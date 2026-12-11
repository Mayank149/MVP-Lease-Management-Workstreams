-- ============================================================================
-- WS1 (Guna · Platform and Access) — OPTIONAL M3 EXTENSION
-- File: optional_m3/09_mcp_server_setup.sql
-- Purpose: Snowflake-managed MCP Server template if MCP access is required in M3
--          (Sections 2 & 5).
-- Prerequisites:
--   1. OAuth Security Integration created (08_oauth_ask_panel.sql)
--   2. WS2 Semantic Views & WS4 Cortex Search/Agents created in WORKPLACE_DEV
-- Required Role: ACCOUNTADMIN / ROLE_WS1_PLATFORM_ADMIN
-- ============================================================================

USE ROLE ACCOUNTADMIN;

-- 1. Bind OAuth authorization server to the AI schema (inherited by MCP servers)
/*
ALTER SCHEMA WORKPLACE_DEV.AI
  SET OAUTH_AUTHORIZATION_SERVER = SEC_INT_WORKPLACE_ASK_PANEL_OAUTH;

ALTER SCHEMA WORKPLACE_DEV.AI
  SET OAUTH_SCOPES_SUPPORTED = 'session:role:ROLE_PERSONA_LEADERSHIP_APAC,session:role:ROLE_PERSONA_LEGAL,session:role:ROLE_PERSONA_FINANCE';
*/

-- 2. Register Snowflake-managed MCP server exposing agreed WS2/WS4 capabilities
--    All invocations execute under the authenticated caller's Snowflake role
--    so WS5 Row Access & Masking policies remain enforced.
/*
CREATE OR REPLACE MCP SERVER WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_MCP
FROM SPECIFICATION $$
tools:
  - name: "workplace-utilisation-analyst"
    type: "CORTEX_ANALYST_MESSAGE"
    identifier: "WORKPLACE_DEV.SEMANTIC.SV_UTILISATION"
    description: "Answers structured workplace utilisation and capacity questions."
    title: "Workplace Utilisation Analyst"
  - name: "workplace-leasing-analyst"
    type: "CORTEX_ANALYST_MESSAGE"
    identifier: "WORKPLACE_DEV.SEMANTIC.SV_LEASING"
    description: "Answers structured lease and monthly rent questions."
    title: "Workplace Leasing Analyst"
  - name: "lease-document-search"
    type: "CORTEX_SEARCH_SERVICE_QUERY"
    identifier: "WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH"
    description: "Searches permission-filtered synthetic lease document clauses."
    title: "Lease Document Search"
$$;

GRANT USAGE ON MCP SERVER WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_MCP TO ROLE ROLE_PERSONA_BASE;
GRANT USAGE ON MCP SERVER WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_MCP TO ROLE ROLE_WS5_GOVERNANCE;
*/
