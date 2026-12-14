-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 07_ws5_governance_hooks.sql
-- Purpose: Non-invasive WS5 (Mayank · Governance & Evaluation) integration
--          views and sync helper for GOVERNANCE.ANSWER_LOG / FEEDBACK_LOG.
--
-- IMPORTANT BOUNDARY RULE:
--   WS4 does NOT create tables or policies in WORKPLACE_DEV.GOVERNANCE.
--   WS4 exposes auditable trace/query_id/freshness/feedback views in
--   WORKPLACE_DEV.AI and provides a guarded sync procedure template once WS5
--   creates GOVERNANCE.ANSWER_LOG and GOVERNANCE.FEEDBACK_LOG.
--
-- Required Role: ROLE_WS4_AGENTS
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA AI;

-- 1. Ensure WS5 has read access to WS4 trace & feedback export views
GRANT SELECT ON VIEW WORKPLACE_DEV.AI.V_AGENT_TRACE_EXPORT     TO ROLE ROLE_WS5_GOVERNANCE;
GRANT SELECT ON VIEW WORKPLACE_DEV.AI.V_AGENT_FEEDBACK_SUMMARY TO ROLE ROLE_WS5_GOVERNANCE;

-- 2. Unified Evaluation Evidence View (WS4 traces + query correlation ready for WS5)
CREATE OR REPLACE VIEW WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE
  COMMENT = 'WS4 -> WS5 Contract: Traceable execution evidence (user, role, question, answer, query_ids, semantic_version, freshness, feedback).'
AS
SELECT
    TRACE_ID,
    THREAD_ID,
    TURN_COUNT,
    REQUEST_ID,
    USER_NAME,
    USER_ROLE,
    AGENT_NAME,
    QUESTION_TEXT,
    ANSWER_TEXT,
    ANSWER_STATUS,
    TOOLS_INVOKED,
    SQL_QUERY_IDS,
    SEMANTIC_VIEWS_USED,
    SEMANTIC_VERSION,
    FRESHNESS_STATUS,
    LATEST_OCCUPANCY_EVENT_UTC,
    LATEST_LEASE_UPDATE_UTC,
    LATEST_DOCUMENT_PARSED_UTC,
    LATENCY_MS,
    CREATED_AT_UTC,
    FEEDBACK_ID,
    FEEDBACK_IS_POSITIVE,
    FEEDBACK_CATEGORY,
    FEEDBACK_COMMENT
FROM WORKPLACE_DEV.AI.V_AGENT_TRACE_EXPORT;

GRANT SELECT ON VIEW WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE TO ROLE ROLE_WS5_GOVERNANCE;

-- 3. Inspect whether WS5 has created GOVERNANCE tables/procedures yet (non-destructive)
SHOW TABLES IN SCHEMA WORKPLACE_DEV.GOVERNANCE;
SHOW PROCEDURES IN SCHEMA WORKPLACE_DEV.GOVERNANCE;

-- 4. Handoff pattern for WS5 (Mayank):
--    Option A (Recommended, zero coupling): WS5 reads directly from
--      WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE into GOVERNANCE.ANSWER_LOG.
--    Option B: If WS5 exposes GOVERNANCE.SP_RECORD_ANSWER_LOG(...), WS4's
--      SP_LOG_AGENT_TRACE can invoke it directly via WS1's USAGE grant on
--      FUTURE PROCEDURES IN SCHEMA WORKPLACE_DEV.GOVERNANCE.
SELECT
    COUNT(*)                                    AS total_traces_logged,
    COUNT_IF(ANSWER_STATUS = 'ANSWERED')        AS answered_count,
    COUNT_IF(ANSWER_STATUS LIKE 'REFUSED_%')    AS refused_count,
    COUNT_IF(FEEDBACK_ID IS NOT NULL)           AS feedback_linked_count
FROM WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE;
