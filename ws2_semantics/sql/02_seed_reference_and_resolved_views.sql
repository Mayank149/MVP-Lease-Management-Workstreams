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
-- 3. Seed Source-to-Canonical Location Crosswalk (Idempotent MERGE)
--    Covers every source system & code from CURATED.V_SOURCE_LOCATION_IDENTIFIERS
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS tgt
USING (
    SELECT 'DESK_INVENTORY'   AS SOURCE_SYSTEM, 'F-07'       AS SOURCE_CODE, 'FLR-TWR-A-07'  AS FLOOR_ID, 'BLD-TWR-A'  AS BUILDING_ID, 'Inventory floor_ref for Tower A Level 7 / L7'   AS RESOLUTION_RULE UNION ALL
    SELECT 'DESK_INVENTORY',                    'FLOOR-8',                  'FLR-TWR-A-08',              'BLD-TWR-A',              'Inventory floor_ref for Tower A Level 8 / Eight'    UNION ALL
    SELECT 'DESK_INVENTORY',                    'C-L3',                     'FLR-BLDG-C-03',             'BLD-BLDG-C',             'Inventory floor_ref for Building C Floor 3'         UNION ALL
    SELECT 'SENSOR_READING',                    'FL-07',                    'FLR-TWR-A-07',              'BLD-TWR-A',              'Sensor floor_code for Tower A Level 7'              UNION ALL
    SELECT 'SENSOR_READING',                    'FLOOR-8',                  'FLR-TWR-A-08',              'BLD-TWR-A',              'Sensor floor_code for Tower A Level 8'              UNION ALL
    SELECT 'SENSOR_READING',                    'BLDG-C-L3',                'FLR-BLDG-C-03',             'BLD-BLDG-C',             'Sensor floor_code for Building C Floor 3'           UNION ALL
    SELECT 'SPACE_MASTER',                      'MEL-A-07',                 'FLR-TWR-A-07',              'BLD-TWR-A',              'Space Master code SPACE-7781 -> Tower A Level 7'    UNION ALL
    SELECT 'SPACE_MASTER',                      'MEL-A-08',                 'FLR-TWR-A-08',              'BLD-TWR-A',              'Space Master code SPACE-7782 -> Tower A Level 8'    UNION ALL
    SELECT 'SPACE_MASTER',                      'BLDG-C-L3',                'FLR-BLDG-C-03',             'BLD-BLDG-C',             'Space Master code BLDC-003-L03 -> Building C F3'    UNION ALL
    SELECT 'SPACE_MASTER',                      'TWR-D-02',                 'FLR-TWR-D-02',              'BLD-TWR-D',              'Space Master code SPACE-9000 -> Tower D Level 2'    UNION ALL
    SELECT 'LEASE_RECORDS',                     'PROP-0091',                'FLR-TWR-A-07',              'BLD-TWR-A',              'Lease property PROP-0091 -> Tower A Level 7'        UNION ALL
    SELECT 'LEASE_RECORDS',                     'PROP-0092',                'FLR-TWR-A-08',              'BLD-TWR-A',              'Lease property PROP-0092 -> Tower A Level 8'        UNION ALL
    SELECT 'LEASE_RECORDS',                     'PROP-0093',                'FLR-BLDG-C-03',             'BLD-BLDG-C',             'Lease property PROP-0093 -> Building C Floor 3'     UNION ALL
    SELECT 'LEASE_RECORDS',                     'PROP-0104',                'FLR-TWR-D-02',              'BLD-TWR-D',              'Lease property PROP-0104 -> Tower D Level 2'        UNION ALL
    SELECT 'LEASE_PDF_PARSED',                  'LEASE-5001',               'FLR-TWR-A-07',              'BLD-TWR-A',              'Lease PDF LEASE-5001 -> Tower A Level 7'            UNION ALL
    SELECT 'LEASE_PDF_PARSED',                  'LEASE-5002',               'FLR-TWR-A-08',              'BLD-TWR-A',              'Lease PDF LEASE-5002 -> Tower A Level 8'            UNION ALL
    SELECT 'LEASE_PDF_PARSED',                  'LEASE-5003',               'FLR-BLDG-C-03',             'BLD-BLDG-C',             'Lease PDF LEASE-5003 -> Building C Floor 3'         UNION ALL
    SELECT 'LEASE_PDF_PARSED',                  'LEASE-5004',               'FLR-TWR-D-02',              'BLD-TWR-D',              'Lease PDF LEASE-5004 -> Tower D Level 2'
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
