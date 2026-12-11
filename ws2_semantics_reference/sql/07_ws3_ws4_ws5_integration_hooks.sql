-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 07_ws3_ws4_ws5_integration_hooks.sql
-- Purpose: Non-invasive cross-workstream integration grants & handoff status
--          for WS3 (Pawani), WS4 (Surya), and WS5 (Mayank) without modifying
--          any WS1, WS3, or WS4 scripts.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- ----------------------------------------------------------------------------
-- 1. Explicit WS3 Reference Maintenance Grant (Section 3.2)
--    WS1 granted DML on REFERENCE tables to ROLE_WS3_DATA; also grant USAGE
--    on WS2's sync procedure so WS3 ETL can refresh SPACE_MASTER cleanly.
-- ----------------------------------------------------------------------------
GRANT USAGE ON PROCEDURE WORKPLACE_DEV.REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED()
    TO ROLE ROLE_WS3_DATA;

-- ----------------------------------------------------------------------------
-- 2. Explicit Semantic View Grants (Defense-in-depth alongside WS1 future grants)
--    Ensures WS4, WS5, and Personas can query SV_* even if WS1 step 05 had to
--    skip FUTURE SEMANTIC VIEWS on an older Snowflake bundle.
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
-- 3. WS2 Handoff Readiness View (Readable by WS3, WS4, WS5, and Personas)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_WS2_HANDOFF_STATUS
  COMMENT = 'WS2 Handoff Status: Exposes approved metric count, test question coverage, and unmapped location count.'
AS
SELECT
    'v1.0.0'                                                              AS SEMANTIC_VERSION,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.BUILDINGS WHERE IS_ACTIVE) AS ACTIVE_BUILDINGS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS WHERE IS_ACTIVE)    AS ACTIVE_FLOORS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK WHERE IS_ACTIVE) AS FLOOR_CROSSWALK_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS WHERE APPROVAL_STATUS = 'APPROVED') AS APPROVED_METRICS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS) AS VERIFIED_TEST_QUESTIONS_COUNT,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS WHERE MAPPING_STATUS = 'UNMAPPED') AS UNMAPPED_SOURCE_CODES_COUNT,
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ                                    AS CHECKED_AT_UTC;

SELECT * FROM WORKPLACE_DEV.SEMANTIC.V_WS2_HANDOFF_STATUS;

-- ----------------------------------------------------------------------------
-- 4. Downstream Workstream Activation Guide (Manual / Automated Next Steps)
-- ----------------------------------------------------------------------------
-- [WS3 · Pawani]:
--   Can now uncomment & run V_OCCUPANCY_HOURLY_CANONICAL in:
--     ws3_data_freshness/sql/08_reference_integration_hooks.sql
--
-- [WS4 · Surya]:
--   Run ws4_agents_search/sql/05_attach_ws2_semantic_views.sql (or
--   .\ws4_agents_search\scripts\deploy_ws4.ps1 -Phase ws2_upgrade)
--   to dynamically attach UtilisationAnalyst, LeasingAnalyst, and WorkplaceAnalyst
--   to WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT.
--
-- [WS5 · Mayank]:
--   - Inspect approved metric contracts in WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS
--   - Load evaluation seed cases from WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS
--   - Attach Row Access Policies to CURATED.* and/or REFERENCE.BUILDINGS (REGION)
--     & REFERENCE.LEASE_METADATA (LEASE_NUMBER); all SEMANTIC views & SV_*
--     automatically enforce them under the caller's role.
