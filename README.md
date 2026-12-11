# Snowflake Context Layer — MVP Integration Repository

Five connected workstreams sharing one Snowflake database (`WORKPLACE_DEV`), aligned identifiers, and governance boundaries per [`snowflake_context_layer_mvp_integration_plan.pdf`](snowflake_context_layer_mvp_integration_plan.pdf).

## Current Workstream Status

| Workstream | Owner | Scope | Status | Module Root |
| :--- | :--- | :--- | :--- | :--- |
| **WS1** | Guna | Platform and Access (`WORKPLACE_DEV`, warehouses, roles, Snowflake Intelligence) | Implemented | [`sql/`](sql/) & [`scripts/`](scripts/) |
| **WS2** | Ishita | Semantics and Reference (`REFERENCE.*`, `SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) | Implemented | [`ws2_semantics_reference/`](ws2_semantics_reference/README.md) |
| **WS3** | Pawani | Data and Freshness (`RAW.*`, `CURATED.*`, `AI_PARSE_DOCUMENT`, DMFs, simulator) | Implemented | [`ws3_data_freshness/`](ws3_data_freshness/README.md) |
| **WS4** | Surya | Agents and Search (`AI.*`, Cortex Search, custom tools, Cortex Agent, threads/traces/feedback) | Implemented | [`ws4_agents_search/`](ws4_agents_search/README.md) |
| **WS5** | Mayank Bansal | Governance and Evaluation (`GOVERNANCE.*`, Row Access/Masking policies, 20+ eval cases) | Pending | *Awaiting WS5* |

> **Integration Contract:** See [`docs/HANDOFF_CONTRACT.md`](docs/HANDOFF_CONTRACT.md) for immutable environment constants, schema ownership boundaries, and cross-workstream handoffs.

---

## WS1 · Guna · Platform and Access

Owns the shared Snowflake foundation (`WORKPLACE_DEV`), compute & cost controls, RBAC & workstream ownership grants, identity verification, Snowflake Intelligence access surface, and optional M3 OAuth/MCP integrations.

### Execution Order

| Order | Script | Purpose | Required Role |
| :---: | :--- | :--- | :--- |
| 0 | `sql/00_preflight_checks.sql` | Read-only check for edition, region, Cortex & roles | Current user / `ACCOUNTADMIN` |
| 1 | `sql/01_cost_controls.sql` | Creates `RM_WORKPLACE_POC` (50 credits/month cap) | `ACCOUNTADMIN` |
| 2 | `sql/02_warehouses.sql` | Creates `WH_WORKPLACE_APP_XS` & `WH_WORKPLACE_ETL_XS` | `ACCOUNTADMIN` / `SYSADMIN` |
| 3 | `sql/03_database_and_schemas.sql` | Creates `WORKPLACE_DEV` + 6 schemas | `SYSADMIN` |
| 4 | `sql/04_roles_and_hierarchy.sql` | Creates WS1–WS5 & Persona roles + hierarchy | `SECURITYADMIN` |
| 4b | `sql/04b_user_role_assignments.sql` | Binds actual Snowflake usernames (`CURRENT_USER()`) | `SECURITYADMIN` |
| 5 | `sql/05_grants_and_contracts.sql` | Transfers schema ownership & sets future grants | `ACCOUNTADMIN` / `SYSADMIN` / `SECURITYADMIN` |
| 6 | `sql/06_identity_verification.sql` | Validates `UPPER(TRIM(CURRENT_USER()))` & persona switch | `ROLE_WS1_PLATFORM_ADMIN` |
| 7 | `sql/07_snowflake_intelligence.sql` | Initializes `SNOWFLAKE_INTELLIGENCE` & agent grants | `ACCOUNTADMIN` |
| 90 | `sql/90_verify_ws1.sql` | Non-destructive M0–M4 completion check | `ACCOUNTADMIN` / `ROLE_WS1_PLATFORM_ADMIN` |

### Optional M3 Modules (Only If Required)
- `sql/optional_m3/08_oauth_ask_panel.sql`: OAuth / External OAuth security integration for an external Ask panel.
- `sql/optional_m3/09_mcp_server_setup.sql`: Snowflake-managed MCP server exposing WS2/WS4 tools.

## WS1 Completion Test (Section 2)
Run `sql/90_verify_ws1.sql` and confirm:
1. All 6 schemas report `PASS` with their assigned workstream role owners.
2. Both X-Small warehouses report `PASS` (`AUTO_SUSPEND <= 60`, bound to `RM_WORKPLACE_POC`).
3. A signed-in user can switch to a persona role and execute under their actual `CURRENT_USER()` identity.

---

## WS2 · Ishita · Semantics and Reference

Implemented in [`ws2_semantics_reference/`](ws2_semantics_reference/README.md) inside `WORKPLACE_DEV.REFERENCE` and `WORKPLACE_DEV.SEMANTIC`:
- **Canonical Reference & Crosswalk Model (`WORKPLACE_DEV.REFERENCE`)**: `BUILDINGS`, `FLOORS`, `SPACE_MASTER` (with `CLOSURES` & `TIMEZONE_IANA`), `FLOOR_CROSSWALK`, `NAME_CROSSWALK`, `LEASE_METADATA`, `METRIC_DEFINITIONS`, `VERIFIED_TEST_QUESTIONS`, `V_UNMAPPED_SOURCE_IDENTIFIERS`, and `SP_SYNC_SPACE_MASTER_FROM_CURATED`.
- **Governed Base Views & Three Semantic Views (`WORKPLACE_DEV.SEMANTIC`)**: `SV_UTILISATION` (M1), `SV_LEASING` (M3), and `SV_WORKPLACE` (M3 cross-domain star schema) with approved metric definitions (`v1.0.0`), synonyms, AI SQL generation rules, and `>= 2` verified test questions per metric.
- **Zero-Breakage Plug-In**: Reads WS3 `CURATED.*` directly (preserving WS5 Row Access & Masking Policies) and attaches directly to WS4's `WORKPLACE_CONTEXT_AGENT` via `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql`.

Quick local validation:
```powershell
.\ws2_semantics_reference\scripts\deploy_ws2.ps1 -DryRun
.\ws2_semantics_reference\scripts\verify_ws2.ps1 -DryRun
```

---

## WS3 · Pawani · Data and Freshness

Implemented in [`ws3_data_freshness/`](ws3_data_freshness/README.md) inside `WORKPLACE_DEV.RAW` and `WORKPLACE_DEV.CURATED`. See [`ws3_data_freshness/README.md`](ws3_data_freshness/README.md) for execution order (`00`–`08`, `90`), [`ws3_data_freshness/docs/DATA_DICTIONARY.md`](ws3_data_freshness/docs/DATA_DICTIONARY.md), and [`ws3_data_freshness/docs/SNOWFLAKE_ISSUES_AND_FIXES.md`](ws3_data_freshness/docs/SNOWFLAKE_ISSUES_AND_FIXES.md).

---

## WS4 · Surya · Agents and Search

Implemented in [`ws4_agents_search/`](ws4_agents_search/README.md) inside `WORKPLACE_DEV.AI` and `SNOWFLAKE_INTELLIGENCE`:
- **Cortex Search (`AI.LEASE_CHUNKS_SEARCH`)**: Indexes WS3 `CURATED.DT_LEASE_CHUNKS` for clause retrieval.
- **Caller-Governed Custom Tools (`EXECUTE AS CALLER`)**: `SP_SEARCH_LEASE_CLAUSES` (enforces Row Access Policies on lease chunks), `SP_GET_DATA_FRESHNESS` (exposes WS3 freshness timestamps), and `SP_LIST_SUPPORTED_CAPABILITIES` (honest refusal guard).
- **Threads, Traces & Feedback**: `AGENT_THREADS`, `AGENT_INTERACTION_TRACES`, `AGENT_FEEDBACK`, `SP_RUN_AGENT_WITH_TRACE`, `SP_SUBMIT_AGENT_FEEDBACK`, and WS5 export view `AI.V_WS5_EVALUATION_EVIDENCE`.
- **Modular Cortex Agent (`AI.WORKPLACE_CONTEXT_AGENT`)**: Deploys baseline immediately (`04_cortex_agent_baseline.sql`) and attaches WS2 Semantic Views dynamically once deployed (`05_attach_ws2_semantic_views.sql`).

Quick local validation:
```powershell
.\ws4_agents_search\scripts\deploy_ws4.ps1 -DryRun
.\ws4_agents_search\scripts\verify_ws4.ps1 -DryRun
```
