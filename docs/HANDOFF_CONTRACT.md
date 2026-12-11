# WS1 Platform Handoff Contract (WS1 -> WS2, WS3, WS4, WS5)

This contract defines the immutable names, boundaries, and access rules provisioned by **WS1 (Guna)** so future workstreams can build independently without modifying WS1 scripts.

---

## 1. Shared Environment Constants

| Component | Identifier | Notes |
| :--- | :--- | :--- |
| **Database** | `WORKPLACE_DEV` | `DATA_RETENTION_TIME_IN_DAYS = 1` |
| **App / BI / AI Warehouse** | `WH_WORKPLACE_APP_XS` | `XSMALL`, `AUTO_SUSPEND = 60`, `AUTO_RESUME = TRUE` |
| **Simulator / ETL Warehouse** | `WH_WORKPLACE_ETL_XS` | `XSMALL`, `AUTO_SUSPEND = 60`, `AUTO_RESUME = TRUE` |
| **Resource Monitor** | `RM_WORKPLACE_POC` | `50` monthly credits (`75%/90%` notify, `100%` suspend, `110%` suspend immediate) |
| **Intelligence Container** | `SNOWFLAKE_INTELLIGENCE.AGENTS` | Agent registry schema + `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` |

---

## 2. Schema Ownership & Cross-Workstream Access Matrix

| Schema | Owner Role | Who Writes Here | Who Reads Here (via Future Grants) |
| :--- | :--- | :--- | :--- |
| `WORKPLACE_DEV.RAW` | `ROLE_WS3_DATA` | WS3 (Pawani) | WS5 (`SELECT` for classification/audit); **Personas blocked** |
| `WORKPLACE_DEV.CURATED` | `ROLE_WS3_DATA` | WS3 (Pawani) | WS2, WS4, WS5, `ROLE_PERSONA_BASE` (governed by WS5 policies) |
| `WORKPLACE_DEV.REFERENCE` | `ROLE_WS2_SEMANTICS` | WS2 (DDL) + WS3 (DDL & DML per Section 3.2) | WS4, WS5, `ROLE_PERSONA_BASE` |
| `WORKPLACE_DEV.SEMANTIC` | `ROLE_WS2_SEMANTICS` | WS2 (Ishita) | WS4, WS5, `ROLE_PERSONA_BASE` (`SELECT, REFERENCES` on semantic views) |
| `WORKPLACE_DEV.AI` | `ROLE_WS4_AGENTS` | WS4 (Surya) | WS5, `ROLE_PERSONA_BASE` (`USAGE` on search services, agents, tools) |
| `WORKPLACE_DEV.GOVERNANCE` | `ROLE_WS5_GOVERNANCE` | WS5 (Mayank) | WS4 (`USAGE` on logging/guardrail procs/funcs); **Personas blocked from raw entitlement tables** |

---

## 3. Identity & Persona Contract (WS1 + WS5)

- **Case-Normalized Policy Key:** `UPPER(TRIM(CURRENT_USER()))`
- WS5 entitlement tables (`GOVERNANCE.USER_REGION`, `GOVERNANCE.LEGAL_ASSIGNMENT`) must store `USER_NAME` normalized with `UPPER(TRIM(...))` matching Snowflake's `CURRENT_USER()`, **never** assumed email addresses.
- **Persona Roles:**
  - `ROLE_PERSONA_LEADERSHIP_APAC` (inherits `ROLE_PERSONA_BASE`)
  - `ROLE_PERSONA_LEGAL` (inherits `ROLE_PERSONA_BASE`)
  - `ROLE_PERSONA_FINANCE` (inherits `ROLE_PERSONA_BASE`)
- **Policy Execution Rule:** WS5 owns Row Access Policies and Masking Policies (`APPLY ... ON ACCOUNT` already granted to `ROLE_WS5_GOVERNANCE`). Because Snowflake policies execute lookups with policy-owner privileges while evaluating `CURRENT_USER()` / `CURRENT_ROLE()` against the caller, `ROLE_PERSONA_*` users do **not** need `SELECT` on `GOVERNANCE.USER_REGION` or `GOVERNANCE.LEGAL_ASSIGNMENT`.

---

## 4. Guidelines for Adding WS2–WS5 Without Breaking WS1

1. **Always start your script with your designated role & warehouse:**
   - WS2: `USE ROLE ROLE_WS2_SEMANTICS; USE WAREHOUSE WH_WORKPLACE_APP_XS;`
   - WS3: `USE ROLE ROLE_WS3_DATA; USE WAREHOUSE WH_WORKPLACE_ETL_XS;`
   - WS4: `USE ROLE ROLE_WS4_AGENTS; USE WAREHOUSE WH_WORKPLACE_APP_XS;`
   - WS5: `USE ROLE ROLE_WS5_GOVERNANCE; USE WAREHOUSE WH_WORKPLACE_APP_XS;`
2. **Never recreate `WORKPLACE_DEV`, schemas, or warehouses** inside WS2–WS5 scripts (`CREATE TABLE/VIEW/SEMANTIC VIEW/AGENT ...` inside the pre-provisioned schema only).
3. **Never add `COPY GRANTS` or `CREATE SCHEMA ... WITH MANAGED ACCESS`** that overrides WS1 future grants.
4. **Never hardcode `ACCOUNTADMIN`** in WS2–WS4 application/simulator scripts; WS1 has already delegated the required privileges to your workstream role.

---

## 5. WS3 Data & Freshness Handoff Contract (WS3 -> WS2, WS4, WS5)

Provisioned by **WS3 (Pawani)** in `ws3_data_freshness/` under `WORKPLACE_DEV.RAW` and `WORKPLACE_DEV.CURATED`. All curated objects inherit WS1 future `SELECT` grants so WS2, WS4, WS5, and governed `ROLE_PERSONA_BASE` consumers can query them immediately.

### 5.1 Additive Admin Prerequisite (One-Time)
WS3 requires `SNOWFLAKE.CORTEX_USER`, `EXECUTE TASK ON ACCOUNT`, and (on Enterprise Edition) DMF privileges on `ROLE_WS3_DATA`. These are isolated in `ws3_data_freshness/sql/00_ws3_prereq_grants_by_admin.sql` so WS1 scripts remain untouched.

### 5.2 Delivered Curated Objects & Grain

| Object (`WORKPLACE_DEV.CURATED`) | Type | Grain / Key | Downstream Consumers |
| :--- | :--- | :--- | :--- |
| `DT_DESK_INVENTORY` | Dynamic Table | `DESK_CODE` | WS2, WS5 |
| `DT_SPACE_CAPACITY` | Dynamic Table | `(SPACE_RECORD_ID, EFFECTIVE_DATE)` | WS2, WS5 |
| `DT_OCCUPANCY_EVENTS` | Dynamic Table | `(EVENT_SOURCE, EVENT_ID)` — **`PERSON_REF` excluded** | WS2, WS5 |
| `DT_OCCUPANCY_HOURLY` | Dynamic Table | `(EVENT_HOUR_UTC, ENRICHED_FLOOR_REF)` | WS2 (`SV_UTILISATION`), WS4, WS5 |
| `DT_OCCUPANCY_DAILY` | Dynamic Table | `(EVENT_DATE_UTC, ENRICHED_FLOOR_REF)` | WS2, WS4, WS5 |
| `DT_LEASES_CURRENT` | Dynamic Table | `LEASE_NUMBER` | WS2 (`SV_LEASING`), WS4, WS5 |
| `LEASE_RENT_HISTORY` | Table (Stream+Task SCD2) | `(LEASE_NUMBER, VALID_FROM)` | WS2, WS5 |
| `LEASE_STAGE_HISTORY` | Table (Stream+Task SCD2) | `(LEASE_NUMBER, VALID_FROM)` | WS2, WS5 |
| `SPACE_CAPACITY_HISTORY` | Table (Stream+Task SCD2) | `(SPACE_RECORD_ID, VALID_FROM)` | WS2, WS5 |
| `DT_LEASE_DOCUMENTS_STRUCTURED` | Dynamic Table | `FILE_NAME` (`AI_PARSE_DOCUMENT` extracted terms) | WS2, WS4, WS5 |
| `DT_LEASE_CHUNKS` | Dynamic Table | `CHUNK_ID` (`LEASE_NUMBER`, `DOCUMENT_VERSION`, `CHUNK_TEXT`) | WS4 (Cortex Search), WS5 (Search/RAP) |
| `V_SOURCE_LOCATION_IDENTIFIERS` | View | Distinct unreconciled `(SOURCE_SYSTEM, SOURCE_FLOOR_CODE)` | WS2 (`REFERENCE` crosswalk input) |
| `V_DATA_FRESHNESS_SUMMARY` | View | Dataset-level `LATEST_BUSINESS_TIMESTAMP_UTC`, `LAST_INGESTED_AT`, `INGESTION_AGE_MINUTES` | WS4 (Agent freshness), WS5 |
| `V_DATA_QUALITY_AUDIT` | View | RAW/CURATED DQ check counts | WS5 |
| `V_DMF_MONITORING_RESULTS` | View | Scheduled DMF output from `SNOWFLAKE.LOCAL.DATA_QUALITY_MONITORING_RESULTS` | WS5 (Enterprise+) |

### 5.3 Workstream-Specific Handoff Rules

1. **WS3 -> WS2 (Semantics & Reference):**
   - WS3 intentionally preserves unreconciled source floor identifiers (`FL-07`, `F-07`, `MEL-A-07`, `FLOOR-8`, `C-L3`, `BLDG-C-L3`) in `CURATED` and exposes them in `CURATED.V_SOURCE_LOCATION_IDENTIFIERS`.
   - Once WS2 defines `REFERENCE.BUILDINGS`, `REFERENCE.FLOORS`, `REFERENCE.SPACE_MASTER`, and crosswalk mappings, connect them using the template in `ws3_data_freshness/sql/08_reference_integration_hooks.sql`.
2. **WS3 -> WS4 (Agents & Search):**
   - Index `CURATED.DT_LEASE_CHUNKS` for Cortex Search (`CHUNK_TEXT`, filterable by `LEASE_NUMBER`, `IS_LATEST_VERSION`, `BUILDING_EXTRACTED`, `FLOOR_EXTRACTED`).
   - Query `CURATED.V_DATA_FRESHNESS_SUMMARY` to expose actual data timestamps and freshness status in agent responses.
3. **WS3 -> WS5 (Governance & Evaluation):**
   - **Sensitive-field inventory:** `RAW.DESK_LOGON.PERSON_REF` is flagged as a synthetic personal identifier in `RAW` (readable by `ROLE_WS5_GOVERNANCE` for classification/audit; Personas blocked) and omitted from all `CURATED` objects.
   - **Policy attachment keys:** Attach Row Access / Masking policies on `LEASE_NUMBER` (`DT_LEASES_CURRENT`, `LEASE_RENT_HISTORY`, `LEASE_STAGE_HISTORY`, `DT_LEASE_DOCUMENTS_STRUCTURED`, `DT_LEASE_CHUNKS`) and floor/building keys (`DT_OCCUPANCY_HOURLY`, `DT_OCCUPANCY_DAILY`, `DT_OCCUPANCY_EVENTS`) per WS1 policy rules.
   - **Full column contracts:** See `ws3_data_freshness/docs/DATA_DICTIONARY.md` and `ws3_data_freshness/docs/SOURCE_DATA_INVENTORY.md`.
