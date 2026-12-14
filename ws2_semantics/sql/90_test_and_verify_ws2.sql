-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 90_test_and_verify_ws2.sql
-- Purpose: Verify canonical reference tables, 0 unmapped source identifiers,
--          all 3 Semantic Views, and 2 verified SQL queries per Semantic View.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- ----------------------------------------------------------------------------
-- 1. Reference & Crosswalk Integrity Checks
-- ----------------------------------------------------------------------------
SELECT
    'TEST_1_UNMAPPED_SOURCE_CODES_ZERO' AS test_case,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES) AS unmapped_count,
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES) = 0 THEN 'PASS' ELSE 'FAIL' END AS status

UNION ALL
SELECT
    'TEST_2_CANONICAL_BUILDINGS_COUNT',
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.BUILDINGS),
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.BUILDINGS) = 3 THEN 'PASS' ELSE 'FAIL' END

UNION ALL
SELECT
    'TEST_3_CANONICAL_FLOORS_COUNT',
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS),
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS) = 4 THEN 'PASS' ELSE 'FAIL' END

UNION ALL
SELECT
    'TEST_4_SPACE_MASTER_POPULATED',
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER),
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER) = 4 THEN 'PASS' ELSE 'FAIL' END;

-- ----------------------------------------------------------------------------
-- 2. Verified Queries for SV_UTILISATION (2 Test Questions)
-- ----------------------------------------------------------------------------

-- Q1: Overall utilisation % and occupied desk-hours by building and floor
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS
        buildings.building_name,
        floors.floor_name
    METRICS
        occupancy.utilisation_pct,
        occupancy.total_occupied_desk_hours,
        occupancy.total_available_desk_hours,
        occupancy.total_valid_events
)
ORDER BY building_name, floor_name;

-- Q2: Hourly utilisation in Tower A
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS
        buildings.building_name,
        floors.floor_name,
        occupancy.event_hour_utc
    METRICS
        occupancy.utilisation_pct,
        occupancy.total_valid_events
)
WHERE building_name = 'Tower A'
ORDER BY floor_name, event_hour_utc;

-- ----------------------------------------------------------------------------
-- 3. Verified Queries for SV_LEASING (2 Test Questions)
-- ----------------------------------------------------------------------------

-- Q1: Monthly and annual rent by building, floor, lease, and stage
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS
        buildings.building_name,
        floors.floor_name,
        leases.lease_number,
        leases.stage_name,
        leases.currency_code
    METRICS
        leases.total_monthly_rent,
        leases.total_annual_rent
)
ORDER BY building_name, floor_name;

-- Q2: Total monthly rent and lease count for Tower A
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS
        buildings.building_name
    METRICS
        leases.lease_count,
        leases.total_monthly_rent,
        leases.avg_monthly_rent
)
WHERE building_name = 'Tower A';

-- ----------------------------------------------------------------------------
-- 4. Verified Queries for SV_WORKPLACE (2 Test Questions)
-- ----------------------------------------------------------------------------

-- Q1: Floors below 80% utilisation with monthly rent and lease info
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS
        buildings.building_name,
        floors.floor_name,
        workplace.lease_number,
        workplace.stage_name
    METRICS
        workplace.utilisation_pct,
        workplace.total_monthly_rent
)
WHERE utilisation_pct < 80
ORDER BY building_name, floor_name;

-- Q2: Bookable desks, monthly rent, and rent per bookable desk by building
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS
        buildings.building_name
    METRICS
        workplace.total_bookable_desks,
        workplace.total_monthly_rent,
        workplace.rent_per_bookable_desk
)
ORDER BY building_name;
