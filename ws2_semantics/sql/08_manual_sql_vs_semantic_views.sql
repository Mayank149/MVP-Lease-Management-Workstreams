-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 08_manual_sql_vs_semantic_views.sql
-- Purpose:
--   1. Worked math demonstration for Checklist Step 7 (38.2% & 44.5% example).
--   2. Hand-written SQL vs Semantic View side-by-side parity comparisons
--      (SV_UTILISATION, SV_LEASING, SV_WORKPLACE -> 0 diff rows).
--   3. 10 Verified Queries (VQ_01..VQ_10) + Name Lookup check (Checklist Step 8).
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

-- ============================================================================
-- PART 1: Worked Question Math (38.2% & 44.5% — Integration Plan Section 6)
-- ============================================================================
-- Formula: Utilisation % = 100 * SUM(occupied_desk_hours) / SUM(available_desk_hours)
-- Worked example over 20 working days x 8 operating hours/day:
--   Level 7: 42 bookable desks * 8 hrs * 20 days = 6,720 available desk-hours
--            2,567.04 occupied desk-hours -> 100 * 2567.04 / 6720 = 38.20%
--   Level 9: 32 bookable desks * 8 hrs * 20 days = 5,120 available desk-hours
--            2,278.40 occupied desk-hours -> 100 * 2278.40 / 5120 = 44.50%
WITH worked_example AS (
    SELECT '121 Collins Street' AS building, 'Level 7' AS floor, 42 AS bookable_desks, 2567.04 AS occupied_desk_hours, (42 * 8 * 20) AS available_desk_hours, 61667.00 AS monthly_rent UNION ALL
    SELECT '121 Collins Street' AS building, 'Level 9' AS floor, 32 AS bookable_desks, 2278.40 AS occupied_desk_hours, (32 * 8 * 20) AS available_desk_hours, 63333.00 AS monthly_rent
)
SELECT
    building,
    floor,
    occupied_desk_hours,
    available_desk_hours,
    ROUND(100.0 * occupied_desk_hours / NULLIF(available_desk_hours, 0), 2) AS calculated_utilisation_pct,
    monthly_rent
FROM worked_example
ORDER BY floor;

-- ============================================================================
-- PART 2: Hand-Written SQL vs Semantic View Comparisons (Live Sample Data)
-- ============================================================================

-- 2A. SV_UTILISATION vs Hand-Written SQL
WITH manual_sql AS (
    SELECT
        b.BUILDING_NAME,
        f.FLOOR_NAME,
        ROUND(
            100.0 * SUM(oh.OCCUPIED_DESK_HOURS) /
            NULLIF(SUM(GREATEST(oh.AVAILABLE_DESK_HOURS - COALESCE(sm.CLOSURES, 0), 0)), 0),
            2
        ) AS UTILISATION_PCT,
        ROUND(SUM(oh.OCCUPIED_DESK_HOURS), 4)                                   AS TOTAL_OCCUPIED_DESK_HOURS,
        ROUND(SUM(GREATEST(oh.AVAILABLE_DESK_HOURS - COALESCE(sm.CLOSURES, 0), 0)), 4) AS TOTAL_AVAILABLE_DESK_HOURS,
        SUM(oh.VALID_EVENTS)                                                    AS TOTAL_VALID_EVENTS
    FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY AS oh
    INNER JOIN (
        SELECT DISTINCT SOURCE_CODE, FLOOR_ID, BUILDING_ID
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
        WHERE SOURCE_SYSTEM IN ('DESK_INVENTORY', 'SENSOR_READING') AND IS_ACTIVE = TRUE
    ) AS cw ON UPPER(TRIM(oh.ENRICHED_FLOOR_REF)) = UPPER(TRIM(cw.SOURCE_CODE))
    INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f ON cw.FLOOR_ID = f.FLOOR_ID
    INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b ON f.BUILDING_ID = b.BUILDING_ID
    LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm ON f.FLOOR_ID = sm.FLOOR_ID
    GROUP BY b.BUILDING_NAME, f.FLOOR_NAME
),
semantic_view_sql AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS occupancy.utilisation_pct, occupancy.total_occupied_desk_hours, occupancy.total_available_desk_hours, occupancy.total_valid_events
    )
),
diff AS (
    (SELECT * FROM manual_sql EXCEPT SELECT * FROM semantic_view_sql)
    UNION ALL
    (SELECT * FROM semantic_view_sql EXCEPT SELECT * FROM manual_sql)
)
SELECT 'PARITY_1_SV_UTILISATION_VS_MANUAL_SQL' AS comparison, COUNT(*) AS diff_rows, IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff;

-- 2B. SV_LEASING vs Hand-Written SQL
WITH manual_sql AS (
    SELECT
        b.BUILDING_NAME,
        f.FLOOR_NAME,
        l.LEASE_NUMBER,
        COUNT(l.LEASE_NUMBER)            AS LEASE_COUNT,
        ROUND(SUM(l.MONTHLY_RENT), 2)    AS TOTAL_MONTHLY_RENT,
        ROUND(SUM(l.ANNUAL_RENT), 2)     AS TOTAL_ANNUAL_RENT
    FROM WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT AS l
    INNER JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
        ON cw.SOURCE_SYSTEM = 'LEASE_RECORDS'
       AND UPPER(TRIM(l.PROPERTY_CODE)) = UPPER(TRIM(cw.SOURCE_CODE))
       AND cw.IS_ACTIVE = TRUE
    INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f ON cw.FLOOR_ID = f.FLOOR_ID
    INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b ON f.BUILDING_ID = b.BUILDING_ID
    GROUP BY b.BUILDING_NAME, f.FLOOR_NAME, l.LEASE_NUMBER
),
semantic_view_sql AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_LEASING
        DIMENSIONS buildings.building_name, floors.floor_name, leases.lease_number
        METRICS leases.lease_count, leases.total_monthly_rent, leases.total_annual_rent
    )
),
diff AS (
    (SELECT * FROM manual_sql EXCEPT SELECT * FROM semantic_view_sql)
    UNION ALL
    (SELECT * FROM semantic_view_sql EXCEPT SELECT * FROM manual_sql)
)
SELECT 'PARITY_2_SV_LEASING_VS_MANUAL_SQL' AS comparison, COUNT(*) AS diff_rows, IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff;

-- 2C. SV_WORKPLACE vs Hand-Written SQL
WITH occ_by_floor AS (
    SELECT
        cw.FLOOR_ID,
        SUM(od.OCCUPIED_DESK_HOURS)  AS OCCUPIED_DESK_HOURS,
        SUM(od.AVAILABLE_DESK_HOURS) AS AVAILABLE_DESK_HOURS
    FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_DAILY AS od
    INNER JOIN (
        SELECT DISTINCT SOURCE_CODE, FLOOR_ID
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
        WHERE SOURCE_SYSTEM IN ('DESK_INVENTORY', 'SENSOR_READING') AND IS_ACTIVE = TRUE
    ) AS cw ON UPPER(TRIM(od.ENRICHED_FLOOR_REF)) = UPPER(TRIM(cw.SOURCE_CODE))
    GROUP BY cw.FLOOR_ID
),
lease_by_floor AS (
    SELECT
        cw.FLOOR_ID,
        l.MONTHLY_RENT
    FROM WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT AS l
    INNER JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
        ON cw.SOURCE_SYSTEM = 'LEASE_RECORDS'
       AND UPPER(TRIM(l.PROPERTY_CODE)) = UPPER(TRIM(cw.SOURCE_CODE))
       AND cw.IS_ACTIVE = TRUE
    QUALIFY ROW_NUMBER() OVER (PARTITION BY cw.FLOOR_ID ORDER BY l.RECORD_UPDATED_ON DESC NULLS LAST) = 1
),
manual_sql AS (
    SELECT
        b.BUILDING_NAME,
        ROUND(100.0 * SUM(COALESCE(o.OCCUPIED_DESK_HOURS, 0)) / NULLIF(SUM(COALESCE(o.AVAILABLE_DESK_HOURS, 0)), 0), 2) AS UTILISATION_PCT,
        SUM(COALESCE(sm.BOOKABLE_DESKS, 0)) AS TOTAL_BOOKABLE_DESKS,
        ROUND(SUM(l.MONTHLY_RENT), 2)       AS TOTAL_MONTHLY_RENT,
        ROUND(SUM(l.MONTHLY_RENT) / NULLIF(SUM(COALESCE(sm.BOOKABLE_DESKS, 0)), 0), 2) AS RENT_PER_BOOKABLE_DESK
    FROM WORKPLACE_DEV.REFERENCE.FLOORS AS f
    INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b ON f.BUILDING_ID = b.BUILDING_ID
    LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm ON f.FLOOR_ID = sm.FLOOR_ID
    LEFT JOIN occ_by_floor AS o ON f.FLOOR_ID = o.FLOOR_ID
    LEFT JOIN lease_by_floor AS l ON f.FLOOR_ID = l.FLOOR_ID
    GROUP BY b.BUILDING_NAME
),
semantic_view_sql AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
        DIMENSIONS buildings.building_name
        METRICS workplace.utilisation_pct, workplace.total_bookable_desks, workplace.total_monthly_rent, workplace.rent_per_bookable_desk
    )
),
diff AS (
    (SELECT * FROM manual_sql EXCEPT SELECT * FROM semantic_view_sql)
    UNION ALL
    (SELECT * FROM semantic_view_sql EXCEPT SELECT * FROM manual_sql)
)
SELECT 'PARITY_3_SV_WORKPLACE_VS_MANUAL_SQL' AS comparison, COUNT(*) AS diff_rows, IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff;

-- ============================================================================
-- PART 3: 10 Verified Queries + Name Lookup (Checklist Step 8)
-- ============================================================================

-- VQ-01: Overall utilisation % and desk-hours by building & floor
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS buildings.building_name, floors.floor_name
    METRICS occupancy.utilisation_pct, occupancy.total_occupied_desk_hours, occupancy.total_available_desk_hours
) ORDER BY building_name, floor_name;

-- VQ-02: Hourly utilisation breakdown for Tower A
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS buildings.building_name, floors.floor_name, occupancy.event_hour_utc
    METRICS occupancy.utilisation_pct, occupancy.total_valid_events
) WHERE building_name = 'Tower A' ORDER BY floor_name, event_hour_utc;

-- VQ-03: Bookable desk capacity by building & region
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS buildings.region, buildings.building_name
    METRICS space_master.total_bookable_desks
) ORDER BY building_name;

-- VQ-04: Daily occupancy event count & utilisation by date
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS occupancy.event_date_utc, buildings.building_name, floors.floor_name
    METRICS occupancy.utilisation_pct, occupancy.total_valid_events
) ORDER BY event_date_utc DESC, building_name, floor_name;

-- VQ-05: Current monthly and annual rent by building, floor, and lease stage
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS buildings.building_name, floors.floor_name, leases.lease_number, leases.stage_name, leases.currency_code
    METRICS leases.total_monthly_rent, leases.total_annual_rent
) ORDER BY building_name, floor_name;

-- VQ-06: Total monthly rent and average rent for Tower A
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS buildings.building_name
    METRICS leases.lease_count, leases.total_monthly_rent, leases.avg_monthly_rent
) WHERE building_name = 'Tower A';

-- VQ-07: Active leases only (STAGE_NAME = 'ACTIVE')
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS buildings.building_name, leases.lease_number, leases.stage_name
    METRICS leases.total_monthly_rent, leases.total_annual_rent
) WHERE stage_name = 'ACTIVE' ORDER BY total_monthly_rent DESC;

-- VQ-08: Lease SCD2 rent history transitions
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS leases.lease_number, rent_history.valid_from, rent_history.valid_to, rent_history.is_current
    METRICS leases.total_monthly_rent
) ORDER BY lease_number, valid_from;

-- VQ-09: Cross-domain floors below 80% utilisation with monthly rent & lease stage
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS buildings.building_name, floors.floor_name, workplace.lease_number, workplace.stage_name
    METRICS workplace.utilisation_pct, workplace.total_monthly_rent
) WHERE utilisation_pct < 80 ORDER BY building_name, floor_name;

-- VQ-10: Cross-domain monthly rent per bookable desk by building
SELECT * FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS buildings.building_name
    METRICS workplace.total_bookable_desks, workplace.total_monthly_rent, workplace.rent_per_bookable_desk
) ORDER BY building_name;

-- Name Lookup verification (V_NAME_LOOKUP + CALENDAR_MONTHS)
SELECT * FROM WORKPLACE_DEV.REFERENCE.V_NAME_LOOKUP ORDER BY SOURCE_SYSTEM, SOURCE_CODE;
SELECT COUNT(*) AS calendar_months_loaded FROM WORKPLACE_DEV.REFERENCE.CALENDAR_MONTHS;
