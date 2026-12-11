-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 01_cortex_search_lease_chunks.sql
-- Purpose: Create the Cortex Search Service over WS3's CURATED.DT_LEASE_CHUNKS
--          inside WORKPLACE_DEV.AI.
--
-- Naming alignment:
--   Matches WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH referenced in WS1's
--   sql/optional_m3/09_mcp_server_setup.sql and docs/HANDOFF_CONTRACT.md.
--
-- Security architecture note (Section 6 · Security Demonstration):
--   Cortex Search indexes run with Owner's Rights. Therefore, the Cortex Agent
--   invokes WS4's EXECUTE AS CALLER wrapper (SP_SEARCH_LEASE_CLAUSES in 02_*)
--   which filters by the caller's Row-Access-Policy-governed leases BEFORE and
--   AFTER calling SEARCH_PREVIEW, preventing unauthorized clause leakage.
--
-- Required Role: ROLE_WS4_AGENTS
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA AI;

-- 1. Create Cortex Search Service over WS3's paragraph-level lease chunks
CREATE OR REPLACE CORTEX SEARCH SERVICE WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH
  ON CHUNK_TEXT
  PRIMARY KEY (CHUNK_ID)
  ATTRIBUTES
    LEASE_NUMBER,
    DOCUMENT_VERSION,
    IS_LATEST_VERSION,
    FILE_NAME,
    BUILDING_EXTRACTED,
    FLOOR_EXTRACTED,
    PREMISES_EXTRACTED,
    CHUNK_INDEX,
    CHUNK_SECTION,
    PARSED_AT
  WAREHOUSE = WH_WORKPLACE_APP_XS
  TARGET_LAG = '5 minutes'
  COMMENT = 'WS4: Semantic + keyword Cortex Search index over WS3 CURATED.DT_LEASE_CHUNKS.'
AS
SELECT
    CHUNK_ID,
    LEASE_NUMBER,
    DOCUMENT_VERSION,
    IS_LATEST_VERSION,
    FILE_NAME,
    BUILDING_EXTRACTED,
    FLOOR_EXTRACTED,
    PREMISES_EXTRACTED,
    CHUNK_INDEX,
    CHUNK_SECTION,
    CHUNK_TEXT,
    PARSED_AT
FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
WHERE NULLIF(TRIM(CHUNK_TEXT), '') IS NOT NULL;

-- 2. Verify search service metadata & readiness
SHOW CORTEX SEARCH SERVICES LIKE 'LEASE_CHUNKS_SEARCH' IN SCHEMA WORKPLACE_DEV.AI;

-- 3. Smoke-test SEARCH_PREVIEW as ROLE_WS4_AGENTS
SELECT PARSE_JSON(
    SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH',
        '{
            "query": "rent review monthly rent Level 7",
            "columns": ["CHUNK_ID", "LEASE_NUMBER", "DOCUMENT_VERSION", "IS_LATEST_VERSION", "CHUNK_SECTION", "CHUNK_TEXT"],
            "filter": {"@eq": {"IS_LATEST_VERSION": true}},
            "limit": 3
        }'
    )
) AS sample_search_preview;
