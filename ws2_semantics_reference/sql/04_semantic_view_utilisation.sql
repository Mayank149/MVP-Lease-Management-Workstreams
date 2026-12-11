-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 04_semantic_view_utilisation.sql
-- Purpose: Create WORKPLACE_DEV.SEMANTIC.SV_UTILISATION (M1 · First Working Answer)
--          Defines canonical workplace utilisation, occupied/available desk-hours,
--          desk capacity, closures, building/floor dimensions, synonyms,
--          Cortex Analyst SQL generation rules, and verified queries.
--
-- Metric Contract (v1.0.0):
--   UTILISATION_PCT = ROUND(100.0 * SUM(OCCUPIED_DESK_HOURS) /
--                     NULLIF(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 0), 2)
--
-- Downstream Consumers:
--   - WS4 UtilisationAnalyst (ws4_agents_search/sql/05_attach_ws2_semantic_views.sql)
--   - WS1 Optional MCP server (sql/optional_m3/09_mcp_server_setup.sql)
--   - WS5 Evaluation & Governance (inherits CURATED Row Access Policies)
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

CREATE OR REPLACE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
  TABLES (
    OCCUPANCY AS WORKPLACE_DEV.SEMANTIC.V_UTILISATION_HOURLY
      PRIMARY KEY (EVENT_HOUR_UTC, FLOOR_ID)
      WITH SYNONYMS ('hourly occupancy', 'desk utilisation', 'utilization')
      COMMENT = 'Canonical hourly floor occupancy and desk-hour utilisation grain.',

    FLOORS AS WORKPLACE_DEV.REFERENCE.FLOORS
      PRIMARY KEY (FLOOR_ID)
      WITH SYNONYMS ('floor', 'level')
      COMMENT = 'Canonical floors mapped to buildings.',

    BUILDINGS AS WORKPLACE_DEV.REFERENCE.BUILDINGS
      PRIMARY KEY (BUILDING_ID)
      WITH SYNONYMS ('building', 'site', 'property', 'office')
      COMMENT = 'Canonical buildings with street address, APAC region, and local timezone.',

    SPACE AS WORKPLACE_DEV.REFERENCE.SPACE_MASTER
      PRIMARY KEY (FLOOR_ID)
      WITH SYNONYMS ('space capacity', 'desk capacity', 'floor inventory')
      COMMENT = 'Canonical floor desk counts, bookable capacity, and desk closures.'
  )

  RELATIONSHIPS (
    OCCUPANCY_TO_FLOORS AS OCCUPANCY (FLOOR_ID) REFERENCES FLOORS,
    FLOORS_TO_BUILDINGS AS FLOORS (BUILDING_ID) REFERENCES BUILDINGS,
    SPACE_TO_FLOORS     AS SPACE (FLOOR_ID) REFERENCES FLOORS
  )

  FACTS (
    OCCUPANCY.OCCUPIED_DESK_HOURS AS OCCUPIED_DESK_HOURS
      COMMENT = 'Summed desk-level occupied ratio in the floor-hour.',
    OCCUPANCY.EFFECTIVE_AVAILABLE_DESK_HOURS AS EFFECTIVE_AVAILABLE_DESK_HOURS
      COMMENT = 'Bookable desk-hours denominator in the floor-hour (0 if floor is closed).',
    OCCUPANCY.VALID_EVENTS AS VALID_EVENTS
      COMMENT = 'Valid sensor and badge events in the floor-hour.',
    OCCUPANCY.INVALID_EVENTS AS INVALID_EVENTS
      COMMENT = 'Invalid or out-of-service events excluded from occupancy ratio.',
    SPACE.TOTAL_DESKS AS TOTAL_DESKS
      COMMENT = 'Total physical desks on the floor.',
    SPACE.BOOKABLE_DESKS AS BOOKABLE_DESKS
      COMMENT = 'Bookable active desks on the floor.',
    SPACE.CLOSURES AS CLOSURES
      COMMENT = 'Closed or non-bookable desks excluded from the utilisation denominator.'
  )

  DIMENSIONS (
    BUILDINGS.BUILDING_ID AS BUILDING_ID
      COMMENT = 'Canonical building identifier (e.g. BLDG-MEL-A).',
    BUILDINGS.BUILDING_NAME AS BUILDING_NAME
      WITH SYNONYMS ('building name', 'tower', 'site name')
      COMMENT = 'Canonical short building name (e.g. Tower A, Building C, Tower D).',
    BUILDINGS.BUILDING_DISPLAY_NAME AS BUILDING_DISPLAY_NAME
      WITH SYNONYMS ('building display name', 'property name', 'location')
      COMMENT = 'Display building name including street address (e.g. 121 Collins Street (Tower A)).',
    BUILDINGS.STREET_ADDRESS AS STREET_ADDRESS
      WITH SYNONYMS ('address', 'street', '121 Collins Street')
      COMMENT = 'Street address of the building (e.g. 121 Collins Street).',
    BUILDINGS.CITY AS CITY
      COMMENT = 'City where the building is located.',
    BUILDINGS.COUNTRY AS COUNTRY
      COMMENT = 'Country where the building is located.',
    BUILDINGS.REGION AS REGION
      WITH SYNONYMS ('territory', 'geography')
      COMMENT = 'Portfolio region used for regional governance (e.g. APAC).',
    BUILDINGS.TIMEZONE_IANA AS TIMEZONE_IANA
      COMMENT = 'IANA timezone identifier of the building (e.g. Australia/Melbourne).',

    FLOORS.FLOOR_ID AS FLOOR_ID
      COMMENT = 'Canonical floor identifier (e.g. FLR-MEL-A-07).',
    FLOORS.FLOOR_CODE AS FLOOR_CODE
      COMMENT = 'Canonical short floor code (e.g. L7, L8, L3).',
    FLOORS.FLOOR_NAME AS FLOOR_NAME
      WITH SYNONYMS ('floor', 'level', 'floor label')
      COMMENT = 'Canonical floor label (e.g. Level 7, Level 8, Floor 3).',
    FLOORS.FLOOR_NUMBER AS FLOOR_NUMBER
      COMMENT = 'Numeric floor level.',

    OCCUPANCY.EVENT_HOUR_UTC AS EVENT_HOUR_UTC
      COMMENT = 'Hourly UTC timestamp bucket.',
    OCCUPANCY.EVENT_DATE_UTC AS EVENT_DATE_UTC
      WITH SYNONYMS ('date', 'utc date', 'day')
      COMMENT = 'UTC calendar date of the occupancy observation.',
    OCCUPANCY.EVENT_MONTH_UTC AS EVENT_MONTH_UTC
      WITH SYNONYMS ('month', 'utc month')
      COMMENT = 'First day of UTC calendar month.',
    OCCUPANCY.EVENT_HOUR_LOCAL AS EVENT_HOUR_LOCAL
      COMMENT = 'Local building hour converted via BUILDINGS.TIMEZONE_IANA.',
    OCCUPANCY.EVENT_DATE_LOCAL AS EVENT_DATE_LOCAL
      WITH SYNONYMS ('local date', 'melbourne date')
      COMMENT = 'Local calendar date in building timezone.',
    OCCUPANCY.EVENT_MONTH_LOCAL AS EVENT_MONTH_LOCAL
      WITH SYNONYMS ('local month')
      COMMENT = 'First day of local calendar month in building timezone.',

    SPACE.IS_FLOOR_CLOSED AS IS_FLOOR_CLOSED
      WITH SYNONYMS ('closed', 'floor closed')
      COMMENT = 'TRUE when the floor is closed (available desk-hours set to 0).'
  )

  METRICS (
    OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS AS ROUND(SUM(OCCUPANCY.OCCUPIED_DESK_HOURS), 4)
      WITH SYNONYMS ('occupied desk hours', 'occupied hours', 'used desk hours')
      COMMENT = 'Total occupied desk-hours across selected hours and floors.',

    OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS AS ROUND(SUM(OCCUPANCY.EFFECTIVE_AVAILABLE_DESK_HOURS), 4)
      WITH SYNONYMS ('available desk hours', 'capacity desk hours', 'bookable desk hours')
      COMMENT = 'Total bookable desk-hours available across selected hours and floors (excludes closed desks/floors).',

    OCCUPANCY.UTILISATION_PCT AS ROUND(
        100.0 * SUM(OCCUPANCY.OCCUPIED_DESK_HOURS) /
        NULLIF(SUM(OCCUPANCY.EFFECTIVE_AVAILABLE_DESK_HOURS), 0),
        2
    )
      WITH SYNONYMS ('utilisation', 'utilization', 'utilisation percentage', 'utilization rate', 'occupancy rate', 'average utilisation')
      COMMENT = 'Approved WS2 metric (v1.0.0): 100 * SUM(OCCUPIED_DESK_HOURS) / NULLIF(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 0).',

    OCCUPANCY.TOTAL_VALID_EVENTS AS SUM(OCCUPANCY.VALID_EVENTS)
      COMMENT = 'Total valid sensor and badge events included in occupancy calculations.',

    OCCUPANCY.TOTAL_INVALID_EVENTS AS SUM(OCCUPANCY.INVALID_EVENTS)
      COMMENT = 'Total invalid or out-of-service events excluded from utilisation.',

    OCCUPANCY.ACTIVE_HOURS_COUNT AS COUNT(OCCUPANCY.EVENT_HOUR_UTC)
      COMMENT = 'Number of observed floor-hours.',

    SPACE.CURRENT_TOTAL_DESKS AS SUM(SPACE.TOTAL_DESKS)
      WITH SYNONYMS ('total desks', 'physical desks')
      COMMENT = 'Total physical desks per canonical floor.',

    SPACE.CURRENT_BOOKABLE_DESKS AS SUM(SPACE.BOOKABLE_DESKS)
      WITH SYNONYMS ('bookable desks', 'available desks', 'capacity')
      COMMENT = 'Current bookable desks per canonical floor.',

    SPACE.CURRENT_CLOSED_DESKS AS SUM(SPACE.CLOSURES)
      WITH SYNONYMS ('closed desks', 'closures', 'reserved desks')
      COMMENT = 'Count of closed or non-bookable desks excluded from the denominator.'
  )

  COMMENT = 'WS2 Semantic View (v1.0.0): Workplace occupancy, desk capacity, closures, and utilisation percentage.'

  AI_SQL_GENERATION 'Use OCCUPANCY.UTILISATION_PCT for all utilisation percentage questions; never compute utilisation by averaging precomputed percentages. Match buildings across BUILDING_NAME, STREET_ADDRESS, and BUILDING_DISPLAY_NAME (for example, "121 Collins Street" and "Tower A" both refer to BLDG-MEL-A). Always query METRICS with DIMENSIONS (never query FACTS with DIMENSIONS). For relative date phrases like "last month", filter EVENT_MONTH_LOCAL or EVENT_MONTH_UTC to DATE_TRUNC(''MONTH'', DATEADD(''MONTH'', -1, CURRENT_DATE())) unless the user asks for the latest available month.'

  AI_VERIFIED_QUERIES (
    utilisation_by_building_floor AS (
      QUESTION 'What is the utilisation percentage by building and floor?'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION TRUE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT, OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS, OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS) ORDER BY BUILDING_DISPLAY_NAME, FLOOR_NAME'
    ),
    floors_below_50_pct_collins AS (
      QUESTION 'Which floors at 121 Collins Street were below 50% utilisation?'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION TRUE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT, OCCUPANCY.TOTAL_OCCUPIED_DESK_HOURS, OCCUPANCY.TOTAL_AVAILABLE_DESK_HOURS) WHERE STREET_ADDRESS = ''121 Collins Street'' AND UTILISATION_PCT < 50.0 ORDER BY UTILISATION_PCT ASC'
    ),
    floor_capacity_and_closures AS (
      QUESTION 'Show total desks, bookable desks, and desk closures by building and floor.'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION FALSE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME, SPACE.IS_FLOOR_CLOSED METRICS SPACE.CURRENT_TOTAL_DESKS, SPACE.CURRENT_BOOKABLE_DESKS, SPACE.CURRENT_CLOSED_DESKS) ORDER BY BUILDING_NAME, FLOOR_NAME'
    )
  );

DESCRIBE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION;
