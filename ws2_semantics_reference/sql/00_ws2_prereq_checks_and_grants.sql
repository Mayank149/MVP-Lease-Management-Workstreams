-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 00_ws2_prereq_checks_and_grants.sql
-- Purpose: Non-destructive preflight checks for WS2 (M0/M1/M3 readiness):
--   1. Verify ROLE_WS2_SEMANTICS, WH_WORKPLACE_APP_XS, and WORKPLACE_DEV access
--   2. Verify WS3 CURATED source objects exist and are readable
--   3. Document one-time ADMIN commands if account lacks Cortex Analyst or
--      Semantic View privileges (without modifying WS1/WS3 scripts)
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- 1. Verify caller role, warehouse, and owned schemas
SELECT
    CURRENT_USER()              AS current_user_name,
    UPPER(TRIM(CURRENT_USER())) AS normalized_user_name,
    CURRENT_ROLE()              AS active_role,
    CURRENT_WAREHOUSE()         AS active_warehouse,
    CURRENT_DATABASE()          AS active_database,
    CURRENT_VERSION()           AS snowflake_version,
    CURRENT_REGION()            AS snowflake_region;

SHOW SCHEMAS LIKE 'REFERENCE' IN DATABASE WORKPLACE_DEV;
SHOW SCHEMAS LIKE 'SEMANTIC'  IN DATABASE WORKPLACE_DEV;
SHOW SCHEMAS LIKE 'CURATED'   IN DATABASE WORKPLACE_DEV;

-- 2. Verify WS3 CURATED handoff objects are visible to ROLE_WS2_SEMANTICS
SHOW DYNAMIC TABLES IN SCHEMA WORKPLACE_DEV.CURATED;
SHOW TABLES         IN SCHEMA WORKPLACE_DEV.CURATED;
SHOW VIEWS          IN SCHEMA WORKPLACE_DEV.CURATED;

-- Quick non-destructive row count check on WS3 upstream datasets
SELECT 'CURATED.DT_DESK_INVENTORY'           AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.DT_DESK_INVENTORY
UNION ALL
SELECT 'CURATED.DT_SPACE_CAPACITY'           AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.DT_SPACE_CAPACITY
UNION ALL
SELECT 'CURATED.DT_OCCUPANCY_HOURLY'         AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY
UNION ALL
SELECT 'CURATED.DT_LEASES_CURRENT'           AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT
UNION ALL
SELECT 'CURATED.LEASE_RENT_HISTORY'          AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.LEASE_RENT_HISTORY
UNION ALL
SELECT 'CURATED.LEASE_STAGE_HISTORY'         AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.LEASE_STAGE_HISTORY
UNION ALL
SELECT 'CURATED.DT_LEASE_DOCUMENTS_STRUCTURED' AS object_name, COUNT(*) AS row_count FROM WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED;

-- 3. Inspect unreconciled source location codes published by WS3
SELECT *
FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS
ORDER BY SOURCE_SYSTEM, SOURCE_FLOOR_CODE;

-- ============================================================================
-- OPTIONAL ONE-TIME ADMIN PREREQUISITES (Run ONLY if Semantic Views or
-- Cortex Analyst fail with privilege/region errors; requires ACCOUNTADMIN)
-- ============================================================================
/*
USE ROLE ACCOUNTADMIN;

-- If Cortex Analyst / cross-region inference is not enabled in your region:
ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';

-- If your Snowflake release uses granular Cortex database roles:
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_WS2_SEMANTICS;
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_WS4_AGENTS;
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_PERSONA_BASE;

-- If WS1 step 05 skipped FUTURE SEMANTIC VIEWS grants on an older bundle,
-- grant future semantic view access once the feature is enabled:
USE ROLE SECURITYADMIN;
GRANT SELECT, REFERENCES ON FUTURE SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC TO ROLE ROLE_WS4_AGENTS;
GRANT SELECT, REFERENCES ON FUTURE SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC TO ROLE ROLE_WS5_GOVERNANCE;
GRANT SELECT, REFERENCES ON FUTURE SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC TO ROLE ROLE_PERSONA_BASE;
*/
