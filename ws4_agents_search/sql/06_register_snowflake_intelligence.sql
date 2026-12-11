-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 06_register_snowflake_intelligence.sql
-- Purpose: Publish WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT to Snowflake
--          Intelligence (SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT) and confirm
--          USAGE grants for ROLE_PERSONA_BASE & ROLE_WS5_GOVERNANCE.
--
-- Prerequisite:
--   Run 00_ws4_prereq_grants_by_admin.sql once as ACCOUNTADMIN so
--   ROLE_WS4_AGENTS holds MODIFY on SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT.
--
-- Required Role: ROLE_WS4_AGENTS
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- 1. Ensure Persona & Governance roles have USAGE on the agent & search service
--    (reinforces WS1 future grants after CREATE OR REPLACE AGENT)
GRANT USAGE ON AGENT WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT
  TO ROLE ROLE_PERSONA_BASE;
GRANT USAGE ON AGENT WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT
  TO ROLE ROLE_WS5_GOVERNANCE;

-- 2. Register agent with Snowflake Intelligence top-level UI object
--    NOTE: If SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT was not initialized in SQL
--    on your Snowflake release, see ws4_agents_search/docs/SNOWFLAKE_ISSUES_AND_FIXES.md
--    to bind the agent via Snowsight -> AI & ML -> Snowflake Intelligence.
ALTER SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT
  ADD AGENT WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT;

-- 3. Verify registration
SHOW SNOWFLAKE INTELLIGENCES;
SHOW GRANTS ON AGENT WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT;
