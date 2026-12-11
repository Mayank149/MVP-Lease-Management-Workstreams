-- ============================================================================
-- WS1 (Guna · Platform and Access) — OPTIONAL M3 EXTENSION
-- File: optional_m3/08_oauth_ask_panel.sql
-- Purpose: OAuth Security Integration template if an external "Ask panel"
--          application is required in M3 (Sections 2 & 8).
-- Note: Do NOT deploy during M0 unless an external UI beyond Snowflake
--       Intelligence is explicitly approved.
-- Required Role: ACCOUNTADMIN
-- ============================================================================

USE ROLE ACCOUNTADMIN;

-- ============================================================================
-- OPTION A: Snowflake OAuth (for a custom Ask Panel web app using Snowflake IdP)
-- ============================================================================
/*
CREATE SECURITY INTEGRATION IF NOT EXISTS SEC_INT_WORKPLACE_ASK_PANEL_OAUTH
  TYPE = OAUTH
  ENABLED = TRUE
  OAUTH_CLIENT = CUSTOM
  OAUTH_CLIENT_TYPE = 'CONFIDENTIAL'
  OAUTH_REDIRECT_URI = 'https://<ASK_PANEL_HOST>/oauth/callback'
  OAUTH_ISSUE_REFRESH_TOKENS = TRUE
  OAUTH_REFRESH_TOKEN_VALIDITY = 86400
  PRE_AUTHORIZED_ROLES_LIST = (
    'ROLE_PERSONA_LEADERSHIP_APAC',
    'ROLE_PERSONA_LEGAL',
    'ROLE_PERSONA_FINANCE'
  )
  BLOCKED_ROLES_LIST = ('ACCOUNTADMIN', 'SECURITYADMIN', 'ORGADMIN')
  COMMENT = 'WS1 M3 optional OAuth integration for external Workplace Ask panel.';

-- Retrieve OAuth Client ID & Secret (handle secrets securely; never commit to git)
-- SELECT SYSTEM$SHOW_OAUTH_CLIENT_SECRETS('SEC_INT_WORKPLACE_ASK_PANEL_OAUTH');
*/

-- ============================================================================
-- OPTION B: External OAuth (e.g., Microsoft Entra ID / Okta SSO)
-- Preserves user identity mapping via LOGIN_NAME -> CURRENT_USER()
-- ============================================================================
/*
CREATE SECURITY INTEGRATION IF NOT EXISTS SEC_INT_WORKPLACE_EXTERNAL_OAUTH
  TYPE = EXTERNAL_OAUTH
  ENABLED = TRUE
  EXTERNAL_OAUTH_TYPE = AZURE -- or OKTA
  EXTERNAL_OAUTH_ISSUER = '<IDP_ISSUER_URL>'
  EXTERNAL_OAUTH_JWS_KEYS_URL = '<IDP_JWKS_URL>'
  EXTERNAL_OAUTH_AUDIENCE_LIST = ('https://<ORGNAME>-<ACCOUNT_NAME>.snowflakecomputing.com')
  EXTERNAL_OAUTH_TOKEN_USER_MAPPING_CLAIM = 'upn'
  EXTERNAL_OAUTH_SNOWFLAKE_USER_MAPPING_ATTRIBUTE = 'login_name'
  EXTERNAL_OAUTH_ANY_ROLE_MODE = 'DISABLE'
  COMMENT = 'WS1 M3 optional External OAuth integration for SSO identity pass-through.';
*/
