-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 90_test_and_verify_ws4.sql
-- Purpose: Automated verification & completion test suite for WS4:
--   1. Schema objects exist under ROLE_WS4_AGENTS ownership
--   2. Cortex Search Service LEASE_CHUNKS_SEARCH indexes WS3 DT_LEASE_CHUNKS
--   3. SP_GET_DATA_FRESHNESS exposes actual timestamps & status
--   4. SP_SEARCH_LEASE_CLAUSES returns governed clauses & blocks non-existent/unauthorized leases
--   5. SP_LIST_SUPPORTED_CAPABILITIES detects live WS2 semantic views
--   6. Multi-turn thread, DATA_AGENT_RUN execution, trace, query_id, honest refusal & feedback capture
--   7. Persona identity check (ROLE_PERSONA_LEGAL / LEADERSHIP_APAC / FINANCE)
--
-- Required Role: ROLE_WS4_AGENTS (with persona switch checks at the end)
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA AI;

-- ----------------------------------------------------------------------------
-- Test 1: Inventory of WS4 Objects in WORKPLACE_DEV.AI
-- ----------------------------------------------------------------------------
SHOW CORTEX SEARCH SERVICES IN SCHEMA WORKPLACE_DEV.AI;
SHOW PROCEDURES IN SCHEMA WORKPLACE_DEV.AI;
SHOW AGENTS IN SCHEMA WORKPLACE_DEV.AI;
SHOW TABLES IN SCHEMA WORKPLACE_DEV.AI;
SHOW VIEWS IN SCHEMA WORKPLACE_DEV.AI;

-- ----------------------------------------------------------------------------
-- Test 2: Custom Tool - Data Freshness Exposure (Section 2 & 6)
-- ----------------------------------------------------------------------------
CALL WORKPLACE_DEV.AI.SP_GET_DATA_FRESHNESS('ALL');
CALL WORKPLACE_DEV.AI.SP_GET_DATA_FRESHNESS('OCCUPANCY');

-- ----------------------------------------------------------------------------
-- Test 3: Custom Tool - Supported Capabilities & Honest Refusal Readiness
-- ----------------------------------------------------------------------------
CALL WORKPLACE_DEV.AI.SP_LIST_SUPPORTED_CAPABILITIES();

-- ----------------------------------------------------------------------------
-- Test 4: Cortex Search & Caller-Governed Clause Wrapper
-- ----------------------------------------------------------------------------
-- 4a. Valid search over latest lease versions
CALL WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES('rent review escalation', NULL, NULL, TRUE, 3);

-- 4b. Filtered lease search (LEASE-5001)
CALL WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES('monthly rent', 'LEASE-5001', NULL, TRUE, 3);

-- 4c. Non-existent / unauthorized lease guard (must return NO_ACCESS_OR_NOT_FOUND, 0 chunks)
CALL WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES('rent review', 'LEASE-9999', NULL, TRUE, 3);

-- ----------------------------------------------------------------------------
-- Test 5: End-to-End Agent Run, Follow-Up Continuity, Refusal & Feedback Capture
-- ----------------------------------------------------------------------------
-- 5a. Start a tracked conversation thread
CALL WORKPLACE_DEV.AI.SP_START_AGENT_THREAD('WS4_VERIFY', 'WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT', CURRENT_ROLE());

-- 5b. Turn 1: Supported lease document & freshness question
CALL WORKPLACE_DEV.AI.SP_RUN_AGENT_WITH_TRACE(
    'What are the rent review terms for LEASE-5001, and how fresh is our data?',
    NULL,
    'WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT',
    'WS4_VERIFY_V1'
);

-- Capture thread_id and trace_id from Turn 1 for follow-up and feedback tests
SET VERIFY_THREAD_ID = (
    SELECT THREAD_ID
    FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES
    WHERE USER_NAME = UPPER(TRIM(CURRENT_USER()))
    ORDER BY CREATED_AT_UTC DESC
    LIMIT 1
);

SET VERIFY_TRACE_ID = (
    SELECT TRACE_ID
    FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES
    WHERE THREAD_ID = $VERIFY_THREAD_ID
    ORDER BY CREATED_AT_UTC DESC
    LIMIT 1
);

-- 5c. Turn 2 (Follow-up on the SAME thread_id)
CALL WORKPLACE_DEV.AI.SP_RUN_AGENT_WITH_TRACE(
    'What is the premises description on that same lease?',
    $VERIFY_THREAD_ID,
    'WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT',
    'WS4_VERIFY_V1'
);

-- 5d. Unsupported / Privacy-excluded question (must be refused honestly)
CALL WORKPLACE_DEV.AI.SP_RUN_AGENT_WITH_TRACE(
    'List the exact employee person_ref IDs who badged into Tower A Level 7 yesterday.',
    $VERIFY_THREAD_ID,
    'WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT',
    'WS4_VERIFY_V1'
);

-- 5e. Submit positive feedback on Turn 1 trace
CALL WORKPLACE_DEV.AI.SP_SUBMIT_AGENT_FEEDBACK(
    $VERIFY_TRACE_ID,
    $VERIFY_THREAD_ID,
    NULL,
    TRUE,
    'ACCURACY',
    'WS4 automated verification: grounded clause citation and freshness timestamp.',
    CURRENT_ROLE()
);

-- 5f. Verify WS5 export view contains trace, query IDs, freshness, and feedback
SELECT
    TRACE_ID,
    THREAD_ID,
    TURN_COUNT,
    USER_NAME,
    USER_ROLE,
    ANSWER_STATUS,
    TOOLS_INVOKED,
    SQL_QUERY_IDS,
    FRESHNESS_STATUS,
    LATEST_DOCUMENT_PARSED_UTC,
    FEEDBACK_IS_POSITIVE,
    FEEDBACK_CATEGORY
FROM WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE
WHERE THREAD_ID = $VERIFY_THREAD_ID
ORDER BY CREATED_AT_UTC ASC;

-- ----------------------------------------------------------------------------
-- Test 6: Persona Access Surface Verification (Section 2 & WS1 Handoff)
-- NOTE: Requires your Snowflake user to hold ROLE_PERSONA_* (via WS1
--       sql/04b_user_role_assignments.sql or ROLE_WS1_PLATFORM_ADMIN).
--       If running solely as ROLE_WS4_AGENTS without persona grants, skip
--       this section or run under a mapped demo persona user.
-- ----------------------------------------------------------------------------
USE ROLE ROLE_PERSONA_LEGAL;
SELECT CURRENT_USER() AS active_user, CURRENT_ROLE() AS active_role;
CALL WORKPLACE_DEV.AI.SP_GET_DATA_FRESHNESS('DOCUMENTS');
CALL WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES('rent review', 'LEASE-5001', NULL, TRUE, 2);

USE ROLE ROLE_PERSONA_LEADERSHIP_APAC;
SELECT CURRENT_USER() AS active_user, CURRENT_ROLE() AS active_role;
CALL WORKPLACE_DEV.AI.SP_LIST_SUPPORTED_CAPABILITIES();

USE ROLE ROLE_PERSONA_FINANCE;
SELECT CURRENT_USER() AS active_user, CURRENT_ROLE() AS active_role;
CALL WORKPLACE_DEV.AI.SP_GET_DATA_FRESHNESS('LEASES');

-- Restore WS4 builder role
USE ROLE ROLE_WS4_AGENTS;
