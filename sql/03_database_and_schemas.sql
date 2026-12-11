-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 03_database_and_schemas.sql
-- Purpose: Provision shared database WORKPLACE_DEV and the 6 agreed schemas
--   Schemas: RAW, CURATED, REFERENCE, SEMANTIC, AI, GOVERNANCE
-- Note: DATA_RETENTION_TIME_IN_DAYS = 1 works on both Standard & Enterprise
--       Editions. Schemas omit WITH MANAGED ACCESS so workstream owners can
--       manage grants within their schemas once ownership is assigned.
-- Required Role: SYSADMIN (or ACCOUNTADMIN)
-- ============================================================================

USE ROLE SYSADMIN;

-- 1. Shared MVP Database
CREATE DATABASE IF NOT EXISTS WORKPLACE_DEV
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'Shared Snowflake Context Layer MVP database provisioned by WS1 (Guna).';

USE DATABASE WORKPLACE_DEV;

-- 2. Six Agreed Workstream Schemas
CREATE SCHEMA IF NOT EXISTS WORKPLACE_DEV.RAW
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'WS3 (Pawani): Synthetic source data, occupancy events & raw lease ingestion.';

CREATE SCHEMA IF NOT EXISTS WORKPLACE_DEV.CURATED
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'WS3 (Pawani): Curated occupancy, lease history, rent, capacity & document chunks.';

CREATE SCHEMA IF NOT EXISTS WORKPLACE_DEV.REFERENCE
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'WS2 (Ishita) design / WS3 (Pawani) load: Canonical buildings, floors & crosswalks.';

CREATE SCHEMA IF NOT EXISTS WORKPLACE_DEV.SEMANTIC
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'WS2 (Ishita): Semantic views (SV_LEASING, SV_UTILISATION, SV_WORKPLACE) & verified SQL.';

CREATE SCHEMA IF NOT EXISTS WORKPLACE_DEV.AI
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'WS4 (Surya): Cortex Agent, Cortex Search services, custom tools & search objects.';

CREATE SCHEMA IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'WS5 (Mayank): Entitlements, classification, row/masking policies, answer & eval logs.';

-- 3. Verify database & schemas
SHOW SCHEMAS IN DATABASE WORKPLACE_DEV;
