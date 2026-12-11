-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 04_roles_and_hierarchy.sql
-- Purpose: Create modular RBAC role hierarchy for workstreams & demo personas
--   Workstream builder roles: WS1..WS5 (strict schema ownership boundaries)
--   Persona consumer roles:   BASE + LEADERSHIP_APAC, LEGAL, FINANCE
-- Required Role: SECURITYADMIN (or USERADMIN + SECURITYADMIN / ACCOUNTADMIN)
-- ============================================================================

USE ROLE SECURITYADMIN;

-- ----------------------------------------------------------------------------
-- 1. Platform Admin Role (WS1 · Guna)
-- ----------------------------------------------------------------------------
CREATE ROLE IF NOT EXISTS ROLE_WS1_PLATFORM_ADMIN
  COMMENT = 'WS1 (Guna): Platform admin for WORKPLACE_DEV infrastructure, warehouses & access surfaces.';

-- ----------------------------------------------------------------------------
-- 2. Workstream Builder Roles (WS2 - WS5)
-- ----------------------------------------------------------------------------
CREATE ROLE IF NOT EXISTS ROLE_WS2_SEMANTICS
  COMMENT = 'WS2 (Ishita): Semantics & Reference owner (REFERENCE, SEMANTIC schemas).';

CREATE ROLE IF NOT EXISTS ROLE_WS3_DATA
  COMMENT = 'WS3 (Pawani): Data & Freshness owner (RAW, CURATED schemas + REFERENCE data loads).';

CREATE ROLE IF NOT EXISTS ROLE_WS4_AGENTS
  COMMENT = 'WS4 (Surya): Agents & Search owner (AI schema + Snowflake Intelligence agents).';

CREATE ROLE IF NOT EXISTS ROLE_WS5_GOVERNANCE
  COMMENT = 'WS5 (Mayank): Governance & Evaluation owner (GOVERNANCE schema + account-wide policies/tags).';

-- ----------------------------------------------------------------------------
-- 3. Demo Persona / End-User Roles (Never hold DDL/Admin privileges)
--    Used for end-to-end M2/M4 testing under actual Snowflake user identities
-- ----------------------------------------------------------------------------
CREATE ROLE IF NOT EXISTS ROLE_PERSONA_BASE
  COMMENT = 'WS1: Base consumer role providing read/AI access surface (governed by WS5 policies).';

CREATE ROLE IF NOT EXISTS ROLE_PERSONA_LEADERSHIP_APAC
  COMMENT = 'Demo Persona: Leadership APAC (regional scope filtered via WS5 USER_REGION policy).';

CREATE ROLE IF NOT EXISTS ROLE_PERSONA_LEGAL
  COMMENT = 'Demo Persona: Legal user (lease/document scope filtered via WS5 LEGAL_ASSIGNMENT policy).';

CREATE ROLE IF NOT EXISTS ROLE_PERSONA_FINANCE
  COMMENT = 'Demo Persona: Finance user (rent & utilisation analysis scope governed by WS5 policies).';

-- ----------------------------------------------------------------------------
-- 4. Role Hierarchy (Best-practice rollup to SYSADMIN + persona inheritance)
-- ----------------------------------------------------------------------------
-- Persona specialization inherits base access surface
GRANT ROLE ROLE_PERSONA_BASE TO ROLE ROLE_PERSONA_LEADERSHIP_APAC;
GRANT ROLE ROLE_PERSONA_BASE TO ROLE_PERSONA_LEGAL;
GRANT ROLE ROLE_PERSONA_BASE TO ROLE_PERSONA_FINANCE;

-- Roll workstream & persona roles up to WS1 Platform Admin & SYSADMIN
-- so admin/ops never lose visibility and Guna/Mayank can test persona switching
GRANT ROLE ROLE_WS2_SEMANTICS            TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT ROLE ROLE_WS3_DATA                 TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT ROLE ROLE_WS4_AGENTS               TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT ROLE ROLE_WS5_GOVERNANCE           TO ROLE ROLE_WS1_PLATFORM_ADMIN;

GRANT ROLE ROLE_PERSONA_LEADERSHIP_APAC  TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT ROLE ROLE_PERSONA_LEGAL            TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT ROLE ROLE_PERSONA_FINANCE          TO ROLE ROLE_WS1_PLATFORM_ADMIN;

GRANT ROLE ROLE_WS1_PLATFORM_ADMIN       TO ROLE SYSADMIN;

-- 5. Verify roles
SHOW ROLES LIKE 'ROLE_WS%';
SHOW ROLES LIKE 'ROLE_PERSONA%';
