-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 07_ws3_ws4_ws5_integration_hooks.sql
-- Purpose: Connect WS2 cleanly to WS1, WS3, WS4, and WS5 without modifying
--          other workstreams' scripts:
--            - WS1: Verifies role/warehouse & reinforces SV_* grants (MCP/Personas)
--            - WS3: Grants SP_SYNC_SPACE_MASTER_FROM_CURATED & refreshes capacity
--            - WS4: Verifies all 3 SV_* exist for 05_attach_ws2_semantic_views.sql
--            - WS5: Verifies RAP/Masking anchor columns & metric/test-case readiness
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- ----------------------------------------------------------------------------
-- 1. WS3 Connection: Grant & Sync Reference Capacity from CURATED
-- ----------------------------------------------------------------------------
GRANT USAGE ON PROCEDURE WORKPLACE_DEV.REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED()
    TO ROLE ROLE_WS3_DATA;

CALL WORKPLACE_DEV.REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED();

-- ----------------------------------------------------------------------------
-- 2. WS1 / WS4 / WS5 / Persona Connection: Explicit Semantic View Grants
--    Ensures WS4 (Agent), WS1 (optional MCP), WS5 (Eval), and Personas can
--    query all 3 Semantic Views even if FUTURE SEMANTIC VIEWS was skipped.
-- ----------------------------------------------------------------------------
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION TO ROLE ROLE_WS4_AGENTS;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION TO ROLE ROLE_WS5_GOVERNANCE;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION TO ROLE ROLE_PERSONA_BASE;

GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_LEASING     TO ROLE ROLE_WS4_AGENTS;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_LEASING     TO ROLE ROLE_WS5_GOVERNANCE;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_LEASING     TO ROLE ROLE_PERSONA_BASE;

GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE   TO ROLE ROLE_WS4_AGENTS;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE   TO ROLE ROLE_WS5_GOVERNANCE;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE   TO ROLE ROLE_PERSONA_BASE;

-- ----------------------------------------------------------------------------
-- 3. WS2 Handoff & Cross-Workstream Readiness View
--    Exposes live WS2 + WS3 crosswalk + WS5 policy-anchor status in one query.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_WS2_HANDOFF_STATUS
  COMMENT = 'WS2 Handoff Status: Exposes approved metric count, test question coverage, and unmapped location count.'
AS
SELECT
    'v1.0.0'                                                              AS SEMANTIC_VERSION,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.BUILDINGS WHERE IS_ACTIVE) AS ACTIVE_BUILDINGS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS WHERE IS_ACTIVE)    AS ACTIVE_FLOORS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK WHERE IS_ACTIVE) AS FLOOR_CROSSWALK_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.LEASE_METADATA WHERE IS_ACTIVE)  AS LEASE_METADATA_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS WHERE APPROVAL_STATUS = 'APPROVED') AS APPROVED_METRICS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS) AS VERIFIED_TEST_QUESTIONS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS WHERE MAPPING_STATUS = 'UNMAPPED') AS UNMAPPED_SOURCE_CODES_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.CURATED.V_DATA_FRESHNESS_SUMMARY) AS WS3_FRESHNESS_DATASETS_COUNT,
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ                                    AS CHECKED_AT_UTC;

SELECT * FROM WORKPLACE_DEV.SEMANTIC.V_WS2_HANDOFF_STATUS;

-- ----------------------------------------------------------------------------
-- 4. Verify WS4 & WS5 Visibility from WS2
-- ----------------------------------------------------------------------------
-- Confirm all 3 Semantic Views are visible for WS4 05_attach_ws2_semantic_views.sql
SHOW SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;

-- Confirm WS5 governance metadata visibility (succeeds once WS5 step 02 runs)
SHOW TABLES IN SCHEMA WORKPLACE_DEV.GOVERNANCE;

-- ----------------------------------------------------------------------------
-- 5. Exact Next-Step Commands to Activate Downstream Connections
-- ----------------------------------------------------------------------------
-- [WS3 · Pawani]:
--   (Optional) Uncomment V_OCCUPANCY_HOURLY_CANONICAL in:
--     ws3_data_freshness/sql/08_reference_integration_hooks.sql
--
-- [WS4 · Surya] (Required to attach SV_UTILISATION, SV_LEASING, SV_WORKPLACE):
--   Run as ROLE_WS4_AGENTS:
--     ws4_agents_search/sql/05_attach_ws2_semantic_views.sql
--   Or via PowerShell:
--     .\ws4_agents_search\scripts\deploy_ws4.ps1 -Connection "<name>" -Phase ws2_upgrade
--
-- [WS5 · Mayank] (Required to attach Row Access / Masking policies & run evals):
--   Run ws5_governance_evaluation/sql/02_classification_tags_and_masking.sql
--   through 06_evaluation_and_security_runner.sql (and 90_test_and_verify_ws5.sql).
