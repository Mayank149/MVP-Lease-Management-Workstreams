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

---

## 6. WS4 Agents & Search Handoff Contract (WS4 -> WS1, WS2, WS5)

Provisioned by **WS4 (Surya)** in `ws4_agents_search/` under `WORKPLACE_DEV.AI` and registered in `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT`. Designed to run immediately on top of WS1 + WS3 while attaching WS2 Semantic Views and WS5 Governance hooks cleanly without modifying upstream scripts.

### 6.1 Additive Admin Prerequisite (One-Time)
WS4 requires `MODIFY ON SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` on `ROLE_WS4_AGENTS` and `CHANGE_TRACKING = TRUE` on `CURATED.DT_LEASE_CHUNKS`. Both are isolated in `ws4_agents_search/sql/00_ws4_prereq_grants_by_admin.sql` so WS1 and WS3 scripts remain untouched.

### 6.2 Delivered AI Objects & Execution Boundaries

| Object (`WORKPLACE_DEV.AI`) | Type | Caller / Owner Model | Downstream Consumers |
| :--- | :--- | :--- | :--- |
| `LEASE_CHUNKS_SEARCH` | Cortex Search Service | Owner's Rights index over `CURATED.DT_LEASE_CHUNKS` | WS4 (`SP_SEARCH_LEASE_CLAUSES`), WS1 MCP (`09_mcp_server_setup.sql`) |
| `WORKPLACE_CONTEXT_AGENT` | Cortex Agent | Registered in `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` | `ROLE_PERSONA_BASE`, WS5, Snowsight Intelligence |
| `SP_SEARCH_LEASE_CLAUSES` | Stored Procedure | `EXECUTE AS CALLER` | Agent (`LeaseClauseSearch` tool), `ROLE_PERSONA_BASE` |
| `SP_GET_DATA_FRESHNESS` | Stored Procedure | `EXECUTE AS CALLER` | Agent (`DataFreshnessCheck` tool), `ROLE_PERSONA_BASE` |
| `SP_LIST_SUPPORTED_CAPABILITIES` | Stored Procedure | `EXECUTE AS CALLER` | Agent (`SupportedCapabilitiesCheck` tool), WS5 |
| `SP_START_AGENT_THREAD` | Stored Procedure | `EXECUTE AS OWNER` | `ROLE_PERSONA_BASE`, WS5 |
| `SP_GET_MY_THREAD_HISTORY` | Stored Procedure | `EXECUTE AS OWNER` (filtered by `CURRENT_USER()`) | `SP_RUN_AGENT_WITH_TRACE` |
| `SP_RUN_AGENT_WITH_TRACE` | Stored Procedure | `EXECUTE AS CALLER` | Automated SQL verification, WS5 evaluation runner |
| `SP_LOG_AGENT_TRACE` | Stored Procedure | `EXECUTE AS OWNER` | `SP_RUN_AGENT_WITH_TRACE`, REST/UI trace capture |
| `SP_SUBMIT_AGENT_FEEDBACK` | Stored Procedure | `EXECUTE AS OWNER` | `ROLE_PERSONA_BASE`, WS5 |
| `AGENT_THREADS`, `AGENT_INTERACTION_TRACES`, `AGENT_FEEDBACK` | Tables | Restricted (`ROLE_WS4_AGENTS`, `ROLE_WS5_GOVERNANCE`) | WS5 audit & evaluation |
| `V_AGENT_TRACE_EXPORT`, `V_AGENT_FEEDBACK_SUMMARY`, `V_WS5_EVALUATION_EVIDENCE` | Views | `SELECT` granted to `ROLE_WS5_GOVERNANCE` | WS5 (`GOVERNANCE.ANSWER_LOG`, evaluation suite) |

### 6.3 Workstream-Specific Handoff Rules (WS4)

1. **WS2 -> WS4 (Semantic Views Attachment):**
   - Baseline deployment (`04_cortex_agent_baseline.sql`) runs cleanly before WS2 exists.
   - Once Ishita (WS2) creates `WORKPLACE_DEV.SEMANTIC.SV_UTILISATION`, `SV_LEASING`, and/or `SV_WORKPLACE`, run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` (or `deploy_ws4.ps1 -Phase ws2_upgrade`) to dynamically attach Cortex Analyst tools for each deployed semantic view without altering WS4 custom tools.
2. **WS4 <-> WS5 (Row Access Security & Trace Auditability):**
   - **Document Search Security (Section 6):** Because Cortex Search runs with Owner's Rights, `WORKPLACE_CONTEXT_AGENT` uses `SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`) rather than exposing `LEASE_CHUNKS_SEARCH` unfiltered. When WS5 attaches a Row Access Policy to `CURATED.DT_LEASE_CHUNKS`, allow `ROLE_WS3_DATA` / `ROLE_WS4_AGENTS` to keep search indexing functional while filtering `ROLE_PERSONA_*` rows via `GOVERNANCE.LEGAL_ASSIGNMENT`.
   - **Trace & Query Evidence (Handoff 8):** WS5 reads `WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE` (includes `USER_NAME`, `USER_ROLE`, `QUESTION_TEXT`, `ANSWER_TEXT`, `ANSWER_STATUS`, `TOOLS_INVOKED`, `SQL_QUERY_IDS`, `SEMANTIC_VERSION`, freshness timestamps, and linked feedback) to populate `GOVERNANCE.ANSWER_LOG` and reproduce evaluations.
3. **Full WS4 Details:** See `ws4_agents_search/README.md`, `ws4_agents_search/docs/AGENT_TOOLS_AND_CONTRACTS.md`, and `ws4_agents_search/docs/SNOWFLAKE_ISSUES_AND_FIXES.md`.

---

## 7. WS2 Semantics & Reference Handoff Contract (WS2 -> WS3, WS4, WS5)

Provisioned by **WS2 (Ishita)** in `ws2_semantics_reference/` under `WORKPLACE_DEV.REFERENCE` and `WORKPLACE_DEV.SEMANTIC`. Designed to run on top of WS1 + WS3 while plugging cleanly into WS3 enrichment hooks, WS4 Cortex Analyst tools, and WS5 Row Access / Masking Policies.

### 7.1 Delivered Reference & Semantic Objects

| Object (`WORKPLACE_DEV`) | Type | Key / Grain | Downstream Consumers |
| :--- | :--- | :--- | :--- |
| `REFERENCE.BUILDINGS` | Table | `BUILDING_ID` (`REGION`, `TIMEZONE_IANA`, `STREET_ADDRESS`) | WS3, WS4, WS5 (`REGION` policy) |
| `REFERENCE.FLOORS` | Table | `FLOOR_ID` (`BUILDING_ID`, `FLOOR_NAME`) | WS3, WS4, WS5 |
| `REFERENCE.SPACE_MASTER` | Table | `FLOOR_ID` (`TOTAL_DESKS`, `BOOKABLE_DESKS`, `CLOSURES`, `IS_FLOOR_CLOSED`) | WS3, WS2 `SV_UTILISATION`/`SV_WORKPLACE`, WS5 |
| `REFERENCE.FLOOR_CROSSWALK` | Table | `SOURCE_FLOOR_CODE` -> `(CANONICAL_BUILDING_ID, CANONICAL_FLOOR_ID)` | WS3 (`08_reference_integration_hooks.sql`), WS2 |
| `REFERENCE.NAME_CROSSWALK` | Table | `(ALIAS_TYPE, NORMALIZED_ALIAS, PARENT_BUILDING_ID)` | WS2, WS4 |
| `REFERENCE.LEASE_METADATA` | Table | `LEASE_NUMBER` (`CANONICAL_BUILDING_ID`, `CANONICAL_FLOOR_ID`, `LANDLORD`) | WS2 `SV_LEASING`/`SV_WORKPLACE`, WS5 |
| `REFERENCE.METRIC_DEFINITIONS` | Table | `METRIC_ID` (approved formulas, grain, denominator, closures, `v1.0.0`) | WS4, WS5 |
| `REFERENCE.VERIFIED_TEST_QUESTIONS` | Table | `TEST_QUESTION_ID` (`>= 2` verified SQL & expected rules per metric) | WS4, WS5 evaluation suite |
| `REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS` | View | Audits WS3 `V_SOURCE_LOCATION_IDENTIFIERS` against `FLOOR_CROSSWALK` | WS2, WS3, WS5 |
| `REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED` | Stored Procedure | Syncs `SPACE_MASTER` from WS3 `CURATED.DT_SPACE_CAPACITY` | WS3 (`ROLE_WS3_DATA`), WS2 |
| `SEMANTIC.V_UTILISATION_HOURLY` | View | `(EVENT_HOUR_UTC, FLOOR_ID)` | `SV_UTILISATION`, `SV_WORKPLACE`, WS5 |
| `SEMANTIC.V_LEASES_CANONICAL`, `V_LEASE_*_HISTORY_CANONICAL` | Views | `LEASE_NUMBER` / `*_HISTORY_ID` | `SV_LEASING`, `SV_WORKPLACE`, WS5 |
| `SEMANTIC.V_WORKPLACE_FLOOR_MONTHLY` | View | `(EVENT_MONTH_UTC, FLOOR_ID)` | BI / SQL verification, WS5 |
| `SEMANTIC.SV_UTILISATION` | Semantic View | `v1.0.0` (M1 Utilisation & closures) | WS4 (`UtilisationAnalyst`), WS1 MCP, WS5 |
| `SEMANTIC.SV_LEASING` | Semantic View | `v1.0.0` (M3 Leasing & SCD2 history) | WS4 (`LeasingAnalyst`), WS1 MCP, WS5 |
| `SEMANTIC.SV_WORKPLACE` | Semantic View | `v1.0.0` (M3 Cross-domain conformed star) | WS4 (`WorkplaceAnalyst`), WS5 |

### 7.2 Workstream-Specific Handoff Rules (WS2)

1. **WS2 <-> WS3 (Reference Loading & Enrichment):**
   - WS3 owns loading/maintaining reference values (`ROLE_WS3_DATA` holds DML on `REFERENCE` tables and `USAGE` on `REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED()`).
   - Once WS2 steps `01`–`02` are run, WS3 can uncomment `CURATED.V_OCCUPANCY_HOURLY_CANONICAL` in `ws3_data_freshness/sql/08_reference_integration_hooks.sql`.
2. **WS2 -> WS4 (Agent Upgrade):**
   - After WS2 creates `SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE`, run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` (or `deploy_ws4.ps1 -Phase ws2_upgrade`) to attach all 3 Cortex Analyst tools to `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT`.
3. **WS2 <-> WS5 (Governance Propagation & Evaluation):**
   - All `SEMANTIC.V_*` and `SEMANTIC.SV_*` objects query `CURATED.*` directly so WS5 Row Access and Masking Policies on `CURATED` tables enforce automatically against the caller's `CURRENT_USER()` / `CURRENT_ROLE()`.
   - Full WS2 details: see `ws2_semantics_reference/README.md`, `ws2_semantics_reference/docs/SEMANTIC_CONTRACT_AND_METRICS.md`, and `ws2_semantics_reference/docs/SNOWFLAKE_ISSUES_AND_FIXES.md`.
