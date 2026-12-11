# WS3 Data Dictionary & Downstream Contract (WS2, WS4, WS5)

All WS3 objects reside in `WORKPLACE_DEV.RAW` (restricted to `ROLE_WS3_DATA` and `ROLE_WS5_GOVERNANCE` audit) and `WORKPLACE_DEV.CURATED` (readable by `ROLE_WS2_SEMANTICS`, `ROLE_WS4_AGENTS`, `ROLE_WS5_GOVERNANCE`, and `ROLE_PERSONA_BASE` via WS1 future grants).

---

## 1. `WORKPLACE_DEV.RAW` Tables

| Object | Type | Grain | Notes |
| :--- | :--- | :--- | :--- |
| `RAW.SENSOR_READING` | Table | 1 row per raw CSV line | Exact raw strings + `_INGESTED_AT`, `_SOURCE_FILE`, `_FILE_ROW_NUMBER` |
| `RAW.DESK_LOGON` | Table | 1 row per raw CSV line | Includes `PERSON_REF` (blocked from Personas & omitted in `CURATED`) |
| `RAW.DESK_INVENTORY` | Table | 1 row per raw CSV line | Exact raw strings + ingestion metadata |
| `RAW.SPACE_MASTER` | Table | 1 row per raw CSV line | Exact raw strings + ingestion metadata |
| `RAW.LEASE_RECORDS` | Table | 1 row per raw CSV line | Exact raw strings + ingestion metadata |
| `RAW.LEASE_DOCUMENT_MANIFEST` | Table | 1 row per raw CSV line | Exact raw strings + ingestion metadata |
| `RAW.LEASE_DOCUMENTS_PARSED` | Table | 1 row per stage PDF file | Stores `AI_PARSE_DOCUMENT` `VARIANT` output, raw markdown `CONTENT_TEXT`, `FILE_MD5`, `PARSED_AT` |

---

## 2. `WORKPLACE_DEV.CURATED` Objects

### 2.1 `CURATED.DT_DESK_INVENTORY` (Dynamic Table · `TARGET_LAG = '5 minutes'`)
- **Grain:** 1 row per unique `DESK_CODE`
- **Key Columns:**
  - `DESK_CODE` (`STRING`): Normalized uppercase desk identifier (`D-101`, `D-302`, etc.)
  - `SOURCE_FLOOR_REF` (`STRING`): Source floor reference (`F-07`, `FLOOR-8`, `C-L3`)
  - `SOURCE_BUILDING_LABEL` (`STRING`): Trimmed building label (`Tower A`, `Building C`)
  - `SOURCE_FLOOR_LABEL` (`STRING`): Preserved floor label (`Level 7`, `L7`, `Level Eight`, `Floor 3`)
  - `DESK_STATUS` (`STRING`): Standardized uppercase (`ACTIVE`, `IN_USE`, `OUT_OF_SERVICE`)
  - `IS_BOOKABLE_DESK` (`BOOLEAN`): `TRUE` when `DESK_STATUS IN ('ACTIVE', 'IN_USE')`
  - `INGESTED_AT` (`TIMESTAMP_NTZ`)

### 2.2 `CURATED.DT_SPACE_CAPACITY` (Dynamic Table · `TARGET_LAG = '5 minutes'`)
- **Grain:** 1 row per `(SPACE_RECORD_ID, EFFECTIVE_DATE)`
- **Key Columns:**
  - `SPACE_RECORD_ID` (`STRING`), `SOURCE_SITE_NAME` (`STRING`), `SOURCE_FLOOR_DESCRIPTION` (`STRING`), `SOURCE_FLOOR_CODE` (`STRING`)
  - `TOTAL_DESKS` (`NUMBER(10,0)`), `BOOKABLE_DESKS` (`NUMBER(10,0)`), `HAS_MISSING_TOTAL_DESKS` (`BOOLEAN`)
  - `EFFECTIVE_DATE` (`DATE`), `VALID_FROM` (`DATE`), `VALID_TO` (`DATE`), `IS_CURRENT_RECORD` (`BOOLEAN`)

### 2.3 `CURATED.DT_OCCUPANCY_EVENTS` (Dynamic Table · `TARGET_LAG = '1 minute'`)
- **Grain:** 1 deduplicated event per `(EVENT_SOURCE, DEDUP_EVENT_KEY)`
- **Privacy Guarantee:** `PERSON_REF` is **never** selected or stored.
- **Key Columns:**
  - `EVENT_ID` (`STRING`): `SEN-*` or `ACC-*`
  - `EVENT_SOURCE` (`STRING`): `'SENSOR'` or `'BADGE_LOGON'`
  - `DESK_CODE` (`STRING`)
  - `SOURCE_FLOOR_CODE` (`STRING`): Raw sensor `floor_code` when present
  - `ENRICHED_FLOOR_REF` (`STRING`): `COALESCE(SOURCE_FLOOR_CODE, DESK_INVENTORY.SOURCE_FLOOR_REF)`
  - `SOURCE_BUILDING_LABEL` (`STRING`), `SOURCE_FLOOR_LABEL` (`STRING`), `DESK_STATUS` (`STRING`)
  - `EVENT_TIMESTAMP_UTC` (`TIMESTAMP_NTZ`): Normalized from all 4 source timestamp formats
  - `EVENT_HOUR_UTC` (`TIMESTAMP_NTZ`): `DATE_TRUNC('HOUR', EVENT_TIMESTAMP_UTC)`
  - `EVENT_DATE_UTC` (`DATE`): `CAST(EVENT_TIMESTAMP_UTC AS DATE)`
  - `IS_OCCUPIED` (`BOOLEAN`): Standardized occupancy state (`NULL` when missing/unparseable)
  - `IS_VALID_EVENT` (`BOOLEAN`): `FALSE` if `IS_OCCUPIED IS NULL`, `EVENT_TIMESTAMP_UTC IS NULL`, or `DESK_STATUS = 'OUT_OF_SERVICE'`
  - `DQ_ISSUE_REASON` (`STRING`): Diagnostic reason when `IS_VALID_EVENT = FALSE` or `FLOOR_CODE` was imputed
  - `DEVICE_OR_READER_ID` (`STRING`), `INGESTED_AT` (`TIMESTAMP_NTZ`)

### 2.4 `CURATED.DT_OCCUPANCY_HOURLY` (Dynamic Table · `TARGET_LAG = '2 minutes'`)
- **Grain:** 1 row per `(EVENT_HOUR_UTC, ENRICHED_FLOOR_REF, SOURCE_BUILDING_LABEL, SOURCE_FLOOR_LABEL)`
- **Key Columns:**
  - `EVENT_HOUR_UTC` (`TIMESTAMP_NTZ`)
  - `ENRICHED_FLOOR_REF` (`STRING`), `SOURCE_BUILDING_LABEL` (`STRING`), `SOURCE_FLOOR_LABEL` (`STRING`)
  - `TOTAL_EVENTS` (`NUMBER`), `VALID_EVENTS` (`NUMBER`), `INVALID_EVENTS` (`NUMBER`)
  - `OCCUPIED_EVENTS` (`NUMBER`), `VACANT_EVENTS` (`NUMBER`)
  - `OBSERVED_DESKS_COUNT` (`NUMBER`), `OCCUPIED_DESKS_COUNT` (`NUMBER`)
  - `OCCUPIED_DESK_HOURS` (`NUMBER(10,4)`): Desk-level occupied ratio summed across observed desks for the hour
  - `AVAILABLE_DESK_HOURS` (`NUMBER(10,4)`): Active/bookable inventory desk count on that floor ref (fallback to observed valid desks when inventory is partial)
  - `UTILISATION_PCT` (`NUMBER(7,2)`): `100.0 * OCCUPIED_DESK_HOURS / NULLIF(AVAILABLE_DESK_HOURS, 0)`
  - `LATEST_EVENT_AT_UTC` (`TIMESTAMP_NTZ`), `LAST_INGESTED_AT` (`TIMESTAMP_NTZ`)

### 2.5 `CURATED.DT_OCCUPANCY_DAILY` (Dynamic Table · `TARGET_LAG = '5 minutes'`)
- **Grain:** 1 row per `(EVENT_DATE_UTC, ENRICHED_FLOOR_REF, SOURCE_BUILDING_LABEL, SOURCE_FLOOR_LABEL)`
- **Key Columns:** Rollup of `DT_OCCUPANCY_HOURLY` (`ACTIVE_HOURS_COUNT`, `OCCUPIED_DESK_HOURS`, `AVAILABLE_DESK_HOURS`, `DAILY_UTILISATION_PCT`, `TOTAL_EVENTS`, `VALID_EVENTS`, `LATEST_EVENT_AT_UTC`).

### 2.6 `CURATED.DT_LEASES_CURRENT` (Dynamic Table · `TARGET_LAG = '5 minutes'`)
- **Grain:** 1 row per `LEASE_NUMBER` (latest `RECORD_UPDATED_ON` after same-day casing deduplication)
- **Key Columns:** `LEASE_NUMBER`, `PROPERTY_CODE`, `PROPERTY_NAME`, `STAGE_NAME` (normalized uppercase e.g. `ACTIVE`, `IN_REVIEW`, `RENEWAL DISCUSSION`, `DRAFT`), `CURRENCY_CODE`, `MONTHLY_RENT` (`NUMBER(12,2)`), `ANNUAL_RENT` (`NUMBER(14,2)`), `COMMENCEMENT_DATE` (`DATE`), `EXPIRY_DATE` (`DATE`), `RECORD_UPDATED_ON` (`DATE`), `HAS_MISSING_COMMENCEMENT_DATE` (`BOOLEAN`).

### 2.7 `CURATED.LEASE_RENT_HISTORY` & `CURATED.LEASE_STAGE_HISTORY` & `CURATED.SPACE_CAPACITY_HISTORY` (Tables maintained by Streams & Tasks)
- **Pattern:** SCD Type 2 (`VALID_FROM`, `VALID_TO`, `IS_CURRENT`, `RECORD_HASH`, `CREATED_AT`, `UPDATED_AT`).
- `LEASE_RENT_HISTORY` tracks rent/currency/expiry transitions per `LEASE_NUMBER`.
- `LEASE_STAGE_HISTORY` tracks normalized `STAGE_NAME` transitions per `LEASE_NUMBER` (ignoring case-only duplicates like `In Review` vs `IN_REVIEW`).
- `SPACE_CAPACITY_HISTORY` tracks `TOTAL_DESKS` / `BOOKABLE_DESKS` effective-date transitions per `SPACE_RECORD_ID`.

### 2.8 `CURATED.DT_LEASE_DOCUMENTS_STRUCTURED` & `CURATED.DT_LEASE_CHUNKS` (Dynamic Tables · `TARGET_LAG = '5 minutes'`)
- **`DT_LEASE_DOCUMENTS_STRUCTURED` (Grain: 1 row per parsed PDF `FILE_NAME`):**
  - Joins `RAW.LEASE_DOCUMENTS_PARSED` with `RAW.LEASE_DOCUMENT_MANIFEST`.
  - Extracts `LEASE_NUMBER_EXTRACTED`, `PREMISES_EXTRACTED`, `BUILDING_EXTRACTED`, `FLOOR_EXTRACTED`, `CURRENCY_EXTRACTED`, `MONTHLY_RENT_EXTRACTED`, `COMMENCEMENT_DATE_EXTRACTED` (NULL when `"Not specified"`), `EXPIRY_DATE_EXTRACTED`, `DOCUMENT_VERSION`, `UPLOADED_AT`, `IS_LATEST_VERSION`.
- **`DT_LEASE_CHUNKS` (Grain: 1 row per paragraph/clause chunk per document):**
  - `CHUNK_ID` (`STRING`), `FILE_NAME`, `LEASE_NUMBER`, `DOCUMENT_VERSION`, `IS_LATEST_VERSION`, `PREMISES_EXTRACTED`, `BUILDING_EXTRACTED`, `FLOOR_EXTRACTED`, `CHUNK_INDEX` (`NUMBER`), `CHUNK_SECTION` (`STRING`), `CHUNK_TEXT` (`STRING`), `PARSED_AT` (`TIMESTAMP_NTZ`).
  - Ready for WS4's Cortex Search service and WS5's Row Access Policy on `LEASE_NUMBER`!

### 2.9 Freshness & Data Quality Monitoring Views (`CURATED`)
- `CURATED.V_DATA_FRESHNESS_SUMMARY`: Real-time freshness across all `RAW` and `CURATED` datasets (`LAST_DATA_TIMESTAMP`, `LAST_INGESTED_AT`, `DATA_AGE_MINUTES`, `INGESTION_AGE_MINUTES`, `ROW_COUNT`, `FRESHNESS_STATUS`).
- `CURATED.V_DMF_MONITORING_RESULTS`: Wrapper over `SNOWFLAKE.LOCAL.DATA_QUALITY_MONITORING_RESULTS` filtered to `WORKPLACE_DEV`.
