-- ============================================================================
-- Lease Management · Four-Role RBAC Alignment
-- File: ws5_governance_evaluation/sql/06_rbac_four_roles_alignment.sql
-- Purpose:
--   Align Snowflake GOVERNANCE.ROLE_PERMISSION_MATRIX and grants with the
--   simplified 4-role application model:
--     1. Admin       (ROLE_WS1_PLATFORM_ADMIN)     -> Full data + Audit/Eval/Validation/Approvals (WS1 + WS5)
--     2. Leadership  (ROLE_PERSONA_LEADERSHIP_APAC) -> Full data across all domains (read-only, no Audit/Admin)
--     3. Legal       (ROLE_PERSONA_LEGAL)           -> Assigned leases, clauses & landlord terms (rent masked)
--     4. Finance     (ROLE_PERSONA_FINANCE)         -> Rent, financial history & occupancy (clauses restricted)
--
-- Required Role: ROLE_WS5_GOVERNANCE (or ACCOUNTADMIN for grant lines)
-- ============================================================================

USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

MERGE INTO WORKPLACE_DEV.GOVERNANCE.ROLE_PERMISSION_MATRIX AS tgt
USING (
    SELECT * FROM VALUES
        ('ROLE_WS1_PLATFORM_ADMIN',      'Admin',      'AUDIT_ONLY', 'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'OWNER', 'Combined WS1 + WS5 administrator: full data access plus Audit Log, Feedback Log, Evaluation Scorecard, Data Validation, and Mapping Approvals.'),
        ('ROLE_PERSONA_LEADERSHIP_APAC', 'Leadership', 'NONE',       'ALL',         'ALL',              'ALL',              'UNMASKED', 'UNMASKED', 'NONE',  'Executive read-only access to all portfolio, occupancy, rent, lease, and clause data across regions. No Audit or Admin controls.'),
        ('ROLE_PERSONA_LEGAL',           'Legal',      'NONE',       'USER_REGION', 'LEGAL_ASSIGNMENT', 'LEGAL_ASSIGNMENT', 'MASKED',   'UNMASKED', 'NONE',  'Strictly scoped to leases and document clauses explicitly assigned in LEGAL_ASSIGNMENT; landlord details visible, financial rent masked.'),
        ('ROLE_PERSONA_FINANCE',         'Finance',    'NONE',       'USER_REGION', 'USER_REGION',      'NONE',             'UNMASKED', 'UNMASKED', 'NONE',  'Unmasked rent, financial history, and occupancy for assigned region(s); unstructured lease clause text restricted.')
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

-- Ensure Admin (ROLE_WS1_PLATFORM_ADMIN) holds WS5 governance/audit privileges.
-- Run the GRANT statements below as ACCOUNTADMIN or SECURITYADMIN if not yet granted:
-- GRANT ROLE ROLE_WS5_GOVERNANCE TO ROLE ROLE_WS1_PLATFORM_ADMIN;
-- GRANT USAGE ON SCHEMA WORKPLACE_DEV.GOVERNANCE TO ROLE ROLE_WS1_PLATFORM_ADMIN;
-- GRANT SELECT ON ALL TABLES IN SCHEMA WORKPLACE_DEV.GOVERNANCE TO ROLE ROLE_WS1_PLATFORM_ADMIN;
-- GRANT SELECT ON ALL VIEWS  IN SCHEMA WORKPLACE_DEV.GOVERNANCE TO ROLE ROLE_WS1_PLATFORM_ADMIN;
