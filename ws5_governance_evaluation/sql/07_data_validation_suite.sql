-- ============================================================================
-- WS1 / WS5 (Unified Upstream & Downstream Data Validation Suite)
-- File: 07_data_validation_suite.sql
-- Purpose:
--   1. GOVERNANCE.DATA_VALIDATION_LOG:
--      Persists every upstream, midstream, and downstream validation check.
--   2. GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(RUN_LABEL, FRESHNESS_SLA_MIN):
--      Single stored procedure executing:
--        - UPSTREAM:   RAW.V_UPSTREAM_VALIDATION_ERRORS (ERROR vs WARN)
--        - MIDSTREAM:  CURATED.V_RAW_CURATED_RECONCILIATION +
--                      REFERENCE.V_UNMAPPED_SOURCE_CODES
--        - DOWNSTREAM: SEMANTIC_VIEW parity (SV_WORKPLACE, SV_UTILISATION),
--                      bulk LEASE-6xxx PDF->chunk coverage, and Freshness SLA
-- Required Role: ROLE_WS5_GOVERNANCE (Warehouse: WH_WORKPLACE_ETL_XS)
-- ============================================================================

USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
    VALIDATION_ID     VARCHAR(64)   NOT NULL,
    RUN_ID            VARCHAR(64)   NOT NULL,
    RUN_LABEL         VARCHAR(128)  NOT NULL,
    LAYER             VARCHAR(32)   NOT NULL, -- UPSTREAM | MIDSTREAM | DOWNSTREAM
    CHECK_NAME        VARCHAR(128)  NOT NULL,
    STATUS            VARCHAR(16)   NOT NULL, -- PASS | WARN | FAIL
    FAILED_COUNT      NUMBER(18,0)  NOT NULL DEFAULT 0,
    DETAILS           VARCHAR(2000),
    WAREHOUSE_NAME    VARCHAR(128),
    EXECUTED_BY_ROLE  VARCHAR(128),
    EXECUTED_AT_UTC   TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_DATA_VALIDATION_LOG PRIMARY KEY (VALIDATION_ID)
)
COMMENT = 'WS5/WS1: Audit log of upstream, midstream, and downstream data validation runs.';

CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS (
    REJECTION_ID          VARCHAR(64)   NOT NULL,
    FILE_NAME             VARCHAR(512)  NOT NULL,
    SOURCE_STAGE_OR_PATH  VARCHAR(512),
    MISSING_PCT           NUMBER(5,2)   NOT NULL,
    THRESHOLD_PCT         NUMBER(5,2)   NOT NULL DEFAULT 10.00,
    MISSING_FIELDS        VARCHAR(2000) NOT NULL,
    TOTAL_EXPECTED_FIELDS NUMBER(10,0)  NOT NULL,
    MISSING_FIELD_COUNT   NUMBER(10,0)  NOT NULL,
    STATUS                VARCHAR(64)   NOT NULL DEFAULT 'REJECTED_NOT_WRITTEN_TO_DB',
    REASON                VARCHAR(2000),
    REJECTED_AT_UTC       TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_DOC_INGESTION_REJECTIONS PRIMARY KEY (REJECTION_ID)
)
COMMENT = 'WS3/WS5: Documents blocked from RAW/CURATED ingestion because missing fields met or exceeded the completeness threshold.';

CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(
    P_RUN_LABEL VARCHAR DEFAULT 'MANUAL_VALIDATION_RUN',
    P_FRESHNESS_SLA_MINUTES NUMBER DEFAULT 1440
)
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'Executes upstream RAW, midstream reconciliation, and downstream Semantic/Freshness validation checks and logs results to GOVERNANCE.DATA_VALIDATION_LOG.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_run_id       VARCHAR := 'DVAL-' || UUID_STRING();
    v_wh           VARCHAR := CURRENT_WAREHOUSE();
    v_role         VARCHAR := CURRENT_ROLE();
    v_err_cnt      NUMBER  := 0;
    v_warn_cnt     NUMBER  := 0;
    v_rej_cnt      NUMBER  := 0;
    v_pass_cnt     NUMBER  := 0;
    v_fail_cnt     NUMBER  := 0;
    v_warn_checks  NUMBER  := 0;
    v_total_checks NUMBER  := 0;
    v_unmapped_cnt NUMBER  := 0;
    v_sv_wp_diff   NUMBER  := 0;
    v_sv_util_diff NUMBER  := 0;
    v_bulk_missing NUMBER  := 0;
    v_stale_cnt    NUMBER  := 0;
    v_empty_cnt    NUMBER  := 0;
    v_max_age_min  NUMBER  := 0;
BEGIN
    -- ------------------------------------------------------------------------
    -- 1. UPSTREAM: RAW.V_UPSTREAM_VALIDATION_ERRORS
    -- ------------------------------------------------------------------------
    SELECT
        COUNT_IF(SEVERITY = 'ERROR'),
        COUNT_IF(SEVERITY = 'WARN')
    INTO :v_err_cnt, :v_warn_cnt
    FROM WORKPLACE_DEV.RAW.V_UPSTREAM_VALIDATION_ERRORS;

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'UPSTREAM',
        'UPSTREAM_RAW_QUARANTINE_CHECK',
        CASE WHEN :v_err_cnt > 0 THEN 'FAIL' WHEN :v_warn_cnt > 0 THEN 'WARN' ELSE 'PASS' END,
        :v_err_cnt + :v_warn_cnt,
        'Upstream RAW quarantine: ' || :v_err_cnt || ' ERROR(s), ' || :v_warn_cnt || ' WARN(s) across RAW tables',
        :v_wh,
        :v_role;

    SELECT COUNT(*)
    INTO :v_rej_cnt
    FROM WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS;

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'UPSTREAM',
        'UPSTREAM_DOCUMENT_COMPLETENESS_GATE',
        IFF(:v_rej_cnt > 0, 'WARN', 'PASS'),
        :v_rej_cnt,
        'Documents blocked from DB (>=10% missing fields): ' || :v_rej_cnt,
        :v_wh,
        :v_role;

    -- ------------------------------------------------------------------------
    -- 2. MIDSTREAM: RAW <-> CURATED Reconciliation + Unmapped Codes
    -- ------------------------------------------------------------------------
    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'MIDSTREAM',
        CHECK_NAME,
        STATUS,
        IFF(STATUS = 'PASS', 0, 1),
        DETAILS || ' (source=' || SOURCE_VALUE || ', target=' || TARGET_VALUE || ')',
        :v_wh,
        :v_role
    FROM WORKPLACE_DEV.CURATED.V_RAW_CURATED_RECONCILIATION;

    SELECT COUNT(*)
    INTO :v_unmapped_cnt
    FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES;

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'MIDSTREAM',
        'MIDSTREAM_UNMAPPED_SOURCE_CODES',
        IFF(:v_unmapped_cnt = 0, 'PASS', 'FAIL'),
        :v_unmapped_cnt,
        'Unmapped building/floor source codes in REFERENCE.V_UNMAPPED_SOURCE_CODES: ' || :v_unmapped_cnt,
        :v_wh,
        :v_role;

    -- ------------------------------------------------------------------------
    -- 3. DOWNSTREAM: Semantic View Parity, Bulk PDF Coverage & Freshness SLA
    -- ------------------------------------------------------------------------
    -- 3A. SV_WORKPLACE vs V_WORKPLACE_FLOOR_SUMMARY parity
    WITH sv_wp AS (
        SELECT
            BUILDING_NAME,
            TOTAL_BOOKABLE_DESKS,
            TOTAL_MONTHLY_RENT
        FROM SEMANTIC_VIEW(
            WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
            DIMENSIONS buildings.building_name
            METRICS workplace.total_bookable_desks, workplace.total_monthly_rent
        )
    ),
    ref_wp AS (
        SELECT
            b.BUILDING_NAME,
            SUM(v.BOOKABLE_DESKS) AS TOTAL_BOOKABLE_DESKS,
            SUM(v.MONTHLY_RENT)   AS TOTAL_MONTHLY_RENT
        FROM WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY AS v
        JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
            ON v.BUILDING_ID = b.BUILDING_ID
        GROUP BY b.BUILDING_NAME
    ),
    diffs AS (
        (SELECT * FROM sv_wp EXCEPT SELECT * FROM ref_wp)
        UNION ALL
        (SELECT * FROM ref_wp EXCEPT SELECT * FROM sv_wp)
    )
    SELECT COUNT(*) INTO :v_sv_wp_diff FROM diffs;

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'DOWNSTREAM',
        'DOWNSTREAM_SV_WORKPLACE_PARITY',
        IFF(:v_sv_wp_diff = 0, 'PASS', 'FAIL'),
        :v_sv_wp_diff,
        'SV_WORKPLACE vs V_WORKPLACE_FLOOR_SUMMARY symmetric diff rows: ' || :v_sv_wp_diff,
        :v_wh,
        :v_role;

    -- 3B. SV_UTILISATION formula parity
    WITH util_check AS (
        SELECT *
        FROM SEMANTIC_VIEW(
            WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
            DIMENSIONS buildings.building_name, floors.floor_name
            METRICS occupancy.utilisation_pct, occupancy.total_occupied_desk_hours, occupancy.total_available_desk_hours
        )
    )
    SELECT COUNT_IF(
        ABS(
            UTILISATION_PCT - COALESCE(ROUND(100.0 * TOTAL_OCCUPIED_DESK_HOURS / NULLIF(TOTAL_AVAILABLE_DESK_HOURS, 0), 2), 0)
        ) > 0.01
    )
    INTO :v_sv_util_diff
    FROM util_check;

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'DOWNSTREAM',
        'DOWNSTREAM_SV_UTILISATION_FORMULA',
        IFF(:v_sv_util_diff = 0, 'PASS', 'FAIL'),
        :v_sv_util_diff,
        'SV_UTILISATION utilisation_pct formula mismatches: ' || :v_sv_util_diff,
        :v_wh,
        :v_role;

    -- 3C. Bulk LEASE-6xxx PDF-to-chunk & attribute coverage
    SELECT COUNT(*)
    INTO :v_bulk_missing
    FROM WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED AS d
    WHERE d.LEASE_NUMBER LIKE 'LEASE-6%'
      AND (
          d.MONTHLY_RENT_EXTRACTED IS NULL
          OR d.BUILDING_EXTRACTED IS NULL
          OR NOT EXISTS (
              SELECT 1
              FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS AS c
              WHERE c.FILE_NAME = d.FILE_NAME
          )
      );

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'DOWNSTREAM',
        'DOWNSTREAM_BULK_LEASE_CHUNK_COVERAGE',
        IFF(:v_bulk_missing = 0, 'PASS', 'FAIL'),
        :v_bulk_missing,
        'Bulk LEASE-6xxx PDFs missing extracted rent/building or searchable chunks: ' || :v_bulk_missing,
        :v_wh,
        :v_role;

    -- 3D. Freshness SLA check across all monitored datasets
    SELECT
        COUNT_IF(ROW_COUNT = 0),
        COUNT_IF(COALESCE(INGESTION_AGE_MINUTES, 999999) > :P_FRESHNESS_SLA_MINUTES),
        COALESCE(MAX(INGESTION_AGE_MINUTES), 0)
    INTO :v_empty_cnt, :v_stale_cnt, :v_max_age_min
    FROM WORKPLACE_DEV.CURATED.V_DATA_FRESHNESS_SUMMARY;

    INSERT INTO WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG (
        VALIDATION_ID, RUN_ID, RUN_LABEL, LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS, WAREHOUSE_NAME, EXECUTED_BY_ROLE
    )
    SELECT
        'CHK-' || UUID_STRING(),
        :v_run_id,
        :P_RUN_LABEL,
        'DOWNSTREAM',
        'DOWNSTREAM_FRESHNESS_SLA',
        CASE
            WHEN :v_empty_cnt > 0 THEN 'FAIL'
            WHEN :v_stale_cnt > 0 THEN 'WARN'
            ELSE 'PASS'
        END,
        :v_empty_cnt + :v_stale_cnt,
        'Empty datasets=' || :v_empty_cnt || ', datasets exceeding ' || :P_FRESHNESS_SLA_MINUTES || 'm SLA=' || :v_stale_cnt || ' (max age=' || :v_max_age_min || 'm)',
        :v_wh,
        :v_role;

    -- ------------------------------------------------------------------------
    -- 4. Summarize Run
    -- ------------------------------------------------------------------------
    SELECT
        COUNT(*),
        COUNT_IF(STATUS = 'PASS'),
        COUNT_IF(STATUS = 'WARN'),
        COUNT_IF(STATUS = 'FAIL')
    INTO :v_total_checks, :v_pass_cnt, :v_warn_checks, :v_fail_cnt
    FROM WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG
    WHERE RUN_ID = :v_run_id;

    RETURN OBJECT_CONSTRUCT(
        'run_id', v_run_id,
        'run_label', P_RUN_LABEL,
        'overall_status', IFF(v_fail_cnt > 0, 'FAIL', IFF(v_warn_checks > 0, 'WARN', 'PASS')),
        'total_checks', v_total_checks,
        'passed', v_pass_cnt,
        'warned', v_warn_checks,
        'failed', v_fail_cnt,
        'warehouse', v_wh,
        'role', v_role
    );
END;
$$;

GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG TO ROLE ROLE_WS2_SEMANTICS;
GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG TO ROLE ROLE_WS3_DATA;
GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG TO ROLE ROLE_WS4_AGENTS;

GRANT SELECT, INSERT ON TABLE WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT SELECT, INSERT ON TABLE WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS TO ROLE ROLE_WS3_DATA;
GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS TO ROLE ROLE_WS2_SEMANTICS;
GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS TO ROLE ROLE_WS4_AGENTS;

GRANT USAGE ON PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(VARCHAR, NUMBER) TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT USAGE ON PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(VARCHAR, NUMBER) TO ROLE ROLE_WS2_SEMANTICS;
GRANT USAGE ON PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(VARCHAR, NUMBER) TO ROLE ROLE_WS3_DATA;
GRANT USAGE ON PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(VARCHAR, NUMBER) TO ROLE ROLE_WS4_AGENTS;
