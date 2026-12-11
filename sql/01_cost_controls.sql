-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 01_cost_controls.sql
-- Purpose: Provision POC credit budget & resource monitor (Section 8.2)
-- Required Role: ACCOUNTADMIN (Snowflake restricts CREATE RESOURCE MONITOR)
-- Idempotent: Safe to re-run without recreating or losing credit counters.
-- ============================================================================

USE ROLE ACCOUNTADMIN;

-- 1. Create POC Resource Monitor (default: 50 credits/month)
--    Adjust CREDIT_QUOTA here if the team agrees on a different POC budget.
CREATE RESOURCE MONITOR IF NOT EXISTS RM_WORKPLACE_POC
  WITH
    CREDIT_QUOTA = 50
    FREQUENCY = MONTHLY
    START_TIMESTAMP = IMMEDIATELY
    TRIGGERS
      ON 75 PERCENT DO NOTIFY
      ON 90 PERCENT DO NOTIFY
      ON 100 PERCENT DO SUSPEND
      ON 110 PERCENT DO SUSPEND_IMMEDIATE;

-- Ensure settings stay aligned on re-runs
ALTER RESOURCE MONITOR RM_WORKPLACE_POC
  SET
    CREDIT_QUOTA = 50
    FREQUENCY = MONTHLY
    TRIGGERS
      ON 75 PERCENT DO NOTIFY
      ON 90 PERCENT DO NOTIFY
      ON 100 PERCENT DO SUSPEND
      ON 110 PERCENT DO SUSPEND_IMMEDIATE;

-- Optional: Add email-verified Snowflake usernames for threshold alerts
-- (Users must have verified email addresses in Snowsight Profile).
-- ALTER RESOURCE MONITOR RM_WORKPLACE_POC SET NOTIFY_USERS = (GUNA, MAYANK);

-- 2. Verify resource monitor configuration
SHOW RESOURCE MONITORS LIKE 'RM_WORKPLACE_POC';
