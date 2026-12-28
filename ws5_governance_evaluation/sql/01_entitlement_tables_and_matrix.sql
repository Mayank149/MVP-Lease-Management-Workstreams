-- ============================================================================
-- WS5 (Mayank Bansal · Governance and Evaluation)
-- File: 01_entitlement_tables_and_matrix.sql
-- Purpose:
--   1. Create Role-Permission Matrix (GOVERNANCE.ROLE_PERMISSION_MATRIX)
--   2. Create Entitlement Tables:
--        - GOVERNANCE.USER_REGION       (USER_NAME, REGION)
--        - GOVERNANCE.LEGAL_ASSIGNMENT  (USER_NAME, LEASE_ID)
--   3. Normalize all USER_NAME keys using UPPER(TRIM(...)) to match WS1
--      CURRENT_USER() contract (never assumed email addresses).
--   4. Provide SP_REGISTER_DEMO_USER_ENTITLEMENT for zero-edit binding of
--      actual Snowflake usernames during M2/M4 demos.
--
-- Required Role: ROLE_WS5_GOVERNANCE
-- ============================================================================

USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

-- ----------------------------------------------------------------------------
-- 1. Role-Permission Matrix (Approved access rules for demo personas & builders)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.ROLE_PERMISSION_MATRIX (
    ROLE_NAME                STRING        NOT NULL,
    PERSONA_LABEL            STRING        NOT NULL,
    RAW_SCHEMA_ACCESS        STRING        NOT NULL, -- NONE | AUDIT_ONLY | FULL
    CURATED_OCCUPANCY_SCOPE  STRING        NOT NULL, -- NONE | USER_REGION | ALL
    CURATED_LEASE_SCOPE      STRING        NOT NULL, -- NONE | USER_REGION | LEGAL_ASSIGNMENT | ALL
    LEASE_CHUNKS_SCOPE       STRING        NOT NULL, -- NONE | LEGAL_ASSIGNMENT | USER_REGION | ALL
    FINANCIAL_RENT_MASKING   STRING        NOT NULL, -- MASKED | UNMASKED
    LANDLORD_PII_MASKING     STRING        NOT NULL, -- MASKED | UNMASKED
    GOVERNANCE_TABLES_ACCESS STRING        NOT NULL, -- NONE | READ_AUDIT | OWNER
    NOTES                    STRING,
    UPDATED_AT               TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_ROLE_PERMISSION_MATRIX PRIMARY KEY (ROLE_NAME)
)
COMMENT = 'WS5: Approved role-permission matrix governing persona and workstream access boundaries.';

MERGE INTO WORKPLACE_DEV.GOVERNANCE.ROLE_PERMISSION_MATRIX AS tgt
USING (
    SELECT * FROM VALUES
        ('ROLE_PERSONA_LEADERSHIP_APAC', 'Leadership APAC', 'NONE',       'USER_REGION', 'USER_REGION',      'USER_REGION',      'UNMASKED', 'MASKED',   'NONE',       'Sees occupancy, rent, and lease summaries for assigned REGION(s) in USER_REGION; landlord details masked unless Finance/Legal/Admin.'),
        ('ROLE_PERSONA_LEGAL',           'Legal',           'NONE',       'NONE',        'USER_REGION',      'USER_REGION',      'MASKED',   'UNMASKED', 'NONE',       'Sees clauses, terms and dates of leases in assigned REGION(s); rent and all amounts in clause text masked; no occupancy or utilisation.'),
        ('ROLE_PERSONA_FINANCE',         'Finance',         'NONE',       'USER_REGION', 'USER_REGION',      'NONE',             'UNMASKED', 'UNMASKED', 'NONE',       'Sees unmasked rent & financial history for assigned REGION(s); blocked from unstructured lease document chunks unless assigned.'),
        ('ROLE_PERSONA_BASE',            'Base Consumer',   'NONE',       'NONE',        'NONE',             'NONE',             'MASKED',   'MASKED',   'NONE',       'Default deny on data rows until a specialized persona role + entitlement row is active.'),
        ('ROLE_WS1_PLATFORM_ADMIN',      'WS1 Platform',    'NONE',       'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'READ_AUDIT', 'Platform administration & persona testing.'),
        ('ROLE_WS2_SEMANTICS',           'WS2 Semantics',   'NONE',       'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'NONE',       'Semantic & reference modeling over CURATED.'),
        ('ROLE_WS3_DATA',                'WS3 Data',        'FULL',       'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'NONE',       'ETL & Dynamic Table owner over RAW and CURATED.'),
        ('ROLE_WS4_AGENTS',              'WS4 Agents',      'NONE',       'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'NONE',       'Cortex Search indexer & trace logger; SP_SEARCH_LEASE_CLAUSES runs EXECUTE AS CALLER.'),
        ('ROLE_WS5_GOVERNANCE',          'WS5 Governance',  'AUDIT_ONLY', 'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'OWNER',      'Owns GOVERNANCE policies, tags, audit logs, and evaluation suite.')
    AS src (
        ROLE_NAME, PERSONA_LABEL, RAW_SCHEMA_ACCESS, CURATED_OCCUPANCY_SCOPE,
        CURATED_LEASE_SCOPE, LEASE_CHUNKS_SCOPE, FINANCIAL_RENT_MASKING,
        LANDLORD_PII_MASKING, GOVERNANCE_TABLES_ACCESS, NOTES
    )
) AS src
ON tgt.ROLE_NAME = src.ROLE_NAME
WHEN MATCHED THEN UPDATE SET
    tgt.PERSONA_LABEL            = src.PERSONA_LABEL,
    tgt.RAW_SCHEMA_ACCESS        = src.RAW_SCHEMA_ACCESS,
    tgt.CURATED_OCCUPANCY_SCOPE  = src.CURATED_OCCUPANCY_SCOPE,
    tgt.CURATED_LEASE_SCOPE      = src.CURATED_LEASE_SCOPE,
    tgt.LEASE_CHUNKS_SCOPE       = src.LEASE_CHUNKS_SCOPE,
    tgt.FINANCIAL_RENT_MASKING   = src.FINANCIAL_RENT_MASKING,
    tgt.LANDLORD_PII_MASKING     = src.LANDLORD_PII_MASKING,
    tgt.GOVERNANCE_TABLES_ACCESS = src.GOVERNANCE_TABLES_ACCESS,
    tgt.NOTES                    = src.NOTES,
    tgt.UPDATED_AT               = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    ROLE_NAME, PERSONA_LABEL, RAW_SCHEMA_ACCESS, CURATED_OCCUPANCY_SCOPE,
    CURATED_LEASE_SCOPE, LEASE_CHUNKS_SCOPE, FINANCIAL_RENT_MASKING,
    LANDLORD_PII_MASKING, GOVERNANCE_TABLES_ACCESS, NOTES
) VALUES (
    src.ROLE_NAME, src.PERSONA_LABEL, src.RAW_SCHEMA_ACCESS, src.CURATED_OCCUPANCY_SCOPE,
    src.CURATED_LEASE_SCOPE, src.LEASE_CHUNKS_SCOPE, src.FINANCIAL_RENT_MASKING,
    src.LANDLORD_PII_MASKING, src.GOVERNANCE_TABLES_ACCESS, src.NOTES
);

-- ----------------------------------------------------------------------------
-- 2. Entitlement Tables (PDF Section 7.1 & 7.2 + WS1 Identity Contract)
--    IMPORTANT: Personas do NOT receive SELECT on these tables.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.USER_REGION (
    USER_NAME   STRING        NOT NULL,
    REGION      STRING        NOT NULL,
    IS_ACTIVE   BOOLEAN       NOT NULL DEFAULT TRUE,
    NOTES       STRING,
    CREATED_AT  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_USER_REGION PRIMARY KEY (USER_NAME, REGION)
)
COMMENT = 'WS5 Entitlement: Normalized UPPER(TRIM(CURRENT_USER())) to REGION mapping for Row Access Policies.';

CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.LEGAL_ASSIGNMENT (
    USER_NAME    STRING        NOT NULL,
    LEASE_ID     STRING        NOT NULL,
    ACCESS_SCOPE STRING        NOT NULL DEFAULT 'READ_CLAUSE_AND_TERMS',
    IS_ACTIVE    BOOLEAN       NOT NULL DEFAULT TRUE,
    NOTES        STRING,
    CREATED_AT   TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT   TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_LEGAL_ASSIGNMENT PRIMARY KEY (USER_NAME, LEASE_ID)
)
COMMENT = 'WS5 Entitlement: Normalized UPPER(TRIM(CURRENT_USER())) to LEASE_ID (LEASE_NUMBER) mapping for Legal RAP.';

-- ----------------------------------------------------------------------------
-- 3. Seed Synthetic Demo Persona Entitlements (Normalized UPPER(TRIM(...)))
--    Note: Replace or supplement with real Snowflake CURRENT_USER() values
--    via SP_REGISTER_DEMO_USER_ENTITLEMENT(...) once users sign in.
-- ----------------------------------------------------------------------------
MERGE INTO WORKPLACE_DEV.GOVERNANCE.USER_REGION AS tgt
USING (
    SELECT
        UPPER(TRIM(USER_NAME)) AS USER_NAME,
        UPPER(TRIM(REGION))    AS REGION,
        TRUE                   AS IS_ACTIVE,
        NOTES
    FROM VALUES
        ('DEMO_LEADERSHIP_APAC', 'APAC', 'Synthetic Leadership APAC persona user (121 Collins St, Building C, Tower D)'),
        ('DEMO_FINANCE_APAC',    'APAC', 'Synthetic Finance APAC persona user'),
        ('DEMO_LEGAL_ASSIGNED',  'APAC', 'Synthetic Legal user assigned to LEASE-5001 and LEASE-5002 (121 Collins St)'),
        ('DEMO_LEGAL_RESTRICTED','APAC', 'Synthetic Legal user with NO LEASE-5003/5004 assignment (security demo)'),
        ('DEMO_LEADERSHIP_EMEA', 'EMEA', 'Synthetic out-of-region user with 0 APAC rows (negative region test)')
    AS src (USER_NAME, REGION, NOTES)
) AS src
ON tgt.USER_NAME = src.USER_NAME AND tgt.REGION = src.REGION
WHEN MATCHED THEN UPDATE SET
    tgt.IS_ACTIVE  = TRUE,
    tgt.NOTES      = src.NOTES,
    tgt.UPDATED_AT = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (USER_NAME, REGION, IS_ACTIVE, NOTES)
VALUES (src.USER_NAME, src.REGION, src.IS_ACTIVE, src.NOTES);

MERGE INTO WORKPLACE_DEV.GOVERNANCE.LEGAL_ASSIGNMENT AS tgt
USING (
    SELECT
        UPPER(TRIM(USER_NAME)) AS USER_NAME,
        UPPER(TRIM(LEASE_ID))  AS LEASE_ID,
        ACCESS_SCOPE,
        TRUE                   AS IS_ACTIVE,
        NOTES
    FROM VALUES
        ('DEMO_LEGAL_ASSIGNED',   'LEASE-5001', 'READ_CLAUSE_AND_TERMS', 'Assigned: 121 Collins Street Level 7'),
        ('DEMO_LEGAL_ASSIGNED',   'LEASE-5002', 'READ_CLAUSE_AND_TERMS', 'Assigned: 121 Collins Street Level 8'),
        ('DEMO_LEGAL_RESTRICTED', 'LEASE-5004', 'READ_CLAUSE_AND_TERMS', 'Assigned ONLY to Tower D; must be blocked from LEASE-5001/5002/5003')
    AS src (USER_NAME, LEASE_ID, ACCESS_SCOPE, NOTES)
) AS src
ON tgt.USER_NAME = src.USER_NAME AND tgt.LEASE_ID = src.LEASE_ID
WHEN MATCHED THEN UPDATE SET
    tgt.ACCESS_SCOPE = src.ACCESS_SCOPE,
    tgt.IS_ACTIVE    = TRUE,
    tgt.NOTES        = src.NOTES,
    tgt.UPDATED_AT   = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (USER_NAME, LEASE_ID, ACCESS_SCOPE, IS_ACTIVE, NOTES)
VALUES (src.USER_NAME, src.LEASE_ID, src.ACCESS_SCOPE, src.IS_ACTIVE, src.NOTES);

-- ----------------------------------------------------------------------------
-- 4. Helper Procedure to Bind Real Snowflake CURRENT_USER() Identities
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT(
    P_USER_NAME    STRING,
    P_PERSONA_TYPE STRING, -- 'LEADERSHIP_APAC' | 'FINANCE' | 'LEGAL_ASSIGNED' | 'LEGAL_RESTRICTED' | 'EMEA_ONLY'
    P_REGION       STRING DEFAULT 'APAC',
    P_LEASE_ID     STRING DEFAULT NULL
)
RETURNS STRING
LANGUAGE SQL
COMMENT = 'WS5 Helper: Registers a real Snowflake CURRENT_USER() into USER_REGION and/or LEGAL_ASSIGNMENT with UPPER(TRIM(...)) normalization.'
EXECUTE AS OWNER
AS
$$
DECLARE
    norm_user    STRING DEFAULT UPPER(TRIM(COALESCE(:P_USER_NAME, '')));
    norm_persona STRING DEFAULT UPPER(TRIM(COALESCE(:P_PERSONA_TYPE, '')));
    norm_region  STRING DEFAULT UPPER(TRIM(COALESCE(:P_REGION, 'APAC')));
    norm_lease   STRING DEFAULT NULLIF(UPPER(TRIM(COALESCE(:P_LEASE_ID, ''))), '');
BEGIN
    IF (norm_user = '') THEN
        RETURN 'ERROR: P_USER_NAME cannot be empty. Pass exact CURRENT_USER() value.';
    END IF;

    IF (norm_persona IN ('LEADERSHIP_APAC', 'FINANCE', 'EMEA_ONLY')) THEN
        MERGE INTO WORKPLACE_DEV.GOVERNANCE.USER_REGION AS tgt
        USING (SELECT :norm_user AS USER_NAME, :norm_region AS REGION) AS src
        ON tgt.USER_NAME = src.USER_NAME AND tgt.REGION = src.REGION
        WHEN MATCHED THEN UPDATE SET tgt.IS_ACTIVE = TRUE, tgt.UPDATED_AT = CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT (USER_NAME, REGION, IS_ACTIVE, NOTES)
        VALUES (src.USER_NAME, src.REGION, TRUE, 'Bound via SP_REGISTER_DEMO_USER_ENTITLEMENT (' || :norm_persona || ')');
    END IF;

    IF (norm_persona IN ('LEGAL_ASSIGNED', 'LEGAL_RESTRICTED')) THEN
        MERGE INTO WORKPLACE_DEV.GOVERNANCE.USER_REGION AS tgt
        USING (SELECT :norm_user AS USER_NAME, :norm_region AS REGION) AS src
        ON tgt.USER_NAME = src.USER_NAME AND tgt.REGION = src.REGION
        WHEN MATCHED THEN UPDATE SET tgt.IS_ACTIVE = TRUE, tgt.UPDATED_AT = CURRENT_TIMESTAMP()
        WHEN NOT MATCHED THEN INSERT (USER_NAME, REGION, IS_ACTIVE, NOTES)
        VALUES (src.USER_NAME, src.REGION, TRUE, 'Legal region binding');

        IF (norm_lease IS NOT NULL) THEN
            MERGE INTO WORKPLACE_DEV.GOVERNANCE.LEGAL_ASSIGNMENT AS tgt
            USING (SELECT :norm_user AS USER_NAME, :norm_lease AS LEASE_ID) AS src
            ON tgt.USER_NAME = src.USER_NAME AND tgt.LEASE_ID = src.LEASE_ID
            WHEN MATCHED THEN UPDATE SET tgt.IS_ACTIVE = TRUE, tgt.UPDATED_AT = CURRENT_TIMESTAMP()
            WHEN NOT MATCHED THEN INSERT (USER_NAME, LEASE_ID, ACCESS_SCOPE, IS_ACTIVE, NOTES)
            VALUES (src.USER_NAME, src.LEASE_ID, 'READ_CLAUSE_AND_TERMS', TRUE, 'Bound via SP_REGISTER_DEMO_USER_ENTITLEMENT');
        ELSEIF (norm_persona = 'LEGAL_ASSIGNED') THEN
            MERGE INTO WORKPLACE_DEV.GOVERNANCE.LEGAL_ASSIGNMENT AS tgt
            USING (
                SELECT :norm_user AS USER_NAME, column1 AS LEASE_ID
                FROM VALUES ('LEASE-5001'), ('LEASE-5002')
            ) AS src
            ON tgt.USER_NAME = src.USER_NAME AND tgt.LEASE_ID = src.LEASE_ID
            WHEN MATCHED THEN UPDATE SET tgt.IS_ACTIVE = TRUE, tgt.UPDATED_AT = CURRENT_TIMESTAMP()
            WHEN NOT MATCHED THEN INSERT (USER_NAME, LEASE_ID, ACCESS_SCOPE, IS_ACTIVE, NOTES)
            VALUES (src.USER_NAME, src.LEASE_ID, 'READ_CLAUSE_AND_TERMS', TRUE, 'Default LEGAL_ASSIGNED leases');
        END IF;
    END IF;

    RETURN 'Registered entitlements for user=' || norm_user || ', persona=' || norm_persona || ', region=' || norm_region;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. Self-Service Secure View (Caller sees ONLY their own entitlement summary)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE SECURE VIEW WORKPLACE_DEV.GOVERNANCE.V_MY_EFFECTIVE_ENTITLEMENTS
  COMMENT = 'WS5: Allows any signed-in user to inspect ONLY their own normalized entitlements without exposing raw entitlement tables.'
AS
SELECT
    UPPER(TRIM(CURRENT_USER())) AS CURRENT_USER_KEY,
    CURRENT_ROLE()              AS ACTIVE_ROLE,
    (SELECT ARRAY_AGG(DISTINCT REGION)
     FROM WORKPLACE_DEV.GOVERNANCE.USER_REGION
     WHERE USER_NAME = UPPER(TRIM(CURRENT_USER())) AND IS_ACTIVE = TRUE) AS ASSIGNED_REGIONS,
    (SELECT ARRAY_AGG(DISTINCT LEASE_ID)
     FROM WORKPLACE_DEV.GOVERNANCE.LEGAL_ASSIGNMENT
     WHERE USER_NAME = UPPER(TRIM(CURRENT_USER())) AND IS_ACTIVE = TRUE) AS ASSIGNED_LEASES;

GRANT SELECT ON VIEW WORKPLACE_DEV.GOVERNANCE.V_MY_EFFECTIVE_ENTITLEMENTS TO ROLE ROLE_PERSONA_BASE;
GRANT SELECT ON VIEW WORKPLACE_DEV.GOVERNANCE.V_MY_EFFECTIVE_ENTITLEMENTS TO ROLE ROLE_WS1_PLATFORM_ADMIN;
GRANT SELECT ON VIEW WORKPLACE_DEV.GOVERNANCE.V_MY_EFFECTIVE_ENTITLEMENTS TO ROLE ROLE_WS4_AGENTS;
