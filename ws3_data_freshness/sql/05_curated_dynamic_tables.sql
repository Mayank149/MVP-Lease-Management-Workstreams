-- ============================================================================
-- WS3 (Pawani · Data and Freshness)
-- File: 05_curated_dynamic_tables.sql
-- Purpose: Build CURATED transformation layer using Snowflake Dynamic Tables
--   1. DT_DESK_INVENTORY              : Deduplicated, standardized desk inventory
--   2. DT_SPACE_CAPACITY              : Cleaned capacity records with valid_from/valid_to
--   3. DT_OCCUPANCY_EVENTS            : Unified sensor + logon events (NO person_ref)
--   4. DT_OCCUPANCY_HOURLY            : Hourly floor occupancy & utilisation grain
--   5. DT_OCCUPANCY_DAILY             : Daily rollup from DT_OCCUPANCY_HOURLY
--   6. DT_LEASES_CURRENT              : Deduplicated latest state per lease_number
--   7. DT_LEASE_DOCUMENTS_STRUCTURED  : Structured lease attributes from AI_PARSE_DOCUMENT
--   8. DT_LEASE_CHUNKS                : Section-level chunks for WS4 Cortex Search
--
-- Note: Preserves unreconciled source floor identifiers cleanly so WS2 can
--       apply canonical IDs & crosswalks in WORKPLACE_DEV.REFERENCE without conflict.
-- Required Role: ROLE_WS3_DATA
-- ============================================================================

USE ROLE ROLE_WS3_DATA;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA CURATED;

-- ----------------------------------------------------------------------------
-- 1. DT_DESK_INVENTORY (Dynamic Table)
--    Standardizes casing while preserving source floor_ref & labels.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_DESK_INVENTORY
  TARGET_LAG = '1 minute'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Deduplicated desk inventory with standardized status casing.'
AS
SELECT
    UPPER(TRIM(DESK_CODE))                                      AS DESK_CODE,
    UPPER(TRIM(FLOOR_REF))                                      AS SOURCE_FLOOR_REF,
    TRIM(BUILDING_LABEL)                                        AS SOURCE_BUILDING_LABEL,
    TRIM(FLOOR_LABEL)                                           AS SOURCE_FLOOR_LABEL,
    UPPER(TRIM(DESK_STATUS))                                    AS DESK_STATUS,
    (UPPER(TRIM(DESK_STATUS)) IN ('ACTIVE', 'IN_USE'))          AS IS_BOOKABLE_DESK,
    _INGESTED_AT                                                AS INGESTED_AT,
    _SOURCE_FILE                                                AS SOURCE_FILE
FROM WORKPLACE_DEV.RAW.DESK_INVENTORY
WHERE NULLIF(TRIM(DESK_CODE), '') IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY UPPER(TRIM(DESK_CODE))
    ORDER BY _INGESTED_AT DESC, _FILE_ROW_NUMBER DESC
) = 1;

-- ----------------------------------------------------------------------------
-- 2. DT_SPACE_CAPACITY (Dynamic Table)
--    Normalizes mixed dates (YYYY-MM-DD, YYYY/MM/DD), casts desk counts,
--    flags missing total_desks, and computes SCD2 effective windows.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_SPACE_CAPACITY
  TARGET_LAG = '5 minutes'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Cleaned capacity snapshots with effective windows and missing-value flags.'
AS
WITH cleaned AS (
    SELECT
        UPPER(TRIM(SPACE_RECORD_ID))                            AS SPACE_RECORD_ID,
        TRIM(SITE_NAME)                                         AS SOURCE_SITE_NAME,
        TRIM(FLOOR_DESCRIPTION)                                 AS SOURCE_FLOOR_DESCRIPTION,
        UPPER(TRIM(FLOOR_CODE))                                 AS SOURCE_FLOOR_CODE,
        TRY_TO_NUMBER(TRIM(TOTAL_DESKS), 10, 0)                 AS TOTAL_DESKS,
        TRY_TO_NUMBER(TRIM(BOOKABLE_DESKS), 10, 0)              AS BOOKABLE_DESKS,
        COALESCE(
            TRY_TO_DATE(TRIM(EFFECTIVE_DATE), 'YYYY-MM-DD'),
            TRY_TO_DATE(TRIM(EFFECTIVE_DATE), 'YYYY/MM/DD'),
            TRY_TO_DATE(TRIM(EFFECTIVE_DATE), 'DD/MM/YYYY')
        )                                                       AS EFFECTIVE_DATE,
        _INGESTED_AT                                            AS INGESTED_AT
    FROM WORKPLACE_DEV.RAW.SPACE_MASTER
    WHERE NULLIF(TRIM(SPACE_RECORD_ID), '') IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY
            UPPER(TRIM(SPACE_RECORD_ID)),
            COALESCE(
                TRY_TO_DATE(TRIM(EFFECTIVE_DATE), 'YYYY-MM-DD'),
                TRY_TO_DATE(TRIM(EFFECTIVE_DATE), 'YYYY/MM/DD'),
                TRY_TO_DATE(TRIM(EFFECTIVE_DATE), 'DD/MM/YYYY')
            )
        ORDER BY _INGESTED_AT DESC, _FILE_ROW_NUMBER DESC
    ) = 1
),
windowed AS (
    SELECT
        SPACE_RECORD_ID,
        SOURCE_SITE_NAME,
        SOURCE_FLOOR_DESCRIPTION,
        SOURCE_FLOOR_CODE,
        TOTAL_DESKS,
        BOOKABLE_DESKS,
        (TOTAL_DESKS IS NULL)                                   AS HAS_MISSING_TOTAL_DESKS,
        EFFECTIVE_DATE,
        EFFECTIVE_DATE                                          AS VALID_FROM,
        DATEADD(
            'DAY', -1,
            LEAD(EFFECTIVE_DATE) OVER (
                PARTITION BY SPACE_RECORD_ID
                ORDER BY EFFECTIVE_DATE ASC
            )
        )                                                       AS VALID_TO,
        (LEAD(EFFECTIVE_DATE) OVER (
            PARTITION BY SPACE_RECORD_ID
            ORDER BY EFFECTIVE_DATE ASC
        ) IS NULL)                                              AS IS_CURRENT_RECORD,
        INGESTED_AT
    FROM cleaned
)
SELECT * FROM windowed;

-- ----------------------------------------------------------------------------
-- 3. DT_OCCUPANCY_EVENTS (Dynamic Table)
--    Combines RAW.SENSOR_READING and RAW.DESK_LOGON:
--      - STRICTLY EXCLUDES PERSON_REF (privacy requirement)
--      - Normalizes 4 timestamp formats to UTC TIMESTAMP_NTZ
--      - Normalizes presence tokens (true/false/1/0/Y/N/occupied/LOGIN/LOGOUT)
--      - Deduplicates exact sensor duplicates (SEN-9006) & logon duplicates (ACC-005/ACC-010)
--      - Enriches missing floor_code (e.g. SEN-9007) via DESK_CODE join to DT_DESK_INVENTORY
--      - Flags invalid events (NULL presence, unparseable timestamp, OUT_OF_SERVICE desk)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_EVENTS
  TARGET_LAG = '1 minute'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Deduplicated, standardized occupancy events (person_ref excluded).'
AS
WITH sensor_normalized AS (
    SELECT
        UPPER(TRIM(EVENT_REF))                                  AS EVENT_ID,
        'SENSOR'                                                AS EVENT_SOURCE,
        UPPER(TRIM(DESK_CODE))                                  AS DESK_CODE,
        NULLIF(UPPER(TRIM(FLOOR_CODE)), '')                     AS SOURCE_FLOOR_CODE,
        CASE
            WHEN TRIM(EVENT_TIME) RLIKE '.*(Z|[+-][0-9]{2}:[0-9]{2})$'
                THEN CONVERT_TIMEZONE('UTC', TRY_TO_TIMESTAMP_TZ(TRIM(EVENT_TIME)))::TIMESTAMP_NTZ
            WHEN TRIM(EVENT_TIME) RLIKE '^[0-9]{2}/[0-9]{2}/[0-9]{4}.*'
                THEN TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIME), 'DD/MM/YYYY HH24:MI:SS')
            ELSE COALESCE(
                TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIME), 'YYYY-MM-DD HH24:MI:SS'),
                TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIME), 'YYYY-MM-DD"T"HH24:MI:SS'),
                TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIME))
            )
        END                                                     AS EVENT_TIMESTAMP_UTC,
        CASE
            WHEN UPPER(TRIM(PRESENCE_VALUE)) IN ('TRUE', '1', 'Y', 'YES', 'OCCUPIED') THEN TRUE
            WHEN UPPER(TRIM(PRESENCE_VALUE)) IN ('FALSE', '0', 'N', 'NO', 'VACANT')  THEN FALSE
            ELSE NULL
        END                                                     AS IS_OCCUPIED,
        UPPER(TRIM(PRESENCE_VALUE))                             AS RAW_STATE_TOKEN,
        TRIM(DEVICE_REF)                                        AS DEVICE_OR_READER_ID,
        _INGESTED_AT                                            AS INGESTED_AT,
        _FILE_ROW_NUMBER                                        AS SOURCE_ROW_NUM
    FROM WORKPLACE_DEV.RAW.SENSOR_READING
    WHERE NULLIF(TRIM(EVENT_REF), '') IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(EVENT_REF))
        ORDER BY _INGESTED_AT DESC, _FILE_ROW_NUMBER ASC
    ) = 1
),
logon_parsed AS (
    SELECT
        UPPER(TRIM(ACCESS_EVENT_ID))                            AS EVENT_ID,
        'BADGE_LOGON'                                           AS EVENT_SOURCE,
        UPPER(TRIM(DESK_CODE))                                  AS DESK_CODE,
        CAST(NULL AS STRING)                                    AS SOURCE_FLOOR_CODE,
        CASE
            WHEN TRIM(EVENT_TIMESTAMP) RLIKE '.*(Z|[+-][0-9]{2}:[0-9]{2})$'
                THEN CONVERT_TIMEZONE('UTC', TRY_TO_TIMESTAMP_TZ(TRIM(EVENT_TIMESTAMP)))::TIMESTAMP_NTZ
            WHEN TRIM(EVENT_TIMESTAMP) RLIKE '^[0-9]{2}/[0-9]{2}/[0-9]{4}.*'
                THEN TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIMESTAMP), 'DD/MM/YYYY HH24:MI:SS')
            ELSE COALESCE(
                TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIMESTAMP), 'YYYY-MM-DD HH24:MI:SS'),
                TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIMESTAMP), 'YYYY-MM-DD"T"HH24:MI:SS'),
                TRY_TO_TIMESTAMP_NTZ(TRIM(EVENT_TIMESTAMP))
            )
        END                                                     AS EVENT_TIMESTAMP_UTC,
        CASE
            WHEN UPPER(TRIM(EVENT_TYPE)) = 'LOGIN'  THEN TRUE
            WHEN UPPER(TRIM(EVENT_TYPE)) = 'LOGOUT' THEN FALSE
            ELSE NULL
        END                                                     AS IS_OCCUPIED,
        UPPER(TRIM(EVENT_TYPE))                                 AS RAW_STATE_TOKEN,
        TRIM(READER_ID)                                         AS DEVICE_OR_READER_ID,
        _INGESTED_AT                                            AS INGESTED_AT,
        _FILE_ROW_NUMBER                                        AS SOURCE_ROW_NUM
    FROM WORKPLACE_DEV.RAW.DESK_LOGON
    WHERE NULLIF(TRIM(ACCESS_EVENT_ID), '') IS NOT NULL
),
logon_deduped AS (
    -- Deduplicate duplicate business events with distinct access_event_id (e.g. ACC-005 & ACC-010)
    SELECT *
    FROM logon_parsed
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY DESK_CODE, RAW_STATE_TOKEN, EVENT_TIMESTAMP_UTC, DEVICE_OR_READER_ID
        ORDER BY EVENT_ID ASC, INGESTED_AT ASC, SOURCE_ROW_NUM ASC
    ) = 1
),
combined AS (
    SELECT * FROM sensor_normalized
    UNION ALL
    SELECT * FROM logon_deduped
)
SELECT
    c.EVENT_ID,
    c.EVENT_SOURCE,
    c.DESK_CODE,
    c.SOURCE_FLOOR_CODE,
    d.SOURCE_FLOOR_REF                                          AS INVENTORY_FLOOR_REF,
    COALESCE(d.SOURCE_FLOOR_REF, c.SOURCE_FLOOR_CODE)           AS ENRICHED_FLOOR_REF,
    d.SOURCE_BUILDING_LABEL,
    d.SOURCE_FLOOR_LABEL,
    d.DESK_STATUS,
    c.EVENT_TIMESTAMP_UTC,
    DATE_TRUNC('HOUR', c.EVENT_TIMESTAMP_UTC)                   AS EVENT_HOUR_UTC,
    CAST(c.EVENT_TIMESTAMP_UTC AS DATE)                         AS EVENT_DATE_UTC,
    c.IS_OCCUPIED,
    c.RAW_STATE_TOKEN,
    c.DEVICE_OR_READER_ID,
    (
        c.EVENT_TIMESTAMP_UTC IS NOT NULL
        AND c.IS_OCCUPIED IS NOT NULL
        AND COALESCE(d.DESK_STATUS, 'ACTIVE') <> 'OUT_OF_SERVICE'
    )                                                           AS IS_VALID_EVENT,
    CASE
        WHEN c.EVENT_TIMESTAMP_UTC IS NULL                      THEN 'INVALID_TIMESTAMP'
        WHEN c.IS_OCCUPIED IS NULL                              THEN 'MISSING_OR_INVALID_PRESENCE'
        WHEN d.DESK_STATUS = 'OUT_OF_SERVICE'                   THEN 'DESK_OUT_OF_SERVICE'
        WHEN c.EVENT_SOURCE = 'SENSOR' AND c.SOURCE_FLOOR_CODE IS NULL
             AND d.SOURCE_FLOOR_REF IS NOT NULL                 THEN 'FLOOR_REF_IMPUTED_FROM_INVENTORY'
        WHEN COALESCE(d.SOURCE_FLOOR_REF, c.SOURCE_FLOOR_CODE) IS NULL
                                                                THEN 'UNMAPPED_DESK_NO_FLOOR_REF'
        ELSE 'OK'
    END                                                         AS DQ_ISSUE_REASON,
    c.INGESTED_AT
FROM combined AS c
LEFT JOIN WORKPLACE_DEV.CURATED.DT_DESK_INVENTORY AS d
    ON c.DESK_CODE = d.DESK_CODE;

-- ----------------------------------------------------------------------------
-- 4. DT_OCCUPANCY_HOURLY (Dynamic Table)
--    Aggregates valid events to hourly floor grain using desk-level occupancy
--    ratios so repeated sensor ticks within an hour do not inflate desk-hours.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY
  TARGET_LAG = '2 minutes'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Hourly floor occupancy & utilisation metrics from curated occupancy events.'
AS
WITH floor_inventory_counts AS (
    SELECT
        SOURCE_FLOOR_REF                                        AS ENRICHED_FLOOR_REF,
        MAX(SOURCE_BUILDING_LABEL)                              AS SOURCE_BUILDING_LABEL,
        -- Prefer standardized verbose label when mixed (e.g. 'Level 7' over 'L7')
        MAX(CASE WHEN LENGTH(SOURCE_FLOOR_LABEL) >= 6 THEN SOURCE_FLOOR_LABEL END) AS PREFERRED_FLOOR_LABEL,
        MAX(SOURCE_FLOOR_LABEL)                                 AS FALLBACK_FLOOR_LABEL,
        COUNT_IF(IS_BOOKABLE_DESK)                              AS BOOKABLE_INVENTORY_DESKS,
        COUNT(*)                                                AS TOTAL_INVENTORY_DESKS
    FROM WORKPLACE_DEV.CURATED.DT_DESK_INVENTORY
    GROUP BY SOURCE_FLOOR_REF
),
desk_hourly AS (
    SELECT
        EVENT_HOUR_UTC,
        ENRICHED_FLOOR_REF,
        DESK_CODE,
        COUNT(*)                                                AS DESK_TOTAL_EVENTS,
        COUNT_IF(IS_VALID_EVENT)                                AS DESK_VALID_EVENTS,
        COUNT_IF(IS_VALID_EVENT AND IS_OCCUPIED)                AS DESK_OCCUPIED_EVENTS,
        COUNT_IF(IS_VALID_EVENT AND NOT IS_OCCUPIED)            AS DESK_VACANT_EVENTS,
        AVG(CASE WHEN IS_VALID_EVENT THEN IFF(IS_OCCUPIED, 1.0, 0.0) END) AS DESK_OCCUPIED_RATIO,
        MAX(EVENT_TIMESTAMP_UTC)                                AS DESK_LATEST_EVENT_AT_UTC,
        MAX(INGESTED_AT)                                        AS DESK_LAST_INGESTED_AT
    FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_EVENTS
    WHERE EVENT_HOUR_UTC IS NOT NULL
    GROUP BY EVENT_HOUR_UTC, ENRICHED_FLOOR_REF, DESK_CODE
)
SELECT
    dh.EVENT_HOUR_UTC,
    CAST(dh.EVENT_HOUR_UTC AS DATE)                             AS EVENT_DATE_UTC,
    dh.ENRICHED_FLOOR_REF,
    COALESCE(fi.SOURCE_BUILDING_LABEL, 'UNKNOWN')               AS SOURCE_BUILDING_LABEL,
    COALESCE(fi.PREFERRED_FLOOR_LABEL, fi.FALLBACK_FLOOR_LABEL, dh.ENRICHED_FLOOR_REF) AS SOURCE_FLOOR_LABEL,
    SUM(dh.DESK_TOTAL_EVENTS)                                   AS TOTAL_EVENTS,
    SUM(dh.DESK_VALID_EVENTS)                                   AS VALID_EVENTS,
    SUM(dh.DESK_TOTAL_EVENTS - dh.DESK_VALID_EVENTS)            AS INVALID_EVENTS,
    SUM(dh.DESK_OCCUPIED_EVENTS)                                AS OCCUPIED_EVENTS,
    SUM(dh.DESK_VACANT_EVENTS)                                  AS VACANT_EVENTS,
    COUNT(DISTINCT IFF(dh.DESK_VALID_EVENTS > 0, dh.DESK_CODE, NULL)) AS OBSERVED_DESKS_COUNT,
    COUNT(DISTINCT IFF(dh.DESK_OCCUPIED_EVENTS > 0, dh.DESK_CODE, NULL)) AS OCCUPIED_DESKS_COUNT,
    ROUND(COALESCE(SUM(dh.DESK_OCCUPIED_RATIO), 0), 4)          AS OCCUPIED_DESK_HOURS,
    CAST(
        GREATEST(
            COALESCE(MAX(fi.BOOKABLE_INVENTORY_DESKS), 0),
            COUNT(DISTINCT IFF(dh.DESK_VALID_EVENTS > 0, dh.DESK_CODE, NULL))
        ) AS NUMBER(10,4)
    )                                                           AS AVAILABLE_DESK_HOURS,
    ROUND(
        100.0 * COALESCE(SUM(dh.DESK_OCCUPIED_RATIO), 0) /
        NULLIF(
            GREATEST(
                COALESCE(MAX(fi.BOOKABLE_INVENTORY_DESKS), 0),
                COUNT(DISTINCT IFF(dh.DESK_VALID_EVENTS > 0, dh.DESK_CODE, NULL))
            ),
            0
        ),
        2
    )                                                           AS UTILISATION_PCT,
    MAX(dh.DESK_LATEST_EVENT_AT_UTC)                            AS LATEST_EVENT_AT_UTC,
    MAX(dh.DESK_LAST_INGESTED_AT)                               AS LAST_INGESTED_AT
FROM desk_hourly AS dh
LEFT JOIN floor_inventory_counts AS fi
    ON dh.ENRICHED_FLOOR_REF = fi.ENRICHED_FLOOR_REF
GROUP BY
    dh.EVENT_HOUR_UTC,
    dh.ENRICHED_FLOOR_REF,
    fi.SOURCE_BUILDING_LABEL,
    fi.PREFERRED_FLOOR_LABEL,
    fi.FALLBACK_FLOOR_LABEL;

-- ----------------------------------------------------------------------------
-- 5. DT_OCCUPANCY_DAILY (Dynamic Table)
--    Daily rollup built downstream of DT_OCCUPANCY_HOURLY.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_DAILY
  TARGET_LAG = '5 minutes'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Daily floor occupancy & utilisation rollup.'
AS
SELECT
    EVENT_DATE_UTC,
    ENRICHED_FLOOR_REF,
    SOURCE_BUILDING_LABEL,
    SOURCE_FLOOR_LABEL,
    COUNT(*)                                                    AS ACTIVE_HOURS_COUNT,
    SUM(TOTAL_EVENTS)                                           AS TOTAL_EVENTS,
    SUM(VALID_EVENTS)                                           AS VALID_EVENTS,
    SUM(INVALID_EVENTS)                                         AS INVALID_EVENTS,
    SUM(OCCUPIED_EVENTS)                                        AS OCCUPIED_EVENTS,
    SUM(VACANT_EVENTS)                                          AS VACANT_EVENTS,
    ROUND(SUM(OCCUPIED_DESK_HOURS), 4)                          AS OCCUPIED_DESK_HOURS,
    ROUND(SUM(AVAILABLE_DESK_HOURS), 4)                         AS AVAILABLE_DESK_HOURS,
    ROUND(
        100.0 * SUM(OCCUPIED_DESK_HOURS) / NULLIF(SUM(AVAILABLE_DESK_HOURS), 0),
        2
    )                                                           AS DAILY_UTILISATION_PCT,
    MAX(LATEST_EVENT_AT_UTC)                                    AS LATEST_EVENT_AT_UTC,
    MAX(LAST_INGESTED_AT)                                       AS LAST_INGESTED_AT
FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY
GROUP BY
    EVENT_DATE_UTC,
    ENRICHED_FLOOR_REF,
    SOURCE_BUILDING_LABEL,
    SOURCE_FLOOR_LABEL;

-- ----------------------------------------------------------------------------
-- 6. DT_LEASES_CURRENT (Dynamic Table)
--    Deduplicates same-day casing/formatting duplicates (e.g. LEASE-5002
--    'In Review'/14200 vs 'IN_REVIEW'/14200.00) and exposes latest lease state.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT
  TARGET_LAG = '5 minutes'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Latest deduplicated lease record per LEASE_NUMBER.'
AS
WITH standardized AS (
    SELECT
        UPPER(TRIM(LEASE_NUMBER))                               AS LEASE_NUMBER,
        UPPER(TRIM(PROPERTY_CODE))                              AS PROPERTY_CODE,
        TRIM(PROPERTY_NAME)                                     AS PROPERTY_NAME,
        UPPER(REGEXP_REPLACE(TRIM(STAGE_NAME), '\\s+', '_'))    AS STAGE_NAME,
        UPPER(TRIM(CURRENCY_CODE))                              AS CURRENCY_CODE,
        TRY_TO_NUMBER(REPLACE(TRIM(MONTHLY_RENT), ',', ''), 12, 2) AS MONTHLY_RENT,
        COALESCE(
            TRY_TO_DATE(TRIM(COMMENCEMENT_DATE), 'YYYY-MM-DD'),
            TRY_TO_DATE(TRIM(COMMENCEMENT_DATE), 'YYYY/MM/DD')
        )                                                       AS COMMENCEMENT_DATE,
        COALESCE(
            TRY_TO_DATE(TRIM(EXPIRY_DATE), 'YYYY-MM-DD'),
            TRY_TO_DATE(TRIM(EXPIRY_DATE), 'YYYY/MM/DD')
        )                                                       AS EXPIRY_DATE,
        COALESCE(
            TRY_TO_DATE(TRIM(RECORD_UPDATED_ON), 'YYYY-MM-DD'),
            TRY_TO_DATE(TRIM(RECORD_UPDATED_ON), 'YYYY/MM/DD')
        )                                                       AS RECORD_UPDATED_ON,
        _INGESTED_AT                                            AS INGESTED_AT,
        _FILE_ROW_NUMBER                                        AS SOURCE_ROW_NUM
    FROM WORKPLACE_DEV.RAW.LEASE_RECORDS
    WHERE NULLIF(TRIM(LEASE_NUMBER), '') IS NOT NULL
)
SELECT
    LEASE_NUMBER,
    PROPERTY_CODE,
    PROPERTY_NAME,
    STAGE_NAME,
    CURRENCY_CODE,
    MONTHLY_RENT,
    ROUND(MONTHLY_RENT * 12, 2)                                 AS ANNUAL_RENT,
    COMMENCEMENT_DATE,
    EXPIRY_DATE,
    (COMMENCEMENT_DATE IS NULL)                                 AS HAS_MISSING_COMMENCEMENT_DATE,
    RECORD_UPDATED_ON,
    INGESTED_AT
FROM standardized
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY LEASE_NUMBER
    ORDER BY RECORD_UPDATED_ON DESC NULLS LAST, INGESTED_AT DESC, SOURCE_ROW_NUM DESC
) = 1;

-- ----------------------------------------------------------------------------
-- 7. DT_LEASE_DOCUMENTS_STRUCTURED (Dynamic Table)
--    Extracts lease dates, rent, building & floor from AI_PARSE_DOCUMENT output
--    and joins manifest metadata (version, upload timestamp).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
  TARGET_LAG = '5 minutes'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Structured lease metadata extracted from AI_PARSE_DOCUMENT PDFs.'
AS
WITH manifest_dedup AS (
    SELECT
        TRIM(FILE_NAME)                                         AS FILE_NAME,
        UPPER(TRIM(LEASE_NUMBER))                               AS MANIFEST_LEASE_NUMBER,
        LOWER(TRIM(DOCUMENT_VERSION))                           AS DOCUMENT_VERSION,
        TRY_TO_DATE(TRIM(UPLOADED_AT), 'YYYY-MM-DD')            AS UPLOADED_AT,
        TRIM(SOURCE_FOLDER)                                     AS SOURCE_FOLDER
    FROM WORKPLACE_DEV.RAW.LEASE_DOCUMENT_MANIFEST
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY TRIM(FILE_NAME)
        ORDER BY _INGESTED_AT DESC, _FILE_ROW_NUMBER DESC
    ) = 1
),
extracted AS (
    SELECT
        p.FILE_NAME,
        p.RELATIVE_PATH,
        p.FILE_SIZE,
        p.FILE_MD5,
        p.PAGE_COUNT,
        p.PARSED_AT,
        m.MANIFEST_LEASE_NUMBER,
        m.DOCUMENT_VERSION,
        m.UPLOADED_AT,
        m.SOURCE_FOLDER,
        UPPER(TRIM(REGEXP_SUBSTR(p.CONTENT_TEXT, 'Lease reference:\\s*([^\\r\\n]+)', 1, 1, 'ie', 1))) AS EXTRACTED_LEASE_NUMBER,
        TRIM(REGEXP_SUBSTR(p.CONTENT_TEXT, 'Premises:\\s*([^\\r\\n]+)', 1, 1, 'ie', 1)) AS PREMISES_EXTRACTED,
        UPPER(TRIM(REGEXP_SUBSTR(p.CONTENT_TEXT, 'Monthly rent:\\s*([A-Z]{3})\\s+[0-9,]+', 1, 1, 'ie', 1))) AS CURRENCY_EXTRACTED,
        TRY_TO_NUMBER(
            REPLACE(
                REGEXP_SUBSTR(p.CONTENT_TEXT, 'Monthly rent:\\s*[A-Z]{3}\\s+([0-9,]+\\.?[0-9]*)', 1, 1, 'ie', 1),
                ',', ''
            ),
            12, 2
        )                                                       AS MONTHLY_RENT_EXTRACTED,
        TRIM(REGEXP_SUBSTR(p.CONTENT_TEXT, 'Commencement date:\\s*([^\\r\\n]+)', 1, 1, 'ie', 1)) AS COMMENCEMENT_DATE_RAW,
        TRIM(REGEXP_SUBSTR(p.CONTENT_TEXT, 'Expiry date:\\s*([^\\r\\n]+)', 1, 1, 'ie', 1)) AS EXPIRY_DATE_RAW,
        NULLIF(TRIM(SPLIT_PART(SPLIT_PART(p.CONTENT_TEXT, 'Rent review:', 2), 'Premises description:', 1)), '') AS RENT_REVIEW_CLAUSE,
        NULLIF(TRIM(SPLIT_PART(p.CONTENT_TEXT, 'Premises description:', 2)), '') AS PREMISES_DESCRIPTION,
        p.CONTENT_TEXT
    FROM WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED AS p
    LEFT JOIN manifest_dedup AS m
        ON LOWER(p.FILE_NAME) = LOWER(m.FILE_NAME)
)
SELECT
    FILE_NAME,
    RELATIVE_PATH,
    COALESCE(EXTRACTED_LEASE_NUMBER, MANIFEST_LEASE_NUMBER)     AS LEASE_NUMBER,
    DOCUMENT_VERSION,
    UPLOADED_AT,
    SOURCE_FOLDER,
    PREMISES_EXTRACTED,
    NULLIF(TRIM(SPLIT_PART(PREMISES_EXTRACTED, ',', 1)), '')    AS BUILDING_EXTRACTED,
    NULLIF(TRIM(SPLIT_PART(PREMISES_EXTRACTED, ',', 2)), '')    AS FLOOR_EXTRACTED,
    CURRENCY_EXTRACTED,
    MONTHLY_RENT_EXTRACTED,
    ROUND(MONTHLY_RENT_EXTRACTED * 12, 2)                       AS ANNUAL_RENT_EXTRACTED,
    COMMENCEMENT_DATE_RAW,
    COALESCE(
        TRY_TO_DATE(COMMENCEMENT_DATE_RAW, 'DD MMMM YYYY'),
        TRY_TO_DATE(COMMENCEMENT_DATE_RAW, 'DD MON YYYY'),
        TRY_TO_DATE(COMMENCEMENT_DATE_RAW, 'YYYY-MM-DD')
    )                                                           AS COMMENCEMENT_DATE_EXTRACTED,
    EXPIRY_DATE_RAW,
    COALESCE(
        TRY_TO_DATE(EXPIRY_DATE_RAW, 'DD MMMM YYYY'),
        TRY_TO_DATE(EXPIRY_DATE_RAW, 'DD MON YYYY'),
        TRY_TO_DATE(EXPIRY_DATE_RAW, 'YYYY-MM-DD')
    )                                                           AS EXPIRY_DATE_EXTRACTED,
    RENT_REVIEW_CLAUSE,
    PREMISES_DESCRIPTION,
    (
        ROW_NUMBER() OVER (
            PARTITION BY COALESCE(EXTRACTED_LEASE_NUMBER, MANIFEST_LEASE_NUMBER)
            ORDER BY UPLOADED_AT DESC NULLS LAST, TRY_TO_NUMBER(DOCUMENT_VERSION) DESC NULLS LAST, FILE_NAME DESC
        ) = 1
    )                                                           AS IS_LATEST_VERSION,
    PAGE_COUNT,
    FILE_MD5,
    PARSED_AT,
    CONTENT_TEXT
FROM extracted;

-- ----------------------------------------------------------------------------
-- 8. DT_LEASE_CHUNKS (Dynamic Table)
--    Paragraph-level document chunks ready for WS4 Cortex Search & WS5 policies.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
  TARGET_LAG = '5 minutes'
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  REFRESH_MODE = AUTO
  INITIALIZE = ON_CREATE
  COMMENT = 'WS3 CURATED: Clause/paragraph chunks derived from AI_PARSE_DOCUMENT output for WS4 Cortex Search.'
AS
SELECT
    d.LEASE_NUMBER || '::' || COALESCE(d.DOCUMENT_VERSION, '0') || '::' || LPAD((f.INDEX + 1)::STRING, 3, '0') AS CHUNK_ID,
    d.LEASE_NUMBER,
    d.DOCUMENT_VERSION,
    d.IS_LATEST_VERSION,
    d.FILE_NAME,
    d.BUILDING_EXTRACTED,
    d.FLOOR_EXTRACTED,
    d.PREMISES_EXTRACTED,
    (f.INDEX + 1)                                               AS CHUNK_INDEX,
    CASE
        WHEN TRIM(f.VALUE::STRING) ILIKE '%SAMPLE COMMERCIAL LEASE AGREEMENT%' THEN 'HEADER_AND_KEY_TERMS'
        WHEN TRIM(f.VALUE::STRING) ILIKE 'Lease reference:%'                    THEN 'HEADER_AND_KEY_TERMS'
        WHEN TRIM(f.VALUE::STRING) ILIKE 'Rent review:%'                        THEN 'RENT_REVIEW'
        WHEN TRIM(f.VALUE::STRING) ILIKE 'Premises description:%'               THEN 'PREMISES_DESCRIPTION'
        WHEN TRIM(f.VALUE::STRING) ILIKE '%synthetic document%'                 THEN 'DISCLAIMER'
        ELSE 'CLAUSE_BODY'
    END                                                         AS CHUNK_SECTION,
    TRIM(f.VALUE::STRING)                                       AS CHUNK_TEXT,
    d.PARSED_AT
FROM WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED AS d,
LATERAL FLATTEN(
    INPUT => SPLIT(
        REGEXP_REPLACE(
            REPLACE(d.CONTENT_TEXT, CHR(13) || CHR(10), CHR(10)),
            '\\n{2,}',
            CHR(10) || CHR(10)
        ),
        CHR(10) || CHR(10)
    )
) AS f
WHERE NULLIF(TRIM(f.VALUE::STRING), '') IS NOT NULL;

SHOW DYNAMIC TABLES IN SCHEMA WORKPLACE_DEV.CURATED;
