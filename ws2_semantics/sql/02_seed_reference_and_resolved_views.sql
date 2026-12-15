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
    SELECT 'RULE-BLDG-TWR-A'  AS RULE_ID, 'BUILDING_ALIAS' AS TARGET_TYPE, '(TOWER[[:space:]]*A|TWR-?A|MEL-A)'    AS MATCH_PATTERN, 'BLD-TWR-A'  AS BUILDING_ID, CAST(NULL AS NUMBER(5,0)) AS FLOOR_NUMBER, 92.00 AS CONFIDENCE_SCORE, 10 AS PRIORITY, 'Matches Tower A / MEL-A building tokens' AS DESCRIPTION UNION ALL
    SELECT 'RULE-BLDG-BLDG-C',            'BUILDING_ALIAS',               '(BUILDING[[:space:]]*C|BLDG-?C|C-L)', 'BLD-BLDG-C',              NULL,                          92.00,                    20,          'Matches Building C / C-L* building tokens' UNION ALL
    SELECT 'RULE-BLDG-TWR-D',             'BUILDING_ALIAS',               '(TOWER[[:space:]]*D|TWR-?D)',          'BLD-TWR-D',               NULL,                          92.00,                    30,          'Matches Tower D building tokens' UNION ALL
    SELECT 'RULE-FLR-EIGHT',              'FLOOR_TOKEN',                  '(^|[^A-Z0-9])EIGHT([^A-Z0-9]|$)',      NULL,                      8,                             92.00,                    10,          'Maps spelled floor number EIGHT -> 8' UNION ALL
    SELECT 'RULE-FLR-SEVEN',              'FLOOR_TOKEN',                  '(^|[^A-Z0-9])SEVEN([^A-Z0-9]|$)',      NULL,                      7,                             92.00,                    10,          'Maps spelled floor number SEVEN -> 7' UNION ALL
    SELECT 'RULE-FLR-THREE',              'FLOOR_TOKEN',                  '(^|[^A-Z0-9])THREE([^A-Z0-9]|$)',      NULL,                      3,                             92.00,                    10,          'Maps spelled floor number THREE -> 3' UNION ALL
    SELECT 'RULE-FLR-TWO',                'FLOOR_TOKEN',                  '(^|[^A-Z0-9])TWO([^A-Z0-9]|$)',        NULL,                      2,                             92.00,                    10,          'Maps spelled floor number TWO -> 2'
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
-- 3b. Dynamic Crosswalk Discovery & Auto-Approval Procedure
--     Reads WS3 CURATED.V_SOURCE_LOCATION_IDENTIFIERS + DT_OCCUPANCY_EVENTS,
--     resolves building & floor dynamically, stages candidates, auto-approves
--     high-confidence matches (>= threshold), and queues unknowns as PENDING.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.REFERENCE.SP_DISCOVER_AND_PROPOSE_CROSSWALKS(
    AUTO_APPROVE_THRESHOLD NUMBER DEFAULT 90
)
RETURNS STRING
LANGUAGE SQL
COMMENT = 'WS2: Dynamically discovers source location codes, proposes canonical mappings, and promotes approved matches.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_staged   NUMBER DEFAULT 0;
    v_promoted NUMBER DEFAULT 0;
    v_pending  NUMBER DEFAULT 0;
BEGIN
    MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING AS tgt
    USING (
        WITH sensor_context AS (
            SELECT
                UPPER(TRIM(SOURCE_FLOOR_CODE)) AS SOURCE_CODE,
                MAX(SOURCE_BUILDING_LABEL)     AS ENRICHED_BUILDING_NAME,
                MAX(SOURCE_FLOOR_LABEL)        AS ENRICHED_FLOOR_NAME
            FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_EVENTS
            WHERE SOURCE_FLOOR_CODE IS NOT NULL
            GROUP BY UPPER(TRIM(SOURCE_FLOOR_CODE))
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
                ) AS COMBINED_TEXT
            FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS AS s
            LEFT JOIN sensor_context AS sc
                ON UPPER(TRIM(s.SOURCE_SYSTEM)) = 'SENSOR_READING'
               AND UPPER(TRIM(s.SOURCE_FLOOR_CODE)) = sc.SOURCE_CODE
            WHERE NULLIF(TRIM(s.SOURCE_FLOOR_CODE), '') IS NOT NULL
            QUALIFY ROW_NUMBER() OVER (
                PARTITION BY UPPER(TRIM(s.SOURCE_SYSTEM)), UPPER(TRIM(s.SOURCE_FLOOR_CODE))
                ORDER BY LENGTH(COALESCE(s.SOURCE_FLOOR_NAME, '')) DESC, s.SOURCE_BUILDING_NAME DESC NULLS LAST
            ) = 1
        ),
        bldg_resolved AS (
            SELECT
                ds.*,
                COALESCE(
                    b_exact.BUILDING_ID,
                    r_bldg.BUILDING_ID
                ) AS PROPOSED_BUILDING_ID,
                CASE
                    WHEN b_exact.BUILDING_ID IS NOT NULL THEN 95.00
                    WHEN r_bldg.BUILDING_ID IS NOT NULL  THEN r_bldg.CONFIDENCE_SCORE
                    ELSE 0.00
                END AS BLDG_CONFIDENCE,
                CASE
                    WHEN b_exact.BUILDING_ID IS NOT NULL THEN 'AUTO_DATA_ENRICHED'
                    WHEN r_bldg.BUILDING_ID IS NOT NULL  THEN 'AUTO_RULE_ENGINE'
                    ELSE 'UNMATCHED_MANUAL_REVIEW'
                END AS BLDG_METHOD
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
            QUALIFY ROW_NUMBER() OVER (
                PARTITION BY ds.SOURCE_SYSTEM, ds.SOURCE_CODE
                ORDER BY IFF(b_exact.BUILDING_ID IS NOT NULL, 0, 1) ASC, COALESCE(r_bldg.PRIORITY, 999) ASC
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
        )
        SELECT
            fr.SOURCE_SYSTEM,
            fr.SOURCE_CODE,
            fr.EFF_BUILDING_NAME                                           AS SOURCE_BUILDING_NAME,
            fr.EFF_FLOOR_NAME                                              AS SOURCE_FLOOR_NAME,
            fr.PROPOSED_BUILDING_ID,
            f.FLOOR_ID                                                     AS PROPOSED_FLOOR_ID,
            IFF(f.FLOOR_ID IS NOT NULL, fr.BLDG_METHOD, 'UNMATCHED_MANUAL_REVIEW') AS MATCH_METHOD,
            IFF(f.FLOOR_ID IS NOT NULL, fr.BLDG_CONFIDENCE, 0.00)          AS CONFIDENCE_SCORE,
            IFF(
                f.FLOOR_ID IS NOT NULL AND fr.BLDG_CONFIDENCE >= :AUTO_APPROVE_THRESHOLD,
                'AUTO_APPROVED',
                'PENDING'
            )                                                              AS APPROVAL_STATUS,
            IFF(
                f.FLOOR_ID IS NOT NULL,
                'Auto-resolved building=' || fr.PROPOSED_BUILDING_ID || ', floor_num=' || fr.PARSED_FLOOR_NUMBER::STRING,
                'Requires steward review in LOCATION_CROSSWALK_STAGING'
            )                                                              AS NOTES
        FROM floor_resolved AS fr
        LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
            ON fr.PROPOSED_BUILDING_ID = f.BUILDING_ID
           AND fr.PARSED_FLOOR_NUMBER = f.FLOOR_NUMBER
           AND f.IS_ACTIVE = TRUE
    ) AS src
    ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM
    AND tgt.SOURCE_CODE = src.SOURCE_CODE
    WHEN MATCHED AND tgt.APPROVAL_STATUS NOT IN ('APPROVED', 'REJECTED') THEN
        UPDATE SET
            tgt.SOURCE_BUILDING_NAME = src.SOURCE_BUILDING_NAME,
            tgt.SOURCE_FLOOR_NAME    = src.SOURCE_FLOOR_NAME,
            tgt.PROPOSED_BUILDING_ID = src.PROPOSED_BUILDING_ID,
            tgt.PROPOSED_FLOOR_ID    = src.PROPOSED_FLOOR_ID,
            tgt.MATCH_METHOD         = src.MATCH_METHOD,
            tgt.CONFIDENCE_SCORE     = src.CONFIDENCE_SCORE,
            tgt.APPROVAL_STATUS      = src.APPROVAL_STATUS,
            tgt.NOTES                = src.NOTES,
            tgt.UPDATED_AT           = CURRENT_TIMESTAMP()
    WHEN NOT MATCHED THEN
        INSERT (
            SOURCE_SYSTEM, SOURCE_CODE, SOURCE_BUILDING_NAME, SOURCE_FLOOR_NAME,
            PROPOSED_BUILDING_ID, PROPOSED_FLOOR_ID, MATCH_METHOD,
            CONFIDENCE_SCORE, APPROVAL_STATUS, NOTES
        ) VALUES (
            src.SOURCE_SYSTEM, src.SOURCE_CODE, src.SOURCE_BUILDING_NAME, src.SOURCE_FLOOR_NAME,
            src.PROPOSED_BUILDING_ID, src.PROPOSED_FLOOR_ID, src.MATCH_METHOD,
            src.CONFIDENCE_SCORE, src.APPROVAL_STATUS, src.NOTES
        );

    v_staged := SQLROWCOUNT;

    -- Promote AUTO_APPROVED and APPROVED rows into LOCATION_CROSSWALK
    MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS tgt
    USING (
        SELECT
            SOURCE_SYSTEM,
            SOURCE_CODE,
            PROPOSED_FLOOR_ID    AS FLOOR_ID,
            PROPOSED_BUILDING_ID AS BUILDING_ID,
            MATCH_METHOD || ' (' || APPROVAL_STATUS || ', conf=' || CONFIDENCE_SCORE::STRING || ')' AS RESOLUTION_RULE
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        WHERE APPROVAL_STATUS IN ('AUTO_APPROVED', 'APPROVED')
          AND PROPOSED_FLOOR_ID IS NOT NULL
          AND PROPOSED_BUILDING_ID IS NOT NULL
    ) AS src
    ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM
    AND tgt.SOURCE_CODE = src.SOURCE_CODE
    WHEN MATCHED THEN
        UPDATE SET
            tgt.FLOOR_ID        = src.FLOOR_ID,
            tgt.BUILDING_ID     = src.BUILDING_ID,
            tgt.RESOLUTION_RULE = src.RESOLUTION_RULE,
            tgt.IS_ACTIVE       = TRUE,
            tgt.UPDATED_AT      = CURRENT_TIMESTAMP()
    WHEN NOT MATCHED THEN
        INSERT (SOURCE_SYSTEM, SOURCE_CODE, FLOOR_ID, BUILDING_ID, RESOLUTION_RULE)
        VALUES (src.SOURCE_SYSTEM, src.SOURCE_CODE, src.FLOOR_ID, src.BUILDING_ID, src.RESOLUTION_RULE);

    v_promoted := SQLROWCOUNT;

    SELECT COUNT(*) INTO :v_pending
    FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
    WHERE APPROVAL_STATUS = 'PENDING';

    RETURN 'SP_DISCOVER_AND_PROPOSE_CROSSWALKS completed. Staged=' || v_staged
        || ', Promoted=' || v_promoted || ', PendingReview=' || v_pending;
END;
$$;

-- ----------------------------------------------------------------------------
-- 3c. Steward Approval / Rejection Procedure for Pending Crosswalk Candidates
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
COMMENT = 'WS2: Steward approval workflow for pending crosswalk candidates in LOCATION_CROSSWALK_STAGING.'
EXECUTE AS CALLER
AS
$$
DECLARE
    v_sys      STRING DEFAULT UPPER(TRIM(:P_SOURCE_SYSTEM));
    v_code     STRING DEFAULT UPPER(TRIM(:P_SOURCE_CODE));
    v_decision STRING DEFAULT UPPER(TRIM(:P_DECISION));
    v_bldg     STRING;
    v_floor    STRING;
BEGIN
    IF (:v_decision NOT IN ('APPROVE', 'REJECT')) THEN
        RETURN 'ERROR: P_DECISION must be APPROVE or REJECT.';
    END IF;

    IF (:v_decision = 'APPROVE') THEN
        SELECT
            COALESCE(NULLIF(TRIM(:P_BUILDING_ID), ''), PROPOSED_BUILDING_ID),
            COALESCE(NULLIF(TRIM(:P_FLOOR_ID), ''), PROPOSED_FLOOR_ID)
        INTO :v_bldg, :v_floor
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        IF (:v_bldg IS NULL OR :v_floor IS NULL) THEN
            RETURN 'ERROR: Cannot APPROVE without valid BUILDING_ID and FLOOR_ID.';
        END IF;

        UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        SET
            PROPOSED_BUILDING_ID = :v_bldg,
            PROPOSED_FLOOR_ID    = :v_floor,
            APPROVAL_STATUS      = 'APPROVED',
            REVIEWED_BY          = UPPER(TRIM(CURRENT_USER())),
            REVIEWED_AT          = CURRENT_TIMESTAMP(),
            NOTES                = COALESCE(:P_NOTES, 'Approved by steward'),
            UPDATED_AT           = CURRENT_TIMESTAMP()
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS tgt
        USING (
            SELECT
                :v_sys   AS SOURCE_SYSTEM,
                :v_code  AS SOURCE_CODE,
                :v_floor AS FLOOR_ID,
                :v_bldg  AS BUILDING_ID,
                'STEWARD_APPROVED by ' || UPPER(TRIM(CURRENT_USER())) AS RESOLUTION_RULE
        ) AS src
        ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM
        AND tgt.SOURCE_CODE = src.SOURCE_CODE
        WHEN MATCHED THEN
            UPDATE SET
                tgt.FLOOR_ID        = src.FLOOR_ID,
                tgt.BUILDING_ID     = src.BUILDING_ID,
                tgt.RESOLUTION_RULE = src.RESOLUTION_RULE,
                tgt.IS_ACTIVE       = TRUE,
                tgt.UPDATED_AT      = CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN
            INSERT (SOURCE_SYSTEM, SOURCE_CODE, FLOOR_ID, BUILDING_ID, RESOLUTION_RULE)
            VALUES (src.SOURCE_SYSTEM, src.SOURCE_CODE, src.FLOOR_ID, src.BUILDING_ID, src.RESOLUTION_RULE);

        RETURN 'APPROVED: ' || :v_sys || ' / ' || :v_code || ' -> ' || :v_floor;
    ELSE
        UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
        SET
            APPROVAL_STATUS = 'REJECTED',
            REVIEWED_BY     = UPPER(TRIM(CURRENT_USER())),
            REVIEWED_AT     = CURRENT_TIMESTAMP(),
            NOTES           = COALESCE(:P_NOTES, 'Rejected by steward'),
            UPDATED_AT      = CURRENT_TIMESTAMP()
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
        SET IS_ACTIVE = FALSE, UPDATED_AT = CURRENT_TIMESTAMP()
        WHERE SOURCE_SYSTEM = :v_sys
          AND SOURCE_CODE   = :v_code;

        RETURN 'REJECTED: ' || :v_sys || ' / ' || :v_code;
    END IF;
END;
$$;

-- Run initial dynamic discovery & auto-approval against live WS3 data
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
