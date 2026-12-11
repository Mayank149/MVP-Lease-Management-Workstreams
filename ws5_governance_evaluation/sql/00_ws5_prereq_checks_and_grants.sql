-- ============================================================================
-- WS5 (Mayank Bansal · Governance and Evaluation)
-- File: 00_ws5_prereq_checks_and_grants.sql
-- Purpose:
--   1. Read-only preflight checks for Snowflake Edition (Enterprise+ required
--      for Row Access Policies, Masking Policies, and Object Tagging),
--      account-level governance privileges, and upstream WS1/WS2/WS3/WS4 objects.
--   2. Non-invasive additive grants so WS5 can read WS4 trace/feedback views
--      and WS2/WS3/WS4 can inspect governance readiness without modifying
--      upstream workstream scripts.
--
-- Required Role:
--   - Section 1: ROLE_WS5_GOVERNANCE (read-only checks)
--   - Section 2: ACCOUNTADMIN (only if WS1 step 05 grants were not yet run)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Preflight Environment & Privilege Checks (ROLE_WS5_GOVERNANCE)
-- ----------------------------------------------------------------------------
USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

SELECT
    CURRENT_ACCOUNT()                       AS ACCOUNT_LOCATOR,
    CURRENT_REGION()                        AS CLOUD_REGION,
    CURRENT_VERSION()                       AS SNOWFLAKE_VERSION,
    CURRENT_USER()                          AS RAW_CURRENT_USER,
    UPPER(TRIM(CURRENT_USER()))             AS NORMALIZED_USER_KEY,
    CURRENT_ROLE()                          AS ACTIVE_ROLE,
    CURRENT_WAREHOUSE()                     AS ACTIVE_WAREHOUSE,
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ      AS CHECKED_AT_UTC;

-- Verify schema ownership & upstream visibility
SHOW SCHEMAS IN DATABASE WORKPLACE_DEV;
SHOW GRANTS TO ROLE ROLE_WS5_GOVERNANCE;

-- Verify upstream WS2, WS3, WS4 objects exist before attaching policies/evals
SELECT
    TABLE_SCHEMA,
    TABLE_NAME,
    TABLE_TYPE
FROM WORKPLACE_DEV.INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA IN ('RAW', 'CURATED', 'REFERENCE', 'SEMANTIC', 'AI', 'GOVERNANCE')
ORDER BY TABLE_SCHEMA, TABLE_TYPE, TABLE_NAME;

-- ----------------------------------------------------------------------------
-- 2. Optional One-Time Admin Verification / Additive Grants
--    (Safe/idempotent if WS1 05_grants_and_contracts.sql already ran;
--     run only if ROLE_WS5_GOVERNANCE lacks APPLY privileges or trace access.)
-- ----------------------------------------------------------------------------
-- USE ROLE ACCOUNTADMIN;
-- GRANT APPLY ROW ACCESS POLICY ON ACCOUNT TO ROLE ROLE_WS5_GOVERNANCE;
-- GRANT APPLY MASKING POLICY    ON ACCOUNT TO ROLE ROLE_WS5_GOVERNANCE;
-- GRANT APPLY TAG               ON ACCOUNT TO ROLE ROLE_WS5_GOVERNANCE;
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER TO ROLE ROLE_WS5_GOVERNANCE;
-- GRANT DATABASE ROLE SNOWFLAKE.GOVERNANCE_VIEWER TO ROLE ROLE_WS5_GOVERNANCE;
-- USE ROLE ROLE_WS5_GOVERNANCE;
