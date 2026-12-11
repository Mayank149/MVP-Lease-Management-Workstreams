-- ============================================================================
-- WS3 (Pawani · Data and Freshness)
-- File: 01_raw_stages_and_file_formats.sql
-- Purpose: Create internal stages and CSV file formats in WORKPLACE_DEV.RAW
--   - STG_WS3_CSV_FILES : Internal stage for raw CSV source exports
--   - STG_WS3_LEASE_DOCS: Internal stage with SNOWFLAKE_SSE + DIRECTORY enabled
--                         (SNOWFLAKE_SSE is required for AI_PARSE_DOCUMENT/TO_FILE)
--   - FF_CSV_RAW        : Preserves raw strings without trimming/coercing
-- Required Role: ROLE_WS3_DATA
-- ============================================================================

USE ROLE ROLE_WS3_DATA;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA RAW;

-- 1. Raw CSV File Format (lossless: preserves original strings, formats, casing)
CREATE FILE FORMAT IF NOT EXISTS WORKPLACE_DEV.RAW.FF_CSV_RAW
  TYPE = 'CSV'
  FIELD_DELIMITER = ','
  SKIP_HEADER = 1
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  NULL_IF = ('')
  EMPTY_FIELD_AS_NULL = TRUE
  TRIM_SPACE = FALSE
  ERROR_ON_COLUMN_COUNT_MISMATCH = TRUE
  COMMENT = 'WS3: Lossless CSV format for raw source files.';

-- 2. Internal Stage for Raw CSV Files
CREATE STAGE IF NOT EXISTS WORKPLACE_DEV.RAW.STG_WS3_CSV_FILES
  FILE_FORMAT = WORKPLACE_DEV.RAW.FF_CSV_RAW
  ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE')
  DIRECTORY = (ENABLE = TRUE)
  COMMENT = 'WS3: Internal stage holding raw synthetic CSV exports (sensor, logon, inventory, space, leases, manifest).';

-- 3. Internal Stage for Lease PDFs (SNOWFLAKE_SSE + DIRECTORY required by AI_PARSE_DOCUMENT)
CREATE STAGE IF NOT EXISTS WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS
  ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE')
  DIRECTORY = (ENABLE = TRUE)
  COMMENT = 'WS3: Internal stage holding synthetic lease PDFs for Cortex AI_PARSE_DOCUMENT.';

-- 4. Verify stages and file formats
SHOW FILE FORMATS IN SCHEMA WORKPLACE_DEV.RAW;
SHOW STAGES IN SCHEMA WORKPLACE_DEV.RAW;
