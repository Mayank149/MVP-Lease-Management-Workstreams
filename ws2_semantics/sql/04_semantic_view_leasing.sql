-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 04_semantic_view_leasing.sql
-- Purpose: Create WORKPLACE_DEV.SEMANTIC.SV_LEASING (M3).
--          Models canonical buildings/floors, current leases, SCD2 rent history,
--          and SCD2 stage history.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

CREATE OR REPLACE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_LEASING

  TABLES (
      buildings AS WORKPLACE_DEV.REFERENCE.BUILDINGS
          PRIMARY KEY (building_id)
          WITH SYNONYMS = ('sites', 'properties')
          COMMENT = 'Canonical workplace buildings',

      floors AS WORKPLACE_DEV.REFERENCE.FLOORS
          PRIMARY KEY (floor_id)
          WITH SYNONYMS = ('levels', 'premises')
          COMMENT = 'Canonical workplace floors',

      leases AS WORKPLACE_DEV.REFERENCE.V_LEASES_CURRENT_RESOLVED
          PRIMARY KEY (lease_number)
          WITH SYNONYMS = ('lease', 'contracts', 'agreements')
          COMMENT = 'Latest deduplicated lease state per lease_number',

      rent_history AS WORKPLACE_DEV.REFERENCE.V_LEASE_RENT_HISTORY_RESOLVED
          PRIMARY KEY (rent_history_id)
          WITH SYNONYMS = ('rent changes', 'historical rent')
          COMMENT = 'SCD Type 2 lease rent history',

      stage_history AS WORKPLACE_DEV.REFERENCE.V_LEASE_STAGE_HISTORY_RESOLVED
          PRIMARY KEY (stage_history_id)
          WITH SYNONYMS = ('lease lifecycle', 'stage transitions')
          COMMENT = 'SCD Type 2 lease stage history'
  )

  RELATIONSHIPS (
      floors_to_buildings    AS floors (building_id) REFERENCES buildings (building_id),
      leases_to_floors       AS leases (floor_id) REFERENCES floors (floor_id),
      rent_hist_to_leases    AS rent_history (lease_number) REFERENCES leases (lease_number),
      stage_hist_to_leases   AS stage_history (lease_number) REFERENCES leases (lease_number)
  )

  FACTS (
      leases.monthly_rent AS leases.MONTHLY_RENT
          COMMENT = 'Current monthly rent amount',
      leases.annual_rent AS leases.ANNUAL_RENT
          COMMENT = 'Current annualised rent (monthly_rent * 12)',
      rent_history.hist_monthly_rent AS rent_history.MONTHLY_RENT
          COMMENT = 'Historical interval monthly rent'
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
      leases.lease_number AS leases.LEASE_NUMBER
          WITH SYNONYMS = ('lease id', 'lease reference', 'contract number')
          COMMENT = 'Unique lease identifier',
      leases.property_code AS leases.PROPERTY_CODE
          COMMENT = 'Source property system code',
      leases.stage_name AS leases.STAGE_NAME
          WITH SYNONYMS = ('status', 'lease stage', 'lease status')
          COMMENT = 'Normalized lease stage (ACTIVE, IN_REVIEW, RENEWAL_DISCUSSION, DRAFT)',
      leases.currency_code AS leases.CURRENCY_CODE
          WITH SYNONYMS = ('currency')
          COMMENT = '3-letter currency code (e.g. AUD)',
      leases.commencement_date AS leases.COMMENCEMENT_DATE
          WITH SYNONYMS = ('start date', 'lease start')
          COMMENT = 'Lease commencement date',
      leases.expiry_date AS leases.EXPIRY_DATE
          WITH SYNONYMS = ('end date', 'lease end', 'expiration date')
          COMMENT = 'Lease expiry date',
      rent_history.valid_from AS rent_history.VALID_FROM
          COMMENT = 'SCD2 rent interval start date',
      rent_history.valid_to AS rent_history.VALID_TO
          COMMENT = 'SCD2 rent interval end date (NULL = current)',
      rent_history.is_current AS rent_history.IS_CURRENT
          COMMENT = 'Whether rent interval is currently active',
      stage_history.hist_stage_name AS stage_history.STAGE_NAME
          COMMENT = 'Historical lease stage name'
  )

  METRICS (
      leases.lease_count AS COUNT(leases.lease_number)
          WITH SYNONYMS = ('number of leases', 'total leases')
          COMMENT = 'Count of distinct current leases',
      leases.total_monthly_rent AS ROUND(SUM(leases.monthly_rent), 2)
          WITH SYNONYMS = ('monthly rent', 'total rent per month')
          COMMENT = 'Sum of current monthly rent',
      leases.total_annual_rent AS ROUND(SUM(leases.annual_rent), 2)
          WITH SYNONYMS = ('annual rent', 'yearly rent')
          COMMENT = 'Sum of current annualised rent',
      leases.avg_monthly_rent AS ROUND(AVG(leases.monthly_rent), 2)
          WITH SYNONYMS = ('average rent', 'avg rent')
          COMMENT = 'Average monthly rent per lease'
  )

  COMMENT = 'WS2 SEMANTIC VIEW (M3): Lease portfolio, rent, and lifecycle history.';

SHOW SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;
