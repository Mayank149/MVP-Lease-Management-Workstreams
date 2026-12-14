-- ============================================================================
-- WS3 (Pawani · Data and Freshness)
-- File: 00_ws3_prereq_grants_by_admin.sql
-- Purpose: Additive one-time prerequisite grants required for WS3 capabilities
--          that were not included in WS1's 05_grants_and_contracts.sql:
--            1. SNOWFLAKE.CORTEX_USER        -> required for AI_PARSE_DOCUMENT
--            2. EXECUTE TASK ON ACCOUNT      -> required to resume Streams/Tasks
--            3. DMF privileges (Enterprise)  -> required for DATA_METRIC_FUNCTION
--
-- IMPORTANT: Does NOT modify any WS1 script or ownership boundary.
-- Required Role: ACCOUNTADMIN (run once by Guna / Account Admin before WS3)
-- ============================================================================

USE ROLE ACCOUNTADMIN;

-- 1. Cortex AI access for AI_PARSE_DOCUMENT (lease PDF parsing)
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER TO ROLE ROLE_WS3_DATA;

-- 2. Task execution privilege so ROLE_WS3_DATA can RESUME history & PDF tasks
GRANT EXECUTE TASK ON ACCOUNT TO ROLE ROLE_WS3_DATA;

-- 3. Data Metric Function (DMF) privileges (Snowflake Enterprise Edition+)
--    If your account is Standard Edition, comment out section 3 and use the
--    SQL-based freshness/quality views in 07_dmf_and_freshness_monitoring.sql.
GRANT EXECUTE DATA METRIC FUNCTION ON ACCOUNT TO ROLE ROLE_WS3_DATA;
GRANT DATABASE ROLE SNOWFLAKE.DATA_METRIC_USER TO ROLE ROLE_WS3_DATA;
GRANT APPLICATION ROLE SNOWFLAKE.DATA_QUALITY_MONITORING_VIEWER TO ROLE ROLE_WS3_DATA;

-- Allow WS5 (Governance) to inspect DMF monitoring results as well
GRANT APPLICATION ROLE SNOWFLAKE.DATA_QUALITY_MONITORING_VIEWER TO ROLE ROLE_WS5_GOVERNANCE;

-- 4. Verify grants applied to ROLE_WS3_DATA
SHOW GRANTS TO ROLE ROLE_WS3_DATA;
