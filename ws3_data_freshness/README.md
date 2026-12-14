# WS3 · Pawani · Data and Freshness

Implements the **Data and Freshness** workstream of the Snowflake Context Layer MVP inside `WORKPLACE_DEV.RAW` and `WORKPLACE_DEV.CURATED`, following the WS1 Platform Handoff Contract (`docs/HANDOFF_CONTRACT.md`) without modifying WS1 or crossing into WS2/WS4/WS5 responsibilities.

---

## Architecture Overview

1. **RAW Layer (`WORKPLACE_DEV.RAW`)** — Lossless source ingestion preserving all raw strings, duplicates, mixed timestamps, and synthetic `PERSON_REF` (blocked from Personas):
   - Internal stages (`STG_WS3_CSV_FILES`, `STG_WS3_LEASE_DOCS` with `SNOWFLAKE_SSE` + Directory Table)
   - Raw tables (`SENSOR_READING`, `DESK_LOGON`, `DESK_INVENTORY`, `SPACE_MASTER`, `LEASE_RECORDS`, `LEASE_DOCUMENT_MANIFEST`, `LEASE_DOCUMENTS_PARSED`)
2. **Cortex AI Document Parsing (`AI_PARSE_DOCUMENT`)** — Parses lease PDFs in `LAYOUT` mode (`04_lease_pdf_ai_parse.sql`) with an automated Directory Stream (`STR_LEASE_DOCS_DIR`) + Task (`TSK_PARSE_NEW_LEASE_PDFS`) for newly uploaded PDFs.
3. **CURATED Dynamic Tables (`WORKPLACE_DEV.CURATED`)** — Pure SQL transformations (`05_curated_dynamic_tables.sql`):
   - `DT_DESK_INVENTORY`, `DT_SPACE_CAPACITY`
   - `DT_OCCUPANCY_EVENTS` (deduplicated, UTC-normalized, boolean-standardized, floor imputed via `DESK_CODE`, **`PERSON_REF` excluded**)
   - `DT_OCCUPANCY_HOURLY` & `DT_OCCUPANCY_DAILY` (hourly & daily floor occupancy and utilisation grain)
   - `DT_LEASES_CURRENT` (deduplicated latest lease state)
   - `DT_LEASE_DOCUMENTS_STRUCTURED` & `DT_LEASE_CHUNKS` (extracted lease terms & section chunks for WS4 Cortex Search)
4. **Streams & Tasks Historical Management (`06_streams_and_tasks_history.sql`)** — Used only where SCD Type 2 history is required:
   - `LEASE_RENT_HISTORY`, `LEASE_STAGE_HISTORY`, `SPACE_CAPACITY_HISTORY` (handles out-of-order / late-arriving historical updates)
   - Controlled SQL occupancy simulator (`SP_SIMULATE_OCCUPANCY_BATCH` + suspended demo task `TSK_SIMULATE_OCCUPANCY_DEMO`)
5. **Freshness & Data Quality Monitoring (`07_dmf_and_freshness_monitoring.sql`)**:
   - Built-in DMFs (`SNOWFLAKE.CORE.FRESHNESS`, `ROW_COUNT`, `NULL_COUNT`, `DUPLICATE_COUNT`) + custom SQL DMFs (`DMF_INVALID_EVENT_COUNT`, `DMF_MISSING_FLOOR_OR_PRESENCE_COUNT`, `DMF_MISSING_COMMENCEMENT_COUNT`)
   - Edition-agnostic SQL monitoring views (`V_DATA_FRESHNESS_SUMMARY`, `V_DATA_QUALITY_AUDIT`, `V_DMF_MONITORING_RESULTS`)
6. **WS2 Integration Hooks (`08_reference_integration_hooks.sql`)** — Exposes `V_SOURCE_LOCATION_IDENTIFIERS` and a non-invasive template for joining WS2's `WORKPLACE_DEV.REFERENCE` tables once WS2 defines canonical IDs.

---

## Execution Order

| Order | Script | Purpose | Required Role |
| :---: | :--- | :--- | :--- |
| 0 | [`sql/00_ws3_prereq_grants_by_admin.sql`](sql/00_ws3_prereq_grants_by_admin.sql) | One-time missing grants (`CORTEX_USER`, `EXECUTE TASK`, DMF roles) | `ACCOUNTADMIN` |
| 1 | [`sql/01_raw_stages_and_file_formats.sql`](sql/01_raw_stages_and_file_formats.sql) | Internal stages & lossless CSV format | `ROLE_WS3_DATA` |
| 2 | [`sql/02_raw_tables.sql`](sql/02_raw_tables.sql) | Raw tables + `CHANGE_TRACKING = TRUE` | `ROLE_WS3_DATA` |
| *Upload* | *Stage Upload* | Upload `sample_data/extracted/*.csv` to `@STG_WS3_CSV_FILES` and `*.pdf` to `@STG_WS3_LEASE_DOCS` | Snowsight UI / CLI |
| 3 | [`sql/03_load_raw_sample_data.sql`](sql/03_load_raw_sample_data.sql) | `COPY INTO` raw tables from stage | `ROLE_WS3_DATA` |
| 4 | [`sql/04_lease_pdf_ai_parse.sql`](sql/04_lease_pdf_ai_parse.sql) | `AI_PARSE_DOCUMENT` merge + Directory Stream/Task | `ROLE_WS3_DATA` |
| 5 | [`sql/05_curated_dynamic_tables.sql`](sql/05_curated_dynamic_tables.sql) | All 8 CURATED Dynamic Tables | `ROLE_WS3_DATA` |
| 6 | [`sql/06_streams_and_tasks_history.sql`](sql/06_streams_and_tasks_history.sql) | SCD2 history tables, streams, procs, tasks & simulator | `ROLE_WS3_DATA` |
| 7 | [`sql/07_dmf_and_freshness_monitoring.sql`](sql/07_dmf_and_freshness_monitoring.sql) | Freshness/DQ views + built-in & custom DMFs | `ROLE_WS3_DATA` |
| 8 | [`sql/08_reference_integration_hooks.sql`](sql/08_reference_integration_hooks.sql) | WS2 source identifier handoff view & join template | `ROLE_WS3_DATA` |
| 90 | [`sql/90_test_and_verify_ws3.sql`](sql/90_test_and_verify_ws3.sql) | Edge-case tests (duplicates, nulls, privacy, late arrivals) | `ROLE_WS3_DATA` |

---

## What Each SQL File Does (Simple Guide)

- **`00_ws3_prereq_grants_by_admin.sql`:** One-time `ACCOUNTADMIN` grants allowing `ROLE_WS3_DATA` to run Cortex `AI_PARSE_DOCUMENT`, automated tasks, and Data Metric Functions.
- **`01_raw_stages_and_file_formats.sql`:** Creates the internal Snowflake landing folders (`@STG_WS3_CSV_FILES` and `@STG_WS3_LEASE_DOCS`) and CSV format rules.
- **`02_raw_tables.sql`:** Creates the 7 raw landing tables (`SENSOR_READING`, `DESK_LOGON`, `DESK_INVENTORY`, `SPACE_MASTER`, `LEASE_RECORDS`, `LEASE_DOCUMENT_MANIFEST`, `LEASE_DOCUMENTS_PARSED`).
- **`03_load_raw_sample_data.sql`:** Loads the uploaded CSV files from `@STG_WS3_CSV_FILES` into the `RAW` tables without altering raw values.
- **`04_lease_pdf_ai_parse.sql` / `04b_lease_pdf_trial_fallback.sql`:** Extracts text and layout from lease PDFs using `AI_PARSE_DOCUMENT` (with `04b` as a trial fallback when AI features are restricted without a payment method).
- **`05_curated_dynamic_tables.sql`:** Cleans, deduplicates, and standardizes raw data into 8 live Dynamic Tables (removing `PERSON_REF` from `CURATED` and splitting lease PDFs into searchable chunks).
- **`06_streams_and_tasks_history.sql`:** Tracks historical changes in lease rent, lease stage, and space capacity (SCD Type 2) and sets up the controlled occupancy event simulator.
- **`07_dmf_and_freshness_monitoring.sql`:** Creates real-time freshness and data-quality views (`V_DATA_FRESHNESS_SUMMARY`, `V_DATA_QUALITY_AUDIT`) plus automated Data Metric Functions.
- **`08_reference_integration_hooks.sql`:** Exposes unreconciled source location codes (`V_SOURCE_LOCATION_IDENTIFIERS`) for WS2 and provides the canonical join template.
- **`90_test_and_verify_ws3.sql`:** Verifies row counts, duplicate removal, privacy (`PERSON_REF` exclusion), and freshness.

---

## Documentation & Helpers

- [`docs/SOURCE_DATA_INVENTORY.md`](docs/SOURCE_DATA_INVENTORY.md) — Sample CSV & PDF inventory and edge cases
- [`docs/DATA_DICTIONARY.md`](docs/DATA_DICTIONARY.md) — RAW & CURATED table contracts for WS2, WS4, and WS5
- [`docs/SNOWFLAKE_ISSUES_AND_FIXES.md`](docs/SNOWFLAKE_ISSUES_AND_FIXES.md) — Exact Snowflake prerequisite & troubleshooting actions
- [`scripts/deploy_ws3.ps1`](scripts/deploy_ws3.ps1) & [`scripts/verify_ws3.ps1`](scripts/verify_ws3.ps1) — Dry-run & CLI runners

### Quick Local Validation (PowerShell)
```powershell
.\ws3_data_freshness\scripts\deploy_ws3.ps1 -DryRun
.\ws3_data_freshness\scripts\verify_ws3.ps1 -DryRun
```
