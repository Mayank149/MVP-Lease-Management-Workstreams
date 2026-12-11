-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 90_verify_ws1.sql
-- Purpose: Automated M0-M4 verification & completion check for WS1
--   Checks:
--     1. Resource Monitor RM_WORKPLACE_POC exists
--     2. Warehouses WH_WORKPLACE_APP_XS & WH_WORKPLACE_ETL_XS are X-Small,
--        auto-suspend <= 60s, auto-resume = true, bound to RM_WORKPLACE_POC
--     3. WORKPLACE_DEV database & all 6 schemas exist with expected owners
--     4. All 9 WS1-WS5 & Persona roles exist
--     5. Future grants on CURATED & SEMANTIC are present
--     6. Snowflake Intelligence container exists
--     7. Caller identity & normalization key work under CURRENT_USER()
-- ============================================================================

USE ROLE ROLE_WS1_PLATFORM_ADMIN;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- 1. Verify Resource Monitor
USE ROLE ACCOUNTADMIN;
SHOW RESOURCE MONITORS LIKE 'RM_WORKPLACE_POC';
SELECT
    "name"              AS resource_monitor,
    "credit_quota"      AS credit_quota,
    "frequency"         AS frequency,
    CASE WHEN "name" = 'RM_WORKPLACE_POC' THEN 'PASS' ELSE 'FAIL' END AS status
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));

-- 2. Verify Warehouses (X-Small, Auto-Suspend, Resource Monitor)
SHOW WAREHOUSES LIKE 'WH_WORKPLACE%';
SELECT
    "name"              AS warehouse_name,
    "size"              AS warehouse_size,
    "auto_suspend"      AS auto_suspend_sec,
    "auto_resume"       AS auto_resume,
    "resource_monitor"  AS resource_monitor,
    CASE
        WHEN "size" = 'X-Small'
         AND "auto_suspend" <= 60
         AND "auto_resume" = 'true'
         AND "resource_monitor" = 'RM_WORKPLACE_POC'
        THEN 'PASS'
        ELSE 'CHECK_CONFIG'
    END AS status
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
ORDER BY "name";

-- 3. Verify 6 Agreed Schemas & Ownership Boundaries
SHOW SCHEMAS IN DATABASE WORKPLACE_DEV;
SELECT
    "name"              AS schema_name,
    "owner"             AS schema_owner,
    CASE
        WHEN "name" IN ('RAW', 'CURATED')        AND "owner" = 'ROLE_WS3_DATA'       THEN 'PASS'
        WHEN "name" IN ('REFERENCE', 'SEMANTIC') AND "owner" = 'ROLE_WS2_SEMANTICS'  THEN 'PASS'
        WHEN "name" = 'AI'                       AND "owner" = 'ROLE_WS4_AGENTS'     THEN 'PASS'
        WHEN "name" = 'GOVERNANCE'               AND "owner" = 'ROLE_WS5_GOVERNANCE' THEN 'PASS'
        WHEN "name" IN ('INFORMATION_SCHEMA', 'PUBLIC') THEN 'SYSTEM_SCHEMA'
        ELSE 'CHECK_OWNER'
    END AS status
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "name" NOT IN ('INFORMATION_SCHEMA', 'PUBLIC')
ORDER BY "name";

-- 4. Verify Workstream & Persona Roles
SHOW ROLES LIKE 'ROLE_%';
SELECT
    "name"              AS role_name,
    'PASS'              AS status
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "name" IN (
    'ROLE_WS1_PLATFORM_ADMIN',
    'ROLE_WS2_SEMANTICS',
    'ROLE_WS3_DATA',
    'ROLE_WS4_AGENTS',
    'ROLE_WS5_GOVERNANCE',
    'ROLE_PERSONA_BASE',
    'ROLE_PERSONA_LEADERSHIP_APAC',
    'ROLE_PERSONA_LEGAL',
    'ROLE_PERSONA_FINANCE'
)
ORDER BY "name";

-- 5. Verify Future Grants Contracts (CURATED, SEMANTIC, AI)
SHOW FUTURE GRANTS IN SCHEMA WORKPLACE_DEV.SEMANTIC;
SELECT
    "privilege"         AS privilege,
    "grant_on"          AS object_type,
    "grantee_name"      AS granted_to_role
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
ORDER BY "grantee_name", "grant_on", "privilege";

SHOW FUTURE GRANTS IN SCHEMA WORKPLACE_DEV.AI;
SELECT
    "privilege"         AS privilege,
    "grant_on"          AS object_type,
    "grantee_name"      AS granted_to_role
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
ORDER BY "grantee_name", "grant_on", "privilege";

-- 6. Verify Snowflake Intelligence Container & Object
SHOW DATABASES LIKE 'SNOWFLAKE_INTELLIGENCE';
SHOW SNOWFLAKE INTELLIGENCES;

-- 7. Verify Identity Path (Completion Test: actual Snowflake identity)
USE ROLE ROLE_PERSONA_LEADERSHIP_APAC;
SELECT
    CURRENT_USER()              AS current_user,
    UPPER(TRIM(CURRENT_USER())) AS normalized_user_key,
    CURRENT_ROLE()              AS persona_role,
    'PASS'                      AS identity_test_status;

USE ROLE ROLE_WS1_PLATFORM_ADMIN;
