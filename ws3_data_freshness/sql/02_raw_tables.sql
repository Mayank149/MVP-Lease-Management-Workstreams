-- ============================================================================
-- WS3 (Pawani · Data and Freshness)
-- File: 02_raw_tables.sql
-- Purpose: Create RAW tables preserving all source files as-is with ingestion
--          metadata and CHANGE_TRACKING = TRUE for Dynamic Tables & Streams.
-- Required Role: ROLE_WS3_DATA
-- ============================================================================

USE ROLE ROLE_WS3_DATA;
USE WAREHOUSE WH_WORKPLACE_ETL_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA RAW;

-- 1. Raw Desk Sensor Readings (source: sensor_reading.csv)
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.SENSOR_READING (
    EVENT_REF         STRING,
    DESK_CODE         STRING,
    FLOOR_CODE        STRING,
    EVENT_TIME        STRING,
    PRESENCE_VALUE    STRING,
    DEVICE_REF        STRING,
    _INGESTED_AT      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _SOURCE_FILE      STRING,
    _FILE_ROW_NUMBER  NUMBER(18,0)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Uncleaned desk sensor events as received from source.';

-- 2. Raw Desk Logon / Badge Events (source: desk_logon.csv)
--    NOTE: Contains synthetic PERSON_REF; must NOT flow into CURATED.
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.DESK_LOGON (
    ACCESS_EVENT_ID   STRING,
    PERSON_REF        STRING COMMENT 'Sensitive synthetic person reference; retained in RAW only, excluded from CURATED.',
    DESK_CODE         STRING,
    EVENT_TYPE        STRING,
    EVENT_TIMESTAMP   STRING,
    READER_ID         STRING,
    _INGESTED_AT      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _SOURCE_FILE      STRING,
    _FILE_ROW_NUMBER  NUMBER(18,0)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Uncleaned badge/logon events including synthetic PERSON_REF (Personas blocked).';

-- 3. Raw Desk Inventory (source: desk_inventory.csv)
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.DESK_INVENTORY (
    DESK_CODE         STRING,
    FLOOR_REF         STRING,
    BUILDING_LABEL    STRING,
    FLOOR_LABEL       STRING,
    DESK_STATUS       STRING,
    _INGESTED_AT      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _SOURCE_FILE      STRING,
    _FILE_ROW_NUMBER  NUMBER(18,0)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Source desk and floor inventory with unreconciled floor refs and casing.';

-- 4. Raw Space Master (source: space_master.csv)
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.SPACE_MASTER (
    SPACE_RECORD_ID    STRING,
    SITE_NAME          STRING,
    FLOOR_DESCRIPTION  STRING,
    FLOOR_CODE         STRING,
    TOTAL_DESKS        STRING,
    BOOKABLE_DESKS     STRING,
    EFFECTIVE_DATE     STRING,
    _INGESTED_AT       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _SOURCE_FILE       STRING,
    _FILE_ROW_NUMBER   NUMBER(18,0)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Source space capacity records with mixed date formats and effective-dated updates.';

-- 5. Raw Lease Records (source: lease_records.csv)
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.LEASE_RECORDS (
    PROPERTY_CODE      STRING,
    PROPERTY_NAME      STRING,
    LEASE_NUMBER       STRING,
    STAGE_NAME         STRING,
    CURRENCY_CODE      STRING,
    MONTHLY_RENT       STRING,
    COMMENCEMENT_DATE  STRING,
    EXPIRY_DATE        STRING,
    RECORD_UPDATED_ON  STRING,
    _INGESTED_AT       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _SOURCE_FILE       STRING,
    _FILE_ROW_NUMBER   NUMBER(18,0)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Source lease-system records and historical updates.';

-- 6. Raw Lease Document Manifest (source: lease_document_manifest.csv)
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.LEASE_DOCUMENT_MANIFEST (
    FILE_NAME          STRING,
    LEASE_NUMBER       STRING,
    DOCUMENT_VERSION   STRING,
    UPLOADED_AT        STRING,
    SOURCE_FOLDER      STRING,
    _INGESTED_AT       TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    _SOURCE_FILE       STRING,
    _FILE_ROW_NUMBER   NUMBER(18,0)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Source manifest linking PDF filenames to lease numbers and versions.';

-- 7. Raw AI_PARSE_DOCUMENT Output Table (source: STG_WS3_LEASE_DOCS PDFs)
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED (
    FILE_NAME          STRING NOT NULL,
    RELATIVE_PATH      STRING NOT NULL,
    FILE_SIZE          NUMBER(18,0),
    LAST_MODIFIED      TIMESTAMP_TZ,
    FILE_MD5           STRING,
    AI_PARSE_MODE      STRING,
    PARSED_RAW         VARIANT,
    CONTENT_TEXT       STRING,
    PAGE_COUNT         NUMBER(10,0),
    PARSED_AT          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_RAW_LEASE_DOCS_PARSED PRIMARY KEY (RELATIVE_PATH)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS3 RAW: Raw JSON/LAYOUT output from Cortex AI_PARSE_DOCUMENT on staged lease PDFs.';

SHOW TABLES IN SCHEMA WORKPLACE_DEV.RAW;
