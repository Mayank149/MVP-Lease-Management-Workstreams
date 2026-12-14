-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 05_semantic_view_workplace.sql
-- Purpose: Create WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE (M3 Cross-Domain).
--          Joins canonical buildings & floors with V_WORKPLACE_FLOOR_SUMMARY
--          (1 row per FLOOR_ID) so utilisation, capacity, and monthly rent
--          can be queried together with zero rent fan-out.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

CREATE OR REPLACE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE

  TABLES (
      buildings AS WORKPLACE_DEV.REFERENCE.BUILDINGS
          PRIMARY KEY (building_id)
          WITH SYNONYMS = ('sites', 'properties')
          COMMENT = 'Canonical workplace buildings',

      floors AS WORKPLACE_DEV.REFERENCE.FLOORS
          PRIMARY KEY (floor_id)
          WITH SYNONYMS = ('levels', 'spaces')
          COMMENT = 'Canonical workplace floors',

      workplace AS WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY
          PRIMARY KEY (floor_id)
          WITH SYNONYMS = ('floor summary', 'cost and utilisation')
          COMMENT = 'Floor-level integrated utilisation, capacity, and lease cost'
  )

  RELATIONSHIPS (
      floors_to_buildings AS floors (building_id) REFERENCES buildings (building_id),
      workplace_to_floors AS workplace (floor_id) REFERENCES floors (floor_id)
  )

  FACTS (
      workplace.occupied_desk_hours AS workplace.OCCUPIED_DESK_HOURS
          COMMENT = 'Observed occupied desk-hours on floor',
      workplace.available_desk_hours AS workplace.AVAILABLE_DESK_HOURS
          COMMENT = 'Observed available desk-hours on floor',
      workplace.capacity_desk_hours AS workplace.CAPACITY_DESK_HOURS
          COMMENT = 'Total capacity desk-hours based on SPACE_MASTER bookable desks minus closures',
      workplace.bookable_desks AS workplace.BOOKABLE_DESKS
          COMMENT = 'Bookable desks from SPACE_MASTER',
      workplace.total_desks AS workplace.TOTAL_DESKS
          COMMENT = 'Total physical desks from SPACE_MASTER',
      workplace.monthly_rent AS workplace.MONTHLY_RENT
          COMMENT = 'Current monthly lease rent for floor',
      workplace.annual_rent AS workplace.ANNUAL_RENT
          COMMENT = 'Current annualised lease rent for floor'
  )

  DIMENSIONS (
      buildings.building_id AS buildings.BUILDING_ID
          COMMENT = 'Canonical building ID',
      buildings.building_name AS buildings.BUILDING_NAME
          WITH SYNONYMS = ('building', 'site', 'tower')
          COMMENT = 'Canonical building name',
      buildings.region AS buildings.REGION
          COMMENT = 'Workplace region',
      floors.floor_id AS floors.FLOOR_ID
          COMMENT = 'Canonical floor ID',
      floors.floor_name AS floors.FLOOR_NAME
          WITH SYNONYMS = ('floor', 'level')
          COMMENT = 'Canonical floor name',
      workplace.lease_number AS workplace.LEASE_NUMBER
          WITH SYNONYMS = ('lease id', 'lease')
          COMMENT = 'Active/latest lease reference for floor',
      workplace.stage_name AS workplace.STAGE_NAME
          WITH SYNONYMS = ('lease stage', 'status')
          COMMENT = 'Normalized lease stage',
      workplace.currency_code AS workplace.CURRENCY_CODE
          COMMENT = 'Rent currency code',
      workplace.expiry_date AS workplace.EXPIRY_DATE
          COMMENT = 'Lease expiry date',
      workplace.latest_event_at_utc AS workplace.LATEST_EVENT_AT_UTC
          COMMENT = 'Latest occupancy observation timestamp in UTC'
  )

  METRICS (
      workplace.utilisation_pct AS ROUND(100.0 * SUM(workplace.occupied_desk_hours) / NULLIF(SUM(workplace.available_desk_hours), 0), 2)
          WITH SYNONYMS = ('utilization pct', 'occupancy percentage', 'utilization rate')
          COMMENT = 'Observed desk utilisation percentage per floor',
      workplace.capacity_utilisation_pct AS ROUND(100.0 * SUM(workplace.occupied_desk_hours) / NULLIF(SUM(workplace.capacity_desk_hours), 0), 2)
          WITH SYNONYMS = ('space master utilisation', 'full capacity utilisation')
          COMMENT = 'Utilisation percentage against total SPACE_MASTER bookable capacity',
      workplace.total_bookable_desks AS SUM(workplace.bookable_desks)
          WITH SYNONYMS = ('bookable capacity')
          COMMENT = 'Sum of bookable desks',
      workplace.total_monthly_rent AS ROUND(SUM(workplace.monthly_rent), 2)
          WITH SYNONYMS = ('monthly rent', 'rent cost')
          COMMENT = 'Total monthly rent without fan-out',
      workplace.total_annual_rent AS ROUND(SUM(workplace.annual_rent), 2)
          WITH SYNONYMS = ('annual rent')
          COMMENT = 'Total annual rent without fan-out',
      workplace.rent_per_bookable_desk AS ROUND(SUM(workplace.monthly_rent) / NULLIF(SUM(workplace.bookable_desks), 0), 2)
          WITH SYNONYMS = ('cost per desk', 'monthly cost per desk')
          COMMENT = 'Monthly rent divided by bookable desks'
  )

  COMMENT = 'WS2 SEMANTIC VIEW (M3): Cross-domain workplace utilisation, capacity & rent.';

SHOW SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;
