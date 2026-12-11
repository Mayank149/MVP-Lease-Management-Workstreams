-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 02_warehouses.sql
-- Purpose: Provision cost-controlled X-Small warehouses (Section 8.2)
--   - WH_WORKPLACE_APP_XS: Snowflake Intelligence, Cortex Analyst/Search/Agent, BI
--   - WH_WORKPLACE_ETL_XS: WS3 synthetic occupancy simulator & curated transforms
-- Required Role: SYSADMIN (plus ACCOUNTADMIN to attach RESOURCE_MONITOR if needed)
-- ============================================================================

USE ROLE ACCOUNTADMIN;

-- 1. Interactive / App / AI / Snowflake Intelligence Warehouse
CREATE WAREHOUSE IF NOT EXISTS WH_WORKPLACE_APP_XS
  WITH
    WAREHOUSE_SIZE = 'XSMALL'
    WAREHOUSE_TYPE = 'STANDARD'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    MIN_CLUSTER_COUNT = 1
    MAX_CLUSTER_COUNT = 1
    SCALING_POLICY = 'STANDARD'
    RESOURCE_MONITOR = RM_WORKPLACE_POC
    STATEMENT_TIMEOUT_IN_SECONDS = 300
    STATEMENT_QUEUED_TIMEOUT_IN_SECONDS = 60
    COMMENT = 'WS1 shared X-Small warehouse for Snowflake Intelligence, Cortex AI, Semantic Views & analytics.';

ALTER WAREHOUSE WH_WORKPLACE_APP_XS SET
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  MIN_CLUSTER_COUNT = 1
  MAX_CLUSTER_COUNT = 1
  RESOURCE_MONITOR = RM_WORKPLACE_POC
  STATEMENT_TIMEOUT_IN_SECONDS = 300
  STATEMENT_QUEUED_TIMEOUT_IN_SECONDS = 60;

-- 2. Controlled Simulator / Ingestion Warehouse (WS3 isolated compute)
CREATE WAREHOUSE IF NOT EXISTS WH_WORKPLACE_ETL_XS
  WITH
    WAREHOUSE_SIZE = 'XSMALL'
    WAREHOUSE_TYPE = 'STANDARD'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    MIN_CLUSTER_COUNT = 1
    MAX_CLUSTER_COUNT = 1
    SCALING_POLICY = 'STANDARD'
    RESOURCE_MONITOR = RM_WORKPLACE_POC
    STATEMENT_TIMEOUT_IN_SECONDS = 600
    STATEMENT_QUEUED_TIMEOUT_IN_SECONDS = 120
    COMMENT = 'WS1 X-Small warehouse dedicated to WS3 controlled occupancy simulator & curated data loads.';

ALTER WAREHOUSE WH_WORKPLACE_ETL_XS SET
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  MIN_CLUSTER_COUNT = 1
  MAX_CLUSTER_COUNT = 1
  RESOURCE_MONITOR = RM_WORKPLACE_POC
  STATEMENT_TIMEOUT_IN_SECONDS = 600
  STATEMENT_QUEUED_TIMEOUT_IN_SECONDS = 120;

-- 3. Verify warehouses
SHOW WAREHOUSES LIKE 'WH_WORKPLACE%';
