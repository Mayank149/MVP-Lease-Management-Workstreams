-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 00_ws4_prereq_grants_by_admin.sql
-- Purpose: Additive, one-time prerequisite grants required by WS4 capabilities
--          that were not included in WS1's initial scripts:
--            1. MODIFY on SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT so ROLE_WS4_AGENTS
--               can register/update agents in Snowflake Intelligence without
--               requiring ACCOUNTADMIN on every agent deployment.
--            2. Enable CHANGE_TRACKING = TRUE on CURATED.DT_LEASE_CHUNKS (and
--               verify base tables) so ROLE_WS4_AGENTS can build Cortex Search
--               over WS3's Dynamic Table without "Insufficient privileges to
--               automatically enable CHANGE_TRACKING".
--            3. Verify SNOWFLAKE.CORTEX_USER (and optional granular Cortex
--               roles) and cross-region inference availability.
--
-- IMPORTANT: Does NOT modify any WS1 or WS3 script or ownership boundary.
-- Required Role: ACCOUNTADMIN (run once by Guna / Account Admin before WS4)
-- ============================================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- 1. Allow ROLE_WS4_AGENTS to register/manage agents in Snowflake Intelligence
--    (WS1 07_snowflake_intelligence.sql granted USAGE; ADD AGENT requires MODIFY)
GRANT MODIFY ON SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT
  TO ROLE ROLE_WS4_AGENTS;

-- 2. Ensure CHANGE_TRACKING is enabled on WS3's DT_LEASE_CHUNKS so WS4's
--    CREATE CORTEX SEARCH SERVICE does not fail trying to alter a WS3 object
ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
  SET CHANGE_TRACKING = TRUE;

-- 3. Verify Cortex AI roles & region availability
SHOW GRANTS TO ROLE ROLE_WS4_AGENTS;
SHOW GRANTS TO ROLE ROLE_PERSONA_BASE;
SHOW PARAMETERS LIKE 'CORTEX_ENABLED_CROSS_REGION' IN ACCOUNT;

-- Optional: If your account restricts Cortex via granular database roles in
-- addition to SNOWFLAKE.CORTEX_USER, uncomment as needed:
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_AGENT_USER   TO ROLE ROLE_WS4_AGENTS;
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_AGENT_USER   TO ROLE ROLE_PERSONA_BASE;
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_WS4_AGENTS;
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_PERSONA_BASE;
-- GRANT DATABASE ROLE SNOWFLAKE.CORTEX_EMBED_USER   TO ROLE ROLE_WS4_AGENTS;
