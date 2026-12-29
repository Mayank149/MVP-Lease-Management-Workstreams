# Lease Management — Snowflake Context Layer MVP

## 30-Second Executive Summary

This repository implements an end-to-end **Snowflake Context Layer MVP** for workplace utilisation and commercial lease intelligence inside a single shared Snowflake database (`WORKPLACE_DEV`). Five connected workstreams deliver the full stack — from cost-controlled platform provisioning (`WS1`) and real-time ingestion/document parsing (`WS3`), through canonical reference models and Cortex Analyst semantic views (`WS2`), to a caller-governed assistant with Cortex Search (`WS4`), all protected by Row Access Policies, Dynamic Data Masking, persistent audit/feedback logging, and a 24-case evaluation suite (`WS5`).

**Key Capabilities Demonstrated:**
- Natural-language analytical queries backed by governed SQL (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) with automatic inline **Visual Comparison** bar charts and Wikipedia-style dotted-underline hover citations.
- Identity-aware access control across 8 roles (WS1–WS5 + `Leadership APAC`, `Legal`, `Finance`) via a custom **RoleSelector** popover enforced identically on SQL and lease clause search.
  - `Finance`: rent and utilisation, no lease clauses. `Legal`: clauses and terms, no rent or utilisation. `Leadership APAC`: all three. Each persona sees only leases in its assigned region.
- **Human-in-the-Loop (HITL)** low-confidence review workflow: verify (`Looks Right`), retry up to 3 attempts with alternative retrieval strategies, or **Flag Issue** (`HITL_FLAGGED` badge in Audit & Feedback Logs).
- Live data freshness exposure with single human-readable status & age badges (e.g. `MIXED_FRESHNESS (8d old)`), interactive column-level SVG SQL Query Lineage, Gemini primary + Groq fallback orchestration, persistent `GOVERNANCE.ANSWER_LOG` & `FEEDBACK_LOG` review drawers with **one-click CSV export** (restricted to `GUNA` and `MAYANK`), and repeatable 30-case evaluation.

> **Key Documentation:** [Integration Plan PDF](snowflake_context_layer_mvp_integration_plan.pdf) | [Handoff Contract](docs/HANDOFF_CONTRACT.md) | [Change & Fix History](docs/CHANGELOG.md)

---

## Workstream Ownership & Live Deployment Status

| Workstream | Owner | Scope | Schemas / Surfaces | Live Snowflake Status | Module Root |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **WS1** | Guna | Platform and Access | `WORKPLACE_DEV`, Warehouses, Roles, `SNOWFLAKE_INTELLIGENCE` | Deployed & Verified | [sql/](sql/) & [scripts/](scripts/) |
| **WS2** | Ishita | Semantics and Reference | `REFERENCE.*`, `SEMANTIC.*` (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) | Deployed & Verified | [ws2_semantics/](ws2_semantics/README.md) |
| **WS3** | Pawani | Data and Freshness | `RAW.*`, `CURATED.*`, `AI_PARSE_DOCUMENT`, DMFs | Deployed & Verified | [ws3_data_freshness/](ws3_data_freshness/README.md) |
| **WS4** | Surya | Agents and Search | `AI.*`, Cortex Search, Custom Tools, Local/Web Assistant (`web_trial_agent.py`) | Deployed & Live (Web UI + Gemini/Groq) | [ws4_agents_search/](ws4_agents_search/README.md) |
| **WS5** | Mayank Bansal | Governance and Evaluation | `GOVERNANCE.*`, RAPs, Masking, Tags, Audit/Feedback Logs, 30 Eval Cases | Deployed (20/20 Baseline, 28/30 Full Edge-Case Benchmark) | [ws5_governance_evaluation/](ws5_governance_evaluation/README.md) |

---

## Quick Start: Run the App (Single Command)

1. **Install Python dependencies (first time only):**
   ```powershell
   pip install -r .\requirements.txt
   ```
2. **Configure `ws4_agents_search/.env`:**
   Set `SNOWFLAKE_ACCOUNT`, default/per-role Snowflake credentials (`WS1`–`WS5`, `LEADERSHIP_APAC`, `LEGAL`, `FINANCE`), `GEMINI_API_KEY`, and optional `GROQ_API_KEY`.
3. **Build the React UI & start the server with one command:**
   ```powershell
   python .\run_app.py
   ```
   *(Automatically runs `npm install` on first run and rebuilds `frontend/dist/` whenever any file in `frontend/` is newer than the last build, then launches FastAPI serving both `/api/*` and the React UI. Pass `--check` for a quick pre-demo readiness check or `--rebuild` to force a rebuild.)*
4. **Open in browser:** `http://127.0.0.1:8000`

### UI Project Structure (`frontend/`)
- `frontend/src/App.tsx` — Top-level state, streaming orchestration, refresh-persistent session with 5-minute TTL & mid-stream resume, governance drawers, and modals
- `frontend/src/api.ts` — Typed FastAPI client (including NDJSON `/api/ask/stream`, `/api/ask/status/{request_id}` resume polling & `/api/lineage`)
- `frontend/src/components/` — Modular components (`Sidebar` with architectural rail styling, `RoleSelector`, `ArchitecturalBackdrop`, `TopBar`, `ChatMessage`, `MarkdownRenderer`, `ComparisonChart`, `ProgressStepper`, `Composer`, `AuditDrawer`, `FeedbackDrawer`, `DetailModal`, `MetricsModal`, `LineageModal`)
- `frontend/src/utils/exportCsv.ts` — One-click CSV export for Audit Log, Feedback Log, and Evaluation Cases
- `ws4_agents_search/scripts/web_trial_agent.py` — Pure FastAPI backend serving API routes and `frontend/dist/`

---

## Interface Screenshots

### Home Screen, Wissen Branding, 4-Role Selector & Quick Demo Cases
![Lease Management Assistant Home](docs/images/lease_management_home.png)

### Governed Lease Clause Response & Dotted-Underline Hover Citations
![LEASE-5001 Escalation Terms Response](docs/images/lease_management_chat_response.png)

### Global Portfolio Comparison Table & Automatic Data Visualization
![Global Portfolio by Region Visual Chart](docs/images/lease_management_chart.png)

### Interactive Column-Level SQL Query Lineage
![Interactive SQL Query Lineage](docs/images/lease_management_lineage.png)

### Data Validation Suite & 10% Missing-Field Document Gate
![Data Validation Suite Modal](docs/images/lease_management_data_validation.png)

---

## WS1: Platform and Access (Guna)

**30-Second Summary:** Provisions the shared `WORKPLACE_DEV` database, six modular schemas, two cost-capped X-Small warehouses (`WH_WORKPLACE_APP_XS`, `WH_WORKPLACE_ETL_XS` under `RM_WORKPLACE_POC` at 50 credits/month), workstream builder roles (`ROLE_WS1`–`ROLE_WS5`), consumer persona roles (`ROLE_PERSONA_BASE`, `LEADERSHIP_APAC`, `LEGAL`, `FINANCE`), future grants, and the `SNOWFLAKE_INTELLIGENCE` access surface.

- **What Each SQL File Does (`sql/`):**
  - `00_preflight_checks.sql`: Checks account region, edition, active role, and available Cortex roles before setup.
  - `01_cost_controls.sql`: Creates `RM_WORKPLACE_POC` (50-credit monthly cap) to prevent runaway trial spend.
  - `02_warehouses.sql`: Creates two X-Small warehouses (`WH_WORKPLACE_APP_XS` and `WH_WORKPLACE_ETL_XS`) with 60-second auto-suspend.
  - `03_database_and_schemas.sql`: Creates `WORKPLACE_DEV` and the 6 isolated schemas (`RAW`, `CURATED`, `REFERENCE`, `SEMANTIC`, `AI`, `GOVERNANCE`).
  - `04_roles_and_hierarchy.sql`: Creates the 5 workstream builder roles and 4 consumer persona roles.
  - `04b_user_role_assignments.sql`: Binds real Snowflake usernames (`CURRENT_USER()`) to their assigned roles.
  - `05_grants_and_contracts.sql`: Transfers schema ownership to each workstream role, grants WS5 policy privileges, and sets cross-workstream future grants.
  - `06_identity_verification.sql`: Confirms `UPPER(TRIM(CURRENT_USER()))` identity matching and persona role switching.
  - `07_snowflake_intelligence.sql`: Initializes `SNOWFLAKE_INTELLIGENCE.AGENTS` and `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT`.
  - `90_verify_ws1.sql`: Verifies all schemas, warehouses, cost controls, and roles report `PASS`.
- **Troubleshooting:** [docs/SNOWFLAKE_ISSUES_AND_FIXES.md](docs/SNOWFLAKE_ISSUES_AND_FIXES.md)

---

## WS2: Semantics and Reference (Ishita)

**30-Second Summary:** Reconciles inconsistent source building/floor/property codes into a canonical location model (`BUILDINGS`, `FLOORS`, `SPACE_MASTER`, `LOCATION_CROSSWALK`) and exposes three Cortex Analyst Semantic Views (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) backed by resolved floor-level views that prevent rent fan-out.

- **Key Components:** `REFERENCE` canonical tables & `LOCATION_CROSSWALK`, 7 resolved views (including `V_WORKPLACE_FLOOR_SUMMARY`), `V_UNMAPPED_SOURCE_CODES`, and Semantic Views `SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`.
- **Execution Order & File Guide:** See [ws2_semantics/README.md](ws2_semantics/README.md) (`01`–`05`, `90`).

---

## WS3: Data and Freshness (Pawani)

**30-Second Summary:** Ingests synthetic occupancy sensor/badge CSVs and lease PDFs into `WORKPLACE_DEV.RAW`, parses PDFs into clause chunks (`AI_PARSE_DOCUMENT` + trial fallback), transforms data via 8 Dynamic Tables (`DT_OCCUPANCY_EVENTS`, `DT_OCCUPANCY_HOURLY`, `DT_LEASES_CURRENT`, `DT_LEASE_CHUNKS`), maintains SCD Type 2 history via Streams and Tasks, and exposes live freshness and data quality via `V_DATA_FRESHNESS_SUMMARY` and DMFs.

- **Key Components:** `RAW` tables (with `PERSON_REF` isolated from `CURATED`), 8 `CURATED` Dynamic Tables, SCD2 history tables, `V_DATA_FRESHNESS_SUMMARY`, `V_DATA_QUALITY_AUDIT`, and `V_SOURCE_LOCATION_IDENTIFIERS`.
- **Execution Order & File Guide:** See [ws3_data_freshness/README.md](ws3_data_freshness/README.md) (`00`–`08`, `90`).
- **Local Validation:**
  ```powershell
  .\ws3_data_freshness\scripts\deploy_ws3.ps1 -DryRun
  .\ws3_data_freshness\scripts\verify_ws3.ps1 -DryRun
  ```

---

## WS4: Agents and Search (Surya)

**30-Second Summary:** Builds the `AI.LEASE_CHUNKS_SEARCH` service, caller-governed custom tools (`SP_SEARCH_LEASE_CLAUSES`, `SP_GET_DATA_FRESHNESS`, `SP_LIST_SUPPORTED_CAPABILITIES`), thread/trace/feedback logging (`V_WS5_EVALUATION_EVIDENCE`), and the local/web trial assistant (`local_trial_agent.py` + `web_trial_agent.py`) using Gemini with automatic Groq fallback.

- **Key Components:** `LEASE_CHUNKS_SEARCH`, `SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`), `SP_GET_DATA_FRESHNESS`, `SP_LIST_SUPPORTED_CAPABILITIES`, `AGENT_THREADS`, `AGENT_INTERACTION_TRACES`, `AGENT_FEEDBACK`, `V_WS5_EVALUATION_EVIDENCE`, and `web_trial_agent.py`.
- **Execution Order & File Guide:** See [ws4_agents_search/README.md](ws4_agents_search/README.md) (`00`–`07`, `90`).
- **Local Validation:**
  ```powershell
  .\ws4_agents_search\scripts\deploy_ws4.ps1 -DryRun
  .\ws4_agents_search\scripts\verify_ws4.ps1 -DryRun
  ```

---

## WS5: Governance and Evaluation (Mayank Bansal)

**30-Second Summary:** Enforces cross-cutting security, auditability, and repeatable testing in `WORKPLACE_DEV.GOVERNANCE`. Maps normalized `UPPER(TRIM(CURRENT_USER()))` identities to regions (`USER_REGION`) and leases (`LEGAL_ASSIGNMENT`), applies `IS_ROLE_IN_SESSION()` Row Access Policies (`RAP_REGION_ACCESS`, `RAP_OCCUPANCY_FLOOR_REGION`, `RAP_LEASE_ACCESS`, `RAP_LEASE_CLAUSE_ACCESS`) and Masking Policies (`MP_MASK_RENT_*`, `MP_MASK_PERSON_REF`), persists auditable runs and LLM provider/model info in `ANSWER_LOG` and `FEEDBACK_LOG`, and powers a 30-case evaluation suite plus a live **Metrics** Scorecard (`V_MODEL_ACCURACY_SCORECARD`).

- **Key Components:** `ROLE_PERMISSION_MATRIX`, `USER_REGION`, `LEGAL_ASSIGNMENT`, `DATA_CLASSIFICATION`, classification tags, Row Access & Masking Policies, `ANSWER_LOG`, `FEEDBACK_LOG`, `RETENTION_POLICY_CONFIG`, `EVALUATION_CASES` (20 M2 + 10 M4/edge cases), `V_MODEL_ACCURACY_SCORECARD`, `SP_RUN_EVALUATION_SUITE`, `SP_RUN_SECURITY_BYPASS_TESTS`, and `scripts/run_persona_security_eval.ps1`.
- **Execution Order & File Guide:** See [ws5_governance_evaluation/README.md](ws5_governance_evaluation/README.md) (`00`–`06`, `90`).
- **Local Validation:**
  ```powershell
  .\ws5_governance_evaluation\scripts\deploy_ws5.ps1 -DryRun
  .\ws5_governance_evaluation\scripts\verify_ws5.ps1 -DryRun
  .\ws5_governance_evaluation\scripts\run_persona_security_eval.ps1 -DryRun
  ```

---

## Troubleshooting & Change History

For Snowflake issues resolved across workstreams, see [docs/SNOWFLAKE_ISSUES_AND_FIXES.md](docs/SNOWFLAKE_ISSUES_AND_FIXES.md). For the full chronological implementation and fix history, see [docs/CHANGELOG.md](docs/CHANGELOG.md).
