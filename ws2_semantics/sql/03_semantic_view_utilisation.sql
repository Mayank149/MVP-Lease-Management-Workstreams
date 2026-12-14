-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 03_semantic_view_utilisation.sql
-- Purpose: Create WORKPLACE_DEV.SEMANTIC.SV_UTILISATION (M1 priority).
--          Connects canonical buildings, floors, space capacity, and hourly
--          occupancy with official utilisation definitions & synonyms.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

CREATE OR REPLACE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION

  TABLES (
      buildings AS WORKPLACE_DEV.REFERENCE.BUILDINGS
          PRIMARY KEY (building_id)
          WITH SYNONYMS = ('sites', 'properties', 'locations')
          COMMENT = 'Canonical workplace buildings',

      floors AS WORKPLACE_DEV.REFERENCE.FLOORS
          PRIMARY KEY (floor_id)
          WITH SYNONYMS = ('levels', 'spaces')
          COMMENT = 'Canonical workplace floors',

      space_master AS WORKPLACE_DEV.REFERENCE.SPACE_MASTER
          PRIMARY KEY (floor_id)
          WITH SYNONYMS = ('capacity', 'desk capacity')
          COMMENT = 'Floor desk capacity and planned closures',

      occupancy AS WORKPLACE_DEV.REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED
          PRIMARY KEY (occupancy_hourly_key)
          WITH SYNONYMS = ('hourly occupancy', 'utilisation', 'utilization')
          COMMENT = 'Hourly floor occupancy and utilisation metrics in UTC'
  )

  RELATIONSHIPS (
      floors_to_buildings AS floors (building_id) REFERENCES buildings (building_id),
      space_to_floors     AS space_master (floor_id) REFERENCES floors (floor_id),
      occ_to_floors       AS occupancy (floor_id) REFERENCES floors (floor_id)
  )

  FACTS (
      occupancy.occupied_desk_hours AS occupancy.OCCUPIED_DESK_HOURS
          COMMENT = 'Sum of desk-level occupied hour ratios on the floor in that UTC hour',
      occupancy.available_desk_hours AS occupancy.EFFECTIVE_AVAILABLE_DESK_HOURS
          COMMENT = 'Available bookable desk-hours minus planned floor closures',
      occupancy.valid_events AS occupancy.VALID_EVENTS
          COMMENT = 'Count of valid non-out-of-service occupancy readings',
      space_master.total_desks AS space_master.TOTAL_DESKS
          COMMENT = 'Total physical desks on floor',
      space_master.bookable_desks AS space_master.BOOKABLE_DESKS
          COMMENT = 'Bookable desks on floor',
      space_master.closures AS space_master.CLOSURES
          COMMENT = 'Planned closed desks on floor'
  )

  DIMENSIONS (
      buildings.building_id AS buildings.BUILDING_ID
          COMMENT = 'Canonical building identifier',
      buildings.building_name AS buildings.BUILDING_NAME
          WITH SYNONYMS = ('building', 'site', 'site name', 'tower')
          COMMENT = 'Canonical building name (e.g. Tower A, Building C, Tower D)',
      buildings.region AS buildings.REGION
          WITH SYNONYMS = ('geo', 'geography')
          COMMENT = 'Workplace region (e.g. APAC)',
      floors.floor_id AS floors.FLOOR_ID
          COMMENT = 'Canonical floor identifier',
      floors.floor_name AS floors.FLOOR_NAME
          WITH SYNONYMS = ('floor', 'level', 'floor label')
          COMMENT = 'Canonical floor label (e.g. Level 7, Level 8, Floor 3)',
      floors.floor_number AS floors.FLOOR_NUMBER
          COMMENT = 'Numeric floor level',
      occupancy.event_hour_utc AS occupancy.EVENT_HOUR_UTC
          WITH SYNONYMS = ('hour', 'hour utc', 'timestamp')
          COMMENT = 'Hourly UTC timestamp bucket',
      occupancy.event_date_utc AS occupancy.EVENT_DATE_UTC
          WITH SYNONYMS = ('date', 'day', 'occupancy date')
          COMMENT = 'UTC calendar date of occupancy',
      occupancy.latest_event_at_utc AS occupancy.LATEST_EVENT_AT_UTC
          COMMENT = 'Latest valid occupancy event timestamp in UTC'
  )

  METRICS (
      occupancy.utilisation_pct AS ROUND(100.0 * SUM(occupancy.occupied_desk_hours) / NULLIF(SUM(occupancy.available_desk_hours), 0), 2)
          WITH SYNONYMS = ('utilization percentage', 'utilization rate', 'utilisation rate', 'occupancy rate', 'occupancy pct')
          COMMENT = '100 * SUM(occupied_desk_hours) / SUM(effective_available_desk_hours)',
      occupancy.total_occupied_desk_hours AS ROUND(SUM(occupancy.occupied_desk_hours), 4)
          WITH SYNONYMS = ('occupied hours', 'occupied desk hours')
          COMMENT = 'Total occupied desk-hours',
      occupancy.total_available_desk_hours AS ROUND(SUM(occupancy.available_desk_hours), 4)
          WITH SYNONYMS = ('available hours', 'available desk hours')
          COMMENT = 'Total available desk-hours after closures',
      occupancy.total_valid_events AS SUM(occupancy.valid_events)
          WITH SYNONYMS = ('event count', 'valid readings')
          COMMENT = 'Total valid sensor and logon events',
      space_master.total_bookable_desks AS SUM(space_master.bookable_desks)
          WITH SYNONYMS = ('bookable capacity', 'desks available')
          COMMENT = 'Total bookable desks across selected floors'
  )

  COMMENT = 'WS2 SEMANTIC VIEW (M1): Workplace occupancy & utilisation metrics.';

SHOW SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;
