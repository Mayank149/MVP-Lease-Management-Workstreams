-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 04b_user_role_assignments.sql
-- Purpose: Bind actual Snowflake usernames (CURRENT_USER()) to roles
-- IMPORTANT (Section 7.2):
--   - Use exact Snowflake usernames from SHOW USERS / CURRENT_USER()
--   - Do NOT assume email addresses and Snowflake usernames are identical
--   - Keep this file isolated so user mappings can be updated without
--     touching core RBAC or grant scripts.
-- Required Role: SECURITYADMIN
-- ============================================================================

USE ROLE SECURITYADMIN;

-- Inspect existing Snowflake users first to confirm exact NAME / LOGIN_NAME:
SHOW USERS;

-- ----------------------------------------------------------------------------
-- Uncomment and replace <SNOWFLAKE_USERNAME> with actual Snowflake usernames
-- ----------------------------------------------------------------------------

-- Workstream Owners
-- GRANT ROLE ROLE_WS1_PLATFORM_ADMIN TO USER "<GUNA_SNOWFLAKE_USER>";
-- GRANT ROLE ROLE_WS2_SEMANTICS      TO USER "<ISHITA_SNOWFLAKE_USER>";
-- GRANT ROLE ROLE_WS3_DATA           TO USER "<PAWANI_SNOWFLAKE_USER>";
-- GRANT ROLE ROLE_WS4_AGENTS         TO USER "<SURYA_SNOWFLAKE_USER>";
-- GRANT ROLE ROLE_WS5_GOVERNANCE     TO USER "<MAYANK_SNOWFLAKE_USER>";

-- Demo Persona Users (for M2/M4 security & persona demonstrations)
-- Note: Assign distinct test users (or test roles to evaluators) so
--       assigned vs unassigned Legal user tests are unambiguous.
-- GRANT ROLE ROLE_PERSONA_LEADERSHIP_APAC TO USER "<APAC_LEAD_USER>";
-- GRANT ROLE ROLE_PERSONA_LEGAL           TO USER "<LEGAL_ASSIGNED_USER>";
-- GRANT ROLE ROLE_PERSONA_LEGAL           TO USER "<LEGAL_UNASSIGNED_USER>";
-- GRANT ROLE ROLE_PERSONA_FINANCE         TO USER "<FINANCE_USER>";

-- Optional: Set safe default warehouse & namespace for team users
-- ALTER USER "<ISHITA_SNOWFLAKE_USER>" SET DEFAULT_ROLE = ROLE_WS2_SEMANTICS, DEFAULT_WAREHOUSE = WH_WORKPLACE_APP_XS, DEFAULT_NAMESPACE = WORKPLACE_DEV.SEMANTIC;
-- ALTER USER "<PAWANI_SNOWFLAKE_USER>" SET DEFAULT_ROLE = ROLE_WS3_DATA,      DEFAULT_WAREHOUSE = WH_WORKPLACE_ETL_XS, DEFAULT_NAMESPACE = WORKPLACE_DEV.CURATED;
-- ALTER USER "<SURYA_SNOWFLAKE_USER>"  SET DEFAULT_ROLE = ROLE_WS4_AGENTS,    DEFAULT_WAREHOUSE = WH_WORKPLACE_APP_XS, DEFAULT_NAMESPACE = WORKPLACE_DEV.AI;
-- ALTER USER "<MAYANK_SNOWFLAKE_USER>" SET DEFAULT_ROLE = ROLE_WS5_GOVERNANCE,DEFAULT_WAREHOUSE = WH_WORKPLACE_APP_XS, DEFAULT_NAMESPACE = WORKPLACE_DEV.GOVERNANCE;
