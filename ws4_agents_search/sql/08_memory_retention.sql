-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 08_memory_retention.sql
-- Purpose: Retention and flushing rules for the agent's persisted conversation
--          memory in WORKPLACE_DEV.AI (AGENT_THREADS, AGENT_INTERACTION_TRACES,
--          AGENT_FEEDBACK).
--
-- Memory layers and who enforces what:
--   1. Working memory (one turn)  -> discarded at the end of every turn (Python).
--   2. Thread memory (LLM context)-> local_trial_agent.MemoryPolicy:
--        retention: last 6 eligible turns, 1,500 chars/answer, 8,000 chars total;
--                   ERROR and REFUSED_UNSUPPORTED turns are never replayed.
--        flush:     role change, 60 min idle, 30 turns, or explicit New Chat / /new.
--   3. Persisted memory (this file):
--        a. Threads idle longer than IDLE_HOURS (default 24) are marked EXPIRED.
--        b. Threads idle longer than RETENTION_DAYS (default 30) are deleted
--           together with their traces and feedback, but ONLY when every trace /
--           feedback row is already copied to WS5 GOVERNANCE.ANSWER_LOG /
--           FEEDBACK_LOG, or is older than WS5's own retention for those logs
--           (read from GOVERNANCE.RETENTION_POLICY_CONFIG, default 90 days).
--           The audit record therefore always outlives the operational copy.
--
-- Safe by default: SP_APPLY_AGENT_MEMORY_RETENTION runs as a dry run unless
-- DRY_RUN => FALSE is passed. The nightly task in section 3 is opt-in.
--
-- Prerequisite grants (run once as ROLE_WS5_GOVERNANCE) so the WS4 owner role can
-- verify that rows were synced before it deletes them:
--   GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.ANSWER_LOG              TO ROLE ROLE_WS4_AGENTS;
--   GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.FEEDBACK_LOG            TO ROLE ROLE_WS4_AGENTS;
--   GRANT SELECT ON TABLE WORKPLACE_DEV.GOVERNANCE.RETENTION_POLICY_CONFIG TO ROLE ROLE_WS4_AGENTS;
--
-- Required Role: ROLE_WS4_AGENTS
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA AI;

-- ----------------------------------------------------------------------------
-- 1. Lifecycle view: thread age and retention state (for monitoring / WS5)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.AI.V_AGENT_MEMORY_LIFECYCLE
COMMENT = 'WS4: Thread memory lifecycle - idle age, turn count, status, and purge eligibility date.'
AS
SELECT
    t.THREAD_ID,
    t.USER_NAME,
    t.USER_ROLE,
    t.STATUS,
    t.TURN_COUNT,
    t.CREATED_AT_UTC,
    t.LAST_ACTIVE_AT_UTC,
    DATEDIFF('MINUTE', t.LAST_ACTIVE_AT_UTC, CONVERT_TIMEZONE('UTC', CURRENT_TIMESTAMP())::TIMESTAMP_NTZ) AS IDLE_MINUTES,
    DATEADD('DAY', 30, t.LAST_ACTIVE_AT_UTC) AS DEFAULT_PURGE_ELIGIBLE_AT_UTC
FROM WORKPLACE_DEV.AI.AGENT_THREADS AS t;

-- ----------------------------------------------------------------------------
-- 2. Retention procedure: expire idle threads, purge old synced memory
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.AI.SP_APPLY_AGENT_MEMORY_RETENTION(
    IDLE_HOURS     NUMBER  DEFAULT 24,
    RETENTION_DAYS NUMBER  DEFAULT 30,
    DRY_RUN        BOOLEAN DEFAULT TRUE
)
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'WS4: Marks idle agent threads EXPIRED and purges thread memory older than RETENTION_DAYS once it is preserved in (or has aged out of) WS5 audit logs. Dry run by default.'
EXECUTE AS OWNER
AS
$$
DECLARE
    now_utc            TIMESTAMP_NTZ DEFAULT CONVERT_TIMEZONE('UTC', CURRENT_TIMESTAMP())::TIMESTAMP_NTZ;
    idle_cutoff        TIMESTAMP_NTZ;
    purge_cutoff       TIMESTAMP_NTZ;
    audit_answer_days  NUMBER DEFAULT 90;
    audit_feedback_days NUMBER DEFAULT 90;
    answer_aged_cutoff TIMESTAMP_NTZ;
    feedback_aged_cutoff TIMESTAMP_NTZ;
    threads_expirable  NUMBER DEFAULT 0;
    threads_purgeable  NUMBER DEFAULT 0;
    threads_held       NUMBER DEFAULT 0;
    traces_purgeable   NUMBER DEFAULT 0;
    feedback_purgeable NUMBER DEFAULT 0;
    threads_expired    NUMBER DEFAULT 0;
    feedback_deleted   NUMBER DEFAULT 0;
    traces_deleted     NUMBER DEFAULT 0;
    threads_deleted    NUMBER DEFAULT 0;
BEGIN
    IF (:IDLE_HOURS IS NULL OR :IDLE_HOURS < 1 OR :RETENTION_DAYS IS NULL OR :RETENTION_DAYS < 7) THEN
        RETURN OBJECT_CONSTRUCT(
            'status', 'REJECTED',
            'reason', 'IDLE_HOURS must be >= 1 and RETENTION_DAYS must be >= 7.'
        );
    END IF;

    idle_cutoff  := DATEADD('HOUR', -1 * :IDLE_HOURS, :now_utc);
    purge_cutoff := DATEADD('DAY', -1 * :RETENTION_DAYS, :now_utc);

    -- WS5 audit retention decides when an unsynced row may go (it would have been purged from WS5 anyway).
    SELECT COALESCE(MAX(IFF(TARGET_TABLE = 'WORKPLACE_DEV.GOVERNANCE.ANSWER_LOG' AND IS_ENABLED, RETENTION_DAYS, NULL)), 90),
           COALESCE(MAX(IFF(TARGET_TABLE = 'WORKPLACE_DEV.GOVERNANCE.FEEDBACK_LOG' AND IS_ENABLED, RETENTION_DAYS, NULL)), 90)
    INTO :audit_answer_days, :audit_feedback_days
    FROM WORKPLACE_DEV.GOVERNANCE.RETENTION_POLICY_CONFIG;

    answer_aged_cutoff   := DATEADD('DAY', -1 * :audit_answer_days, :now_utc);
    feedback_aged_cutoff := DATEADD('DAY', -1 * :audit_feedback_days, :now_utc);

    -- Threads that still hold data WS5 has not captured yet must be kept.
    CREATE OR REPLACE TEMPORARY TABLE WS4_MEMORY_HELD_THREADS AS
    SELECT DISTINCT tr.THREAD_ID
    FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES AS tr
    LEFT JOIN WORKPLACE_DEV.GOVERNANCE.ANSWER_LOG AS a
        ON a.TRACE_ID = tr.TRACE_ID
    WHERE a.TRACE_ID IS NULL
      AND tr.CREATED_AT_UTC >= :answer_aged_cutoff
    UNION
    SELECT DISTINCT COALESCE(f.THREAD_ID, tr.THREAD_ID)
    FROM WORKPLACE_DEV.AI.AGENT_FEEDBACK AS f
    LEFT JOIN WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES AS tr
        ON tr.TRACE_ID = f.TRACE_ID
    LEFT JOIN WORKPLACE_DEV.GOVERNANCE.FEEDBACK_LOG AS fl
        ON fl.SOURCE_FEEDBACK_ID = f.FEEDBACK_ID
    WHERE fl.SOURCE_FEEDBACK_ID IS NULL
      AND f.CREATED_AT_UTC >= :feedback_aged_cutoff
      AND COALESCE(f.THREAD_ID, tr.THREAD_ID) IS NOT NULL;

    CREATE OR REPLACE TEMPORARY TABLE WS4_MEMORY_PURGE_THREADS AS
    SELECT t.THREAD_ID
    FROM WORKPLACE_DEV.AI.AGENT_THREADS AS t
    WHERE t.LAST_ACTIVE_AT_UTC < :purge_cutoff
      AND t.THREAD_ID NOT IN (SELECT THREAD_ID FROM WS4_MEMORY_HELD_THREADS WHERE THREAD_ID IS NOT NULL);

    SELECT COUNT(*) INTO :threads_expirable
    FROM WORKPLACE_DEV.AI.AGENT_THREADS
    WHERE STATUS = 'ACTIVE' AND LAST_ACTIVE_AT_UTC < :idle_cutoff;

    SELECT COUNT(*) INTO :threads_purgeable FROM WS4_MEMORY_PURGE_THREADS;

    SELECT COUNT(*) INTO :threads_held
    FROM WORKPLACE_DEV.AI.AGENT_THREADS
    WHERE LAST_ACTIVE_AT_UTC < :purge_cutoff
      AND THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_HELD_THREADS);

    SELECT COUNT(*) INTO :traces_purgeable
    FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES
    WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS);

    SELECT COUNT(*) INTO :feedback_purgeable
    FROM WORKPLACE_DEV.AI.AGENT_FEEDBACK
    WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS)
       OR TRACE_ID IN (
            SELECT TRACE_ID FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES
            WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS)
       );

    IF (NOT COALESCE(:DRY_RUN, TRUE)) THEN
        UPDATE WORKPLACE_DEV.AI.AGENT_THREADS
        SET STATUS = 'EXPIRED'
        WHERE STATUS = 'ACTIVE' AND LAST_ACTIVE_AT_UTC < :idle_cutoff;
        threads_expired := SQLROWCOUNT;

        -- Children first so a failure part-way never leaves orphaned feedback pointing at deleted traces.
        DELETE FROM WORKPLACE_DEV.AI.AGENT_FEEDBACK
        WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS)
           OR TRACE_ID IN (
                SELECT TRACE_ID FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES
                WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS)
           );
        feedback_deleted := SQLROWCOUNT;

        DELETE FROM WORKPLACE_DEV.AI.AGENT_INTERACTION_TRACES
        WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS);
        traces_deleted := SQLROWCOUNT;

        DELETE FROM WORKPLACE_DEV.AI.AGENT_THREADS
        WHERE THREAD_ID IN (SELECT THREAD_ID FROM WS4_MEMORY_PURGE_THREADS);
        threads_deleted := SQLROWCOUNT;
    END IF;

    RETURN OBJECT_CONSTRUCT(
        'status', IFF(COALESCE(:DRY_RUN, TRUE), 'DRY_RUN', 'APPLIED'),
        'evaluated_at_utc', :now_utc,
        'idle_hours', :IDLE_HOURS,
        'retention_days', :RETENTION_DAYS,
        'ws5_answer_log_retention_days', :audit_answer_days,
        'ws5_feedback_log_retention_days', :audit_feedback_days,
        'threads_expirable', :threads_expirable,
        'threads_purgeable', :threads_purgeable,
        'threads_held_unsynced', :threads_held,
        'traces_purgeable', :traces_purgeable,
        'feedback_purgeable', :feedback_purgeable,
        'threads_expired', :threads_expired,
        'feedback_deleted', :feedback_deleted,
        'traces_deleted', :traces_deleted,
        'threads_deleted', :threads_deleted
    );
END;
$$;

GRANT SELECT ON VIEW WORKPLACE_DEV.AI.V_AGENT_MEMORY_LIFECYCLE TO ROLE ROLE_WS5_GOVERNANCE;
GRANT USAGE ON PROCEDURE WORKPLACE_DEV.AI.SP_APPLY_AGENT_MEMORY_RETENTION(NUMBER, NUMBER, BOOLEAN) TO ROLE ROLE_WS5_GOVERNANCE;

-- Preview what would be expired / purged (changes nothing). Run after the WS5 prerequisite grants:
-- CALL WORKPLACE_DEV.AI.SP_APPLY_AGENT_MEMORY_RETENTION(24, 30, TRUE);

-- ----------------------------------------------------------------------------
-- 3. OPTIONAL nightly enforcement (opt-in; needs CREATE TASK on WORKPLACE_DEV.AI
--    and the account-level EXECUTE TASK privilege). Uncomment to enable.
-- ----------------------------------------------------------------------------
-- CREATE OR REPLACE TASK WORKPLACE_DEV.AI.TASK_AGENT_MEMORY_RETENTION
--     WAREHOUSE = WH_WORKPLACE_APP_XS
--     SCHEDULE  = 'USING CRON 0 3 * * * UTC'
--     COMMENT   = 'WS4: Nightly agent memory retention (expire idle threads, purge synced memory older than 30 days).'
-- AS
--     CALL WORKPLACE_DEV.AI.SP_APPLY_AGENT_MEMORY_RETENTION(24, 30, FALSE);
-- ALTER TASK WORKPLACE_DEV.AI.TASK_AGENT_MEMORY_RETENTION RESUME;
