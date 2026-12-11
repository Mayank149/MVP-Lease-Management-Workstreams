-- ============================================================================
-- WS1 (Guna · Platform and Access)
-- File: 06_identity_verification.sql
-- Purpose: Verify Snowflake user identity & case-normalization contract
--   Alignment with WS5 (Section 7.2):
--     - Policy lookups must use normalized Snowflake username:
--         UPPER(TRIM(CURRENT_USER()))
--     - Never assume corporate email == Snowflake username.
--     - Executes under the signed-in user's actual identity and role.
-- ============================================================================

USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- 1. Check active identity & normalization output
SELECT
    CURRENT_USER()                         AS raw_snowflake_user,
    UPPER(TRIM(CURRENT_USER()))            AS agreed_policy_lookup_key,
    CURRENT_ROLE()                         AS active_role,
    CURRENT_SECONDARY_ROLES()              AS secondary_roles_config;

-- 2. Inspect Snowflake directory attributes (NAME vs LOGIN_NAME vs EMAIL)
--    so Guna (WS1) and Mayank (WS5) can confirm exact USER_NAME values
--    before populating GOVERNANCE.USER_REGION and GOVERNANCE.LEGAL_ASSIGNMENT.
SHOW USERS;

SELECT
    "name"                                 AS snowflake_user_name,
    UPPER(TRIM("name"))                    AS normalized_user_name,
    "login_name"                           AS login_name,
    "email"                                AS email_address,
    "default_role"                         AS default_role,
    "disabled"                             AS is_disabled
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
WHERE "disabled" = 'false'
ORDER BY "name";

-- 3. Persona role-switch smoke check (for Guna / Mayank during M2 verification)
--    Confirms a signed-in user can assume each persona role cleanly while
--    retaining their actual CURRENT_USER() identity.
USE ROLE ROLE_PERSONA_LEADERSHIP_APAC;
SELECT 'ROLE_PERSONA_LEADERSHIP_APAC' AS test_persona, CURRENT_ROLE() AS actual_role, UPPER(TRIM(CURRENT_USER())) AS user_key;

USE ROLE ROLE_PERSONA_LEGAL;
SELECT 'ROLE_PERSONA_LEGAL'           AS test_persona, CURRENT_ROLE() AS actual_role, UPPER(TRIM(CURRENT_USER())) AS user_key;

USE ROLE ROLE_PERSONA_FINANCE;
SELECT 'ROLE_PERSONA_FINANCE'         AS test_persona, CURRENT_ROLE() AS actual_role, UPPER(TRIM(CURRENT_USER())) AS user_key;

-- Restore admin role at end of verification
USE ROLE ROLE_WS1_PLATFORM_ADMIN;
