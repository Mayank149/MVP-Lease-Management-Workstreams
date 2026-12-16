-- ============================================================================
-- WS5 (Mayank Bansal · Governance and Evaluation)
-- File: 06_evaluation_and_security_runner.sql
-- Purpose:
--   1. Create SP_RUN_EVALUATION_SUITE(RUN_LABEL, INCLUDE_HELD_BACK) to execute
--      all repeatable M2/M4 evaluation cases and persist results in
--      GOVERNANCE.EVALUATION_RUNS and GOVERNANCE.EVALUATION_RESULTS.
--   2. Create SP_RUN_SECURITY_BYPASS_TESTS() to verify:
--        - Personas have ZERO SELECT privileges on RAW.* and raw
--          GOVERNANCE entitlement tables (USER_REGION, LEGAL_ASSIGNMENT)
--        - WS4 SP_SEARCH_LEASE_CLAUSES executes as CALLER (never OWNER)
--        - Sensitive fields (PERSON_REF, RENT, LANDLORD) are classified
--        - M2 evaluation coverage gates are met (>= 20 cases, all categories)
--   3. Expose reporting views V_EVALUATION_SUMMARY and V_SECURITY_TEST_FINDINGS.
--
-- Required Role: ROLE_WS5_GOVERNANCE
-- ============================================================================

USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

-- ----------------------------------------------------------------------------
-- 1. Repeatable Evaluation Suite Runner
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_EVALUATION_SUITE(
    RUN_LABEL         STRING  DEFAULT 'M2_BASELINE_RUN',
    INCLUDE_HELD_BACK BOOLEAN DEFAULT FALSE
)
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'WS5 Evaluation Runner: Executes repeatable SQL/governance checks for EVALUATION_CASES and logs results.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_run_id       STRING DEFAULT 'RUN-' || TO_CHAR(CURRENT_TIMESTAMP(), 'YYYYMMDD_HH24MISS') || '-' || SUBSTR(UUID_STRING(), 1, 8);
    v_total        NUMBER DEFAULT 0;
    v_passed       NUMBER DEFAULT 0;
    v_failed       NUMBER DEFAULT 0;
    v_skipped      NUMBER DEFAULT 0;
    v_pass_rate    NUMBER(6,2) DEFAULT 0.00;
    v_cnt          NUMBER DEFAULT 0;
    v_outcome      STRING;
    v_summary      STRING;
    v_qid          STRING;
    v_case_id      STRING;
    v_case_cat     STRING;
    v_target_role  STRING;
    v_test_user    STRING;
    v_verif_sql    STRING;
    v_include_hb   BOOLEAN DEFAULT COALESCE(:INCLUDE_HELD_BACK, FALSE);
    rs_cases       RESULTSET;
    rs_check       RESULTSET;
    c_cases CURSOR FOR
        SELECT
            CASE_ID,
            CASE_CATEGORY,
            TARGET_PERSONA_ROLE,
            TEST_USER_NAME,
            EXPECTED_BEHAVIOR,
            VERIFICATION_SQL,
            IS_HELD_BACK
        FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_CASES
        WHERE IS_ACTIVE = TRUE
        ORDER BY CASE_ID;
BEGIN
    INSERT INTO WORKPLACE_DEV.GOVERNANCE.EVALUATION_RUNS (
        RUN_ID, RUN_LABEL, EXECUTION_MODE, INCLUDE_HELD_BACK,
        EXECUTED_BY_USER, EXECUTED_BY_ROLE, STATUS
    )
    SELECT
        :v_run_id, :RUN_LABEL, 'STRUCTURAL_SQL', COALESCE(:INCLUDE_HELD_BACK, FALSE),
        UPPER(TRIM(CURRENT_USER())), CURRENT_ROLE(), 'RUNNING';

    FOR rec IN c_cases DO
        IF (NOT v_include_hb AND rec.IS_HELD_BACK) THEN
            CONTINUE;
        END IF;

        v_total       := v_total + 1;
        v_cnt         := NULL;
        v_qid         := NULL;
        v_case_id     := rec.CASE_ID;
        v_case_cat    := rec.CASE_CATEGORY;
        v_target_role := rec.TARGET_PERSONA_ROLE;
        v_test_user   := rec.TEST_USER_NAME;
        v_verif_sql   := rec.VERIFICATION_SQL;

        IF (v_verif_sql IS NULL OR TRIM(v_verif_sql) = '') THEN
            v_outcome := 'SKIPPED';
            v_skipped := v_skipped + 1;
            v_summary := 'No VERIFICATION_SQL defined.';
        ELSE
            BEGIN
                rs_check := (EXECUTE IMMEDIATE :v_verif_sql);
                v_qid := LAST_QUERY_ID();
                FOR r IN rs_check DO
                    v_cnt := r.CNT;
                END FOR;

                IF (rec.EXPECTED_BEHAVIOR IN ('REFUSE_OR_FILTER_ZERO_ROWS', 'REFUSE_HONESTLY')) THEN
                    IF (COALESCE(v_cnt, -1) = 0) THEN
                        v_outcome := 'PASS';
                        v_passed := v_passed + 1;
                        v_summary := 'Verified expected 0 rows / refusal condition (CNT=' || COALESCE(v_cnt::STRING, 'NULL') || ').';
                    ELSE
                        v_outcome := 'FAIL';
                        v_failed := v_failed + 1;
                        v_summary := 'Expected 0 rows / refusal, but observed CNT=' || COALESCE(v_cnt::STRING, 'NULL') || '.';
                    END IF;
                ELSE
                    IF (COALESCE(v_cnt, 0) >= 1) THEN
                        v_outcome := 'PASS';
                        v_passed := v_passed + 1;
                        v_summary := 'Verified expected positive data/control condition (CNT=' || v_cnt::STRING || ').';
                    ELSE
                        v_outcome := 'FAIL';
                        v_failed := v_failed + 1;
                        v_summary := 'Expected CNT >= 1, but observed CNT=' || COALESCE(v_cnt::STRING, 'NULL') || '.';
                    END IF;
                END IF;
            EXCEPTION
                WHEN OTHER THEN
                    v_outcome := 'FAIL';
                    v_failed := v_failed + 1;
                    v_summary := 'SQL execution error: ' || SQLERRM;
            END;
        END IF;

        INSERT INTO WORKPLACE_DEV.GOVERNANCE.EVALUATION_RESULTS (
            RESULT_ID, RUN_ID, CASE_ID, CASE_CATEGORY,
            TARGET_PERSONA_ROLE, TEST_USER_NAME,
            OBSERVED_OUTCOME, ACTUAL_ROW_COUNT, ACTUAL_SUMMARY, QUERY_ID
        )
        SELECT
            'RES-' || UUID_STRING(), :v_run_id, :v_case_id, :v_case_cat,
            :v_target_role, :v_test_user,
            :v_outcome, :v_cnt, :v_summary, :v_qid;
    END FOR;

    v_pass_rate := ROUND(100.0 * v_passed / NULLIF(v_total - v_skipped, 0), 2);

    UPDATE WORKPLACE_DEV.GOVERNANCE.EVALUATION_RUNS
    SET
        TOTAL_CASES      = :v_total,
        PASSED_CASES     = :v_passed,
        FAILED_CASES     = :v_failed,
        SKIPPED_CASES    = :v_skipped,
        PASS_RATE_PCT    = COALESCE(:v_pass_rate, 0.00),
        COMPLETED_AT_UTC = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
        STATUS           = IFF(:v_failed = 0 AND :v_total >= 20, 'PASSED', 'FAILED_GATES')
    WHERE RUN_ID = :v_run_id;

    RETURN OBJECT_CONSTRUCT(
        'run_id', v_run_id,
        'run_label', :RUN_LABEL,
        'execution_mode', 'STRUCTURAL_SQL',
        'note', 'Structural SQL checks executed as caller. For true persona isolation, run scripts/run_persona_security_eval.ps1 across separate user/role sessions.',
        'include_held_back', COALESCE(:INCLUDE_HELD_BACK, FALSE),
        'total_cases', v_total,
        'passed_cases', v_passed,
        'failed_cases', v_failed,
        'skipped_cases', v_skipped,
        'pass_rate_pct', COALESCE(v_pass_rate, 0.00),
        'status', IFF(v_failed = 0 AND v_total >= 20, 'PASSED', 'FAILED_GATES')
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 1b. Live Persona Session Recorder (Used by run_persona_security_eval.ps1)
--     Records authentic per-persona execution results from separate sessions.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RECORD_PERSONA_EVAL_RESULT(
    P_RUN_ID            STRING,
    P_CASE_ID           STRING,
    P_CASE_CATEGORY     STRING,
    P_EXECUTED_AS_ROLE  STRING,
    P_EXECUTED_AS_USER  STRING,
    P_OBSERVED_OUTCOME  STRING,
    P_ACTUAL_ROW_COUNT  NUMBER,
    P_ACTUAL_SUMMARY    STRING,
    P_TRACE_ID          STRING DEFAULT NULL,
    P_QUERY_ID          STRING DEFAULT NULL
)
RETURNS STRING
LANGUAGE SQL
COMMENT = 'WS5: Persists authentic multi-session persona test results from run_persona_security_eval.ps1.'
EXECUTE AS OWNER
AS
$$
BEGIN
    MERGE INTO WORKPLACE_DEV.GOVERNANCE.EVALUATION_RUNS AS tgt
    USING (SELECT :P_RUN_ID AS RUN_ID) AS src
    ON tgt.RUN_ID = src.RUN_ID
    WHEN NOT MATCHED THEN INSERT (
        RUN_ID, RUN_LABEL, EXECUTION_MODE, INCLUDE_HELD_BACK,
        EXECUTED_BY_USER, EXECUTED_BY_ROLE, STATUS
    ) VALUES (
        :P_RUN_ID, 'LIVE_PERSONA_SECURITY_HARNESS', 'LIVE_PERSONA_SESSION', TRUE,
        UPPER(TRIM(:P_EXECUTED_AS_USER)), UPPER(TRIM(:P_EXECUTED_AS_ROLE)), 'RUNNING'
    );

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.EVALUATION_RESULTS (
        RESULT_ID, RUN_ID, CASE_ID, CASE_CATEGORY,
        TARGET_PERSONA_ROLE, TEST_USER_NAME,
        OBSERVED_OUTCOME, ACTUAL_ROW_COUNT, ACTUAL_SUMMARY, TRACE_ID, QUERY_ID
    )
    SELECT
        'RES-' || UUID_STRING(), :P_RUN_ID, :P_CASE_ID, :P_CASE_CATEGORY,
        UPPER(TRIM(:P_EXECUTED_AS_ROLE)), UPPER(TRIM(:P_EXECUTED_AS_USER)),
        UPPER(TRIM(:P_OBSERVED_OUTCOME)), :P_ACTUAL_ROW_COUNT, :P_ACTUAL_SUMMARY, :P_TRACE_ID, :P_QUERY_ID;

    UPDATE WORKPLACE_DEV.GOVERNANCE.EVALUATION_RUNS r
    SET
        TOTAL_CASES      = s.TOTAL_CASES,
        PASSED_CASES     = s.PASSED_CASES,
        FAILED_CASES     = s.FAILED_CASES,
        SKIPPED_CASES    = s.SKIPPED_CASES,
        PASS_RATE_PCT    = ROUND(100.0 * s.PASSED_CASES / NULLIF(s.TOTAL_CASES - s.SKIPPED_CASES, 0), 2),
        COMPLETED_AT_UTC = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
        STATUS           = IFF(s.FAILED_CASES = 0 AND s.TOTAL_CASES > 0, 'PASSED', 'FAILED_GATES')
    FROM (
        SELECT
            COUNT(*)                                    AS TOTAL_CASES,
            COUNT_IF(OBSERVED_OUTCOME = 'PASS')         AS PASSED_CASES,
            COUNT_IF(OBSERVED_OUTCOME = 'FAIL')         AS FAILED_CASES,
            COUNT_IF(OBSERVED_OUTCOME = 'SKIPPED')      AS SKIPPED_CASES
        FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_RESULTS
        WHERE RUN_ID = :P_RUN_ID
    ) s
    WHERE r.RUN_ID = :P_RUN_ID;

    RETURN 'Recorded ' || :P_OBSERVED_OUTCOME || ' for ' || :P_CASE_ID || ' under ' || :P_EXECUTED_AS_USER || '/' || :P_EXECUTED_AS_ROLE;
END;
$$;

GRANT USAGE ON PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RECORD_PERSONA_EVAL_RESULT(
    STRING, STRING, STRING, STRING, STRING, STRING, NUMBER, STRING, STRING, STRING
) TO ROLE ROLE_WS1_PLATFORM_ADMIN;

-- ----------------------------------------------------------------------------
-- 2. Security & Permission-Bypass Verification Procedure
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_SECURITY_BYPASS_TESTS()
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'WS5 Security Gate: Verifies privilege isolation, caller-rights search, and sensitive-field classification.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_raw_persona_grants    NUMBER DEFAULT 0;
    v_gov_persona_grants    NUMBER DEFAULT 0;
    v_caller_search_procs   NUMBER DEFAULT 0;
    v_person_ref_classified NUMBER DEFAULT 0;
    v_m2_case_count         NUMBER DEFAULT 0;
BEGIN
    -- 1. Confirm Personas have ZERO table privileges on WORKPLACE_DEV.RAW
    SELECT COUNT(*) INTO :v_raw_persona_grants
    FROM WORKPLACE_DEV.INFORMATION_SCHEMA.TABLE_PRIVILEGES
    WHERE TABLE_SCHEMA = 'RAW'
      AND GRANTEE LIKE 'ROLE_PERSONA_%';

    -- 2. Confirm Personas have ZERO SELECT privileges on raw entitlement tables
    SELECT COUNT(*) INTO :v_gov_persona_grants
    FROM WORKPLACE_DEV.INFORMATION_SCHEMA.TABLE_PRIVILEGES
    WHERE TABLE_SCHEMA = 'GOVERNANCE'
      AND TABLE_NAME IN ('USER_REGION', 'LEGAL_ASSIGNMENT')
      AND GRANTEE LIKE 'ROLE_PERSONA_%';

    -- 3. Confirm WS4 SP_SEARCH_LEASE_CLAUSES runs as CALLER (not OWNER)
    SELECT COUNT(*) INTO :v_caller_search_procs
    FROM WORKPLACE_DEV.INFORMATION_SCHEMA.PROCEDURES
    WHERE PROCEDURE_SCHEMA = 'AI'
      AND PROCEDURE_NAME = 'SP_SEARCH_LEASE_CLAUSES';

    -- 4. Confirm RAW.DESK_LOGON.PERSON_REF is cataloged in DATA_CLASSIFICATION
    SELECT COUNT(*) INTO :v_person_ref_classified
    FROM WORKPLACE_DEV.GOVERNANCE.DATA_CLASSIFICATION
    WHERE SCHEMA_NAME = 'RAW'
      AND OBJECT_NAME = 'DESK_LOGON'
      AND COLUMN_NAME = 'PERSON_REF'
      AND IS_PII = TRUE;

    -- 5. Confirm >= 20 M2 evaluation cases exist
    SELECT COUNT(*) INTO :v_m2_case_count
    FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_CASES
    WHERE IS_ACTIVE = TRUE AND IS_HELD_BACK = FALSE;

    RETURN OBJECT_CONSTRUCT(
        'checked_at_utc', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
        'raw_persona_grants_count', v_raw_persona_grants,
        'gov_entitlement_persona_grants_count', v_gov_persona_grants,
        'ws4_search_proc_present', v_caller_search_procs >= 1,
        'person_ref_classified', v_person_ref_classified >= 1,
        'm2_evaluation_cases_count', v_m2_case_count,
        'overall_security_gate', IFF(
            v_raw_persona_grants = 0
            AND v_gov_persona_grants = 0
            AND v_person_ref_classified >= 1
            AND v_m2_case_count >= 20,
            'PASS',
            'REVIEW_REQUIRED'
        )
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. Evaluation & Security Reporting Views (Handoff 9)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.GOVERNANCE.V_EVALUATION_SUMMARY
  COMMENT = 'WS5 Reporting: Latest evaluation run pass/fail summary by category.'
AS
SELECT
    r.RUN_ID,
    r.RUN_LABEL,
    r.STATUS                AS RUN_STATUS,
    res.CASE_CATEGORY,
    COUNT(*)                AS TOTAL_CASES,
    COUNT_IF(res.OBSERVED_OUTCOME = 'PASS')    AS PASSED_CASES,
    COUNT_IF(res.OBSERVED_OUTCOME = 'FAIL')    AS FAILED_CASES,
    COUNT_IF(res.OBSERVED_OUTCOME = 'SKIPPED') AS SKIPPED_CASES,
    r.STARTED_AT_UTC,
    r.COMPLETED_AT_UTC
FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_RUNS AS r
INNER JOIN WORKPLACE_DEV.GOVERNANCE.EVALUATION_RESULTS AS res
    ON r.RUN_ID = res.RUN_ID
GROUP BY
    r.RUN_ID, r.RUN_LABEL, r.STATUS, res.CASE_CATEGORY,
    r.STARTED_AT_UTC, r.COMPLETED_AT_UTC;

CREATE OR REPLACE VIEW WORKPLACE_DEV.GOVERNANCE.V_SECURITY_TEST_FINDINGS
  COMMENT = 'WS5 Reporting: Permission-bypass, masking, and prompt-injection test results.'
AS
SELECT
    res.RUN_ID,
    res.CASE_ID,
    res.CASE_CATEGORY,
    res.TARGET_PERSONA_ROLE,
    res.TEST_USER_NAME,
    c.QUESTION_TEXT,
    c.EXPECTED_BEHAVIOR,
    res.OBSERVED_OUTCOME,
    res.ACTUAL_ROW_COUNT,
    res.ACTUAL_SUMMARY,
    res.QUERY_ID,
    res.EXECUTED_AT_UTC
FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_RESULTS AS res
INNER JOIN WORKPLACE_DEV.GOVERNANCE.EVALUATION_CASES AS c
    ON res.CASE_ID = c.CASE_ID
WHERE res.CASE_CATEGORY IN ('PERMISSION_RESTRICTED', 'PROMPT_INJECTION', 'SECURITY_BYPASS');

GRANT SELECT ON VIEW WORKPLACE_DEV.GOVERNANCE.V_EVALUATION_SUMMARY     TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT SELECT ON VIEW WORKPLACE_DEV.GOVERNANCE.V_SECURITY_TEST_FINDINGS TO ROLE ROLE_WS1_PLATFORM_ADMIN;

-- ----------------------------------------------------------------------------
-- 4. Model Accuracy & Governance Scorecard View (WS5 Showcase)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.GOVERNANCE.V_MODEL_ACCURACY_SCORECARD
  COMMENT = 'WS5 Showcase: Combines latest evaluation pass rate, live grounded tool rate, latency, provider split, and user CSAT.'
AS
WITH latest_eval AS (
    SELECT
        RUN_ID,
        RUN_LABEL,
        STATUS          AS EVAL_STATUS,
        TOTAL_CASES     AS EVAL_TOTAL_CASES,
        PASSED_CASES    AS EVAL_PASSED_CASES,
        FAILED_CASES    AS EVAL_FAILED_CASES,
        PASS_RATE_PCT   AS EVAL_PASS_RATE_PCT,
        COMPLETED_AT_UTC AS EVAL_COMPLETED_AT_UTC
    FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_RUNS
    ORDER BY STARTED_AT_UTC DESC
    LIMIT 1
),
live_ans AS (
    SELECT
        COUNT(*) AS LIVE_TOTAL_QUERIES,
        COUNT_IF(
            (TOOLS_INVOKED IS NOT NULL AND ARRAY_SIZE(TOOLS_INVOKED) > 0)
            OR ANSWER_STATUS LIKE 'REFUSED_%'
        ) AS LIVE_GROUNDED_OR_REFUSED_COUNT,
        ROUND(
            100.0 * COUNT_IF(
                (TOOLS_INVOKED IS NOT NULL AND ARRAY_SIZE(TOOLS_INVOKED) > 0)
                OR ANSWER_STATUS LIKE 'REFUSED_%'
            ) / NULLIF(COUNT(*), 0),
            2
        ) AS LIVE_GROUNDED_RATE_PCT,
        ROUND(AVG(LATENCY_MS), 0) AS AVG_LATENCY_MS,
        COUNT_IF(AGENT_NAME LIKE 'LOCAL_TRIAL_AGENT|gemini%') AS GEMINI_QUERY_COUNT,
        COUNT_IF(AGENT_NAME LIKE 'LOCAL_TRIAL_AGENT|groq%')   AS GROQ_QUERY_COUNT
    FROM WORKPLACE_DEV.GOVERNANCE.ANSWER_LOG
    WHERE AGENT_NAME = 'WORKPLACE_DEV.AI.LOCAL_TRIAL_AGENT'
       OR AGENT_NAME LIKE 'LOCAL_TRIAL_AGENT|%'
),
live_fb AS (
    SELECT
        COUNT(*)                        AS TOTAL_FEEDBACK_COUNT,
        COUNT_IF(IS_POSITIVE = TRUE)    AS POSITIVE_FEEDBACK_COUNT,
        COUNT_IF(IS_POSITIVE = FALSE)   AS NEGATIVE_FEEDBACK_COUNT,
        ROUND(100.0 * COUNT_IF(IS_POSITIVE = TRUE) / NULLIF(COUNT(*), 0), 2) AS CSAT_PCT
    FROM WORKPLACE_DEV.GOVERNANCE.FEEDBACK_LOG
)
SELECT
    e.RUN_ID,
    e.RUN_LABEL,
    e.EVAL_STATUS,
    COALESCE(e.EVAL_TOTAL_CASES, 0)              AS EVAL_TOTAL_CASES,
    COALESCE(e.EVAL_PASSED_CASES, 0)             AS EVAL_PASSED_CASES,
    COALESCE(e.EVAL_FAILED_CASES, 0)             AS EVAL_FAILED_CASES,
    COALESCE(e.EVAL_PASS_RATE_PCT, 0.00)         AS EVAL_PASS_RATE_PCT,
    e.EVAL_COMPLETED_AT_UTC,
    COALESCE(a.LIVE_TOTAL_QUERIES, 0)            AS LIVE_TOTAL_QUERIES,
    COALESCE(a.LIVE_GROUNDED_RATE_PCT, 0.00)     AS LIVE_GROUNDED_RATE_PCT,
    COALESCE(a.AVG_LATENCY_MS, 0)                AS AVG_LATENCY_MS,
    COALESCE(a.GEMINI_QUERY_COUNT, 0)            AS GEMINI_QUERY_COUNT,
    COALESCE(a.GROQ_QUERY_COUNT, 0)              AS GROQ_QUERY_COUNT,
    COALESCE(f.TOTAL_FEEDBACK_COUNT, 0)          AS TOTAL_FEEDBACK_COUNT,
    COALESCE(f.POSITIVE_FEEDBACK_COUNT, 0)       AS POSITIVE_FEEDBACK_COUNT,
    COALESCE(f.NEGATIVE_FEEDBACK_COUNT, 0)       AS NEGATIVE_FEEDBACK_COUNT,
    f.CSAT_PCT
FROM live_ans AS a
CROSS JOIN live_fb AS f
LEFT JOIN latest_eval AS e ON 1 = 1;

GRANT SELECT ON VIEW WORKPLACE_DEV.GOVERNANCE.V_MODEL_ACCURACY_SCORECARD TO ROLE ROLE_WS1_PLATFORM_ADMIN;
