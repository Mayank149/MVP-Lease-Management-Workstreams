-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 02_reference_seed_and_crosswalk_rules.sql
-- Purpose: Populate canonical buildings, floors, space capacity/closures,
--          deterministic crosswalks, name-resolution rules, metric contracts,
--          and verified test questions using idempotent MERGE statements.
--          Also provides:
--            - REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS (crosswalk QA audit)
--            - REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED (WS3 pipeline hook)
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA REFERENCE;

-- ----------------------------------------------------------------------------
-- 1. Seed Canonical BUILDINGS
--    Maps synthetic properties to canonical IDs, display addresses, APAC region,
--    and Australia/Melbourne local timezone.
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.BUILDINGS AS tgt
USING (
    SELECT * FROM VALUES
        ('BLDG-MEL-A', 'TOWER_A', 'Tower A',    '121 Collins Street (Tower A)', '121 Collins Street', 'Melbourne', 'Australia', 'APAC', 'Australia/Melbourne', TRUE),
        ('BLDG-MEL-C', 'BLDG_C',  'Building C', 'Building C (450 Bourke St)',   '450 Bourke Street',  'Melbourne', 'Australia', 'APAC', 'Australia/Melbourne', TRUE),
        ('BLDG-MEL-D', 'TOWER_D', 'Tower D',    'Tower D (800 Collins St)',     '800 Collins Street', 'Melbourne', 'Australia', 'APAC', 'Australia/Melbourne', TRUE)
    AS src (BUILDING_ID, BUILDING_CODE, BUILDING_NAME, BUILDING_DISPLAY_NAME, STREET_ADDRESS, CITY, COUNTRY, REGION, TIMEZONE_IANA, IS_ACTIVE)
) AS src
ON tgt.BUILDING_ID = src.BUILDING_ID
WHEN MATCHED THEN UPDATE SET
    tgt.BUILDING_CODE         = src.BUILDING_CODE,
    tgt.BUILDING_NAME         = src.BUILDING_NAME,
    tgt.BUILDING_DISPLAY_NAME = src.BUILDING_DISPLAY_NAME,
    tgt.STREET_ADDRESS        = src.STREET_ADDRESS,
    tgt.CITY                  = src.CITY,
    tgt.COUNTRY               = src.COUNTRY,
    tgt.REGION                = src.REGION,
    tgt.TIMEZONE_IANA         = src.TIMEZONE_IANA,
    tgt.IS_ACTIVE             = src.IS_ACTIVE,
    tgt.UPDATED_AT            = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    BUILDING_ID, BUILDING_CODE, BUILDING_NAME, BUILDING_DISPLAY_NAME,
    STREET_ADDRESS, CITY, COUNTRY, REGION, TIMEZONE_IANA, IS_ACTIVE
) VALUES (
    src.BUILDING_ID, src.BUILDING_CODE, src.BUILDING_NAME, src.BUILDING_DISPLAY_NAME,
    src.STREET_ADDRESS, src.CITY, src.COUNTRY, src.REGION, src.TIMEZONE_IANA, src.IS_ACTIVE
);

-- ----------------------------------------------------------------------------
-- 2. Seed Canonical FLOORS
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.FLOORS AS tgt
USING (
    SELECT * FROM VALUES
        ('FLR-MEL-A-07', 'BLDG-MEL-A', 'L7', 'Level 7', 7, TRUE),
        ('FLR-MEL-A-08', 'BLDG-MEL-A', 'L8', 'Level 8', 8, TRUE),
        ('FLR-MEL-C-03', 'BLDG-MEL-C', 'L3', 'Floor 3', 3, TRUE),
        ('FLR-MEL-D-02', 'BLDG-MEL-D', 'L2', 'Level 2', 2, TRUE)
    AS src (FLOOR_ID, BUILDING_ID, FLOOR_CODE, FLOOR_NAME, FLOOR_NUMBER, IS_ACTIVE)
) AS src
ON tgt.FLOOR_ID = src.FLOOR_ID
WHEN MATCHED THEN UPDATE SET
    tgt.BUILDING_ID  = src.BUILDING_ID,
    tgt.FLOOR_CODE   = src.FLOOR_CODE,
    tgt.FLOOR_NAME   = src.FLOOR_NAME,
    tgt.FLOOR_NUMBER = src.FLOOR_NUMBER,
    tgt.IS_ACTIVE    = src.IS_ACTIVE,
    tgt.UPDATED_AT   = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    FLOOR_ID, BUILDING_ID, FLOOR_CODE, FLOOR_NAME, FLOOR_NUMBER, IS_ACTIVE
) VALUES (
    src.FLOOR_ID, src.BUILDING_ID, src.FLOOR_CODE, src.FLOOR_NAME, src.FLOOR_NUMBER, src.IS_ACTIVE
);

-- ----------------------------------------------------------------------------
-- 3. Seed Canonical FLOOR_CROSSWALK
--    Covers every unreconciled source floor/property code from WS3:
--      - SENSOR_READING: FL-07, FLOOR-8, BLDG-C-L3
--      - DESK_INVENTORY: F-07, FLOOR-8, C-L3
--      - SPACE_MASTER:   MEL-A-07, MEL-A-08, BLDG-C-L3, TWR-D-02
--      - LEASE_RECORDS:  PROP-0091, PROP-0092, PROP-0093, PROP-0104
--      - LEASE_PDF/IDs:  LEASE-5001, LEASE-5002, LEASE-5003, LEASE-5004
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS tgt
USING (
    SELECT * FROM VALUES
        ('FL-07',      'SENSOR_READING', 'Tower A',             'Level 7',     'BLDG-MEL-A', 'FLR-MEL-A-07', 'EXACT_FLOOR_CODE'),
        ('F-07',       'DESK_INVENTORY', 'Tower A',             'Level 7',     'BLDG-MEL-A', 'FLR-MEL-A-07', 'EXACT_FLOOR_CODE'),
        ('MEL-A-07',   'SPACE_MASTER',   'Tower A',             'Level 7',     'BLDG-MEL-A', 'FLR-MEL-A-07', 'EXACT_FLOOR_CODE'),
        ('PROP-0091',  'LEASE_RECORDS',  'Tower A - Level 7',   'Level 7',     'BLDG-MEL-A', 'FLR-MEL-A-07', 'PROPERTY_CODE_MAP'),
        ('LEASE-5001', 'LEASE_PDF',      'Tower A',             'Level 7',     'BLDG-MEL-A', 'FLR-MEL-A-07', 'LEASE_NUMBER_MAP'),

        ('FLOOR-8',    'SENSOR_READING', 'Tower A',             'Level 8',     'BLDG-MEL-A', 'FLR-MEL-A-08', 'EXACT_FLOOR_CODE'),
        ('MEL-A-08',   'SPACE_MASTER',   'Tower A',             'Level 8',     'BLDG-MEL-A', 'FLR-MEL-A-08', 'EXACT_FLOOR_CODE'),
        ('PROP-0092',  'LEASE_RECORDS',  'Tower A Level Eight', 'Level Eight', 'BLDG-MEL-A', 'FLR-MEL-A-08', 'PROPERTY_CODE_MAP'),
        ('LEASE-5002', 'LEASE_PDF',      'Tower A',             'Level 8',     'BLDG-MEL-A', 'FLR-MEL-A-08', 'LEASE_NUMBER_MAP'),

        ('C-L3',       'DESK_INVENTORY', 'Building C',          'Floor 3',     'BLDG-MEL-C', 'FLR-MEL-C-03', 'EXACT_FLOOR_CODE'),
        ('BLDG-C-L3',  'SPACE_MASTER',   'Building C',          'Floor 3',     'BLDG-MEL-C', 'FLR-MEL-C-03', 'EXACT_FLOOR_CODE'),
        ('PROP-0093',  'LEASE_RECORDS',  'Building C / Floor 3','Floor 3',     'BLDG-MEL-C', 'FLR-MEL-C-03', 'PROPERTY_CODE_MAP'),
        ('LEASE-5003', 'LEASE_PDF',      'Building C',          'Floor 3',     'BLDG-MEL-C', 'FLR-MEL-C-03', 'LEASE_NUMBER_MAP'),

        ('TWR-D-02',   'SPACE_MASTER',   'Tower D',             'Level 2',     'BLDG-MEL-D', 'FLR-MEL-D-02', 'EXACT_FLOOR_CODE'),
        ('PROP-0104',  'LEASE_RECORDS',  'Tower D L2',          'Level 2',     'BLDG-MEL-D', 'FLR-MEL-D-02', 'PROPERTY_CODE_MAP'),
        ('LEASE-5004', 'LEASE_PDF',      'Tower D',             'Level 2',     'BLDG-MEL-D', 'FLR-MEL-D-02', 'LEASE_NUMBER_MAP')
    AS src (SOURCE_FLOOR_CODE, SOURCE_SYSTEM, SOURCE_BUILDING_NAME, SOURCE_FLOOR_NAME, CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID, RESOLUTION_RULE)
) AS src
ON UPPER(TRIM(tgt.SOURCE_FLOOR_CODE)) = UPPER(TRIM(src.SOURCE_FLOOR_CODE))
WHEN MATCHED THEN UPDATE SET
    tgt.SOURCE_SYSTEM         = src.SOURCE_SYSTEM,
    tgt.SOURCE_BUILDING_NAME  = src.SOURCE_BUILDING_NAME,
    tgt.SOURCE_FLOOR_NAME     = src.SOURCE_FLOOR_NAME,
    tgt.CANONICAL_BUILDING_ID = src.CANONICAL_BUILDING_ID,
    tgt.CANONICAL_FLOOR_ID    = src.CANONICAL_FLOOR_ID,
    tgt.RESOLUTION_RULE       = src.RESOLUTION_RULE,
    tgt.IS_ACTIVE             = TRUE,
    tgt.UPDATED_AT            = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    SOURCE_FLOOR_CODE, SOURCE_SYSTEM, SOURCE_BUILDING_NAME, SOURCE_FLOOR_NAME,
    CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID, RESOLUTION_RULE
) VALUES (
    UPPER(TRIM(src.SOURCE_FLOOR_CODE)), src.SOURCE_SYSTEM, src.SOURCE_BUILDING_NAME, src.SOURCE_FLOOR_NAME,
    src.CANONICAL_BUILDING_ID, src.CANONICAL_FLOOR_ID, src.RESOLUTION_RULE
);

-- ----------------------------------------------------------------------------
-- 4. Seed NAME_CROSSWALK (Canonical Name-Resolution Aliases)
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.NAME_CROSSWALK AS tgt
USING (
    SELECT * FROM VALUES
        ('BUILDING', 'TOWER A',            'ANY',        'BLDG-MEL-A', NULL,           'EXACT_BUILDING_NAME'),
        ('BUILDING', '121 COLLINS STREET', 'ANY',        'BLDG-MEL-A', NULL,           'STREET_ADDRESS_ALIAS'),
        ('BUILDING', '121 COLLINS ST',     'ANY',        'BLDG-MEL-A', NULL,           'STREET_ADDRESS_ALIAS'),
        ('BUILDING', 'MEL-A',              'ANY',        'BLDG-MEL-A', NULL,           'BUILDING_CODE_ALIAS'),
        ('BUILDING', 'BUILDING C',         'ANY',        'BLDG-MEL-C', NULL,           'EXACT_BUILDING_NAME'),
        ('BUILDING', 'BLDG C',             'ANY',        'BLDG-MEL-C', NULL,           'BUILDING_CODE_ALIAS'),
        ('BUILDING', '450 BOURKE STREET',  'ANY',        'BLDG-MEL-C', NULL,           'STREET_ADDRESS_ALIAS'),
        ('BUILDING', 'TOWER D',            'ANY',        'BLDG-MEL-D', NULL,           'EXACT_BUILDING_NAME'),
        ('BUILDING', '800 COLLINS STREET', 'ANY',        'BLDG-MEL-D', NULL,           'STREET_ADDRESS_ALIAS'),

        ('FLOOR_IN_BUILDING', 'LEVEL 7',     'BLDG-MEL-A', 'BLDG-MEL-A', 'FLR-MEL-A-07', 'EXACT_FLOOR_NAME'),
        ('FLOOR_IN_BUILDING', 'L7',          'BLDG-MEL-A', 'BLDG-MEL-A', 'FLR-MEL-A-07', 'ABBREVIATED_FLOOR_LABEL'),
        ('FLOOR_IN_BUILDING', 'LEVEL 8',     'BLDG-MEL-A', 'BLDG-MEL-A', 'FLR-MEL-A-08', 'EXACT_FLOOR_NAME'),
        ('FLOOR_IN_BUILDING', 'LEVEL EIGHT', 'BLDG-MEL-A', 'BLDG-MEL-A', 'FLR-MEL-A-08', 'SPELLED_NUMBER_LABEL'),
        ('FLOOR_IN_BUILDING', 'L8',          'BLDG-MEL-A', 'BLDG-MEL-A', 'FLR-MEL-A-08', 'ABBREVIATED_FLOOR_LABEL'),
        ('FLOOR_IN_BUILDING', 'FLOOR 3',     'BLDG-MEL-C', 'BLDG-MEL-C', 'FLR-MEL-C-03', 'EXACT_FLOOR_NAME'),
        ('FLOOR_IN_BUILDING', 'LEVEL 3',     'BLDG-MEL-C', 'BLDG-MEL-C', 'FLR-MEL-C-03', 'SYNONYM_FLOOR_LABEL'),
        ('FLOOR_IN_BUILDING', 'L3',          'BLDG-MEL-C', 'BLDG-MEL-C', 'FLR-MEL-C-03', 'ABBREVIATED_FLOOR_LABEL'),
        ('FLOOR_IN_BUILDING', 'LEVEL 2',     'BLDG-MEL-D', 'BLDG-MEL-D', 'FLR-MEL-D-02', 'EXACT_FLOOR_NAME'),
        ('FLOOR_IN_BUILDING', 'L2',          'BLDG-MEL-D', 'BLDG-MEL-D', 'FLR-MEL-D-02', 'ABBREVIATED_FLOOR_LABEL')
    AS src (ALIAS_TYPE, NORMALIZED_ALIAS, PARENT_BUILDING_ID, CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID, RESOLUTION_RULE)
) AS src
ON tgt.ALIAS_TYPE = src.ALIAS_TYPE
AND tgt.NORMALIZED_ALIAS = src.NORMALIZED_ALIAS
AND tgt.PARENT_BUILDING_ID = src.PARENT_BUILDING_ID
WHEN MATCHED THEN UPDATE SET
    tgt.CANONICAL_BUILDING_ID = src.CANONICAL_BUILDING_ID,
    tgt.CANONICAL_FLOOR_ID    = src.CANONICAL_FLOOR_ID,
    tgt.RESOLUTION_RULE       = src.RESOLUTION_RULE,
    tgt.IS_ACTIVE             = TRUE,
    tgt.UPDATED_AT            = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    ALIAS_TYPE, NORMALIZED_ALIAS, PARENT_BUILDING_ID,
    CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID, RESOLUTION_RULE
) VALUES (
    src.ALIAS_TYPE, src.NORMALIZED_ALIAS, src.PARENT_BUILDING_ID,
    src.CANONICAL_BUILDING_ID, src.CANONICAL_FLOOR_ID, src.RESOLUTION_RULE
);

-- ----------------------------------------------------------------------------
-- 5. Seed Canonical SPACE_MASTER (Initial baseline + SP_SYNC_SPACE_MASTER_FROM_CURATED)
--    Explicitly records total_desks, bookable_desks, and closures (reserved/OOS desks).
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS tgt
USING (
    SELECT * FROM VALUES
        ('FLR-MEL-A-07', 'BLDG-MEL-A', 'SPACE-7781',   50, 44, 6, 'Reserved buffer & collaboration zones', FALSE, 10.00, DATE '2026-12-01'),
        ('FLR-MEL-A-08', 'BLDG-MEL-A', 'SPACE-7782',   36, 32, 4, 'Reserved executive quiet desks',      FALSE, 10.00, DATE '2026-01-01'),
        ('FLR-MEL-C-03', 'BLDG-MEL-C', 'BLDC-003-L03', 24, 20, 4, 'Includes out-of-service desk D-302',    FALSE, 10.00, DATE '2026-01-01'),
        ('FLR-MEL-D-02', 'BLDG-MEL-D', 'SPACE-9000', NULL, 18, 0, 'Pre-occupancy fitout (total_desks TBD)', FALSE, 10.00, DATE '2026-04-01')
    AS src (FLOOR_ID, BUILDING_ID, SPACE_RECORD_ID, TOTAL_DESKS, BOOKABLE_DESKS, CLOSURES, CLOSURE_REASON, IS_FLOOR_CLOSED, OPERATING_HOURS_PER_DAY, EFFECTIVE_FROM)
) AS src
ON tgt.FLOOR_ID = src.FLOOR_ID
WHEN MATCHED THEN UPDATE SET
    tgt.BUILDING_ID             = src.BUILDING_ID,
    tgt.SPACE_RECORD_ID         = src.SPACE_RECORD_ID,
    tgt.TOTAL_DESKS             = src.TOTAL_DESKS,
    tgt.BOOKABLE_DESKS          = src.BOOKABLE_DESKS,
    tgt.CLOSURES                = src.CLOSURES,
    tgt.CLOSURE_REASON          = src.CLOSURE_REASON,
    tgt.IS_FLOOR_CLOSED         = src.IS_FLOOR_CLOSED,
    tgt.OPERATING_HOURS_PER_DAY = src.OPERATING_HOURS_PER_DAY,
    tgt.EFFECTIVE_FROM          = src.EFFECTIVE_FROM,
    tgt.IS_CURRENT              = TRUE,
    tgt.UPDATED_AT              = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    FLOOR_ID, BUILDING_ID, SPACE_RECORD_ID, TOTAL_DESKS, BOOKABLE_DESKS,
    CLOSURES, CLOSURE_REASON, IS_FLOOR_CLOSED, OPERATING_HOURS_PER_DAY, EFFECTIVE_FROM
) VALUES (
    src.FLOOR_ID, src.BUILDING_ID, src.SPACE_RECORD_ID, src.TOTAL_DESKS, src.BOOKABLE_DESKS,
    src.CLOSURES, src.CLOSURE_REASON, src.IS_FLOOR_CLOSED, src.OPERATING_HOURS_PER_DAY, src.EFFECTIVE_FROM
);

-- Sync procedure so WS3 (Pawani) can refresh SPACE_MASTER values dynamically from
-- CURATED.DT_SPACE_CAPACITY whenever new capacity records arrive (Section 3.2).
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED()
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
COMMENT = 'WS2+WS3 Contract: Syncs REFERENCE.SPACE_MASTER from CURATED.DT_SPACE_CAPACITY using FLOOR_CROSSWALK.'
AS
$$
DECLARE
    v_merged NUMBER DEFAULT 0;
BEGIN
    MERGE INTO WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS tgt
    USING (
        SELECT
            cw.CANONICAL_FLOOR_ID                                     AS FLOOR_ID,
            cw.CANONICAL_BUILDING_ID                                  AS BUILDING_ID,
            sc.SPACE_RECORD_ID,
            sc.TOTAL_DESKS,
            COALESCE(sc.BOOKABLE_DESKS, 0)                            AS BOOKABLE_DESKS,
            GREATEST(COALESCE(sc.TOTAL_DESKS - sc.BOOKABLE_DESKS, 0), 0) AS CLOSURES,
            sc.EFFECTIVE_DATE                                         AS EFFECTIVE_FROM
        FROM WORKPLACE_DEV.CURATED.DT_SPACE_CAPACITY AS sc
        INNER JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw
            ON UPPER(TRIM(sc.SOURCE_FLOOR_CODE)) = UPPER(TRIM(cw.SOURCE_FLOOR_CODE))
        WHERE sc.IS_CURRENT_RECORD = TRUE
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY cw.CANONICAL_FLOOR_ID
            ORDER BY sc.EFFECTIVE_DATE DESC, sc.INGESTED_AT DESC
        ) = 1
    ) AS src
    ON tgt.FLOOR_ID = src.FLOOR_ID
    WHEN MATCHED THEN UPDATE SET
        tgt.BUILDING_ID     = src.BUILDING_ID,
        tgt.SPACE_RECORD_ID = src.SPACE_RECORD_ID,
        tgt.TOTAL_DESKS     = src.TOTAL_DESKS,
        tgt.BOOKABLE_DESKS  = src.BOOKABLE_DESKS,
        tgt.CLOSURES        = src.CLOSURES,
        tgt.EFFECTIVE_FROM  = src.EFFECTIVE_FROM,
        tgt.IS_CURRENT      = TRUE,
        tgt.UPDATED_AT      = CURRENT_TIMESTAMP()
    WHEN NOT MATCHED THEN INSERT (
        FLOOR_ID, BUILDING_ID, SPACE_RECORD_ID, TOTAL_DESKS, BOOKABLE_DESKS,
        CLOSURES, CLOSURE_REASON, IS_FLOOR_CLOSED, OPERATING_HOURS_PER_DAY, EFFECTIVE_FROM
    ) VALUES (
        src.FLOOR_ID, src.BUILDING_ID, src.SPACE_RECORD_ID, src.TOTAL_DESKS, src.BOOKABLE_DESKS,
        src.CLOSURES, 'Synced from CURATED.DT_SPACE_CAPACITY', FALSE, 10.00, src.EFFECTIVE_FROM
    );

    v_merged := SQLROWCOUNT;
    RETURN 'SP_SYNC_SPACE_MASTER_FROM_CURATED completed. Rows merged: ' || v_merged;
END;
$$;

-- Run initial sync against CURATED.DT_SPACE_CAPACITY if populated
CALL WORKPLACE_DEV.REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED();

-- ----------------------------------------------------------------------------
-- 6. Seed LEASE_METADATA (Canonical Lease-to-Floor & Landlord Mapping)
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.LEASE_METADATA AS tgt
USING (
    SELECT * FROM VALUES
        ('LEASE-5001', 'BLDG-MEL-A', 'FLR-MEL-A-07', 'Collins Street Holdings Pty Ltd', 'COMMERCIAL_OFFICE'),
        ('LEASE-5002', 'BLDG-MEL-A', 'FLR-MEL-A-08', 'Collins Street Holdings Pty Ltd', 'COMMERCIAL_OFFICE'),
        ('LEASE-5003', 'BLDG-MEL-C', 'FLR-MEL-C-03', 'Bourke Commercial Trust',       'COMMERCIAL_OFFICE'),
        ('LEASE-5004', 'BLDG-MEL-D', 'FLR-MEL-D-02', 'Docklands Property Group',        'COMMERCIAL_OFFICE')
    AS src (LEASE_NUMBER, CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID, LANDLORD, LEASE_TYPE)
) AS src
ON tgt.LEASE_NUMBER = src.LEASE_NUMBER
WHEN MATCHED THEN UPDATE SET
    tgt.CANONICAL_BUILDING_ID = src.CANONICAL_BUILDING_ID,
    tgt.CANONICAL_FLOOR_ID    = src.CANONICAL_FLOOR_ID,
    tgt.LANDLORD              = src.LANDLORD,
    tgt.LEASE_TYPE            = src.LEASE_TYPE,
    tgt.IS_ACTIVE             = TRUE,
    tgt.UPDATED_AT            = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    LEASE_NUMBER, CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID, LANDLORD, LEASE_TYPE
) VALUES (
    src.LEASE_NUMBER, src.CANONICAL_BUILDING_ID, src.CANONICAL_FLOOR_ID, src.LANDLORD, src.LEASE_TYPE
);

-- ----------------------------------------------------------------------------
-- 7. Seed Approved METRIC_DEFINITIONS (Version 1.0.0)
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS AS tgt
USING (
    SELECT * FROM VALUES
        (
            'MET_UTILISATION_PCT',
            'UTILISATION_PCT',
            'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'v1.0.0',
            'ROUND(100.0 * SUM(OCCUPIED_DESK_HOURS) / NULLIF(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 0), 2)',
            'Floor x Hour UTC (EVENT_HOUR_UTC, FLOOR_ID), rollable to Day / Month / Building',
            'EFFECTIVE_AVAILABLE_DESK_HOURS uses REFERENCE.SPACE_MASTER.BOOKABLE_DESKS (fallback to observed/curated floor desk count when reference missing) for each active floor-hour.',
            'If IS_FLOOR_CLOSED = TRUE, EFFECTIVE_AVAILABLE_DESK_HOURS = 0 (excluded from denominator via NULLIF). Non-bookable / closed desks (CLOSURES = TOTAL_DESKS - BOOKABLE_DESKS) are excluded from the bookable denominator.',
            'Storage grain in UTC (EVENT_HOUR_UTC, EVENT_DATE_UTC, EVENT_MONTH_UTC) with building local calendar attributes (EVENT_DATE_LOCAL, EVENT_MONTH_LOCAL) converted via BUILDINGS.TIMEZONE_IANA.',
            'utilisation percentage, utilization rate, occupancy rate, desk utilisation'
        ),
        (
            'MET_OCCUPIED_DESK_HOURS',
            'TOTAL_OCCUPIED_DESK_HOURS',
            'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'v1.0.0',
            'ROUND(SUM(OCCUPIED_DESK_HOURS), 4)',
            'Floor x Hour UTC (EVENT_HOUR_UTC, FLOOR_ID)',
            'Numerator of UTILISATION_PCT; summed desk-level occupied ratios across valid sensor and badge events.',
            'Invalid or OUT_OF_SERVICE desk events are excluded upstream by WS3 IS_VALID_EVENT.',
            'UTC timestamps normalized from all 4 source formats by WS3; local dates derived via BUILDINGS.TIMEZONE_IANA.',
            'occupied desk hours, occupied hours, desk usage hours'
        ),
        (
            'MET_AVAILABLE_DESK_HOURS',
            'TOTAL_AVAILABLE_DESK_HOURS',
            'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'v1.0.0',
            'ROUND(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 4)',
            'Floor x Hour UTC (EVENT_HOUR_UTC, FLOOR_ID)',
            'Bookable desk capacity per active hour on non-closed floors.',
            'Closed floors contribute 0 available desk-hours; out-of-service / closed desks are excluded.',
            'UTC active hours with local building date dimensions.',
            'available desk hours, capacity hours, bookable desk hours'
        ),
        (
            'MET_MONTHLY_RENT',
            'TOTAL_MONTHLY_RENT',
            'WORKPLACE_DEV.SEMANTIC.SV_LEASING',
            'v1.0.0',
            'ROUND(SUM(MONTHLY_RENT), 2)',
            'Current deduplicated Lease (LEASE_NUMBER) mapped to canonical FLOOR_ID and BUILDING_ID',
            'Direct sum of current contractual monthly rent in lease currency (AUD).',
            'Not adjusted for desk closures; contractual rent remains payable per lease terms.',
            'Effective dates in calendar DATE (RECORD_UPDATED_ON, COMMENCEMENT_DATE, EXPIRY_DATE).',
            'monthly rent, lease cost per month, rent payable'
        ),
        (
            'MET_ANNUAL_RENT',
            'TOTAL_ANNUAL_RENT',
            'WORKPLACE_DEV.SEMANTIC.SV_LEASING',
            'v1.0.0',
            'ROUND(SUM(ANNUAL_RENT), 2)',
            'Current deduplicated Lease (LEASE_NUMBER)',
            'MONTHLY_RENT * 12 summed across selected leases.',
            'Not adjusted for desk closures.',
            'Calendar DATE.',
            'annual rent, yearly rent, annual lease commitment'
        ),
        (
            'MET_RENT_PER_BOOKABLE_DESK',
            'MONTHLY_RENT_PER_BOOKABLE_DESK',
            'WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE',
            'v1.0.0',
            'ROUND(SUM(LEASES.MONTHLY_RENT) / NULLIF(SUM(SPACE.BOOKABLE_DESKS), 0), 2)',
            'Canonical Floor / Building cross-domain grain',
            'Denominator is canonical BOOKABLE_DESKS from REFERENCE.SPACE_MASTER.',
            'Closed floors (BOOKABLE_DESKS = 0 or IS_FLOOR_CLOSED) return NULL via NULLIF.',
            'Current lease state paired with current floor capacity.',
            'rent per desk, monthly cost per desk, desk unit rent'
        )
    AS src (METRIC_ID, METRIC_NAME, SEMANTIC_VIEW_NAME, SEMANTIC_VERSION, BUSINESS_FORMULA, DATA_GRAIN, DENOMINATOR_RULE, CLOSURE_TREATMENT, TIMEZONE_RULE, SYNONYMS)
) AS src
ON tgt.METRIC_ID = src.METRIC_ID
WHEN MATCHED THEN UPDATE SET
    tgt.METRIC_NAME        = src.METRIC_NAME,
    tgt.SEMANTIC_VIEW_NAME = src.SEMANTIC_VIEW_NAME,
    tgt.SEMANTIC_VERSION   = src.SEMANTIC_VERSION,
    tgt.BUSINESS_FORMULA   = src.BUSINESS_FORMULA,
    tgt.DATA_GRAIN         = src.DATA_GRAIN,
    tgt.DENOMINATOR_RULE   = src.DENOMINATOR_RULE,
    tgt.CLOSURE_TREATMENT  = src.CLOSURE_TREATMENT,
    tgt.TIMEZONE_RULE      = src.TIMEZONE_RULE,
    tgt.SYNONYMS           = src.SYNONYMS,
    tgt.APPROVAL_STATUS    = 'APPROVED',
    tgt.UPDATED_AT         = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    METRIC_ID, METRIC_NAME, SEMANTIC_VIEW_NAME, SEMANTIC_VERSION,
    BUSINESS_FORMULA, DATA_GRAIN, DENOMINATOR_RULE, CLOSURE_TREATMENT,
    TIMEZONE_RULE, SYNONYMS
) VALUES (
    src.METRIC_ID, src.METRIC_NAME, src.SEMANTIC_VIEW_NAME, src.SEMANTIC_VERSION,
    src.BUSINESS_FORMULA, src.DATA_GRAIN, src.DENOMINATOR_RULE, src.CLOSURE_TREATMENT,
    src.TIMEZONE_RULE, src.SYNONYMS
);

-- ----------------------------------------------------------------------------
-- 8. Seed VERIFIED_TEST_QUESTIONS (>= 2 test questions per demo metric)
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS AS tgt
USING (
    SELECT * FROM VALUES
        (
            'VQ_UTIL_01', 'MET_UTILISATION_PCT', 'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'What is the utilisation percentage by building and floor?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT, OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS, OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS) ORDER BY BUILDING_DISPLAY_NAME, FLOOR_NAME;',
            'Returns 1 row per canonical building/floor with UTILISATION_PCT = ROUND(100 * occupied / available, 2).',
            TRUE
        ),
        (
            'VQ_UTIL_02', 'MET_UTILISATION_PCT', 'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'Which floors at 121 Collins Street were below 50% utilisation?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT) WHERE STREET_ADDRESS = ''121 Collins Street'' AND UTILISATION_PCT < 50.0;',
            'Resolves 121 Collins Street -> BLDG-MEL-A (Tower A) and returns floors with UTILISATION_PCT < 50%.',
            TRUE
        ),
        (
            'VQ_OCC_HRS_01', 'MET_OCCUPIED_DESK_HOURS', 'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'How many occupied desk-hours were recorded per floor by date?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS OCCUPANCY.EVENT_DATE_UTC, BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME METRICS OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS) ORDER BY EVENT_DATE_UTC DESC, FLOOR_NAME;',
            'Aggregates occupied desk-hours at date x floor grain excluding invalid/OUT_OF_SERVICE events.',
            FALSE
        ),
        (
            'VQ_OCC_HRS_02', 'MET_OCCUPIED_DESK_HOURS', 'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'Compare total occupied desk-hours across Tower A and Building C.',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_NAME METRICS OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS) ORDER BY TOTAL_OCCUPIED_DESK_HOURS DESC;',
            'Groups canonical occupied desk-hours cleanly by BUILDING_NAME.',
            FALSE
        ),
        (
            'VQ_AVAIL_HRS_01', 'MET_AVAILABLE_DESK_HOURS', 'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'What are the total available desk-hours and current bookable desks per floor?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME METRICS OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS, SPACE.CURRENT_BOOKABLE_DESKS, SPACE.CURRENT_CLOSED_DESKS) ORDER BY BUILDING_NAME, FLOOR_NAME;',
            'Uses REFERENCE.SPACE_MASTER bookable desks as denominator basis and exposes closures.',
            FALSE
        ),
        (
            'VQ_AVAIL_HRS_02', 'MET_AVAILABLE_DESK_HOURS', 'WORKPLACE_DEV.SEMANTIC.SV_UTILISATION',
            'How many desk closures are recorded per building?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_NAME METRICS SPACE.CURRENT_TOTAL_DESKS, SPACE.CURRENT_BOOKABLE_DESKS, SPACE.CURRENT_CLOSED_DESKS);',
            'Reports TOTAL_DESKS, BOOKABLE_DESKS, and CLOSURES from canonical SPACE_MASTER.',
            FALSE
        ),
        (
            'VQ_RENT_M_01', 'MET_MONTHLY_RENT', 'WORKPLACE_DEV.SEMANTIC.SV_LEASING',
            'Show the monthly rent and active lease stage for each floor at 121 Collins Street.',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME, LEASES.LEASE_NUMBER, LEASES.STAGE_NAME, LEASES.CURRENCY_CODE METRICS LEASES.TOTAL_MONTHLY_RENT) WHERE STREET_ADDRESS = ''121 Collins Street'' ORDER BY FLOOR_NAME;',
            'Returns LEASE-5001 (Level 7, AUD 19,200, RENEWAL_DISCUSSION) and LEASE-5002 (Level 8, AUD 14,200, IN_REVIEW).',
            TRUE
        ),
        (
            'VQ_RENT_M_02', 'MET_MONTHLY_RENT', 'WORKPLACE_DEV.SEMANTIC.SV_LEASING',
            'What is the total monthly rent across all active leases?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS LEASES.STAGE_NAME, LEASES.CURRENCY_CODE METRICS LEASES.TOTAL_MONTHLY_RENT, LEASES.LEASE_COUNT) WHERE STAGE_NAME = ''ACTIVE'';',
            'Sums MONTHLY_RENT for leases with STAGE_NAME = ACTIVE.',
            FALSE
        ),
        (
            'VQ_RENT_A_01', 'MET_ANNUAL_RENT', 'WORKPLACE_DEV.SEMANTIC.SV_LEASING',
            'What is the total annual rent commitment by building and landlord?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS BUILDINGS.BUILDING_NAME, LEASES.LANDLORD, LEASES.CURRENCY_CODE METRICS LEASES.TOTAL_ANNUAL_RENT, LEASES.LEASE_COUNT) ORDER BY TOTAL_ANNUAL_RENT DESC;',
            'Aggregates ANNUAL_RENT (MONTHLY_RENT * 12) by building and landlord.',
            FALSE
        ),
        (
            'VQ_RENT_A_02', 'MET_ANNUAL_RENT', 'WORKPLACE_DEV.SEMANTIC.SV_LEASING',
            'Show all lease rent history versions for LEASE-5001.',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS LEASES.LEASE_NUMBER, RENT_HISTORY.VALID_FROM, RENT_HISTORY.VALID_TO, RENT_HISTORY.IS_CURRENT METRICS RENT_HISTORY.HISTORICAL_MONTHLY_RENT) WHERE LEASE_NUMBER = ''LEASE-5001'' ORDER BY VALID_FROM;',
            'Shows SCD2 rent transition for LEASE-5001 (AUD 18,500 -> AUD 19,200).',
            FALSE
        ),
        (
            'VQ_CROSS_01', 'MET_RENT_PER_BOOKABLE_DESK', 'WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE',
            'Which floors at 121 Collins Street were below 50% utilisation last month? Show their monthly rent and lease count.',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT, LEASES.TOTAL_MONTHLY_RENT, LEASES.ACTIVE_LEASE_COUNT, SPACE.CURRENT_BOOKABLE_DESKS) WHERE STREET_ADDRESS = ''121 Collins Street'' AND UTILISATION_PCT < 50.0;',
            'Combines canonical occupancy utilisation and canonical monthly rent per floor at 121 Collins Street without fan-out.',
            TRUE
        ),
        (
            'VQ_CROSS_02', 'MET_RENT_PER_BOOKABLE_DESK', 'WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE',
            'What is the monthly rent per bookable desk across each building and floor?',
            'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE DIMENSIONS BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME METRICS LEASES.TOTAL_MONTHLY_RENT, SPACE.CURRENT_BOOKABLE_DESKS, OCCUPANCY.UTILISATION_PCT) ORDER BY BUILDING_NAME, FLOOR_NAME;',
            'Exposes monthly rent alongside canonical bookable desks and utilisation per floor.',
            FALSE
        )
    AS src (TEST_QUESTION_ID, METRIC_ID, SEMANTIC_VIEW_NAME, QUESTION_TEXT, VERIFIED_SQL, EXPECTED_ANSWER_RULE, IS_ONBOARDING_QUESTION)
) AS src
ON tgt.TEST_QUESTION_ID = src.TEST_QUESTION_ID
WHEN MATCHED THEN UPDATE SET
    tgt.METRIC_ID              = src.METRIC_ID,
    tgt.SEMANTIC_VIEW_NAME     = src.SEMANTIC_VIEW_NAME,
    tgt.QUESTION_TEXT          = src.QUESTION_TEXT,
    tgt.VERIFIED_SQL           = src.VERIFIED_SQL,
    tgt.EXPECTED_ANSWER_RULE   = src.EXPECTED_ANSWER_RULE,
    tgt.IS_ONBOARDING_QUESTION = src.IS_ONBOARDING_QUESTION,
    tgt.UPDATED_AT             = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    TEST_QUESTION_ID, METRIC_ID, SEMANTIC_VIEW_NAME, QUESTION_TEXT,
    VERIFIED_SQL, EXPECTED_ANSWER_RULE, IS_ONBOARDING_QUESTION
) VALUES (
    src.TEST_QUESTION_ID, src.METRIC_ID, src.SEMANTIC_VIEW_NAME, src.QUESTION_TEXT,
    src.VERIFIED_SQL, src.EXPECTED_ANSWER_RULE, src.IS_ONBOARDING_QUESTION
);

-- ----------------------------------------------------------------------------
-- 9. Crosswalk QA Audit View: Unmapped Source Identifiers
--    Detects any new building/floor codes from WS3 that have not yet been mapped
--    in REFERENCE.FLOOR_CROSSWALK or REFERENCE.NAME_CROSSWALK.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS
  COMMENT = 'WS2 QA View: Surfaces unreconciled WS3 location codes missing from FLOOR_CROSSWALK.'
AS
SELECT
    s.SOURCE_SYSTEM,
    s.SOURCE_FLOOR_CODE,
    s.SOURCE_BUILDING_NAME,
    s.SOURCE_FLOOR_NAME,
    cw.CANONICAL_BUILDING_ID,
    cw.CANONICAL_FLOOR_ID,
    IFF(cw.SOURCE_FLOOR_CODE IS NULL, 'UNMAPPED', 'MAPPED') AS MAPPING_STATUS
FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS AS s
LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw
    ON UPPER(TRIM(s.SOURCE_FLOOR_CODE)) = UPPER(TRIM(cw.SOURCE_FLOOR_CODE))
   AND cw.IS_ACTIVE = TRUE;

-- Inspect canonical seed results & check for zero unmapped codes
SELECT * FROM WORKPLACE_DEV.REFERENCE.BUILDINGS ORDER BY BUILDING_ID;
SELECT * FROM WORKPLACE_DEV.REFERENCE.FLOORS ORDER BY FLOOR_ID;
SELECT * FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER ORDER BY FLOOR_ID;
SELECT * FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS ORDER BY MAPPING_STATUS DESC, SOURCE_SYSTEM;
