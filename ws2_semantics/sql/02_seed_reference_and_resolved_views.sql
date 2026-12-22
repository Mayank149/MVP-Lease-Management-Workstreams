-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 02_seed_reference_and_resolved_views.sql
-- Purpose:
--   1. Seed canonical BUILDINGS, FLOORS, and LOCATION_CROSSWALK in REFERENCE.
--   2. Populate REFERENCE.SPACE_MASTER from WS3 CURATED.DT_SPACE_CAPACITY via
--      LOCATION_CROSSWALK (no hardcoded desk numbers).
--   3. Create canonical resolved views in WORKPLACE_DEV.REFERENCE so WS2
--      Semantic Views (and WS4/WS5) consume unified BUILDING_ID / FLOOR_ID.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA REFERENCE;

-- ----------------------------------------------------------------------------
-- 1. Seed Canonical Buildings (Idempotent MERGE)
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.BUILDINGS AS tgt
USING (
    SELECT 'BLD-TWR-A'  AS BUILDING_ID, 'Tower A'    AS BUILDING_NAME, 'TWR-A'  AS BUILDING_CODE, 'APAC' AS REGION, 'AU' AS COUNTRY, 'UTC' AS TIMEZONE UNION ALL
    SELECT 'BLD-BLDG-C' AS BUILDING_ID, 'Building C' AS BUILDING_NAME, 'BLDG-C' AS BUILDING_CODE, 'APAC' AS REGION, 'AU' AS COUNTRY, 'UTC' AS TIMEZONE UNION ALL
    SELECT 'BLD-TWR-D'  AS BUILDING_ID, 'Tower D'    AS BUILDING_NAME, 'TWR-D'  AS BUILDING_CODE, 'APAC' AS REGION, 'AU' AS COUNTRY, 'UTC' AS TIMEZONE
) AS src
ON tgt.BUILDING_ID = src.BUILDING_ID
WHEN MATCHED THEN
    UPDATE SET
        tgt.BUILDING_NAME = src.BUILDING_NAME,
        tgt.BUILDING_CODE = src.BUILDING_CODE,
        tgt.REGION        = src.REGION,
        tgt.COUNTRY       = src.COUNTRY,
        tgt.TIMEZONE      = src.TIMEZONE,
        tgt.UPDATED_AT    = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (BUILDING_ID, BUILDING_NAME, BUILDING_CODE, REGION, COUNTRY, TIMEZONE)
    VALUES (src.BUILDING_ID, src.BUILDING_NAME, src.BUILDING_CODE, src.REGION, src.COUNTRY, src.TIMEZONE);

-- ----------------------------------------------------------------------------
-- 2. Seed Canonical Floors (Idempotent MERGE)
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.FLOORS AS tgt
USING (
    SELECT 'FLR-TWR-A-07'  AS FLOOR_ID, 'BLD-TWR-A'  AS BUILDING_ID, 'Level 7' AS FLOOR_NAME, 7 AS FLOOR_NUMBER UNION ALL
    SELECT 'FLR-TWR-A-08'  AS FLOOR_ID, 'BLD-TWR-A'  AS BUILDING_ID, 'Level 8' AS FLOOR_NAME, 8 AS FLOOR_NUMBER UNION ALL
    SELECT 'FLR-BLDG-C-03' AS FLOOR_ID, 'BLD-BLDG-C' AS BUILDING_ID, 'Floor 3' AS FLOOR_NAME, 3 AS FLOOR_NUMBER UNION ALL
    SELECT 'FLR-TWR-D-02'  AS FLOOR_ID, 'BLD-TWR-D'  AS BUILDING_ID, 'Level 2' AS FLOOR_NAME, 2 AS FLOOR_NUMBER
) AS src
ON tgt.FLOOR_ID = src.FLOOR_ID
WHEN MATCHED THEN
    UPDATE SET
        tgt.BUILDING_ID  = src.BUILDING_ID,
        tgt.FLOOR_NAME   = src.FLOOR_NAME,
        tgt.FLOOR_NUMBER = src.FLOOR_NUMBER,
        tgt.UPDATED_AT   = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (FLOOR_ID, BUILDING_ID, FLOOR_NAME, FLOOR_NUMBER)
    VALUES (src.FLOOR_ID, src.BUILDING_ID, src.FLOOR_NAME, src.FLOOR_NUMBER);

-- ----------------------------------------------------------------------------
-- 3. Seed Generic Pattern Mapping Rules (Replaces 18 hardcoded crosswalk rows)
--    Dynamic discovery matches CURATED.V_SOURCE_LOCATION_IDENTIFIERS +
--    DT_OCCUPANCY_EVENTS against BUILDINGS, FLOORS, and these generic rules.
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_MAPPING_RULES AS tgt
USING (
    SELECT 'RULE-BLDG-TWR-A'  AS RULE_ID, 'BUILDING_ALIAS' AS TARGET_TYPE, '(TOWER\\s*A|TWR-?A|MEL-A)'    AS MATCH_PATTERN, 'BLD-TWR-A'  AS BUILDING_ID, CAST(NULL AS NUMBER(5,0)) AS FLOOR_NUMBER, 92.00 AS CONFIDENCE_SCORE, 10 AS PRIORITY, 'Matches Tower A / MEL-A building tokens' AS DESCRIPTION UNION ALL
    SELECT 'RULE-BLDG-BLDG-C',            'BUILDING_ALIAS',               '(BUILDING\\s*C|BLDG-?C|C-L)', 'BLD-BLDG-C',              NULL,                          92.00,                    20,          'Matches Building C / C-L* building tokens' UNION ALL
    SELECT 'RULE-BLDG-TWR-D',             'BUILDING_ALIAS',               '(TOWER\\s*D|TWR-?D)',          'BLD-TWR-D',               NULL,                          92.00,                    30,          'Matches Tower D building tokens' UNION ALL
    SELECT 'RULE-FLR-EIGHT',              'FLOOR_TOKEN',                  '\\bEIGHT\\b',                   NULL,                      8,                             92.00,                    10,          'Maps spelled floor number EIGHT -> 8' UNION ALL
    SELECT 'RULE-FLR-SEVEN',              'FLOOR_TOKEN',                  '\\bSEVEN\\b',                   NULL,                      7,                             92.00,                    10,          'Maps spelled floor number SEVEN -> 7' UNION ALL
    SELECT 'RULE-FLR-THREE',              'FLOOR_TOKEN',                  '\\bTHREE\\b',                   NULL,                      3,                             92.00,                    10,          'Maps spelled floor number THREE -> 3' UNION ALL
    SELECT 'RULE-FLR-TWO',                'FLOOR_TOKEN',                  '\\bTWO\\b',                     NULL,                      2,                             92.00,                    10,          'Maps spelled floor number TWO -> 2'
) AS src
ON tgt.RULE_ID = src.RULE_ID
WHEN MATCHED THEN
    UPDATE SET
        tgt.TARGET_TYPE      = src.TARGET_TYPE,
        tgt.MATCH_PATTERN    = src.MATCH_PATTERN,
        tgt.BUILDING_ID      = src.BUILDING_ID,
        tgt.FLOOR_NUMBER     = src.FLOOR_NUMBER,
        tgt.CONFIDENCE_SCORE = src.CONFIDENCE_SCORE,
        tgt.PRIORITY         = src.PRIORITY,
        tgt.DESCRIPTION      = src.DESCRIPTION,
        tgt.IS_ACTIVE        = TRUE,
        tgt.UPDATED_AT       = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (RULE_ID, TARGET_TYPE, MATCH_PATTERN, BUILDING_ID, FLOOR_NUMBER, CONFIDENCE_SCORE, PRIORITY, DESCRIPTION)
    VALUES (src.RULE_ID, src.TARGET_TYPE, src.MATCH_PATTERN, src.BUILDING_ID, src.FLOOR_NUMBER, src.CONFIDENCE_SCORE, src.PRIORITY, src.DESCRIPTION);

-- ----------------------------------------------------------------------------
-- 3b. Dynamic Crosswalk Discovery & 4-Checkpoint Confidence Scoring Procedure
--     Weighted score: 0.20*S + 0.35*M + 0.25*X + 0.20*V (version: ws2_mapping_v1)
--     Hard-failure gates override any high score. Never overwrites steward
--     APPROVED or REJECTED decisions.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.REFERENCE.SP_DISCOVER_AND_PROPOSE_CROSSWALKS(
    AUTO_APPROVE_THRESHOLD NUMBER DEFAULT 90
)
RETURNS STRING
LANGUAGE SQL
COMMENT = 'WS2: 4-checkpoint confidence scoring, hard gates, staging, validation history, and crosswalk promotion.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_staged   NUMBER DEFAULT 0;
    v_promoted NUMBER DEFAULT 0;
    v_pending  NUMBER DEFAULT 0;
    v_failed   NUMBER DEFAULT 0;
BEGIN
    CREATE OR REPLACE TEMPORARY TABLE WORKPLACE_DEV.REFERENCE._TMP_WS2_SCORED AS
    WITH sensor_context AS (
        SELECT
            UPPER(TRIM(SOURCE_FLOOR_CODE)) AS SOURCE_CODE,
            MAX(SOURCE_BUILDING_LABEL)     AS ENRICHED_BUILDING_NAME,
            MAX(SOURCE_FLOOR_LABEL)        AS ENRICHED_FLOOR_NAME
        FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_EVENTS
        WHERE SOURCE_FLOOR_CODE IS NOT NULL
        GROUP BY UPPER(TRIM(SOURCE_FLOOR_CODE))
    ),
    raw_source_counts AS (
        SELECT
            UPPER(TRIM(SOURCE_SYSTEM))     AS SOURCE_SYSTEM,
            UPPER(TRIM(SOURCE_FLOOR_CODE)) AS SOURCE_CODE,
            COUNT(*)                       AS RAW_OCCURRENCES
        FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS
        WHERE NULLIF(TRIM(SOURCE_FLOOR_CODE), '') IS NOT NULL
        GROUP BY UPPER(TRIM(SOURCE_SYSTEM)), UPPER(TRIM(SOURCE_FLOOR_CODE))
    ),
    dedup_sources AS (
        SELECT
            UPPER(TRIM(s.SOURCE_SYSTEM))                                   AS SOURCE_SYSTEM,
            UPPER(TRIM(s.SOURCE_FLOOR_CODE))                               AS SOURCE_CODE,
            COALESCE(NULLIF(TRIM(s.SOURCE_BUILDING_NAME), ''), sc.ENRICHED_BUILDING_NAME) AS EFF_BUILDING_NAME,
            COALESCE(NULLIF(TRIM(s.SOURCE_FLOOR_NAME), ''), sc.ENRICHED_FLOOR_NAME)       AS EFF_FLOOR_NAME,
            UPPER(
                COALESCE(NULLIF(TRIM(s.SOURCE_BUILDING_NAME), ''), sc.ENRICHED_BUILDING_NAME, '') || ' ' ||
                COALESCE(NULLIF(TRIM(s.SOURCE_FLOOR_NAME), ''), sc.ENRICHED_FLOOR_NAME, '') || ' ' ||
                UPPER(TRIM(s.SOURCE_FLOOR_CODE))
            ) AS COMBINED_TEXT,
            COALESCE(rsc.RAW_OCCURRENCES, 1)                               AS RAW_OCCURRENCES
        FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS AS s
        LEFT JOIN sensor_context AS sc
            ON UPPER(TRIM(s.SOURCE_SYSTEM)) = 'SENSOR_READING'
           AND UPPER(TRIM(s.SOURCE_FLOOR_CODE)) = sc.SOURCE_CODE
        LEFT JOIN raw_source_counts AS rsc
            ON UPPER(TRIM(s.SOURCE_SYSTEM)) = rsc.SOURCE_SYSTEM
           AND UPPER(TRIM(s.SOURCE_FLOOR_CODE)) = rsc.SOURCE_CODE
        WHERE NULLIF(TRIM(s.SOURCE_FLOOR_CODE), '') IS NOT NULL
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY UPPER(TRIM(s.SOURCE_SYSTEM)), UPPER(TRIM(s.SOURCE_FLOOR_CODE))
            ORDER BY LENGTH(COALESCE(s.SOURCE_FLOOR_NAME, '')) DESC, s.SOURCE_BUILDING_NAME DESC NULLS LAST
        ) = 1
    ),
    bldg_candidates AS (
        SELECT
            ds.*,
            COALESCE(b_exact.BUILDING_ID, r_bldg.BUILDING_ID) AS PROPOSED_BUILDING_ID,
            COALESCE(b_exact.IS_ACTIVE, r_bldg_b.IS_ACTIVE, FALSE) AS BUILDING_IS_ACTIVE,
            COUNT(DISTINCT COALESCE(b_exact.BUILDING_ID, r_bldg.BUILDING_ID)) OVER (
                PARTITION BY ds.SOURCE_SYSTEM, ds.SOURCE_CODE
            ) AS DISTINCT_BLDG_MATCHES,
            CASE
                WHEN b_exact.BUILDING_ID IS NOT NULL THEN 95.00
                WHEN r_bldg.BUILDING_ID IS NOT NULL  THEN r_bldg.CONFIDENCE_SCORE
                ELSE 0.00
            END AS RULE_BLDG_CONFIDENCE,
            CASE
                WHEN b_exact.BUILDING_ID IS NOT NULL THEN 'AUTO_DATA_ENRICHED'
                WHEN r_bldg.BUILDING_ID IS NOT NULL  THEN 'AUTO_RULE_ENGINE'
                ELSE 'UNMATCHED_MANUAL_REVIEW'
            END AS MATCH_METHOD
        FROM dedup_sources AS ds
        LEFT JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b_exact
            ON b_exact.IS_ACTIVE = TRUE
           AND (
               ds.COMBINED_TEXT ILIKE '%' || b_exact.BUILDING_NAME || '%'
               OR ds.COMBINED_TEXT ILIKE '%' || b_exact.BUILDING_CODE || '%'
           )
        LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_MAPPING_RULES AS r_bldg
            ON r_bldg.TARGET_TYPE = 'BUILDING_ALIAS'
           AND r_bldg.IS_ACTIVE = TRUE
           AND REGEXP_LIKE(ds.COMBINED_TEXT, '.*' || r_bldg.MATCH_PATTERN || '.*', 'i')
        LEFT JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS r_bldg_b
            ON r_bldg.BUILDING_ID = r_bldg_b.BUILDING_ID
    ),
    bldg_resolved AS (
        SELECT *
        FROM bldg_candidates
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY SOURCE_SYSTEM, SOURCE_CODE
            ORDER BY IFF(MATCH_METHOD = 'AUTO_DATA_ENRICHED', 0, 1) ASC, RULE_BLDG_CONFIDENCE DESC
        ) = 1
    ),
    floor_resolved AS (
        SELECT
            br.*,
            COALESCE(
                TRY_TO_NUMBER(REGEXP_SUBSTR(br.COMBINED_TEXT, '(LEVEL|FLOOR|FL|F|L)[- [:space:]]*0*([0-9]+)', 1, 1, 'ie', 2)),
                TRY_TO_NUMBER(REGEXP_SUBSTR(br.SOURCE_CODE, '-0*([0-9]+)$', 1, 1, 'ie', 1)),
                r_flr.FLOOR_NUMBER
            ) AS PARSED_FLOOR_NUMBER
        FROM bldg_resolved AS br
        LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_MAPPING_RULES AS r_flr
            ON r_flr.TARGET_TYPE = 'FLOOR_TOKEN'
           AND r_flr.IS_ACTIVE = TRUE
           AND REGEXP_LIKE(br.COMBINED_TEXT, '.*' || r_flr.MATCH_PATTERN || '.*', 'i')
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY br.SOURCE_SYSTEM, br.SOURCE_CODE
            ORDER BY COALESCE(r_flr.PRIORITY, 999) ASC
        ) = 1
    ),
    floor_joined AS (
        SELECT
            fr.*,
            f.FLOOR_ID                                     AS PROPOSED_FLOOR_ID,
            COALESCE(f.IS_ACTIVE, FALSE)                   AS FLOOR_IS_ACTIVE,
            (f.BUILDING_ID = fr.PROPOSED_BUILDING_ID)      AS FLOOR_BELONGS_TO_BLDG
        FROM floor_resolved AS fr
        LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
            ON fr.PROPOSED_BUILDING_ID = f.BUILDING_ID
           AND fr.PARSED_FLOOR_NUMBER  = f.FLOOR_NUMBER
           AND f.IS_ACTIVE = TRUE
    ),
    cross_source_evidence AS (
        SELECT
            fj.*,
            (
                SELECT COUNT(DISTINCT fj2.SOURCE_SYSTEM)
                FROM floor_joined AS fj2
                WHERE fj2.PROPOSED_FLOOR_ID = fj.PROPOSED_FLOOR_ID
                  AND fj2.PROPOSED_FLOOR_ID IS NOT NULL
                  AND fj2.SOURCE_SYSTEM <> fj.SOURCE_SYSTEM
            ) AS PEER_SYSTEM_COUNT,
            (
                SELECT COUNT(DISTINCT fj2.PROPOSED_FLOOR_ID)
                FROM floor_joined AS fj2
                WHERE fj2.SOURCE_CODE = fj.SOURCE_CODE
                  AND fj2.PROPOSED_FLOOR_ID IS NOT NULL
            ) AS DISTINCT_FLOOR_CLAIMS_FOR_CODE,
            (
                SELECT COUNT(*)
                FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm
                WHERE sm.FLOOR_ID = fj.PROPOSED_FLOOR_ID
            ) AS HAS_SPACE_MASTER_ROW
        FROM floor_joined AS fj
    ),
    checkpoints AS (
        SELECT
            cs.*,
            IFF(NULLIF(TRIM(cs.SOURCE_SYSTEM), '') IS NOT NULL AND NULLIF(TRIM(cs.SOURCE_CODE), '') IS NOT NULL,
                IFF(cs.EFF_BUILDING_NAME IS NOT NULL OR cs.EFF_FLOOR_NAME IS NOT NULL, 100.00, 90.00),
                0.00
            ) AS S_SCORE,
            IFF(NULLIF(TRIM(cs.SOURCE_SYSTEM), '') IS NOT NULL AND NULLIF(TRIM(cs.SOURCE_CODE), '') IS NOT NULL, 'PASS', 'FAIL') AS S_STATUS,
            IFF(NULLIF(TRIM(cs.SOURCE_SYSTEM), '') IS NOT NULL AND NULLIF(TRIM(cs.SOURCE_CODE), '') IS NOT NULL,
                'Source system and normalized source code are present',
                'Missing or blank source_system / source_code'
            ) AS S_REASON,

            CASE
                WHEN cs.PROPOSED_BUILDING_ID IS NULL OR NOT cs.BUILDING_IS_ACTIVE THEN 0.00
                WHEN cs.PROPOSED_FLOOR_ID IS NULL OR NOT cs.FLOOR_IS_ACTIVE THEN 0.00
                WHEN NOT COALESCE(cs.FLOOR_BELONGS_TO_BLDG, FALSE) THEN 0.00
                WHEN cs.DISTINCT_BLDG_MATCHES > 1 THEN 50.00
                ELSE cs.RULE_BLDG_CONFIDENCE
            END AS M_SCORE,
            CASE
                WHEN cs.PROPOSED_BUILDING_ID IS NULL OR NOT cs.BUILDING_IS_ACTIVE THEN 'FAIL'
                WHEN cs.PROPOSED_FLOOR_ID IS NULL OR NOT cs.FLOOR_IS_ACTIVE THEN 'FAIL'
                WHEN NOT COALESCE(cs.FLOOR_BELONGS_TO_BLDG, FALSE) THEN 'FAIL'
                WHEN cs.DISTINCT_BLDG_MATCHES > 1 THEN 'FAIL'
                ELSE 'PASS'
            END AS M_STATUS,
            CASE
                WHEN cs.PROPOSED_BUILDING_ID IS NULL OR NOT cs.BUILDING_IS_ACTIVE THEN 'Canonical building missing or inactive'
                WHEN cs.PROPOSED_FLOOR_ID IS NULL OR NOT cs.FLOOR_IS_ACTIVE THEN 'Canonical floor missing or inactive'
                WHEN NOT COALESCE(cs.FLOOR_BELONGS_TO_BLDG, FALSE) THEN 'Floor does not belong to proposed building'
                WHEN cs.DISTINCT_BLDG_MATCHES > 1 THEN 'Ambiguous: matched multiple canonical buildings'
                ELSE 'Active building and floor exist; floor belongs to building'
            END AS M_REASON,

            CASE
                WHEN cs.PROPOSED_FLOOR_ID IS NULL THEN 0.00
                WHEN cs.DISTINCT_FLOOR_CLAIMS_FOR_CODE > 1 THEN 0.00
                WHEN cs.PEER_SYSTEM_COUNT >= 3 THEN 100.00
                WHEN cs.PEER_SYSTEM_COUNT >= 1 THEN 85.00
                ELSE NULL
            END AS X_SCORE,
            CASE
                WHEN cs.PROPOSED_FLOOR_ID IS NULL THEN 'FAIL'
                WHEN cs.DISTINCT_FLOOR_CLAIMS_FOR_CODE > 1 THEN 'FAIL'
                WHEN cs.PEER_SYSTEM_COUNT >= 3 THEN 'PASS'
                WHEN cs.PEER_SYSTEM_COUNT >= 1 THEN 'PARTIAL'
                ELSE 'NOT_EVALUATED'
            END AS X_STATUS,
            CASE
                WHEN cs.PROPOSED_FLOOR_ID IS NULL THEN 'Cannot evaluate cross-source consistency without canonical floor'
                WHEN cs.DISTINCT_FLOOR_CLAIMS_FOR_CODE > 1 THEN 'Conflicting canonical floor claims across source systems'
                WHEN cs.PEER_SYSTEM_COUNT >= 3 THEN 'All related source systems corroborate canonical floor'
                WHEN cs.PEER_SYSTEM_COUNT >= 1 THEN 'Related source evidence agrees with limited peer coverage'
                ELSE 'No peer source-system evidence available (NOT_EVALUATED)'
            END AS X_REASON,

            CASE
                WHEN cs.PROPOSED_FLOOR_ID IS NULL OR cs.PROPOSED_BUILDING_ID IS NULL THEN 0.00
                WHEN cs.DISTINCT_BLDG_MATCHES > 1 THEN 0.00
                WHEN cs.HAS_SPACE_MASTER_ROW >= 1 THEN 95.00
                ELSE 90.00
            END AS V_SCORE,
            CASE
                WHEN cs.PROPOSED_FLOOR_ID IS NULL OR cs.PROPOSED_BUILDING_ID IS NULL THEN 'FAIL'
                WHEN cs.DISTINCT_BLDG_MATCHES > 1 THEN 'FAIL'
                ELSE 'PASS'
            END AS V_STATUS,
            CASE
                WHEN cs.PROPOSED_FLOOR_ID IS NULL OR cs.PROPOSED_BUILDING_ID IS NULL THEN 'Unresolved mapping cannot satisfy semantic grain'
                WHEN cs.DISTINCT_BLDG_MATCHES > 1 THEN 'Ambiguous mapping risks fan-out in resolved views'
                ELSE 'Resolved mapping satisfies uniqueness and 1:1 floor grain checks'
            END AS V_REASON
        FROM cross_source_evidence AS cs
    ),
    final_scored AS (
        SELECT
            c.*,
            ROUND(
                (0.20 * c.S_SCORE)
                + (0.35 * c.M_SCORE)
                + (0.25 * COALESCE(c.X_SCORE, 0.00))
                + (0.20 * c.V_SCORE),
                2
            ) AS FINAL_SCORE,
            (
                c.S_STATUS = 'FAIL'
                OR c.M_STATUS = 'FAIL'
                OR c.X_STATUS = 'FAIL'
                OR c.V_STATUS = 'FAIL'
                OR c.X_STATUS = 'NOT_EVALUATED'
                OR c.DISTINCT_BLDG_MATCHES > 1
                OR c.DISTINCT_FLOOR_CLAIMS_FOR_CODE > 1
            ) AS HARD_GATE_FAILED,
            CASE
                WHEN c.S_STATUS = 'FAIL' THEN c.S_REASON
                WHEN c.M_STATUS = 'FAIL' THEN c.M_REASON
                WHEN c.X_STATUS = 'FAIL' THEN c.X_REASON
                WHEN c.V_STATUS = 'FAIL' THEN c.V_REASON
                WHEN c.X_STATUS = 'NOT_EVALUATED' THEN 'Required checkpoint cross_source_consistency is NOT_EVALUATED'
                ELSE NULL
            END AS HARD_GATE_REASON
        FROM checkpoints AS c
    )
    SELECT
        fs.*,
        IFF(
            fs.FINAL_SCORE >= :AUTO_APPROVE_THRESHOLD AND NOT fs.HARD_GATE_FAILED,
            'AUTO_APPROVED',
            'PENDING'
        ) AS COMPUTED_APPROVAL_STATUS,
        OBJECT_CONSTRUCT(
            'validation_version', 'ws2_mapping_v1',
            'source_validation', OBJECT_CONSTRUCT('status', fs.S_STATUS, 'score', fs.S_SCORE, 'reason', fs.S_REASON),
            'canonical_mapping', OBJECT_CONSTRUCT('status', fs.M_STATUS, 'score', fs.M_SCORE, 'reason', fs.M_REASON),
            'cross_source_consistency', OBJECT_CONSTRUCT('status', fs.X_STATUS, 'score', fs.X_SCORE, 'reason', fs.X_REASON),
            'semantic_validation', OBJECT_CONSTRUCT('status', fs.V_STATUS, 'score', fs.V_SCORE, 'reason', fs.V_REASON),
            'hard_gate_failed', fs.HARD_GATE_FAILED,
            'hard_gate_reason', fs.HARD_GATE_REASON,
            'final_confidence_score', fs.FINAL_SCORE
        ) AS VALIDATION_DETAILS_JSON
    FROM final_scored AS fs;

    -- Stage results into LOCATION_CROSSWALK_STAGING without overwriting steward APPROVED/REJECTED decisions
    MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING AS tgt
    USING WORKPLACE_DEV.REFERENCE._TMP_WS2_SCORED AS src
    ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM
    AND tgt.SOURCE_CODE  = src.SOURCE_CODE
    WHEN MATCHED AND tgt.APPROVAL_STATUS NOT IN ('APPROVED', 'REJECTED') THEN
        UPDATE SET
            tgt.SOURCE_BUILDING_NAME      = src.EFF_BUILDING_NAME,
            tgt.SOURCE_FLOOR_NAME         = src.EFF_FLOOR_NAME,
            tgt.PROPOSED_BUILDING_ID      = src.PROPOSED_BUILDING_ID,
            tgt.PROPOSED_FLOOR_ID         = src.PROPOSED_FLOOR_ID,
            tgt.MATCH_METHOD              = src.MATCH_METHOD,
            tgt.CONFIDENCE_SCORE          = src.FINAL_SCORE,
            tgt.SOURCE_VALIDATION_SCORE   = src.S_SCORE,
            tgt.MAPPING_VALIDATION_SCORE  = src.M_SCORE,
            tgt.CONSISTENCY_SCORE         = src.X_SCORE,
            tgt.SEMANTIC_VALIDATION_SCORE = src.V_SCORE,
            tgt.VALIDATION_DETAILS        = src.VALIDATION_DETAILS_JSON,
            tgt.VALIDATION_FAILED         = src.HARD_GATE_FAILED,
            tgt.VALIDATION_VERSION        = 'ws2_mapping_v1',
            tgt.APPROVAL_STATUS           = src.COMPUTED_APPROVAL_STATUS,
            tgt.NOTES                     = COALESCE(src.HARD_GATE_REASON, 'Scored via ws2_mapping_v1'),
            tgt.UPDATED_AT                = CURRENT_TIMESTAMP()
    WHEN NOT MATCHED THEN
        INSERT (
            SOURCE_SYSTEM, SOURCE_CODE, SOURCE_BUILDING_NAME, SOURCE_FLOOR_NAME,
            PROPOSED_BUILDING_ID, PROPOSED_FLOOR_ID, MATCH_METHOD,
            CONFIDENCE_SCORE, SOURCE_VALIDATION_SCORE, MAPPING_VALIDATION_SCORE,
            CONSISTENCY_SCORE, SEMANTIC_VALIDATION_SCORE, VALIDATION_DETAILS,
            VALIDATION_FAILED, VALIDATION_VERSION, APPROVAL_STATUS, NOTES
        ) VALUES (
            src.SOURCE_SYSTEM, src.SOURCE_CODE, src.EFF_BUILDING_NAME, src.EFF_FLOOR_NAME,
            src.PROPOSED_BUILDING_ID, src.PROPOSED_FLOOR_ID, src.MATCH_METHOD,
            src.FINAL_SCORE, src.S_SCORE, src.M_SCORE,
            src.X_SCORE, src.V_SCORE, src.VALIDATION_DETAILS_JSON,
            src.HARD_GATE_FAILED, 'ws2_mapping_v1', src.COMPUTED_APPROVAL_STATUS,
            COALESCE(src.HARD_GATE_REASON, 'Scored via ws2_mapping_v1')
        );

    v_staged := SQLROWCOUNT;

    -- Append audit snapshot to LOCATION_MAPPING_VALIDATION_HISTORY
    INSERT INTO WORKPLACE_DEV.REFERENCE.LOCATION_MAPPING_VALIDATION_HISTORY (
        SOURCE_SYSTEM, SOURCE_CODE, PROPOSED_BUILDING_ID, PROPOSED_FLOOR_ID,
        SOURCE_VALIDATION_SCORE, MAPPING_VALIDATION_SCORE, CONSISTENCY_SCORE,
        SEMANTIC_VALIDATION_SCORE, FINAL_CONFIDENCE_SCORE, HARD_GATE_FAILED,
        APPROVAL_STATUS, VALIDATION_VERSION, VALIDATION_DETAILS
    )
    SELECT
        SOURCE_SYSTEM, SOURCE_CODE, PROPOSED_BUILDING_ID, PROPOSED_FLOOR_ID,
        S_SCORE, M_SCORE, X_SCORE, V_SCORE, FINAL_SCORE, HARD_GATE_FAILED,
        COMPUTED_APPROVAL_STATUS, 'ws2_mapping_v1', VALIDATION_DETAILS_JSON
    FROM WORKPLACE_DEV.REFERENCE._TMP_WS2_SCORED;

    -- Promote only valid AUTO_APPROVED and steward APPROVED candidates to LOCATION_CROSSWALK
    MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS tgt
    USING (
        SELECT
            s.STAGING_ID,
            s.SOURCE_SYSTEM,
            s.SOURCE_CODE,
            s.PROPOSED_FLOOR_ID    AS FLOOR_ID,
            s.PROPOSED_BUILDING_ID AS BUILDING_ID,
            s.CONFIDENCE_SCORE,
            s.MATCH_METHOD,
            s.APPROVAL_STATUS,
            COALESCE(s.VALIDATION_VERSION, 'ws2_mapping_v1') AS VALIDATION_VERSION,
            s.MATCH_METHOD || ' (' || s.APPROVAL_STATUS || ', conf=' || COALESCE(s.CONFIDENCE_SCORE::STRING, '0') || ')' AS RESOLUTION_RULE
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING AS s
        INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
            ON s.PROPOSED_BUILDING_ID = b.BUILDING_ID AND b.IS_ACTIVE = TRUE
        INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
            ON s.PROPOSED_FLOOR_ID = f.FLOOR_ID AND f.BUILDING_ID = b.BUILDING_ID AND f.IS_ACTIVE = TRUE
        WHERE s.APPROVAL_STATUS IN ('AUTO_APPROVED', 'APPROVED')
          AND (s.APPROVAL_STATUS = 'APPROVED' OR COALESCE(s.VALIDATION_FAILED, FALSE) = FALSE)
    ) AS src
    ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM
    AND tgt.SOURCE_CODE  = src.SOURCE_CODE
    WHEN MATCHED THEN
        UPDATE SET
            tgt.FLOOR_ID           = src.FLOOR_ID,
            tgt.BUILDING_ID        = src.BUILDING_ID,
            tgt.RESOLUTION_RULE    = src.RESOLUTION_RULE,
            tgt.CONFIDENCE_SCORE   = src.CONFIDENCE_SCORE,
            tgt.MATCH_METHOD       = src.MATCH_METHOD,
            tgt.APPROVAL_STATUS    = src.APPROVAL_STATUS,
            tgt.STAGING_ID         = src.STAGING_ID,
            tgt.VALIDATION_VERSION = src.VALIDATION_VERSION,
            tgt.IS_ACTIVE          = TRUE,
            tgt.UPDATED_AT         = CURRENT_TIMESTAMP()
    WHEN NOT MATCHED THEN
        INSERT (
            SOURCE_SYSTEM, SOURCE_CODE, FLOOR_ID, BUILDING_ID, RESOLUTION_RULE,
            CONFIDENCE_SCORE, MATCH_METHOD, APPROVAL_STATUS, STAGING_ID, VALIDATION_VERSION
        ) VALUES (
            src.SOURCE_SYSTEM, src.SOURCE_CODE, src.FLOOR_ID, src.BUILDING_ID, src.RESOLUTION_RULE,
            src.CONFIDENCE_SCORE, src.MATCH_METHOD, src.APPROVAL_STATUS, src.STAGING_ID, src.VALIDATION_VERSION
        );

    v_promoted := SQLROWCOUNT;

    SELECT
        COUNT_IF(APPROVAL_STATUS = 'PENDING'),
        COUNT_IF(COALESCE(VALIDATION_FAILED, FALSE) = TRUE)
    INTO :v_pending, :v_failed
    FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING;

    DROP TABLE IF EXISTS WORKPLACE_DEV.REFERENCE._TMP_WS2_SCORED;

    RETURN 'SP_DISCOVER_AND_PROPOSE_CROSSWALKS completed. Staged=' || v_staged
        || ', Promoted=' || v_promoted
        || ', PendingReview=' || v_pending
        || ', HardGateFailed=' || v_failed;
END;
$$;

-- ----------------------------------------------------------------------------
-- 3c. Steward Approval / Rejection Procedure (Validates active parent-child IDs,
--     requires reason, preserves computed score, and updates active crosswalk)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.REFERENCE.SP_REVIEW_CROSSWALK_CANDIDATE(
    P_SOURCE_SYSTEM STRING,
    P_SOURCE_CODE   STRING,
    P_DECISION      STRING, -- 'APPROVE' or 'REJECT'
    P_BUILDING_ID   STRING DEFAULT NULL,
    P_FLOOR_ID      STRING DEFAULT NULL,
    P_NOTES         STRING DEFAULT NULL
)
RETURNS STRING
LANGUAGE SQL
COMMENT = 'WS2: Steward approval workflow validating active canonical building/floor and preserving audit metadata.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_sys        STRING DEFAULT UPPER(TRIM(:P_SOURCE_SYSTEM));
    v_code       STRING DEFAULT UPPER(TRIM(:P_SOURCE_CODE));
    v_decision   STRING DEFAULT UPPER(TRIM(:P_DECISION));
    v_notes      STRING DEFAULT NULLIF(TRIM(COALESCE(:P_NOTES, '')), '');
    v_bldg       STRING;
    v_floor      STRING;
    v_valid_pair NUMBER DEFAULT 0;
    v_exists_stg NUMBER DEFAULT 0;
    v_staging_id STRING;
    v_score      NUMBER(5,2);
    v_method     STRING;
    v_ver        STRING;
BEGIN
    IF (:v_decision NOT IN ('APPROVE', 'REJECT')) THEN
        RETURN 'ERROR: P_DECISION must be APPROVE or REJECT.';
    END IF;

    IF (:v_notes IS NULL) THEN
        RETURN 'ERROR: A review reason/comment (P_NOTES) is required for steward decisions.';
    END IF;

    SELECT COUNT(*) INTO :v_exists_stg
    FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
    WHERE SOURCE_SYSTEM = :v_sys
      AND SOURCE_CODE   = :v_code;

    IF (:v_exists_stg = 0) THEN
        RETURN 'ERROR: Candidate ' || :v_sys || ' / ' || :v_code || ' not found in LOCATION_CROSSWALK_STAGING.';
    END IF;

    IF (:v_decision = 'APPROVE') THEN
        SELECT
            STAGING_ID,
            COALESCE(NULLIF(TRIM(:P_BUILDING_ID), ''), PROPOSED_BUILDING_ID),
            COALESCE(NULLIF(TRIM(:P_FLOOR_ID), ''), PROPOSED_FLOOR_ID),
            CONFIDENCE_SCORE,
            MATCH_METHOD,
            COALESCE(VALIDATION_VERSION, 'ws2_mapping_v1')
        INTO :v_staging_id, :v_bldg, :v_floor, :v_score, :v_method, :v_ver
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        IF (:v_bldg IS NULL OR :v_floor IS NULL) THEN
            RETURN 'ERROR: Cannot APPROVE without valid BUILDING_ID and FLOOR_ID.';
        END IF;

        -- Validate active BUILDING_ID, active FLOOR_ID, and parent-child relationship
        SELECT COUNT(*) INTO :v_valid_pair
        FROM WORKPLACE_DEV.REFERENCE.FLOORS AS f
        INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
            ON f.BUILDING_ID = b.BUILDING_ID
        WHERE f.FLOOR_ID     = :v_floor
          AND f.BUILDING_ID  = :v_bldg
          AND f.IS_ACTIVE    = TRUE
          AND b.IS_ACTIVE    = TRUE;

        IF (:v_valid_pair = 0) THEN
            RETURN 'ERROR: Invalid or inactive canonical mapping (' || :v_bldg || ' / ' || :v_floor || ' do not form an active parent-child pair).';
        END IF;

        UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        SET
            PROPOSED_BUILDING_ID = :v_bldg,
            PROPOSED_FLOOR_ID    = :v_floor,
            APPROVAL_STATUS      = 'APPROVED',
            REVIEWED_BY          = UPPER(TRIM(CURRENT_USER())),
            REVIEWED_AT          = CURRENT_TIMESTAMP(),
            NOTES                = :v_notes,
            UPDATED_AT           = CURRENT_TIMESTAMP()
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS tgt
        USING (
            SELECT
                :v_sys        AS SOURCE_SYSTEM,
                :v_code       AS SOURCE_CODE,
                :v_floor      AS FLOOR_ID,
                :v_bldg       AS BUILDING_ID,
                :v_score      AS CONFIDENCE_SCORE,
                COALESCE(:v_method, 'STEWARD_APPROVED') AS MATCH_METHOD,
                'APPROVED'    AS APPROVAL_STATUS,
                :v_staging_id AS STAGING_ID,
                :v_ver        AS VALIDATION_VERSION,
                'STEWARD_APPROVED by ' || UPPER(TRIM(CURRENT_USER())) || ' (conf=' || COALESCE(:v_score::STRING, '0') || ')' AS RESOLUTION_RULE
        ) AS src
        ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM
        AND tgt.SOURCE_CODE  = src.SOURCE_CODE
        WHEN MATCHED THEN
            UPDATE SET
                tgt.FLOOR_ID           = src.FLOOR_ID,
                tgt.BUILDING_ID        = src.BUILDING_ID,
                tgt.RESOLUTION_RULE    = src.RESOLUTION_RULE,
                tgt.CONFIDENCE_SCORE   = src.CONFIDENCE_SCORE,
                tgt.MATCH_METHOD       = src.MATCH_METHOD,
                tgt.APPROVAL_STATUS    = src.APPROVAL_STATUS,
                tgt.STAGING_ID         = src.STAGING_ID,
                tgt.VALIDATION_VERSION = src.VALIDATION_VERSION,
                tgt.IS_ACTIVE          = TRUE,
                tgt.UPDATED_AT         = CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN
            INSERT (
                SOURCE_SYSTEM, SOURCE_CODE, FLOOR_ID, BUILDING_ID, RESOLUTION_RULE,
                CONFIDENCE_SCORE, MATCH_METHOD, APPROVAL_STATUS, STAGING_ID, VALIDATION_VERSION
            ) VALUES (
                src.SOURCE_SYSTEM, src.SOURCE_CODE, src.FLOOR_ID, src.BUILDING_ID, src.RESOLUTION_RULE,
                src.CONFIDENCE_SCORE, src.MATCH_METHOD, src.APPROVAL_STATUS, src.STAGING_ID, src.VALIDATION_VERSION
            );

        RETURN 'APPROVED: ' || :v_sys || ' / ' || :v_code || ' -> ' || :v_bldg || ' / ' || :v_floor;
    ELSE
        UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        SET
            APPROVAL_STATUS = 'REJECTED',
            REVIEWED_BY     = UPPER(TRIM(CURRENT_USER())),
            REVIEWED_AT     = CURRENT_TIMESTAMP(),
            NOTES           = :v_notes,
            UPDATED_AT      = CURRENT_TIMESTAMP()
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
        SET
            IS_ACTIVE       = FALSE,
            APPROVAL_STATUS = 'REJECTED',
            UPDATED_AT      = CURRENT_TIMESTAMP()
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        RETURN 'REJECTED: ' || :v_sys || ' / ' || :v_code;
    END IF;
END;
$$;

-- Run initial dynamic discovery & 4-checkpoint scoring against live WS3 data
CALL WORKPLACE_DEV.REFERENCE.SP_DISCOVER_AND_PROPOSE_CROSSWALKS(90);

-- ----------------------------------------------------------------------------
-- 3d. Seed Canonical Month Calendar (2025-01 through 2027-12) & Name Lookup View
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.CALENDAR_MONTHS AS tgt
USING (
    WITH months AS (
        SELECT DATEADD('MONTH', SEQ4(), DATE '2025-01-01') AS m_start
        FROM TABLE(GENERATOR(ROWCOUNT => 36))
    )
    SELECT
        m_start                                   AS MONTH_START_DATE,
        LAST_DAY(m_start)                         AS MONTH_END_DATE,
        TO_CHAR(m_start, 'YYYY-MM')               AS MONTH_KEY,
        YEAR(m_start)                             AS YEAR_NUM,
        MONTH(m_start)                            AS MONTH_NUM,
        TO_CHAR(m_start, 'MMMM YYYY')             AS MONTH_NAME,
        20                                        AS WORKING_DAYS_STD
    FROM months
) AS src
ON tgt.MONTH_START_DATE = src.MONTH_START_DATE
WHEN MATCHED THEN
    UPDATE SET
        tgt.MONTH_END_DATE   = src.MONTH_END_DATE,
        tgt.MONTH_KEY        = src.MONTH_KEY,
        tgt.MONTH_NAME       = src.MONTH_NAME,
        tgt.WORKING_DAYS_STD = src.WORKING_DAYS_STD
WHEN NOT MATCHED THEN
    INSERT (MONTH_START_DATE, MONTH_END_DATE, MONTH_KEY, YEAR_NUM, MONTH_NUM, MONTH_NAME, WORKING_DAYS_STD)
    VALUES (src.MONTH_START_DATE, src.MONTH_END_DATE, src.MONTH_KEY, src.YEAR_NUM, src.MONTH_NUM, src.MONTH_NAME, src.WORKING_DAYS_STD);

CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_NAME_LOOKUP
  COMMENT = 'WS2 REFERENCE: Unified name-lookup dictionary resolving building/floor aliases & source codes.'
AS
SELECT
    cw.SOURCE_SYSTEM,
    cw.SOURCE_CODE,
    b.BUILDING_ID,
    b.BUILDING_NAME,
    b.BUILDING_CODE,
    b.REGION,
    f.FLOOR_ID,
    f.FLOOR_NAME,
    f.FLOOR_NUMBER,
    cw.RESOLUTION_RULE
FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
    ON cw.BUILDING_ID = b.BUILDING_ID
INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
    ON cw.FLOOR_ID = f.FLOOR_ID
WHERE cw.IS_ACTIVE = TRUE;

-- ----------------------------------------------------------------------------
-- 4. Populate REFERENCE.SPACE_MASTER from WS3 CURATED.DT_SPACE_CAPACITY
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS tgt
USING (
    SELECT
        cw.FLOOR_ID,
        sc.SPACE_RECORD_ID,
        sc.TOTAL_DESKS,
        sc.BOOKABLE_DESKS,
        0 AS CLOSURES,
        sc.EFFECTIVE_DATE
    FROM WORKPLACE_DEV.CURATED.DT_SPACE_CAPACITY AS sc
    INNER JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
        ON cw.SOURCE_SYSTEM = 'SPACE_MASTER'
       AND UPPER(TRIM(sc.SOURCE_FLOOR_CODE)) = UPPER(TRIM(cw.SOURCE_CODE))
       AND cw.IS_ACTIVE = TRUE
    WHERE sc.IS_CURRENT_RECORD = TRUE
    QUALIFY ROW_NUMBER() OVER (PARTITION BY cw.FLOOR_ID ORDER BY sc.EFFECTIVE_DATE DESC) = 1
) AS src
ON tgt.FLOOR_ID = src.FLOOR_ID
WHEN MATCHED THEN
    UPDATE SET
        tgt.SPACE_RECORD_ID = src.SPACE_RECORD_ID,
        tgt.TOTAL_DESKS     = src.TOTAL_DESKS,
        tgt.BOOKABLE_DESKS  = src.BOOKABLE_DESKS,
        tgt.CLOSURES        = src.CLOSURES,
        tgt.EFFECTIVE_DATE  = src.EFFECTIVE_DATE,
        tgt.UPDATED_AT      = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (FLOOR_ID, SPACE_RECORD_ID, TOTAL_DESKS, BOOKABLE_DESKS, CLOSURES, EFFECTIVE_DATE)
    VALUES (src.FLOOR_ID, src.SPACE_RECORD_ID, src.TOTAL_DESKS, src.BOOKABLE_DESKS, src.CLOSURES, src.EFFECTIVE_DATE);

-- ----------------------------------------------------------------------------
-- 5. Canonical Resolved Views (Join CURATED Facts to REFERENCE Dimensions)
-- ----------------------------------------------------------------------------

-- 5A. Hourly Occupancy Resolved
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED
  COMMENT = 'WS2 REFERENCE: CURATED.DT_OCCUPANCY_HOURLY resolved to canonical BUILDING_ID & FLOOR_ID.'
AS
WITH inv_or_sensor_cw AS (
    SELECT DISTINCT SOURCE_CODE, FLOOR_ID, BUILDING_ID
    FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
    WHERE SOURCE_SYSTEM IN ('DESK_INVENTORY', 'SENSOR_READING')
      AND IS_ACTIVE = TRUE
)
SELECT
    TO_VARCHAR(oh.EVENT_HOUR_UTC, 'YYYYMMDDHH24') || '::' || COALESCE(cw.FLOOR_ID, oh.ENRICHED_FLOOR_REF) AS OCCUPANCY_HOURLY_KEY,
    cw.BUILDING_ID,
    cw.FLOOR_ID,
    oh.EVENT_HOUR_UTC,
    oh.EVENT_DATE_UTC,
    oh.ENRICHED_FLOOR_REF                                       AS SOURCE_FLOOR_REF,
    oh.TOTAL_EVENTS,
    oh.VALID_EVENTS,
    oh.INVALID_EVENTS,
    oh.OCCUPIED_EVENTS,
    oh.VACANT_EVENTS,
    oh.OBSERVED_DESKS_COUNT,
    oh.OCCUPIED_DESKS_COUNT,
    oh.OCCUPIED_DESK_HOURS,
    oh.AVAILABLE_DESK_HOURS,
    COALESCE(sm.CLOSURES, 0)                                    AS PLANNED_CLOSURES,
    GREATEST(oh.AVAILABLE_DESK_HOURS - COALESCE(sm.CLOSURES, 0), 0) AS EFFECTIVE_AVAILABLE_DESK_HOURS,
    ROUND(
        100.0 * oh.OCCUPIED_DESK_HOURS /
        NULLIF(GREATEST(oh.AVAILABLE_DESK_HOURS - COALESCE(sm.CLOSURES, 0), 0), 0),
        2
    )                                                           AS UTILISATION_PCT,
    oh.LATEST_EVENT_AT_UTC,
    oh.LAST_INGESTED_AT
FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY AS oh
LEFT JOIN inv_or_sensor_cw AS cw
    ON UPPER(TRIM(oh.ENRICHED_FLOOR_REF)) = UPPER(TRIM(cw.SOURCE_CODE))
LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm
    ON cw.FLOOR_ID = sm.FLOOR_ID;

-- 5B. Daily Occupancy Resolved
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_OCCUPANCY_DAILY_RESOLVED
  COMMENT = 'WS2 REFERENCE: CURATED.DT_OCCUPANCY_DAILY resolved to canonical BUILDING_ID & FLOOR_ID.'
AS
WITH inv_or_sensor_cw AS (
    SELECT DISTINCT SOURCE_CODE, FLOOR_ID, BUILDING_ID
    FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
    WHERE SOURCE_SYSTEM IN ('DESK_INVENTORY', 'SENSOR_READING')
      AND IS_ACTIVE = TRUE
)
SELECT
    TO_VARCHAR(od.EVENT_DATE_UTC, 'YYYYMMDD') || '::' || COALESCE(cw.FLOOR_ID, od.ENRICHED_FLOOR_REF) AS OCCUPANCY_DAILY_KEY,
    cw.BUILDING_ID,
    cw.FLOOR_ID,
    od.EVENT_DATE_UTC,
    od.ACTIVE_HOURS_COUNT,
    od.TOTAL_EVENTS,
    od.VALID_EVENTS,
    od.OCCUPIED_DESK_HOURS,
    od.AVAILABLE_DESK_HOURS,
    COALESCE(sm.CLOSURES, 0)                                    AS PLANNED_CLOSURES,
    GREATEST(od.AVAILABLE_DESK_HOURS - (od.ACTIVE_HOURS_COUNT * COALESCE(sm.CLOSURES, 0)), 0) AS EFFECTIVE_AVAILABLE_DESK_HOURS,
    od.DAILY_UTILISATION_PCT,
    od.LATEST_EVENT_AT_UTC,
    od.LAST_INGESTED_AT
FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_DAILY AS od
LEFT JOIN inv_or_sensor_cw AS cw
    ON UPPER(TRIM(od.ENRICHED_FLOOR_REF)) = UPPER(TRIM(cw.SOURCE_CODE))
LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm
    ON cw.FLOOR_ID = sm.FLOOR_ID;

-- 5C. Current Leases Resolved
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_LEASES_CURRENT_RESOLVED
  COMMENT = 'WS2 REFERENCE: CURATED.DT_LEASES_CURRENT resolved to canonical BUILDING_ID & FLOOR_ID.'
AS
SELECT
    l.LEASE_NUMBER,
    cw.BUILDING_ID,
    cw.FLOOR_ID,
    l.PROPERTY_CODE,
    l.PROPERTY_NAME,
    l.STAGE_NAME,
    l.CURRENCY_CODE,
    l.MONTHLY_RENT,
    l.ANNUAL_RENT,
    l.COMMENCEMENT_DATE,
    l.EXPIRY_DATE,
    l.HAS_MISSING_COMMENCEMENT_DATE,
    l.RECORD_UPDATED_ON,
    l.INGESTED_AT
FROM WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT AS l
LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
    ON cw.SOURCE_SYSTEM = 'LEASE_RECORDS'
   AND UPPER(TRIM(l.PROPERTY_CODE)) = UPPER(TRIM(cw.SOURCE_CODE))
   AND cw.IS_ACTIVE = TRUE;

-- 5D. Lease Rent History Resolved
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_LEASE_RENT_HISTORY_RESOLVED
  COMMENT = 'WS2 REFERENCE: CURATED.LEASE_RENT_HISTORY resolved to canonical BUILDING_ID & FLOOR_ID.'
AS
SELECT
    h.RENT_HISTORY_ID,
    h.LEASE_NUMBER,
    cw.BUILDING_ID,
    cw.FLOOR_ID,
    h.PROPERTY_CODE,
    h.CURRENCY_CODE,
    h.MONTHLY_RENT,
    h.ANNUAL_RENT,
    h.COMMENCEMENT_DATE,
    h.EXPIRY_DATE,
    h.VALID_FROM,
    h.VALID_TO,
    h.IS_CURRENT
FROM WORKPLACE_DEV.CURATED.LEASE_RENT_HISTORY AS h
LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
    ON cw.SOURCE_SYSTEM = 'LEASE_RECORDS'
   AND UPPER(TRIM(h.PROPERTY_CODE)) = UPPER(TRIM(cw.SOURCE_CODE))
   AND cw.IS_ACTIVE = TRUE;

-- 5E. Lease Stage History Resolved
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_LEASE_STAGE_HISTORY_RESOLVED
  COMMENT = 'WS2 REFERENCE: CURATED.LEASE_STAGE_HISTORY resolved to canonical BUILDING_ID & FLOOR_ID.'
AS
SELECT
    h.STAGE_HISTORY_ID,
    h.LEASE_NUMBER,
    cw.BUILDING_ID,
    cw.FLOOR_ID,
    h.PROPERTY_CODE,
    h.STAGE_NAME,
    h.VALID_FROM,
    h.VALID_TO,
    h.IS_CURRENT
FROM WORKPLACE_DEV.CURATED.LEASE_STAGE_HISTORY AS h
LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
    ON cw.SOURCE_SYSTEM = 'LEASE_RECORDS'
   AND UPPER(TRIM(h.PROPERTY_CODE)) = UPPER(TRIM(cw.SOURCE_CODE))
   AND cw.IS_ACTIVE = TRUE;

-- 5F. Lease Documents Resolved
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_LEASE_DOCUMENTS_RESOLVED
  COMMENT = 'WS2 REFERENCE: CURATED.DT_LEASE_DOCUMENTS_STRUCTURED resolved to canonical BUILDING_ID & FLOOR_ID.'
AS
SELECT
    d.FILE_NAME,
    d.LEASE_NUMBER,
    cw.BUILDING_ID,
    cw.FLOOR_ID,
    d.DOCUMENT_VERSION,
    d.IS_LATEST_VERSION,
    d.CURRENCY_EXTRACTED,
    d.MONTHLY_RENT_EXTRACTED,
    d.ANNUAL_RENT_EXTRACTED,
    d.COMMENCEMENT_DATE_EXTRACTED,
    d.EXPIRY_DATE_EXTRACTED,
    d.UPLOADED_AT,
    d.PARSED_AT
FROM WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED AS d
LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
    ON cw.SOURCE_SYSTEM = 'LEASE_PDF_PARSED'
   AND UPPER(TRIM(d.LEASE_NUMBER)) = UPPER(TRIM(cw.SOURCE_CODE))
   AND cw.IS_ACTIVE = TRUE;

-- 5G. Cross-Domain Floor Summary (1 row per FLOOR_ID — prevents rent fan-out in SV_WORKPLACE)
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY
  COMMENT = 'WS2 REFERENCE: Canonical 1:1 floor grain combining occupancy, capacity, and latest lease rent.'
AS
WITH floor_occ AS (
    SELECT
        FLOOR_ID,
        COUNT(DISTINCT EVENT_DATE_UTC)   AS OBSERVED_DAYS,
        SUM(ACTIVE_HOURS_COUNT)          AS ACTIVE_HOURS,
        SUM(VALID_EVENTS)                AS TOTAL_VALID_EVENTS,
        SUM(OCCUPIED_DESK_HOURS)         AS OCCUPIED_DESK_HOURS,
        SUM(AVAILABLE_DESK_HOURS)        AS AVAILABLE_DESK_HOURS,
        MAX(LATEST_EVENT_AT_UTC)         AS LATEST_EVENT_AT_UTC
    FROM WORKPLACE_DEV.REFERENCE.V_OCCUPANCY_DAILY_RESOLVED
    WHERE FLOOR_ID IS NOT NULL
    GROUP BY FLOOR_ID
),
floor_lease AS (
    SELECT
        FLOOR_ID,
        LEASE_NUMBER,
        PROPERTY_CODE,
        STAGE_NAME,
        CURRENCY_CODE,
        MONTHLY_RENT,
        ANNUAL_RENT,
        COMMENCEMENT_DATE,
        EXPIRY_DATE
    FROM WORKPLACE_DEV.REFERENCE.V_LEASES_CURRENT_RESOLVED
    WHERE FLOOR_ID IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY FLOOR_ID ORDER BY RECORD_UPDATED_ON DESC NULLS LAST) = 1
)
SELECT
    f.FLOOR_ID,
    f.BUILDING_ID,
    COALESCE(sm.TOTAL_DESKS, 0)                                 AS TOTAL_DESKS,
    COALESCE(sm.BOOKABLE_DESKS, 0)                              AS BOOKABLE_DESKS,
    COALESCE(sm.CLOSURES, 0)                                    AS CLOSURES,
    GREATEST(COALESCE(sm.BOOKABLE_DESKS, 0) - COALESCE(sm.CLOSURES, 0), 0) AS EFFECTIVE_BOOKABLE_DESKS,
    COALESCE(o.OBSERVED_DAYS, 0)                                AS OBSERVED_DAYS,
    COALESCE(o.ACTIVE_HOURS, 0)                                 AS ACTIVE_HOURS,
    COALESCE(o.TOTAL_VALID_EVENTS, 0)                           AS TOTAL_VALID_EVENTS,
    COALESCE(o.OCCUPIED_DESK_HOURS, 0)                          AS OCCUPIED_DESK_HOURS,
    COALESCE(o.AVAILABLE_DESK_HOURS, 0)                         AS AVAILABLE_DESK_HOURS,
    (COALESCE(o.ACTIVE_HOURS, 0) * GREATEST(COALESCE(sm.BOOKABLE_DESKS, 0) - COALESCE(sm.CLOSURES, 0), 0)) AS CAPACITY_DESK_HOURS,
    l.LEASE_NUMBER,
    l.PROPERTY_CODE,
    l.STAGE_NAME,
    l.CURRENCY_CODE,
    l.MONTHLY_RENT,
    l.ANNUAL_RENT,
    l.COMMENCEMENT_DATE,
    l.EXPIRY_DATE,
    o.LATEST_EVENT_AT_UTC
FROM WORKPLACE_DEV.REFERENCE.FLOORS AS f
LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm
    ON f.FLOOR_ID = sm.FLOOR_ID
LEFT JOIN floor_occ AS o
    ON f.FLOOR_ID = o.FLOOR_ID
LEFT JOIN floor_lease AS l
    ON f.FLOOR_ID = l.FLOOR_ID;

-- Verify zero unmapped codes remain
SELECT * FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES;
SELECT * FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER ORDER BY FLOOR_ID;
