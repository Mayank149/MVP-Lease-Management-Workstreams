-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 06_semantic_view_workplace.sql
-- Purpose: Create WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE (M3 · Cross-Domain Intelligence)
--          Unifies workplace occupancy/utilisation, space capacity/closures,
--          and lease rent/status around conformed canonical BUILDINGS & FLOORS.
--          Directly powers the Section 6 End-to-End Demo Scenario:
--            "Which floors at 121 Collins Street were below 50% utilisation last
--             month? Show their monthly rent and the relevant lease information."
--
-- Architecture Note:
--   - Uses conformed star topology (OCCUPANCY -> FLOORS <- LEASES, SPACE -> FLOORS)
--     so multi-fact queries grouped by BUILDINGS and FLOORS never fan out or
--     double-count rent or desk-hours.
--
-- Downstream Consumers:
--   - WS4 WorkplaceAnalyst (ws4_agents_search/sql/05_attach_ws2_semantic_views.sql)
--   - WS5 Evaluation & Governance (inherits CURATED Row Access & Masking Policies)
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

CREATE OR REPLACE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
  TABLES (
    BUILDINGS AS WORKPLACE_DEV.REFERENCE.BUILDINGS
      PRIMARY KEY (BUILDING_ID)
      WITH SYNONYMS ('building', 'property', 'site', 'office')
      COMMENT = 'Conformed canonical building dimension.',

    FLOORS AS WORKPLACE_DEV.REFERENCE.FLOORS
      PRIMARY KEY (FLOOR_ID)
      WITH SYNONYMS ('floor', 'level')
      COMMENT = 'Conformed canonical floor dimension linking occupancy, capacity, and leases.',

    SPACE AS WORKPLACE_DEV.REFERENCE.SPACE_MASTER
      PRIMARY KEY (FLOOR_ID)
      WITH SYNONYMS ('space capacity', 'desk inventory')
      COMMENT = 'Canonical current desk capacity and closures per floor.',

    OCCUPANCY AS WORKPLACE_DEV.SEMANTIC.V_UTILISATION_HOURLY
      PRIMARY KEY (EVENT_HOUR_UTC, FLOOR_ID)
      WITH SYNONYMS ('utilisation', 'utilization', 'hourly occupancy')
      COMMENT = 'Canonical hourly occupancy fact view.',

    LEASES AS WORKPLACE_DEV.SEMANTIC.V_LEASES_CANONICAL
      PRIMARY KEY (LEASE_NUMBER)
      WITH SYNONYMS ('leases', 'rent', 'lease contracts')
      COMMENT = 'Canonical current lease fact view.'
  )

  RELATIONSHIPS (
    FLOORS_TO_BUILDINGS AS FLOORS (BUILDING_ID) REFERENCES BUILDINGS,
    SPACE_TO_FLOORS     AS SPACE (FLOOR_ID) REFERENCES FLOORS,
    OCCUPANCY_TO_FLOORS AS OCCUPANCY (FLOOR_ID) REFERENCES FLOORS,
    LEASES_TO_FLOORS    AS LEASES (FLOOR_ID) REFERENCES FLOORS
  )

  FACTS (
    OCCUPANCY.OCCUPIED_DESK_HOURS AS OCCUPIED_DESK_HOURS
      COMMENT = 'Occupied desk-hours per floor-hour.',
    OCCUPANCY.EFFECTIVE_AVAILABLE_DESK_HOURS AS EFFECTIVE_AVAILABLE_DESK_HOURS
      COMMENT = 'Available bookable desk-hours per floor-hour.',
    SPACE.TOTAL_DESKS AS TOTAL_DESKS
      COMMENT = 'Total physical desks on floor.',
    SPACE.BOOKABLE_DESKS AS BOOKABLE_DESKS
      COMMENT = 'Current bookable desks on floor.',
    SPACE.CLOSURES AS CLOSURES
      COMMENT = 'Closed or non-bookable desks on floor.',
    LEASES.MONTHLY_RENT AS MONTHLY_RENT
      COMMENT = 'Current monthly lease rent.',
    LEASES.ANNUAL_RENT AS ANNUAL_RENT
      COMMENT = 'Current annual lease rent.'
  )

  DIMENSIONS (
    BUILDINGS.BUILDING_ID AS BUILDING_ID
      COMMENT = 'Canonical building identifier.',
    BUILDINGS.BUILDING_NAME AS BUILDING_NAME
      WITH SYNONYMS ('building name', 'tower')
      COMMENT = 'Short building name (Tower A, Building C, Tower D).',
    BUILDINGS.BUILDING_DISPLAY_NAME AS BUILDING_DISPLAY_NAME
      WITH SYNONYMS ('building', 'location', 'property')
      COMMENT = 'Display name with address (e.g. 121 Collins Street (Tower A)).',
    BUILDINGS.STREET_ADDRESS AS STREET_ADDRESS
      WITH SYNONYMS ('address', '121 Collins Street')
      COMMENT = 'Street address of building.',
    BUILDINGS.REGION AS REGION
      COMMENT = 'Portfolio region (e.g. APAC).',

    FLOORS.FLOOR_ID AS FLOOR_ID
      COMMENT = 'Canonical floor identifier.',
    FLOORS.FLOOR_CODE AS FLOOR_CODE
      COMMENT = 'Short floor code (L7, L8, L3, L2).',
    FLOORS.FLOOR_NAME AS FLOOR_NAME
      WITH SYNONYMS ('floor', 'level')
      COMMENT = 'Canonical floor label (Level 7, Level 8, Floor 3, Level 2).',
    FLOORS.FLOOR_NUMBER AS FLOOR_NUMBER
      COMMENT = 'Numeric floor level.',

    SPACE.IS_FLOOR_CLOSED AS IS_FLOOR_CLOSED
      COMMENT = 'TRUE if floor is closed.',

    OCCUPANCY.EVENT_HOUR_UTC AS EVENT_HOUR_UTC
      COMMENT = 'UTC hour timestamp.',
    OCCUPANCY.EVENT_DATE_UTC AS EVENT_DATE_UTC
      COMMENT = 'UTC calendar date.',
    OCCUPANCY.EVENT_MONTH_UTC AS EVENT_MONTH_UTC
      COMMENT = 'UTC calendar month start date.',
    OCCUPANCY.EVENT_DATE_LOCAL AS EVENT_DATE_LOCAL
      COMMENT = 'Local calendar date in building timezone.',
    OCCUPANCY.EVENT_MONTH_LOCAL AS EVENT_MONTH_LOCAL
      COMMENT = 'Local calendar month start date in building timezone.',

    LEASES.LEASE_NUMBER AS LEASE_NUMBER
      WITH SYNONYMS ('lease id', 'lease reference')
      COMMENT = 'Canonical lease identifier (e.g. LEASE-5001).',
    LEASES.STAGE_NAME AS STAGE_NAME
      WITH SYNONYMS ('lease status', 'lease stage')
      COMMENT = 'Normalized lease stage (ACTIVE, IN_REVIEW, RENEWAL_DISCUSSION, DRAFT).',
    LEASES.CURRENCY_CODE AS CURRENCY_CODE
      COMMENT = 'Lease currency (AUD).',
    LEASES.LANDLORD AS LANDLORD
      COMMENT = 'Landlord entity.',
    LEASES.COMMENCEMENT_DATE AS COMMENCEMENT_DATE
      COMMENT = 'Lease commencement date.',
    LEASES.EXPIRY_DATE AS EXPIRY_DATE
      COMMENT = 'Lease expiry date.'
  )

  METRICS (
    OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS AS ROUND(SUM(OCCUPANCY.OCCUPIED_DESK_HOURS), 4)
      COMMENT = 'Total occupied desk-hours.',
    OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS AS ROUND(SUM(OCCUPANCY.EFFECTIVE_AVAILABLE_DESK_HOURS), 4)
      COMMENT = 'Total available bookable desk-hours.',
    OCCUPANCY.UTILISATION_PCT AS ROUND(
        100.0 * SUM(OCCUPANCY.OCCUPIED_DESK_HOURS) /
        NULLIF(SUM(OCCUPANCY.EFFECTIVE_AVAILABLE_DESK_HOURS), 0),
        2
    )
      WITH SYNONYMS ('utilisation', 'utilization', 'utilisation percentage', 'occupancy rate')
      COMMENT = 'Approved WS2 cross-domain utilisation percentage (v1.0.0).',

    SPACE.CURRENT_TOTAL_DESKS AS SUM(SPACE.TOTAL_DESKS)
      COMMENT = 'Total physical desks.',
    SPACE.CURRENT_BOOKABLE_DESKS AS SUM(SPACE.BOOKABLE_DESKS)
      COMMENT = 'Current bookable desks.',
    SPACE.CURRENT_CLOSED_DESKS AS SUM(SPACE.CLOSURES)
      COMMENT = 'Closed/reserved desks excluded from denominator.',

    LEASES.TOTAL_MONTHLY_RENT AS ROUND(SUM(LEASES.MONTHLY_RENT), 2)
      WITH SYNONYMS ('monthly rent', 'rent per month')
      COMMENT = 'Total contractual monthly rent.',
    LEASES.TOTAL_ANNUAL_RENT AS ROUND(SUM(LEASES.ANNUAL_RENT), 2)
      WITH SYNONYMS ('annual rent', 'yearly rent')
      COMMENT = 'Total contractual annual rent.',
    LEASES.LEASE_COUNT AS COUNT(LEASES.LEASE_NUMBER)
      COMMENT = 'Count of distinct leases.',
    LEASES.ACTIVE_LEASE_COUNT AS COUNT(CASE WHEN LEASES.STAGE_NAME = 'ACTIVE' THEN LEASES.LEASE_NUMBER END)
      COMMENT = 'Count of ACTIVE leases.'
  )

  COMMENT = 'WS2 Semantic View (v1.0.0): Unified cross-domain workplace utilisation, capacity, and leasing model.'

  AI_SQL_GENERATION 'When combining utilisation and lease rent in one query, group by conformed dimensions from BUILDINGS and FLOORS (such as BUILDING_DISPLAY_NAME, STREET_ADDRESS, FLOOR_NAME) alongside metrics OCCUPANCY.UTILISATION_PCT and LEASES.TOTAL_MONTHLY_RENT. If lease metadata like LEASE_NUMBER or STAGE_NAME is also needed per floor, query LEASES metrics/dimensions at the floor grain without joining OCCUPANCY directly to LEASES. Match "121 Collins Street" and "Tower A" via STREET_ADDRESS or BUILDING_NAME. Always query METRICS with DIMENSIONS (never query FACTS with DIMENSIONS).'

  AI_VERIFIED_QUERIES (
    cross_domain_underutilised_floors_collins AS (
      QUESTION 'Which floors at 121 Collins Street were below 50% utilisation last month? Show their monthly rent and lease count.'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION TRUE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT, LEASES.TOTAL_MONTHLY_RENT, LEASES.LEASE_COUNT, SPACE.CURRENT_BOOKABLE_DESKS) WHERE STREET_ADDRESS = ''121 Collins Street'' AND UTILISATION_PCT < 50.0 ORDER BY UTILISATION_PCT ASC'
    ),
    portfolio_floor_utilisation_and_rent AS (
      QUESTION 'Compare utilisation, bookable desks, and monthly rent across all buildings and floors.'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION TRUE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE DIMENSIONS BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT, SPACE.CURRENT_BOOKABLE_DESKS, LEASES.TOTAL_MONTHLY_RENT, LEASES.TOTAL_ANNUAL_RENT) ORDER BY BUILDING_NAME, FLOOR_NAME'
    )
  );

DESCRIBE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE;
