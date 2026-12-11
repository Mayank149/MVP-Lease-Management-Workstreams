-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 05_semantic_view_leasing.sql
-- Purpose: Create WORKPLACE_DEV.SEMANTIC.SV_LEASING (M3 · Cross-Domain Intelligence)
--          Defines canonical lease portfolio, monthly/annual rent, landlord,
--          lease stage, key dates, and SCD2 rent/stage history metrics.
--
-- Downstream Consumers:
--   - WS4 LeasingAnalyst (ws4_agents_search/sql/05_attach_ws2_semantic_views.sql)
--   - WS1 Optional MCP server (sql/optional_m3/09_mcp_server_setup.sql)
--   - WS5 Governance (inherits Row Access & Masking Policies on CURATED leases)
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

CREATE OR REPLACE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_LEASING
  TABLES (
    LEASES AS WORKPLACE_DEV.SEMANTIC.V_LEASES_CANONICAL
      PRIMARY KEY (LEASE_NUMBER)
      WITH SYNONYMS ('lease', 'lease portfolio', 'contracts')
      COMMENT = 'Current deduplicated lease state linked to canonical floors and landlords.',

    FLOORS AS WORKPLACE_DEV.REFERENCE.FLOORS
      PRIMARY KEY (FLOOR_ID)
      WITH SYNONYMS ('floor', 'level')
      COMMENT = 'Canonical floors.',

    BUILDINGS AS WORKPLACE_DEV.REFERENCE.BUILDINGS
      PRIMARY KEY (BUILDING_ID)
      WITH SYNONYMS ('building', 'property', 'site')
      COMMENT = 'Canonical buildings with street address and region.',

    RENT_HISTORY AS WORKPLACE_DEV.SEMANTIC.V_LEASE_RENT_HISTORY_CANONICAL
      PRIMARY KEY (RENT_HISTORY_ID)
      WITH SYNONYMS ('rent changes', 'rent history')
      COMMENT = 'SCD Type 2 lease rent change history.',

    STAGE_HISTORY AS WORKPLACE_DEV.SEMANTIC.V_LEASE_STAGE_HISTORY_CANONICAL
      PRIMARY KEY (STAGE_HISTORY_ID)
      WITH SYNONYMS ('stage changes', 'lease stage history')
      COMMENT = 'SCD Type 2 lease stage transition history.'
  )

  RELATIONSHIPS (
    LEASES_TO_FLOORS       AS LEASES (FLOOR_ID) REFERENCES FLOORS,
    FLOORS_TO_BUILDINGS    AS FLOORS (BUILDING_ID) REFERENCES BUILDINGS,
    RENT_HIST_TO_LEASES    AS RENT_HISTORY (LEASE_NUMBER) REFERENCES LEASES,
    STAGE_HIST_TO_LEASES   AS STAGE_HISTORY (LEASE_NUMBER) REFERENCES LEASES
  )

  FACTS (
    LEASES.MONTHLY_RENT AS MONTHLY_RENT
      COMMENT = 'Current monthly lease rent in lease currency.',
    LEASES.ANNUAL_RENT AS ANNUAL_RENT
      COMMENT = 'Current annualised lease rent (MONTHLY_RENT * 12).',
    RENT_HISTORY.HIST_MONTHLY_RENT AS MONTHLY_RENT
      COMMENT = 'Historical monthly rent for a given SCD2 effective window.',
    RENT_HISTORY.HIST_ANNUAL_RENT AS ANNUAL_RENT
      COMMENT = 'Historical annual rent for a given SCD2 effective window.'
  )

  DIMENSIONS (
    BUILDINGS.BUILDING_ID AS BUILDING_ID
      COMMENT = 'Canonical building identifier.',
    BUILDINGS.BUILDING_NAME AS BUILDING_NAME
      WITH SYNONYMS ('building name', 'tower')
      COMMENT = 'Canonical short building name (Tower A, Building C, Tower D).',
    BUILDINGS.BUILDING_DISPLAY_NAME AS BUILDING_DISPLAY_NAME
      WITH SYNONYMS ('building', 'location')
      COMMENT = 'Building display name with street address.',
    BUILDINGS.STREET_ADDRESS AS STREET_ADDRESS
      WITH SYNONYMS ('address', '121 Collins Street')
      COMMENT = 'Street address of the leased building.',
    BUILDINGS.REGION AS REGION
      COMMENT = 'Portfolio region (e.g. APAC).',

    FLOORS.FLOOR_ID AS FLOOR_ID
      COMMENT = 'Canonical floor identifier.',
    FLOORS.FLOOR_NAME AS FLOOR_NAME
      WITH SYNONYMS ('floor', 'level')
      COMMENT = 'Canonical floor label (e.g. Level 7, Level 8, Floor 3).',

    LEASES.LEASE_NUMBER AS LEASE_NUMBER
      WITH SYNONYMS ('lease id', 'lease reference', 'lease code')
      COMMENT = 'Unique lease identifier (e.g. LEASE-5001).',
    LEASES.PROPERTY_CODE AS PROPERTY_CODE
      COMMENT = 'Source property system reference code (e.g. PROP-0091).',
    LEASES.STAGE_NAME AS STAGE_NAME
      WITH SYNONYMS ('status', 'lease status', 'lease stage')
      COMMENT = 'Normalized lease stage (ACTIVE, IN_REVIEW, RENEWAL_DISCUSSION, DRAFT).',
    LEASES.CURRENCY_CODE AS CURRENCY_CODE
      WITH SYNONYMS ('currency')
      COMMENT = 'Three-letter lease currency code (e.g. AUD).',
    LEASES.LANDLORD AS LANDLORD
      WITH SYNONYMS ('lessor', 'owner', 'property owner')
      COMMENT = 'Canonical landlord entity for the lease.',
    LEASES.LEASE_TYPE AS LEASE_TYPE
      COMMENT = 'Lease classification.',
    LEASES.COMMENCEMENT_DATE AS COMMENCEMENT_DATE
      WITH SYNONYMS ('start date', 'lease start')
      COMMENT = 'Contractual lease commencement date (NULL if not yet specified).',
    LEASES.EXPIRY_DATE AS EXPIRY_DATE
      WITH SYNONYMS ('end date', 'lease end', 'maturity date')
      COMMENT = 'Contractual lease expiry date.',
    LEASES.RECORD_UPDATED_ON AS RECORD_UPDATED_ON
      COMMENT = 'Date the latest lease record was updated.',
    LEASES.HAS_MISSING_COMMENCEMENT_DATE AS HAS_MISSING_COMMENCEMENT_DATE
      COMMENT = 'TRUE when commencement date is missing (e.g. draft leases).',

    RENT_HISTORY.VALID_FROM AS VALID_FROM
      COMMENT = 'Start date of historical rent version.',
    RENT_HISTORY.VALID_TO AS VALID_TO
      COMMENT = 'End date of historical rent version (NULL when current).',
    RENT_HISTORY.IS_CURRENT AS IS_CURRENT
      COMMENT = 'TRUE for the active rent history version.',

    STAGE_HISTORY.VALID_FROM AS VALID_FROM
      COMMENT = 'Start date of historical stage version.',
    STAGE_HISTORY.VALID_TO AS VALID_TO
      COMMENT = 'End date of historical stage version.',
    STAGE_HISTORY.STAGE_NAME AS STAGE_NAME
      COMMENT = 'Historical lease stage name.'
  )

  METRICS (
    LEASES.TOTAL_MONTHLY_RENT AS ROUND(SUM(LEASES.MONTHLY_RENT), 2)
      WITH SYNONYMS ('monthly rent', 'total rent per month', 'rent')
      COMMENT = 'Approved WS2 metric (v1.0.0): Sum of current monthly rent.',

    LEASES.TOTAL_ANNUAL_RENT AS ROUND(SUM(LEASES.ANNUAL_RENT), 2)
      WITH SYNONYMS ('annual rent', 'yearly rent', 'annual commitment')
      COMMENT = 'Approved WS2 metric (v1.0.0): Sum of current annualised rent (monthly * 12).',

    LEASES.AVG_MONTHLY_RENT AS ROUND(AVG(LEASES.MONTHLY_RENT), 2)
      WITH SYNONYMS ('average monthly rent')
      COMMENT = 'Average monthly rent per lease.',

    LEASES.LEASE_COUNT AS COUNT(LEASES.LEASE_NUMBER)
      WITH SYNONYMS ('number of leases', 'total leases')
      COMMENT = 'Count of distinct current leases.',

    LEASES.ACTIVE_LEASE_COUNT AS COUNT(CASE WHEN LEASES.STAGE_NAME = 'ACTIVE' THEN LEASES.LEASE_NUMBER END)
      WITH SYNONYMS ('active leases')
      COMMENT = 'Count of leases currently in ACTIVE stage.',

    RENT_HISTORY.HISTORICAL_MONTHLY_RENT AS ROUND(MAX(RENT_HISTORY.HIST_MONTHLY_RENT), 2)
      COMMENT = 'Monthly rent for historical SCD2 rent versions.',

    RENT_HISTORY.RENT_VERSION_COUNT AS COUNT(RENT_HISTORY.RENT_HISTORY_ID)
      COMMENT = 'Number of SCD2 rent history records.',

    STAGE_HISTORY.STAGE_VERSION_COUNT AS COUNT(STAGE_HISTORY.STAGE_HISTORY_ID)
      COMMENT = 'Number of SCD2 stage history transitions.'
  )

  COMMENT = 'WS2 Semantic View (v1.0.0): Current lease portfolio, monthly/annual rent, landlord, and SCD2 rent/stage history.'

  AI_SQL_GENERATION 'Use LEASES.TOTAL_MONTHLY_RENT and LEASES.TOTAL_ANNUAL_RENT for current lease cost questions. Stage names are uppercase with underscores: ACTIVE, IN_REVIEW, RENEWAL_DISCUSSION, DRAFT. Match buildings across BUILDING_NAME, STREET_ADDRESS, and BUILDING_DISPLAY_NAME. Always query METRICS with DIMENSIONS (never query FACTS with DIMENSIONS).'

  AI_VERIFIED_QUERIES (
    rent_by_floor_collins AS (
      QUESTION 'Show the monthly rent and lease stage for each floor at 121 Collins Street.'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION TRUE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS BUILDINGS.BUILDING_DISPLAY_NAME, BUILDINGS.STREET_ADDRESS, FLOORS.FLOOR_NAME, LEASES.LEASE_NUMBER, LEASES.STAGE_NAME, LEASES.CURRENCY_CODE, LEASES.EXPIRY_DATE METRICS LEASES.TOTAL_MONTHLY_RENT, LEASES.TOTAL_ANNUAL_RENT) WHERE STREET_ADDRESS = ''121 Collins Street'' ORDER BY FLOOR_NAME'
    ),
    annual_rent_by_building_landlord AS (
      QUESTION 'What is the total annual rent commitment by building and landlord?'
      VERIFIED_AT 1765400000
      ONBOARDING_QUESTION TRUE
      VERIFIED_BY 'ISHITA (WS2)'
      SQL 'SELECT * FROM SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS BUILDINGS.BUILDING_NAME, LEASES.LANDLORD, LEASES.CURRENCY_CODE METRICS LEASES.TOTAL_ANNUAL_RENT, LEASES.LEASE_COUNT, LEASES.ACTIVE_LEASE_COUNT) ORDER BY TOTAL_ANNUAL_RENT DESC'
    )
  );

DESCRIBE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_LEASING;
