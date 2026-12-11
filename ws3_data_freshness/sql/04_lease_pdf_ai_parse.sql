-- ============================================================================
-- WS3 (Pawani · Data and Freshness)
-- File: 04_lease_pdf_ai_parse.sql
-- Purpose: Parse synthetic lease PDFs from @RAW.STG_WS3_LEASE_DOCS using
--          Snowflake Cortex AI_PARSE_DOCUMENT in LAYOUT mode, and configure a
--          Directory Stream + Task to auto-parse newly uploaded PDFs.
-- Prerequisites:
--   1. Run 00_ws3_prereq_grants_by_admin.sql (SNOWFLAKE.CORTEX_USER & EXECUTE TASK)
--   2. Upload all 5 *.pdf files from sample_data/extracted/ to @RAW.STG_WS3_LEASE_DOCS
-- Required Role: ROLE_WS3_DATA
-- ============================================================================

USE ROLE ROLE_WS3_DATA;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA RAW;

-- 1. Refresh directory metadata so newly uploaded PDFs are visible
ALTER STAGE WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS REFRESH;

-- Inspect staged PDFs
SELECT RELATIVE_PATH, SIZE, LAST_MODIFIED, MD5
FROM DIRECTORY(@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS)
WHERE RELATIVE_PATH ILIKE '%.pdf'
ORDER BY RELATIVE_PATH;

-- 2. Idempotent AI_PARSE_DOCUMENT ingestion for new or updated PDFs
--    Using {'mode': 'LAYOUT'} preserves line structure & headings with minimal token overhead.
MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED AS tgt
USING (
    SELECT
        SPLIT_PART(d.RELATIVE_PATH, '/', -1)                          AS FILE_NAME,
        d.RELATIVE_PATH                                               AS RELATIVE_PATH,
        d.SIZE                                                        AS FILE_SIZE,
        d.LAST_MODIFIED                                               AS LAST_MODIFIED,
        d.MD5                                                         AS FILE_MD5,
        'LAYOUT'                                                      AS AI_PARSE_MODE,
        AI_PARSE_DOCUMENT(
            TO_FILE('@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS', d.RELATIVE_PATH),
            {'mode': 'LAYOUT'}
        )                                                             AS PARSED_RAW
    FROM DIRECTORY(@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS) AS d
    WHERE d.RELATIVE_PATH ILIKE '%.pdf'
) AS src
ON tgt.RELATIVE_PATH = src.RELATIVE_PATH
WHEN MATCHED AND (tgt.FILE_MD5 IS DISTINCT FROM src.FILE_MD5 OR tgt.LAST_MODIFIED IS DISTINCT FROM src.LAST_MODIFIED) THEN
    UPDATE SET
        tgt.FILE_NAME     = src.FILE_NAME,
        tgt.FILE_SIZE     = src.FILE_SIZE,
        tgt.LAST_MODIFIED = src.LAST_MODIFIED,
        tgt.FILE_MD5      = src.FILE_MD5,
        tgt.AI_PARSE_MODE = src.AI_PARSE_MODE,
        tgt.PARSED_RAW    = src.PARSED_RAW,
        tgt.CONTENT_TEXT  = src.PARSED_RAW:content::STRING,
        tgt.PAGE_COUNT    = COALESCE(src.PARSED_RAW:metadata:pageCount::NUMBER(10,0), 1),
        tgt.PARSED_AT     = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (
        FILE_NAME, RELATIVE_PATH, FILE_SIZE, LAST_MODIFIED, FILE_MD5,
        AI_PARSE_MODE, PARSED_RAW, CONTENT_TEXT, PAGE_COUNT, PARSED_AT
    )
    VALUES (
        src.FILE_NAME, src.RELATIVE_PATH, src.FILE_SIZE, src.LAST_MODIFIED, src.FILE_MD5,
        src.AI_PARSE_MODE, src.PARSED_RAW,
        src.PARSED_RAW:content::STRING,
        COALESCE(src.PARSED_RAW:metadata:pageCount::NUMBER(10,0), 1),
        CURRENT_TIMESTAMP()
    );

-- 3. Automated Stream + Task on the Stage Directory Table for future PDF arrivals
--    (Only consumes compute when new/modified PDFs appear after ALTER STAGE ... REFRESH)
CREATE STREAM IF NOT EXISTS WORKPLACE_DEV.RAW.STR_LEASE_DOCS_DIR
  ON STAGE WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS
  COMMENT = 'WS3: Detects newly uploaded or modified lease PDFs in STG_WS3_LEASE_DOCS.';

CREATE TASK IF NOT EXISTS WORKPLACE_DEV.RAW.TSK_PARSE_NEW_LEASE_PDFS
  WAREHOUSE = WH_WORKPLACE_ETL_XS
  SCHEDULE = '5 MINUTE'
  WHEN SYSTEM$STREAM_HAS_DATA('WORKPLACE_DEV.RAW.STR_LEASE_DOCS_DIR')
AS
MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED AS tgt
USING (
    SELECT
        SPLIT_PART(s.RELATIVE_PATH, '/', -1) AS FILE_NAME,
        s.RELATIVE_PATH                      AS RELATIVE_PATH,
        s.SIZE                               AS FILE_SIZE,
        s.LAST_MODIFIED                      AS LAST_MODIFIED,
        s.MD5                                AS FILE_MD5,
        'LAYOUT'                             AS AI_PARSE_MODE,
        AI_PARSE_DOCUMENT(
            TO_FILE('@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS', s.RELATIVE_PATH),
            {'mode': 'LAYOUT'}
        )                                    AS PARSED_RAW
    FROM WORKPLACE_DEV.RAW.STR_LEASE_DOCS_DIR AS s
    WHERE s.METADATA$ACTION = 'INSERT'
      AND s.RELATIVE_PATH ILIKE '%.pdf'
    QUALIFY ROW_NUMBER() OVER (PARTITION BY s.RELATIVE_PATH ORDER BY s.LAST_MODIFIED DESC) = 1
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
        tgt.CONTENT_TEXT  = src.PARSED_RAW:content::STRING,
        tgt.PAGE_COUNT    = COALESCE(src.PARSED_RAW:metadata:pageCount::NUMBER(10,0), 1),
        tgt.PARSED_AT     = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (
        FILE_NAME, RELATIVE_PATH, FILE_SIZE, LAST_MODIFIED, FILE_MD5,
        AI_PARSE_MODE, PARSED_RAW, CONTENT_TEXT, PAGE_COUNT, PARSED_AT
    )
    VALUES (
        src.FILE_NAME, src.RELATIVE_PATH, src.FILE_SIZE, src.LAST_MODIFIED, src.FILE_MD5,
        src.AI_PARSE_MODE, src.PARSED_RAW,
        src.PARSED_RAW:content::STRING,
        COALESCE(src.PARSED_RAW:metadata:pageCount::NUMBER(10,0), 1),
        CURRENT_TIMESTAMP()
    );

-- Resume the PDF parser task (requires EXECUTE TASK ON ACCOUNT from 00_ws3_prereq_grants_by_admin.sql)
ALTER TASK WORKPLACE_DEV.RAW.TSK_PARSE_NEW_LEASE_PDFS RESUME;

-- 4. Verify parsed PDF output
SELECT
    FILE_NAME,
    PAGE_COUNT,
    LENGTH(CONTENT_TEXT) AS content_chars,
    LEFT(CONTENT_TEXT, 160) AS content_preview,
    PARSED_AT
FROM WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED
ORDER BY FILE_NAME;
