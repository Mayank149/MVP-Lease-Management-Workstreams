-- ============================================================================
-- WS5 (Governance and Evaluation)
-- File: 07_persona_domain_separation.sql
-- Purpose: Align live policies with the approved persona data domains:
--
--   Persona      Rent    Utilisation   Clause text & documents
--   ----------   -----   -----------   ------------------------------------
--   Leadership   Yes     Yes           Yes
--   Finance      Yes     Yes           No
--   Legal        No      No            Yes (amounts redacted)
--
--   Every persona sees only leases in the regions set for the user in USER_REGION.
--   LEGAL_ASSIGNMENT is kept for reference but no longer drives access.
--
--   Safe to re-run. Policies already attached to tables cannot be replaced, so
--   bodies are updated in place with ALTER ... SET BODY, and the chunk policy is
--   swapped in a single ALTER TABLE so the table is never left unprotected.
--
-- Run after: 03_row_access_policies.sql
-- Required Role: ROLE_WS5_GOVERNANCE
-- ============================================================================

USE ROLE ROLE_WS5_GOVERNANCE;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA GOVERNANCE;

-- ----------------------------------------------------------------------------
-- 1. Occupancy & utilisation: Leadership and Finance only (Legal denied)
-- ----------------------------------------------------------------------------
ALTER ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_OCCUPANCY_FLOOR_REGION SET BODY ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN TRUE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL') THEN FALSE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE')
        THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
            INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
                ON cw.BUILDING_ID = b.BUILDING_ID
            INNER JOIN WORKPLACE_DEV.GOVERNANCE.USER_REGION AS ur
                ON UPPER(TRIM(b.REGION)) = UPPER(TRIM(ur.REGION))
            WHERE UPPER(TRIM(cw.SOURCE_CODE)) = UPPER(TRIM(FLOOR_REF_VAL))
              AND cw.IS_ACTIVE = TRUE
              AND b.IS_ACTIVE  = TRUE
              AND ur.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND ur.IS_ACTIVE = TRUE
        )
        ELSE FALSE
    END;

-- ----------------------------------------------------------------------------
-- 2. Leases: every persona by region. Clause chunks: Leadership and Legal only.
--    RAP_LEASE_ACCESS stays on structured lease tables, where Finance needs rows.
-- ----------------------------------------------------------------------------
ALTER ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS SET BODY ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN TRUE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL')
        THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
            INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
                ON cw.BUILDING_ID = b.BUILDING_ID
            INNER JOIN WORKPLACE_DEV.GOVERNANCE.USER_REGION AS ur
                ON UPPER(TRIM(b.REGION)) = UPPER(TRIM(ur.REGION))
            WHERE UPPER(TRIM(cw.SOURCE_CODE)) = UPPER(TRIM(LEASE_NUM_VAL))
              AND cw.IS_ACTIVE = TRUE
              AND b.IS_ACTIVE  = TRUE
              AND ur.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND ur.IS_ACTIVE = TRUE
        )
        ELSE FALSE
    END;

CREATE ROW ACCESS POLICY IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_CLAUSE_ACCESS
AS (LEASE_NUM_VAL STRING) RETURNS BOOLEAN -> FALSE
COMMENT = 'WS5: Clause text rows for Legal and Leadership by USER_REGION; Finance and others denied.';

ALTER ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_CLAUSE_ACCESS SET BODY ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN TRUE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE') THEN FALSE
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL')
          OR IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC')
        THEN EXISTS (
            SELECT 1
            FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
            INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
                ON cw.BUILDING_ID = b.BUILDING_ID
            INNER JOIN WORKPLACE_DEV.GOVERNANCE.USER_REGION AS ur
                ON UPPER(TRIM(b.REGION)) = UPPER(TRIM(ur.REGION))
            WHERE UPPER(TRIM(cw.SOURCE_CODE)) = UPPER(TRIM(LEASE_NUM_VAL))
              AND cw.IS_ACTIVE = TRUE
              AND b.IS_ACTIVE  = TRUE
              AND ur.USER_NAME = UPPER(TRIM(CURRENT_USER()))
              AND ur.IS_ACTIVE = TRUE
        )
        ELSE FALSE
    END;

EXECUTE IMMEDIATE $$
DECLARE
    already_attached NUMBER DEFAULT 0;
BEGIN
    SELECT COUNT(*) INTO :already_attached
    FROM TABLE(WORKPLACE_DEV.INFORMATION_SCHEMA.POLICY_REFERENCES(
        POLICY_NAME => 'WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_CLAUSE_ACCESS'))
    WHERE REF_ENTITY_NAME = 'DT_LEASE_CHUNKS';

    IF (already_attached = 0) THEN
        ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
            DROP ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS,
            ADD ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_CLAUSE_ACCESS ON (LEASE_NUMBER);
        RETURN 'DT_LEASE_CHUNKS now uses RAP_LEASE_CLAUSE_ACCESS';
    END IF;
    RETURN 'RAP_LEASE_CLAUSE_ACCESS already attached';
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. Clause text masking
--    - Legal reads the wording, with every monetary amount redacted. All amounts
--      are covered because guarantees and exit fees are multiples of the rent.
--    - Finance (and any other role) receives NULL.
--    Matches '<ISO code or symbol> <number>' and '<number> per month|/mo|/yr ...'
--    (the latter covers amounts split from their currency code across chunks).
-- ----------------------------------------------------------------------------
CREATE MASKING POLICY IF NOT EXISTS WORKPLACE_DEV.GOVERNANCE.MP_MASK_CLAUSE_TEXT
AS (VAL STRING) RETURNS STRING -> NULL
COMMENT = 'WS5: Clause text in full for Leadership/builders, amounts redacted for Legal, NULL for Finance and others.';

ALTER MASKING POLICY WORKPLACE_DEV.GOVERNANCE.MP_MASK_CLAUSE_TEXT SET BODY ->
    CASE
        WHEN IS_ROLE_IN_SESSION('ACCOUNTADMIN')
          OR IS_ROLE_IN_SESSION('SYSADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS1_PLATFORM_ADMIN')
          OR IS_ROLE_IN_SESSION('ROLE_WS2_SEMANTICS')
          OR IS_ROLE_IN_SESSION('ROLE_WS3_DATA')
          OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')
          OR IS_ROLE_IN_SESSION('ROLE_WS5_GOVERNANCE')
        THEN VAL
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_FINANCE') THEN NULL
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEGAL')
        THEN REGEXP_REPLACE(
            REGEXP_REPLACE(
                VAL,
                '(\\b(AUD|NZD|USD|CAD|SGD|HKD|GBP|EUR|CHF|JPY|AED|INR|CNY)|[$\u00A3\u20AC\u00A5])\\s*[0-9][0-9,]*([.][0-9]+)?(\\s*(million|thousand|bn|[mk])\\b)?',
                '[AMOUNT RESTRICTED]', 1, 0, 'i'
            ),
            '[0-9][0-9,]*([.][0-9]+)?\\s*(/\\s*(mo|month|yr|year)\\b|per\\s+(month|annum|year)\\b)',
            '[AMOUNT RESTRICTED]', 1, 0, 'i'
        )
        WHEN IS_ROLE_IN_SESSION('ROLE_PERSONA_LEADERSHIP_APAC') THEN VAL
        ELSE NULL
    END;

ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
    MODIFY COLUMN CHUNK_TEXT
    SET MASKING POLICY WORKPLACE_DEV.GOVERNANCE.MP_MASK_CLAUSE_TEXT FORCE;

ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
    MODIFY COLUMN CONTENT_TEXT
    SET MASKING POLICY WORKPLACE_DEV.GOVERNANCE.MP_MASK_CLAUSE_TEXT FORCE;

ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
    MODIFY COLUMN RENT_REVIEW_CLAUSE
    SET MASKING POLICY WORKPLACE_DEV.GOVERNANCE.MP_MASK_CLAUSE_TEXT FORCE;

-- ----------------------------------------------------------------------------
-- 4. Rent extracted from lease PDFs: same masking as the lease system of record
-- ----------------------------------------------------------------------------
ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
    MODIFY COLUMN MONTHLY_RENT_EXTRACTED
    SET MASKING POLICY WORKPLACE_DEV.GOVERNANCE.MP_MASK_RENT_12_2 FORCE;

ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
    MODIFY COLUMN ANNUAL_RENT_EXTRACTED
    SET MASKING POLICY WORKPLACE_DEV.GOVERNANCE.MP_MASK_RENT_14_2 FORCE;

-- ----------------------------------------------------------------------------
-- 5. Keep the approved matrix in step with enforcement
-- ----------------------------------------------------------------------------
UPDATE WORKPLACE_DEV.GOVERNANCE.ROLE_PERMISSION_MATRIX
SET CURATED_OCCUPANCY_SCOPE = 'NONE',
    CURATED_LEASE_SCOPE = 'USER_REGION',
    LEASE_CHUNKS_SCOPE = 'USER_REGION',
    NOTES = 'Sees clauses, terms and dates of leases in assigned REGION(s); rent and all amounts in clause text masked; no occupancy or utilisation.',
    UPDATED_AT = CURRENT_TIMESTAMP()
WHERE ROLE_NAME = 'ROLE_PERSONA_LEGAL';

ALTER ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_ACCESS
    SET COMMENT = 'WS5: Enforces USER_REGION for Leadership, Finance and Legal using IS_ROLE_IN_SESSION; default deny.';
ALTER ROW ACCESS POLICY WORKPLACE_DEV.GOVERNANCE.RAP_LEASE_CLAUSE_ACCESS
    SET COMMENT = 'WS5: Clause text rows for Legal and Leadership by USER_REGION; Finance and others denied.';
