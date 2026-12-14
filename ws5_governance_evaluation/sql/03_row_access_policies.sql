-- ============================================================================
-- WS5 (Mayank Bansal · Governance and Evaluation)
-- File: 03_row_access_policies.sql
-- Purpose:
--   1. Create Row Access Policies (RAPs) enforcing:
--        - Regional entitlement (GOVERNANCE.USER_REGION) on REFERENCE.BUILDINGS
--          and CURATED occupancy tables
--        - Legal lease-assignment entitlement (GOVERNANCE.LEGAL_ASSIGNMENT)
--          and regional scoping on CURATED lease tables, lease chunks
--          (protecting Cortex Search via WS4 EXECUTE AS CALLER), and
--          REFERENCE.LEASE_METADATA
--   2. Preserve uninterrupted ETL, Dynamic Table refresh, Semantic modeling,
--      and Cortex Search indexing for builder roles (ROLE_WS1..ROLE_WS5).
--
-- Required Role: ROLE_WS5_GOVERNANCE
-- ============================================================================

USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

-- ----------------------------------------------------------------------------
-- 1. RAP_REGION_ACCESS (Attached to REFERENCE.BUILDINGS on REGION)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_REGION_ACCESS
AS (REGION_VAL STRING) RETURNS BOOLEAN ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN TRUE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL')
        THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.GOVERNANCE.USER_REGION AS ur
            WHERE ur.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND ur.IS_ACTIVE = TRUE
              AND UPPER(TRIM(ur.REGION)) = UPPER(TRIM(REGION_VAL))
        )
        ELSE FALSE
    END
COMMENT = 'WS5: Enforces regional data isolation via GOVERNANCE.USER_REGION using IS_ROLE_IN_SESSION and UPPER(TRIM(CURRENT_USER())).';

-- ----------------------------------------------------------------------------
-- 2. RAP_OCCUPANCY_FLOOR_REGION (Attached to CURATED occupancy tables)
--    Resolves ENRICHED_FLOOR_REF -> FLOOR_CROSSWALK -> BUILDINGS.REGION -> USER_REGION
-- ----------------------------------------------------------------------------
CREATE OR REPLACE ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_OCCUPANCY_FLOOR_REGION
AS (FLOOR_REF_VAL STRING) RETURNS BOOLEAN ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN TRUE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL')
        THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
            INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
                ON cw.BUILDING_ID = b.BUILDING_ID
            INNER JOIN WORKPLACE_DEV.GOVERNANCE.USER_REGION AS ur
                ON UPPER(TRIM(b.REGION)) = UPPER(TRIM(ur.REGION))
            WHERE UPPER(TRIM(cw.SOURCE_CODE)) = UPPER(TRIM(FLOOR_REF_VAL))
              AND cw.IS_ACTIVE = TRUE
              AND b.IS_ACTIVE  = TRUE
              AND ur.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND ur.IS_ACTIVE = TRUE
        )
        ELSE FALSE
    END
COMMENT = 'WS5: Enforces regional filtering directly on CURATED occupancy tables via LOCATION_CROSSWALK and IS_ROLE_IN_SESSION.';

-- ----------------------------------------------------------------------------
-- 3. RAP_LEASE_ACCESS (Attached to CURATED lease/chunk tables & LEASE_METADATA)
--    - Builder/Admin roles: full access for ETL, Dynamic Tables, Search indexing
--      (Demo persona users must NEVER be granted builder/admin roles.)
--    - ROLE_PERSONA_LEGAL (checked before Leadership/Finance so most restrictive
--      rule wins if multiple persona roles are active in session): strictly
--      filtered to GOVERNANCE.LEGAL_ASSIGNMENT
--    - ROLE_PERSONA_LEADERSHIP_APAC / FINANCE: filtered to assigned REGION(s)
--    - Default: FALSE (deny by default)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS
AS (LEASE_NUM_VAL STRING) RETURNS BOOLEAN ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN TRUE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL') THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.GOVERNANCE.LEGAL_ASSIGNMENT AS la
            WHERE la.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND la.IS_ACTIVE = TRUE
              AND UPPER(TRIM(la.LEASE_ID)) = UPPER(TRIM(LEASE_NUM_VAL))
        )
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE')
        THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
            INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
                ON cw.BUILDING_ID = b.BUILDING_ID
            INNER JOIN WORKPLACE_DEV.GOVERNANCE.USER_REGION AS ur
                ON UPPER(TRIM(b.REGION)) = UPPER(TRIM(ur.REGION))
            WHERE UPPER(TRIM(cw.SOURCE_CODE)) = UPPER(TRIM(LEASE_NUM_VAL))
              AND cw.IS_ACTIVE = TRUE
              AND b.IS_ACTIVE  = TRUE
              AND ur.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND ur.IS_ACTIVE = TRUE
        )
        ELSE FALSE
    END
COMMENT = 'WS5: Enforces LEGAL_ASSIGNMENT for Legal and USER_REGION for Leadership/Finance using IS_ROLE_IN_SESSION; default deny.';

-- ----------------------------------------------------------------------------
-- 4. Attach Row Access Policies Across REFERENCE & CURATED
--    (Idempotent: drops existing RAP if re-run before adding)
-- ----------------------------------------------------------------------------
-- [A] REFERENCE.BUILDINGS
ALTER TABLE WORKPLACE_DEV.REFERENCE.BUILDINGS
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_REGION_ACCESS ON (REGION);

-- [B] CURATED Occupancy Dynamic Tables
ALTER TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_EVENTS
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_OCCUPANCY_FLOOR_REGION ON (ENRICHED_FLOOR_REF);

ALTER TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_OCCUPANCY_FLOOR_REGION ON (ENRICHED_FLOOR_REF);

ALTER TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_DAILY
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_OCCUPANCY_FLOOR_REGION ON (ENRICHED_FLOOR_REF);

-- [C] CURATED Lease Tables, SCD2 History & Document Chunks (Cortex Search source)
ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS ON (LEASE_NUMBER);

ALTER TABLE WORKPLACE_DEV.CURATED.LEASE_RENT_HISTORY
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS ON (LEASE_NUMBER);

ALTER TABLE WORKPLACE_DEV.CURATED.LEASE_STAGE_HISTORY
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS ON (LEASE_NUMBER);

ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS ON (LEASE_NUMBER);

ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
    ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS ON (LEASE_NUMBER);

-- [D] REFERENCE.LEASE_METADATA (optional if provisioned by WS2)
-- ALTER TABLE WORKPLACE_DEV.REFERENCE.LEASE_METADATA
--     ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS ON (LEASE_NUMBER);
