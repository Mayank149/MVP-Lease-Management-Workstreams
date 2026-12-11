-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 01_reference_canonical_tables.sql
-- Purpose: Define canonical reference data model & crosswalk tables in
--          WORKPLACE_DEV.REFERENCE per MVP Integration Plan Sections 3.1 & 3.2:
--            1. BUILDINGS            : Canonical building entities + region + timezone
--            2. FLOORS               : Canonical floor entities linked to BUILDINGS
--            3. SPACE_MASTER         : Current canonical capacity & closures per floor
--            4. FLOOR_CROSSWALK      : Deterministic source_floor_code -> canonical IDs
--            5. NAME_CROSSWALK       : Building & floor label/alias resolution rules
--            6. LEASE_METADATA       : Canonical lease-to-floor & landlord attributes
--            7. METRIC_DEFINITIONS   : Approved metric formulas, versions & contracts
--            8. VERIFIED_TEST_QUESTIONS : >= 2 test questions & expected outputs/metric
--
-- Boundary Rules (docs/HANDOFF_CONTRACT.md):
--   - Runs under ROLE_WS2_SEMANTICS + WH_WORKPLACE_APP_XS
--   - Does NOT recreate database, schemas, or warehouses
--   - WS1 future grants automatically grant ROLE_WS3_DATA DML on REFERENCE tables
--     so Pawani's pipeline can load/refresh reference data per Section 3.2.
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA REFERENCE;

-- ----------------------------------------------------------------------------
-- 1. BUILDINGS (Canonical Building Reference)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.BUILDINGS (
    BUILDING_ID            STRING        NOT NULL,
    BUILDING_CODE          STRING        NOT NULL,
    BUILDING_NAME          STRING        NOT NULL,
    BUILDING_DISPLAY_NAME  STRING        NOT NULL,
    STREET_ADDRESS         STRING,
    CITY                   STRING,
    COUNTRY                STRING,
    REGION                 STRING        NOT NULL,
    TIMEZONE_IANA          STRING        NOT NULL DEFAULT 'UTC',
    IS_ACTIVE              BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_BUILDINGS PRIMARY KEY (BUILDING_ID)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS2 REFERENCE: Canonical buildings with region (WS5 policy key) and local timezone.';

-- ----------------------------------------------------------------------------
-- 2. FLOORS (Canonical Floor Reference)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.FLOORS (
    FLOOR_ID               STRING        NOT NULL,
    BUILDING_ID            STRING        NOT NULL,
    FLOOR_CODE             STRING        NOT NULL,
    FLOOR_NAME             STRING        NOT NULL,
    FLOOR_NUMBER           NUMBER(5,0),
    IS_ACTIVE              BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_FLOORS PRIMARY KEY (FLOOR_ID),
    CONSTRAINT FK_REF_FLOORS_BUILDING FOREIGN KEY (BUILDING_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.BUILDINGS (BUILDING_ID)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS2 REFERENCE: Canonical floors mapped to canonical buildings.';

-- ----------------------------------------------------------------------------
-- 3. SPACE_MASTER (Canonical Current Capacity & Closures per Floor)
--    1:1 with FLOORS so downstream joins (including WS3 08_reference_integration_hooks.sql)
--    never fan out occupancy or lease metrics.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.SPACE_MASTER (
    FLOOR_ID                STRING        NOT NULL,
    BUILDING_ID             STRING        NOT NULL,
    SPACE_RECORD_ID         STRING,
    TOTAL_DESKS             NUMBER(10,0),
    BOOKABLE_DESKS          NUMBER(10,0)  NOT NULL,
    CLOSURES                NUMBER(10,0)  NOT NULL DEFAULT 0,
    CLOSURE_REASON          STRING,
    IS_FLOOR_CLOSED         BOOLEAN       NOT NULL DEFAULT FALSE,
    OPERATING_HOURS_PER_DAY NUMBER(5,2)   NOT NULL DEFAULT 10.00,
    EFFECTIVE_FROM          DATE          NOT NULL,
    EFFECTIVE_TO            DATE,
    IS_CURRENT              BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_AT              TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT              TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_SPACE_MASTER PRIMARY KEY (FLOOR_ID),
    CONSTRAINT FK_REF_SPACE_FLOOR FOREIGN KEY (FLOOR_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.FLOORS (FLOOR_ID),
    CONSTRAINT FK_REF_SPACE_BUILDING FOREIGN KEY (BUILDING_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.BUILDINGS (BUILDING_ID)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS2 REFERENCE: Canonical floor capacity, desk closures, and denominator rules.';

-- ----------------------------------------------------------------------------
-- 4. FLOOR_CROSSWALK (Source Floor/Property Code -> Canonical IDs)
--    SOURCE_FLOOR_CODE is unique (UPPER/TRIM normalized) to guarantee 1:1
--    deterministic resolution for WS3 DT_OCCUPANCY_HOURLY, DT_LEASES_CURRENT,
--    and DT_SPACE_CAPACITY without fan-out.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK (
    SOURCE_FLOOR_CODE      STRING        NOT NULL,
    SOURCE_SYSTEM          STRING        NOT NULL,
    SOURCE_BUILDING_NAME   STRING,
    SOURCE_FLOOR_NAME      STRING,
    CANONICAL_BUILDING_ID  STRING        NOT NULL,
    CANONICAL_FLOOR_ID     STRING        NOT NULL,
    RESOLUTION_RULE        STRING        NOT NULL,
    CONFIDENCE             STRING        NOT NULL DEFAULT 'APPROVED',
    IS_ACTIVE              BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_FLOOR_CROSSWALK PRIMARY KEY (SOURCE_FLOOR_CODE),
    CONSTRAINT FK_REF_FCW_BUILDING FOREIGN KEY (CANONICAL_BUILDING_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.BUILDINGS (BUILDING_ID),
    CONSTRAINT FK_REF_FCW_FLOOR FOREIGN KEY (CANONICAL_FLOOR_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.FLOORS (FLOOR_ID)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS2 REFERENCE: Deterministic crosswalk from unreconciled source floor/property codes to canonical IDs.';

-- ----------------------------------------------------------------------------
-- 5. NAME_CROSSWALK (Building & Floor Name/Alias Resolution Rules)
--    Resolves free-text labels (e.g., "121 Collins Street", "Tower A", "Level Eight", "L7")
--    from PDFs, raw labels, and natural-language queries.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.NAME_CROSSWALK (
    ALIAS_TYPE             STRING        NOT NULL, -- 'BUILDING' or 'FLOOR_IN_BUILDING'
    NORMALIZED_ALIAS       STRING        NOT NULL, -- UPPER(TRIM(...))
    PARENT_BUILDING_ID     STRING        NOT NULL DEFAULT 'ANY',
    CANONICAL_BUILDING_ID  STRING,
    CANONICAL_FLOOR_ID     STRING,
    RESOLUTION_RULE        STRING        NOT NULL,
    IS_ACTIVE              BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_NAME_CROSSWALK PRIMARY KEY (ALIAS_TYPE, NORMALIZED_ALIAS, PARENT_BUILDING_ID)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS2 REFERENCE: Canonical name-resolution dictionary for buildings and floor labels.';

-- ----------------------------------------------------------------------------
-- 6. LEASE_METADATA (Canonical Lease-to-Floor & Landlord Attributes)
--    Enriches WS3 DT_LEASES_CURRENT with canonical floor/building IDs and
--    business attributes (e.g. LANDLORD per Plan Section 3.1).
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.LEASE_METADATA (
    LEASE_NUMBER           STRING        NOT NULL,
    CANONICAL_BUILDING_ID  STRING        NOT NULL,
    CANONICAL_FLOOR_ID     STRING        NOT NULL,
    LANDLORD               STRING        NOT NULL,
    LEASE_TYPE             STRING        NOT NULL DEFAULT 'COMMERCIAL_OFFICE',
    IS_ACTIVE              BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_LEASE_METADATA PRIMARY KEY (LEASE_NUMBER),
    CONSTRAINT FK_REF_LM_BUILDING FOREIGN KEY (CANONICAL_BUILDING_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.BUILDINGS (BUILDING_ID),
    CONSTRAINT FK_REF_LM_FLOOR FOREIGN KEY (CANONICAL_FLOOR_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.FLOORS (FLOOR_ID)
)
CHANGE_TRACKING = TRUE
COMMENT = 'WS2 REFERENCE: Canonical lease-to-location and landlord reference attributes.';

-- ----------------------------------------------------------------------------
-- 7. METRIC_DEFINITIONS (Business Metric Contract & Versioning Registry)
--    Satisfies Plan Sections 2 & 3.3: approved definitions, explicit grain,
--    denominator, closure treatment, timezone, and semantic version.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS (
    METRIC_ID              STRING        NOT NULL,
    METRIC_NAME            STRING        NOT NULL,
    SEMANTIC_VIEW_NAME     STRING        NOT NULL,
    SEMANTIC_VERSION       STRING        NOT NULL,
    BUSINESS_FORMULA       STRING        NOT NULL,
    DATA_GRAIN             STRING        NOT NULL,
    DENOMINATOR_RULE       STRING        NOT NULL,
    CLOSURE_TREATMENT      STRING        NOT NULL,
    TIMEZONE_RULE          STRING        NOT NULL,
    SYNONYMS               STRING,
    OWNER_ROLE             STRING        NOT NULL DEFAULT 'ROLE_WS2_SEMANTICS',
    APPROVAL_STATUS        STRING        NOT NULL DEFAULT 'APPROVED',
    APPROVED_BY            STRING        NOT NULL DEFAULT 'ISHITA (WS2)',
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_METRIC_DEFINITIONS PRIMARY KEY (METRIC_ID)
)
COMMENT = 'WS2 REFERENCE: Approved business metric contract registry for WS4 & WS5.';

-- ----------------------------------------------------------------------------
-- 8. VERIFIED_TEST_QUESTIONS (WS2 Completion Test Evidence)
--    Satisfies Plan Section 2: >= 2 test questions with expected SQL & answers
--    per approved metric.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS (
    TEST_QUESTION_ID       STRING        NOT NULL,
    METRIC_ID              STRING        NOT NULL,
    SEMANTIC_VIEW_NAME     STRING        NOT NULL,
    QUESTION_TEXT          STRING        NOT NULL,
    VERIFIED_SQL           STRING        NOT NULL,
    EXPECTED_ANSWER_RULE   STRING        NOT NULL,
    IS_ONBOARDING_QUESTION BOOLEAN       NOT NULL DEFAULT TRUE,
    CREATED_BY             STRING        NOT NULL DEFAULT 'ISHITA (WS2)',
    UPDATED_AT             TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT PK_REF_VERIFIED_QUESTIONS PRIMARY KEY (TEST_QUESTION_ID),
    CONSTRAINT FK_REF_VQ_METRIC FOREIGN KEY (METRIC_ID)
        REFERENCES WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS (METRIC_ID)
)
COMMENT = 'WS2 REFERENCE: Verified test questions and expected SQL/answer contracts per metric.';

SHOW TABLES IN SCHEMA WORKPLACE_DEV.REFERENCE;
