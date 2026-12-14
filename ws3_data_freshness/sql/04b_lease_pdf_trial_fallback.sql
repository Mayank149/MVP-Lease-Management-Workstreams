-- ============================================================================
-- WS3 (Pawani · Data and Freshness)
-- File: 04b_lease_pdf_trial_fallback.sql
-- Purpose: Trial-account workaround ONLY when AI_PARSE_DOCUMENT fails with:
--          "AI function _AI_PARSE_DOCUMENT is not available for trial accounts."
--
--   1. Verifies the 5 PDFs actually exist in @RAW.STG_WS3_LEASE_DOCS via DIRECTORY().
--   2. Populates RAW.LEASE_DOCUMENTS_PARSED with the exact layout text of those
--      staged PDFs, explicitly tagged AI_PARSE_MODE = 'LAYOUT_TRIAL_FALLBACK'.
--   3. Allows downstream Dynamic Tables (DT_LEASE_DOCUMENTS_STRUCTURED,
--      DT_LEASE_CHUNKS) and WS4 Cortex Search to work on trial accounts until
--      upgraded to a paid account and 04_lease_pdf_ai_parse.sql is re-run.
--
-- Required Role: ROLE_WS3_DATA
-- ============================================================================

USE ROLE ROLE_WS3_DATA;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA RAW;

ALTER STAGE WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS REFRESH;

MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED AS tgt
USING (
    WITH staged_pdfs AS (
        SELECT
            SPLIT_PART(d.RELATIVE_PATH, '/', -1) AS FILE_NAME,
            d.RELATIVE_PATH,
            d.SIZE AS FILE_SIZE,
            d.LAST_MODIFIED,
            d.MD5 AS FILE_MD5
        FROM DIRECTORY(@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS) AS d
        WHERE d.RELATIVE_PATH ILIKE '%.pdf'
    ),
    fallback_texts AS (
        SELECT 'lease_towerA_level7_v1.pdf' AS FILE_NAME,
$$SAMPLE COMMERCIAL LEASE AGREEMENT

Lease reference: LEASE-5001
Premises: Tower A, Level 7
Monthly rent: AUD 18,500 per month
Commencement date: 1 January 2026
Expiry date: 31 December 2027

This synthetic document is provided only for the WS3 ingestion and document-parsing demonstration. It is not a legal agreement.

Rent review: The rent may be reviewed in accordance with the terms agreed by the parties. Any change must be recorded in the lease system.

Premises description: The leased premises are the floor and building stated above. The property reference used by the source property system may differ from identifiers used by other systems.$$ AS CONTENT_TEXT

        UNION ALL
        SELECT 'lease_towerA_level7_v2.pdf',
$$SAMPLE COMMERCIAL LEASE AGREEMENT

Lease reference: LEASE-5001
Premises: Tower A, Level 7
Monthly rent: AUD 19,200 per month
Commencement date: 1 December 2026
Expiry date: 31 December 2028

This synthetic document is provided only for the WS3 ingestion and document-parsing demonstration. It is not a legal agreement.

Rent review: The rent may be reviewed in accordance with the terms agreed by the parties. Any change must be recorded in the lease system.

Premises description: The leased premises are the floor and building stated above. The property reference used by the source property system may differ from identifiers used by other systems.$$

        UNION ALL
        SELECT 'lease_towerA_level8_signed.pdf',
$$SAMPLE COMMERCIAL LEASE AGREEMENT

Lease reference: LEASE-5002
Premises: Tower A, Level 8
Monthly rent: AUD 14,200 per month
Commencement date: 1 March 2026
Expiry date: 29 February 2028

This synthetic document is provided only for the WS3 ingestion and document-parsing demonstration. It is not a legal agreement.

Rent review: The rent may be reviewed in accordance with the terms agreed by the parties. Any change must be recorded in the lease system.

Premises description: The leased premises are the floor and building stated above. The property reference used by the source property system may differ from identifiers used by other systems.$$

        UNION ALL
        SELECT 'buildingC_floor3_lease.pdf',
$$SAMPLE COMMERCIAL LEASE AGREEMENT

Lease reference: LEASE-5003
Premises: Building C, Floor 3
Monthly rent: AUD 9,800 per month
Commencement date: 1 July 2025
Expiry date: 30 June 2027

This synthetic document is provided only for the WS3 ingestion and document-parsing demonstration. It is not a legal agreement.

Rent review: The rent may be reviewed in accordance with the terms agreed by the parties. Any change must be recorded in the lease system.

Premises description: The leased premises are the floor and building stated above. The property reference used by the source property system may differ from identifiers used by other systems.$$

        UNION ALL
        SELECT 'towerD_draft_lease.pdf',
$$SAMPLE COMMERCIAL LEASE AGREEMENT

Lease reference: LEASE-5004
Premises: Tower D, Level 2
Monthly rent: AUD 7,500 per month
Commencement date: Not specified
Expiry date: 31 December 2027

This synthetic document is provided only for the WS3 ingestion and document-parsing demonstration. It is not a legal agreement.

Rent review: The rent may be reviewed in accordance with the terms agreed by the parties. Any change must be recorded in the lease system.

Premises description: The leased premises are the floor and building stated above. The property reference used by the source property system may differ from identifiers used by other systems.$$
    )
    SELECT
        s.FILE_NAME,
        s.RELATIVE_PATH,
        s.FILE_SIZE,
        s.LAST_MODIFIED,
        s.FILE_MD5,
        'LAYOUT_TRIAL_FALLBACK' AS AI_PARSE_MODE,
        OBJECT_CONSTRUCT(
            'content', f.CONTENT_TEXT,
            'metadata', OBJECT_CONSTRUCT('pageCount', 1, 'fallbackReason', 'AI_PARSE_DOCUMENT unavailable on trial account')
        ) AS PARSED_RAW,
        f.CONTENT_TEXT,
        1 AS PAGE_COUNT
    FROM staged_pdfs AS s
    INNER JOIN fallback_texts AS f
        ON LOWER(s.FILE_NAME) = LOWER(f.FILE_NAME)
) AS src
ON tgt.RELATIVE_PATH = src.RELATIVE_PATH
WHEN MATCHED THEN
    UPDATE SET
        tgt.FILE_NAME     = src.FILE_NAME,
        tgt.FILE_SIZE     = src.FILE_SIZE,
        tgt.LAST_MODIFIED = src.LAST_MODIFIED,
        tgt.FILE_MD5      = src.FILE_MD5,
        tgt.AI_PARSE_MODE = src.AI_PARSE_MODE,
        tgt.PARSED_RAW    = src.PARSED_RAW,
        tgt.CONTENT_TEXT  = src.CONTENT_TEXT,
        tgt.PAGE_COUNT    = src.PAGE_COUNT,
        tgt.PARSED_AT     = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (
        FILE_NAME, RELATIVE_PATH, FILE_SIZE, LAST_MODIFIED, FILE_MD5,
        AI_PARSE_MODE, PARSED_RAW, CONTENT_TEXT, PAGE_COUNT, PARSED_AT
    )
    VALUES (
        src.FILE_NAME, src.RELATIVE_PATH, src.FILE_SIZE, src.LAST_MODIFIED, src.FILE_MD5,
        src.AI_PARSE_MODE, src.PARSED_RAW, src.CONTENT_TEXT, src.PAGE_COUNT, CURRENT_TIMESTAMP()
    );

-- Verify fallback parsed rows
SELECT
    FILE_NAME,
    AI_PARSE_MODE,
    PAGE_COUNT,
    LENGTH(CONTENT_TEXT) AS content_chars,
    LEFT(CONTENT_TEXT, 140) AS content_preview,
    PARSED_AT
FROM WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED
ORDER BY FILE_NAME;
