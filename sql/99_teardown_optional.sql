-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 99_teardown_optional.sql
-- Purpose: Safety-locked teardown for cleanly resetting the POC platform
-- WARNING: DESTRUCTIVE! Drops WORKPLACE_DEV (all WS2-WS5 objects inside it),
--          warehouses, resource monitor, and custom WS1/Persona roles.
--          All statements are commented out intentionally. Uncomment ONLY when
--          you explicitly want to destroy and rebuild the dev environment.
-- ============================================================================

/*
USE ROLE ACCOUNTADMIN;

-- 1. Drop Shared Database (removes all 6 schemas and any WS2-WS5 objects)
DROP DATABASE IF EXISTS WORKPLACE_DEV;

-- 2. Drop Warehouses & Resource Monitor
DROP WAREHOUSE IF EXISTS WH_WORKPLACE_APP_XS;
DROP WAREHOUSE IF EXISTS WH_WORKPLACE_ETL_XS;
DROP RESOURCE MONITOR IF EXISTS RM_WORKPLACE_POC;

-- 3. Drop Snowflake Intelligence Container (only if dedicated to this POC)
-- DROP SNOWFLAKE INTELLIGENCE IF EXISTS SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT;
-- DROP DATABASE IF EXISTS SNOWFLAKE_INTELLIGENCE;

-- 4. Drop Custom Roles
USE ROLE SECURITYADMIN;
DROP ROLE IF EXISTS ROLE_PERSONA_LEADERSHIP_APAC;
DROP ROLE IF EXISTS ROLE_PERSONA_LEGAL;
DROP ROLE IF EXISTS ROLE_PERSONA_FINANCE;
DROP ROLE IF EXISTS ROLE_PERSONA_BASE;
DROP ROLE IF EXISTS ROLE_WS5_GOVERNANCE;
DROP ROLE IF EXISTS ROLE_WS4_AGENTS;
DROP ROLE IF EXISTS ROLE_WS3_DATA;
DROP ROLE IF EXISTS ROLE_WS2_SEMANTICS;
DROP ROLE IF EXISTS ROLE_WS1_PLATFORM_ADMIN;
*/
