-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 90_test_and_verify_ws2.sql
-- Purpose: Automated verification & completion test suite for WS2:
--   1. Verify REFERENCE tables & SEMANTIC views/semantic views exist under ROLE_WS2_SEMANTICS
--   2. Verify zero unmapped WS3 source location identifiers
--   3. Verify WS2 Completion Test (Section 2): every approved metric has a
--      version and >= 2 verified test questions
--   4. Execute live SEMANTIC_VIEW() queries across SV_UTILISATION, SV_LEASING,
--      and SV_WORKPLACE (including Section 6 "121 Collins Street" scenario)
--   5. Verify dynamic extensibility (adding a new building without code changes)
--   6. Verify Persona read access on Semantic Views
--
-- Required Role: ROLE_WS2_SEMANTICS (plus optional Persona switch check at end)
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- ----------------------------------------------------------------------------
-- Test 1: Inventory of WS2 Objects
-- ----------------------------------------------------------------------------
SHOW TABLES         IN SCHEMA WORKPLACE_DEV.REFERENCE;
SHOW VIEWS          IN SCHEMA WORKPLACE_DEV.REFERENCE;
SHOW PROCEDURES     IN SCHEMA WORKPLACE_DEV.REFERENCE;
SHOW VIEWS          IN SCHEMA WORKPLACE_DEV.SEMANTIC;
SHOW SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;

-- ----------------------------------------------------------------------------
-- Test 2: Crosswalk Completeness Check (WS3 -> WS2)
--         Expect 0 rows with MAPPING_STATUS = 'UNMAPPED'.
-- ----------------------------------------------------------------------------
SELECT
    MAPPING_STATUS,
    COUNT(*) AS identifier_count
FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS
GROUP BY MAPPING_STATUS;

SELECT *
FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS
WHERE MAPPING_STATUS = 'UNMAPPED';

-- ----------------------------------------------------------------------------
-- Test 3: WS2 Completion Test Gate (Plan Section 2)
--         Every approved metric must have a version and >= 2 test questions.
-- ----------------------------------------------------------------------------
SELECT
    m.METRIC_ID,
    m.METRIC_NAME,
    m.SEMANTIC_VIEW_NAME,
    m.SEMANTIC_VERSION,
    m.APPROVAL_STATUS,
    COUNT(q.TEST_QUESTION_ID) AS verified_question_count,
    IFF(
        m.APPROVAL_STATUS = 'APPROVED'
        AND m.SEMANTIC_VERSION IS NOT NULL
        AND COUNT(q.TEST_QUESTION_ID) >= 2,
        'PASS',
        'FAIL'
    ) AS completion_gate_status
FROM WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS AS m
LEFT JOIN WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS AS q
    ON m.METRIC_ID = q.METRIC_ID
GROUP BY
    m.METRIC_ID, m.METRIC_NAME, m.SEMANTIC_VIEW_NAME,
    m.SEMANTIC_VERSION, m.APPROVAL_STATUS
ORDER BY m.SEMANTIC_VIEW_NAME, m.METRIC_ID;

-- ----------------------------------------------------------------------------
-- Test 4: Live SEMANTIC_VIEW() Query Tests (M1 & M3)
-- ----------------------------------------------------------------------------
-- 4a. SV_UTILISATION: Floor utilisation percentage across all canonical buildings
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, FLOORS.FLOOR_NAME
    METRICS OCCUPANCY.UTILISATION_PCT, OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS, OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS
)
ORDER BY BUILDING_DISPLAY_NAME, FLOOR_NAME;

-- 4b. SV_UTILISATION: "121 Collins Street" floors below 50% utilisation
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME
    METRICS OCCUPANCY.UTILISATION_PCT, SPACE.CURRENT_BOOKABLE_DESKS, SPACE.CURRENT_CLOSED_DESKS
)
WHERE STREET_ADDRESS = '121 Collins Street'
  AND UTILISATION_PCT < 50.0
ORDER BY UTILISATION_PCT ASC;

-- 4c. SV_LEASING: Monthly & annual rent by floor and stage
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, FLOORS.FLOOR_NAME, LEASES.LEASE_NUMBER, LEASES.STAGE_NAME, LEASES.LANDLORD, LEASES.CURRENCY_CODE
    METRICS LEASES.TOTAL_MONTHLY_RENT, LEASES.TOTAL_ANNUAL_RENT
)
ORDER BY BUILDING_DISPLAY_NAME, FLOOR_NAME;

-- 4d. SV_WORKPLACE: Cross-domain Section 6 scenario (utilisation + monthly rent)
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME
    METRICS OCCUPANCY.UTILISATION_PCT, SPACE.CURRENT_BOOKABLE_DESKS, LEASES.TOTAL_MONTHLY_RENT, LEASES.LEASE_COUNT
)
WHERE STREET_ADDRESS = '121 Collins Street'
ORDER BY FLOOR_NAME;

-- 4e. Governed Monthly SQL Summary View check
SELECT *
FROM WORKPLACE_DEV.SEMANTIC.V_WORKPLACE_FLOOR_MONTHLY
ORDER BY EVENT_MONTH_UTC DESC, BUILDING_NAME, FLOOR_NAME;

-- ----------------------------------------------------------------------------
-- Test 5: Dynamic Extensibility Check (Plan Section 5 M4 & Section 11)
--         Proves a new synthetic building can be added in REFERENCE and queried
--         via SV_* with ZERO SQL/DDL code changes, then cleans up test row.
-- ----------------------------------------------------------------------------
INSERT INTO WORKPLACE_DEV.REFERENCE.BUILDINGS (
    BUILDING_ID, BUILDING_CODE, BUILDING_NAME, BUILDING_DISPLAY_NAME,
    STREET_ADDRESS, CITY, COUNTRY, REGION, TIMEZONE_IANA, IS_ACTIVE
)
VALUES (
    'BLDG-SYD-TEST', 'SYD_TEST', 'Sydney Test Tower', '200 George Street (Test)',
    '200 George Street', 'Sydney', 'Australia', 'APAC', 'Australia/Sydney', TRUE
);

INSERT INTO WORKPLACE_DEV.REFERENCE.FLOORS (
    FLOOR_ID, BUILDING_ID, FLOOR_CODE, FLOOR_NAME, FLOOR_NUMBER, IS_ACTIVE
)
VALUES (
    'FLR-SYD-TEST-01', 'BLDG-SYD-TEST', 'L1', 'Level 1', 1, TRUE
);

INSERT INTO WORKPLACE_DEV.REFERENCE.SPACE_MASTER (
    FLOOR_ID, BUILDING_ID, SPACE_RECORD_ID, TOTAL_DESKS, BOOKABLE_DESKS,
    CLOSURES, CLOSURE_REASON, IS_FLOOR_CLOSED, OPERATING_HOURS_PER_DAY, EFFECTIVE_FROM
)
VALUES (
    'FLR-SYD-TEST-01', 'BLDG-SYD-TEST', 'SPACE-TEST-01', 20, 18,
    2, 'Test extensibility check', FALSE, 10.00, CURRENT_DATE()
);

SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS BUILDINGS.BUILDING_ID, BUILDINGS.BUILDING_DISPLAY_NAME, FLOORS.FLOOR_NAME
    METRICS SPACE.CURRENT_TOTAL_DESKS, SPACE.CURRENT_BOOKABLE_DESKS, SPACE.CURRENT_CLOSED_DESKS
)
WHERE BUILDING_ID = 'BLDG-SYD-TEST';

-- Clean up temporary test building rows
DELETE FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER WHERE FLOOR_ID = 'FLR-SYD-TEST-01';
DELETE FROM WORKPLACE_DEV.REFERENCE.FLOORS       WHERE FLOOR_ID = 'FLR-SYD-TEST-01';
DELETE FROM WORKPLACE_DEV.REFERENCE.BUILDINGS    WHERE BUILDING_ID = 'BLDG-SYD-TEST';

-- ----------------------------------------------------------------------------
-- Test 6: Persona Access Verification (Requires user mapped in WS1 04b)
--         If your user only holds ROLE_WS2_SEMANTICS without persona grants,
--         skip this block or run as a mapped demo user / ROLE_WS1_PLATFORM_ADMIN.
-- ----------------------------------------------------------------------------
/*
USE ROLE ROLE_PERSONA_LEADERSHIP_APAC;
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME
    METRICS OCCUPANCY.UTILISATION_PCT
);

USE ROLE ROLE_PERSONA_FINANCE;
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS BUILDINGS.BUILDING_NAME, LEASES.CURRENCY_CODE
    METRICS LEASES.TOTAL_MONTHLY_RENT, LEASES.TOTAL_ANNUAL_RENT
);

USE ROLE ROLE_WS2_SEMANTICS;
*/
