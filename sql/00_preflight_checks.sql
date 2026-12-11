-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 00_preflight_checks.sql
-- Purpose: Non-destructive preflight checks for M0 ("Ready to build")
--   - Verify current identity, active/available roles, region, account
--   - Check Cortex feature settings & database roles (CORTEX_USER, etc.)
--   - Check Snowflake Intelligence readiness and Enterprise governance notes
-- Safe to run repeatedly; performs read-only inspection only.
-- ============================================================================

-- 1. Caller identity & role check (used by WS1 + WS5 identity contract)
SELECT
    CURRENT_USER()                         AS raw_current_user,
    UPPER(TRIM(CURRENT_USER()))            AS normalized_current_user,
    CURRENT_ROLE()                         AS active_role,
    CURRENT_ACCOUNT()                      AS account_locator,
    CURRENT_ORGANIZATION_NAME()            AS org_name,
    CURRENT_ACCOUNT_NAME()                 AS account_name,
    CURRENT_REGION()                       AS snowflake_region,
    CURRENT_VERSION()                      AS snowflake_version,
    CURRENT_AVAILABLE_ROLES()              AS available_roles;

-- 2. Verify Cortex cross-region & AI parameters (run as ACCOUNTADMIN if permitted)
SHOW PARAMETERS LIKE 'CORTEX_ENABLED_CROSS_REGION' IN ACCOUNT;
SHOW PARAMETERS LIKE 'CORTEX_MODELS_ALLOWLIST' IN ACCOUNT;

-- 3. Inspect Cortex database roles available in shared SNOWFLAKE database
SHOW DATABASE ROLES IN DATABASE SNOWFLAKE;

-- Filter for Cortex roles specifically from the previous SHOW output:
SELECT
    "name"       AS database_role_name,
    "comment"    AS description
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "name" ILIKE '%CORTEX%';

-- 4. Check existing warehouses, databases, and resource monitors (avoid collisions)
SHOW RESOURCE MONITORS LIKE 'RM_WORKPLACE%';
SHOW WAREHOUSES LIKE 'WH_WORKPLACE%';
SHOW DATABASES LIKE 'WORKPLACE_DEV';
SHOW DATABASES LIKE 'SNOWFLAKE_INTELLIGENCE';

-- 5. Enterprise Edition governance feature readiness note:
--    Row Access Policies, Masking Policies, and Object Tags (used by WS5 in M2)
--    require Snowflake Enterprise Edition or higher.
--    Verify your edition in Snowsight -> Admin -> Billing & Terms, or via:
--    SELECT SYSTEM$GET_SNOWFLAKE_PLATFORM_INFO();
SELECT SYSTEM$GET_SNOWFLAKE_PLATFORM_INFO() AS platform_info;
