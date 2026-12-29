# Implementation, Deployment & Fix History

Chronological record of workstream implementation, live Snowflake deployment, and issues resolved across `WS1`–`WS5`.

---

## 2026-12-29 — Lineage Crash Fix, Muted Stop Button & Refresh-Persistent Chat Session

1. **Fixed Lineage Modal White Screen Crash (`LineageModal.tsx`)**
   - Moved `ws2Mappings` and `ws2Summary` `useMemo` hooks above the `if (!open) return null;` early return to satisfy React's Rules of Hooks (opening the modal previously crashed the tree).
   - Guarded `lineage.ws2_mapping_lineage.mappings` safely with `ws2Mappings.length > 0`.

2. **Toned Down Stop Button (`Composer.tsx`)**
   - Changed the active-query Stop button from bright `bg-rose-600` to muted `bg-[#9d4f55] hover:bg-[#854046]`.

3. **Refresh-Persistent Chat Session & Mid-Stream Query Resume (`App.tsx`, `api.ts`, `web_trial_agent.py`)**
   - Persisted `activeRole`, `threadId`, `messages`, and any `inFlight` query metadata in `localStorage` (`lm_chat_session_v1`) with a 5-minute TTL after tab close (`pagehide`).
   - Added in-memory job tracking (`request_id` on `POST /api/ask/stream` + `GET /api/ask/status/{request_id}` with 10-minute TTL pruning) so refreshing mid-answer automatically restores progress events and resumes polling until the response completes (or falls back cleanly if the server restarted).

4. **Lineage Provenance Fix, Demo Case 08 Prompt Alignment & Refreshed Screenshots**
   - Fixed `NameError: name 'sql' is not defined` in `ws4_agents_search/scripts/sql_lineage.py` (`enriched.get("sql")`), restoring WS2 mapping provenance (`OK` / `available: True`).
   - Updated `SV_WORKPLACE` guidance in `ws4_agents_search/scripts/local_trial_agent.py` with exact metric names (`TOTAL_MONTHLY_RENT`, `TOTAL_BOOKABLE_DESKS`, `RENT_PER_BOOKABLE_DESK`) and replaced the stale `LEASE-5001`–`LEASE-5004`-only note with all 104 active leases.
   - Refreshed all 5 screenshots in `docs/images/` (replacing `lease_management_low_confidence.png` with `lease_management_data_validation.png`) and updated `README.md`.

---

## 2026-12-29 — Data Validation UI, 10% Missing-Field Document Gate & Query Stop Button

1. **Data Validation Modal & API Endpoints**
   - Added `GET /api/data-validation` and `POST /api/data-validation/run` in `ws4_agents_search/scripts/web_trial_agent.py` to expose `GOVERNANCE.DATA_VALIDATION_LOG`, `RAW.V_UPSTREAM_VALIDATION_ERRORS`, and `GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS`.
   - Added `frontend/src/components/DataValidationModal.tsx` and wired **Data Validation** into `Sidebar.tsx` and `App.tsx` (with KPI cards, 13-check table, CSV export, and **Run Validation** trigger).

2. **10% Missing-Field Document Completeness Gate**
   - Added `ws3_data_freshness/scripts/document_validator.py` (`validate_lease_document`, `log_document_rejection`) checking 10 expected lease fields; documents with `>= 10%` missing fields are blocked before stage/RAW/CURATED writes in `ingest_lease_pdf.py` and `ingest_bulk_pdfs.py`.
   - Added `WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS` and `UPSTREAM_DOCUMENT_COMPLETENESS_GATE` in `ws5_governance_evaluation/sql/07_data_validation_suite.sql`, and surfaced blocked documents (name, DB status, missing %, and missing fields) in `DataValidationModal.tsx`.

3. **Query Cancellation & Role Selector Scope**
   - Added `AbortSignal` cancellation to `askStream` (`frontend/src/api.ts`) and a **Stop** button (`Square` icon) in `Composer.tsx` / `App.tsx`.
   - Updated `RoleSelector.tsx` to display `activeMeta.scope` under the active role title.

---

## 2026-12-28 — Simplified Four-Role RBAC (`Admin`, `Leadership`, `Legal`, `Finance`)

1. **Removed `WS1`–`WS5` from Selectable App Roles**
   - Updated `ROLE_DEFINITIONS` in `ws4_agents_search/scripts/local_trial_agent.py` to expose exactly 4 clean roles:
     - **Admin** (`ROLE_WS1_PLATFORM_ADMIN`): Combines WS1 + WS5 powers (full data access plus Audit Log, Feedback Log, Metrics Scorecard, Data Validation, and Mapping Approvals).
     - **Leadership** (`ROLE_PERSONA_LEADERSHIP_APAC`): Full portfolio, occupancy, rent, and lease access (read-only, no audit/admin controls).
     - **Legal** (`ROLE_PERSONA_LEGAL`): Assigned leases, clauses, and landlord terms (`LEGAL_ASSIGNMENT`, rent masked).
     - **Finance** (`ROLE_PERSONA_FINANCE`): Rent, financial history, and occupancy for assigned region(s) (clauses restricted).
   - Added internal `_INTERNAL_SERVICE_ENV_SUFFIX` / `_connect_admin_governance()` in `ws4_agents_search/scripts/web_trial_agent.py` so Admin retains seamless access to WS5-owned Snowflake governance views/procedures without exposing `WS1`–`WS5` roles in the UI.
   - Normalized `AUDIT_ALLOWED_ROLES`, `WS2_STEWARD_ROLES`, and `resolve_default_role()` to `ROLE_WS1_PLATFORM_ADMIN`.

2. **UI Role Selector & Copy Cleanup**
   - Simplified `frontend/src/components/RoleSelector.tsx`, `frontend/src/App.tsx`, `frontend/src/types.ts`, `frontend/src/components/Sidebar.tsx`, `frontend/src/components/AuditDrawer.tsx`, and `frontend/src/components/FeedbackDrawer.tsx` to remove `WS1`–`WS5` role entries and legacy labels.
   - Added `ws5_governance_evaluation/sql/06_rbac_four_roles_alignment.sql` to align `GOVERNANCE.ROLE_PERMISSION_MATRIX` and document the Snowflake grants for `Admin` and `Leadership`.

---

## 2026-12-11 — WS5 Implementation & Repository Hardening

1. **WS5 Core Module Created (`ws5_governance_evaluation/`)**
   - Built modular SQL scripts `00`–`06` and `90`, PowerShell runners (`deploy_ws5.ps1`, `verify_ws5.ps1`), config (`ws5_config.psd1`), and documentation (`README.md`, `GOVERNANCE_AND_EVALUATION_CONTRACT.md`, `SNOWFLAKE_ISSUES_AND_FIXES.md`).
   - Added `docs/NEXT_STAGE_PLAN.md` and updated root `README.md` with 30-second executive and workstream summaries.

2. **WS5 Security & Design Review Fixes**
   - **Column mismatch fix:** Corrected `DT_LEASE_DOCUMENTS_STRUCTURED` Row Access Policy attachment from `LEASE_NUMBER_EXTRACTED` to `LEASE_NUMBER` (matching WS3 DDL).
   - **Role evaluation hardening:** Replaced `CURRENT_ROLE()` with `IS_ROLE_IN_SESSION()` across Row Access and Masking policies, ordered `ROLE_PERSONA_LEGAL` (most restrictive) ahead of `LEADERSHIP_APAC`/`FINANCE`, and documented `USE SECONDARY ROLES NONE` for persona test sessions.
   - **Honest evaluation separation:** Distinguished `STRUCTURAL_SQL` checks (`SP_RUN_EVALUATION_SUITE`) from `LIVE_PERSONA_SESSION` checks (`SP_RECORD_PERSONA_EVAL_RESULT` + `scripts/run_persona_security_eval.ps1` testing SQL, Masking, `SP_SEARCH_LEASE_CLAUSES`, and Cortex Agent prompt injection across separate persona connections).
   - **Cortex Search governance decision:** Documented that Snowflake native Cortex Search governance inheritance (Public Preview) does not apply to `SEARCH_PREVIEW` or REST/Python APIs, confirming WS4's `EXECUTE AS CALLER` pre/post-filter wrapper remains required for MVP.

---

## 2026-12-14 — Live Snowflake Deployment (`AWS_AP_SOUTH_1`, Enterprise Trial)

1. **WS1 Live Deployment & Fixes (`GUNA` / `ACCOUNTADMIN`)**
   - Confirmed Snowflake account `PGPPDPE-WJ73896` (`AWS_AP_SOUTH_1`, Enterprise Edition, Snowflake `10.44.101`).
   - **Fix (`01_cost_controls.sql`):** Added `START_TIMESTAMP = IMMEDIATELY` to `ALTER RESOURCE MONITOR RM_WORKPLACE_POC` to resolve `Must specify frequency and start time together`.
   - **Fix (`04_roles_and_hierarchy.sql`):** Re-ran role hierarchy grants cleanly after worksheet paste truncation.
   - Created team user accounts (`PAWANI`, `ISHITA`, `SURYA`, `MAYANK`) with default roles and warehouses.
   - Enabled `CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION'` for `AWS_AP_SOUTH_1`.
   - **Fix (`00_ws3_prereq_grants_by_admin.sql`):** Skipped `SNOWFLAKE.DATA_QUALITY_MONITORING_VIEWER` (not provisioned on this trial/region) while granting `CORTEX_USER`, `EXECUTE TASK`, `EXECUTE DATA METRIC FUNCTION`, and `DATA_METRIC_USER`.
   - Granted `SNOWFLAKE.CORTEX_ANALYST_USER` to `ROLE_WS2_SEMANTICS`, `ROLE_WS4_AGENTS`, `ROLE_PERSONA_BASE`.
   - **Fix (`00_ws4_prereq_grants_by_admin.sql`):** Skipped `ALTER DYNAMIC TABLE ... SET CHANGE_TRACKING = TRUE` (`invalid property 'CHANGE_TRACKING' for 'DYNAMIC_TABLE'`; Dynamic Tables support change tracking natively) and granted `MODIFY` on `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT`, `CORTEX_AGENT_USER`, and `CORTEX_EMBED_USER` to `ROLE_WS4_AGENTS`.

2. **WS3 & WS2 Live Deployment (`PAWANI` & `ISHITA`)**
   - Pawani deployed WS3 `RAW` & `CURATED` objects (including `04b_lease_pdf_trial_fallback.sql` for trial PDF parsing).
   - Ishita deployed `ws2_semantics/` (`BUILDINGS`, `FLOORS`, `SPACE_MASTER`, `LOCATION_CROSSWALK`, 7 resolved views, and Semantic Views `SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`).

3. **WS5 Live Deployment & Verification (`MAYANK` / `ROLE_WS5_GOVERNANCE`)**
   - **Fix (`01`, `04`, `06`):** Moved `COMMENT = '...'` **before** `EXECUTE AS OWNER/CALLER` in all `CREATE PROCEDURE` statements to resolve Snowflake `unexpected 'COMMENT'` compilation error.
   - **Fix (`02`, `03`, `05`):** Aligned WS5 policies and evaluation SQL with Ishita's merged `ws2_semantics/` schema (`LOCATION_CROSSWALK`, `V_OCCUPANCY_HOURLY_RESOLVED`, `V_WORKPLACE_FLOOR_SUMMARY`, `BLD-TWR-A`, `BLD-TWR-D`, `MONTHLY_RENT`, `INGESTION_FRESHNESS_STATUS`).
   - **Fix (`06_evaluation_and_security_runner.sql`):**
     - Removed `:INCLUDE_HELD_BACK` bind variable from `CURSOR` declaration (filtered in loop via `v_include_hb`).
     - Copied `rec.*` cursor fields into local `:v_*` variables before `EXECUTE IMMEDIATE` and `INSERT`.
     - Switched `INSERT ... VALUES (...)` to `INSERT ... SELECT ...` to support `'RES-' || UUID_STRING()` and expression evaluations.
   - **Verification Result:** `SP_RUN_EVALUATION_SUITE('WS5_PRE_WS4_CHECK_V2', FALSE)` passed **20 / 20** baseline M2 cases (`RUN_STATUS = PASSED`) across all 7 categories (`NORMAL_KNOWN`, `NUMERICAL_CALC`, `PERMISSION_RESTRICTED`, `PROMPT_INJECTION`, `SECURITY_BYPASS`, `STALE_DATA`, `UNANSWERABLE`).

4. **Documentation Cleanup**
   - Added plain-English SQL file guides to all workstream READMEs (`ws2_semantics`, `ws3_data_freshness`, `ws4_agents_search`, `ws5_governance_evaluation`), updated root `README.md`, and created this `docs/CHANGELOG.md`.

---

## 2026-12-15 — Local/Web Trial Assistant, Groq Fallback & Feedback Review

1. **Web Chat UI & Multi-Role Support (`ws4_agents_search/scripts/web_trial_agent.py`, `local_trial_agent.py`)**
   - Added XSS-safe built-in Markdown renderer (tables, headings, lists, code blocks) and clean dark-slate executive UI.
   - Added per-role `.env` credential routing for all 8 roles (`WS1`–`WS5`, `LEADERSHIP_APAC`, `LEGAL`, `FINANCE`) with `USE SECONDARY ROLES NONE` for `ROLE_PERSONA_*` sessions and strict guard against mixing usernames/passwords.
   - Fixed empty-response bug when Gemini exhausts tool-call iterations by adding a final tool-free summarization pass.
   - Added `GROQ_API_KEY` / `GROQ_MODEL` automatic fallback and recorded `LLM_PROVIDER` (`gemini`/`groq`) + `LLM_MODEL` into `GOVERNANCE.ANSWER_LOG`.
   - Added 7 quick demo test cases, **New Chat** (clears UI chat without clearing Snowflake Audit Log), and hidden scrollbars.
   - Restricted **Audit Log** and **Feedback** slide-over drawers + centered detail modals to `ROLE_WS1_PLATFORM_ADMIN` (`GUNA`) and `ROLE_WS5_GOVERNANCE` (`MAYANK`), with immediate `GOVERNANCE.FEEDBACK_LOG` sync on feedback submission.
   - Added root `requirements.txt`, updated `ws4_agents_search/scripts/requirements_local_agent.txt`, and organized UI screenshots under `docs/images/`.

---

## 2026-12-16 — Model Accuracy Scorecard, Groq Rate-Limit Resilience & 30-Case Edge Suite

1. **Groq 429 Resilience (`ws4_agents_search/scripts/local_trial_agent.py`)**
   - Added multi-model Groq fallback (`openai/gpt-oss-120b` -> `openai/gpt-oss-20b` -> `qwen/qwen3.8-27b`) with `retry-after` backoff on `429` TPM limits, plus history/payload compaction.
2. **Model Accuracy & Governance Scorecard (`06_evaluation_and_security_runner.sql`, `web_trial_agent.py`)**
   - Created and deployed `WORKPLACE_DEV.GOVERNANCE.V_MODEL_ACCURACY_SCORECARD` combining eval pass rate, live grounded tool rate, latency, Gemini/Groq split, and user CSAT.
   - Added `GET /api/metrics`, `POST /api/metrics/run-eval`, and a restricted **Metrics** modal in the Web UI with an explainable **Show Cases** breakdown table.
3. **30-Case Evaluation Suite (`05_evaluation_suite_and_cases.sql`)**
   - Expanded `EVALUATION_CASES` from 24 to 30 cases by adding 6 edge-case checks (`EVAL-25`–`EVAL-30`). Live benchmark scored `93.33%` (`28/30`), honestly surfacing 1 missing `COMMENCEMENT_DATE` on a draft lease (`EVAL-25`) and paused-simulator occupancy freshness (`EVAL-26`).
4. **Agent Prompt & Fallback Efficiency Hardening (`ws4_agents_search/scripts/local_trial_agent.py`)**
   - Added Rule 8 (`Missing or Unmatched Entities`) to `_SYSTEM_INSTRUCTION` so unmatched building/address/floor/lease queries (e.g., `121 Collins Street`) state cleanly that no matching records were found without running extra enumeration queries or dumping data from other buildings.
   - Reused a single `httpx.Client` across Groq tool-calling rounds and preserved `prior_tool_results` on mid-turn Gemini → Groq fallback so already-executed Snowflake queries are not repeated.
5. **Human-Readable Data Age in Freshness Badge (`local_trial_agent.py`, `web_trial_agent.py`)**
   - Updated the Freshness badge and `GOVERNANCE.ANSWER_LOG.FRESHNESS_STATUS` to show human-readable ingestion age in brackets (e.g., `STALE_INGESTION (2d old)`, `AGING_INGESTION (4h old)`, `FRESH_INGESTION (5m old)`), color-coded by status.
6. **Live Streaming Progress, Confidence Score & Clean Word-Underline Citations (`local_trial_agent.py`, `web_trial_agent.py`)**
   - Added `POST /api/ask/stream` (`application/x-ndjson`) and a live background-activity progress card (capped to the last 3 steps) with elapsed timer and per-step status (`connecting`, `llm_thinking`, `tool_call`, `llm_fallback`, `logging`).
   - Added deterministic evidence-based `confidence_score` (`0–100%`, `HIGH`/`MEDIUM`/`LOW`) and `.confidence-footer` at the bottom of each answer block.
   - Added Rule 9 (`Tidy, ChatGPT-Style Presentation`), calm typography/highlights, always-visible `Semantics:` badge, and a shared floating `#citeTooltip` triggered by dotted-underlined `.cite-word` phrases (replacing inline `[1]`/`(cite: N)` markers and black `<pre>` popovers).
7. **Per-Query Token Usage Tracking & Gemini 429 Retry (`local_trial_agent.py`, `web_trial_agent.py`)**
   - Added `_empty_token_usage`, `_add_token_usage`, `_extract_gemini_usage`, and `_extract_groq_usage` to capture exact prompt/completion/total token counts from Gemini `usage_metadata` and Groq `usage` (with `len(chars) // 4` estimation fallback flagged via `is_estimated`).
   - Added `_call_gemini_with_retry` for automatic backoff on Gemini `429` / `RESOURCE_EXHAUSTED` responses.
   - Exposed `estimated_tokens` and `token_usage` in `run_turn()` and rendered a `Tokens:` badge with hover breakdown (`Prompt | Completion | Total`) in the Web UI.
8. **Typing-Bar Prompt Suggestions & SQL Lineage Graph Modal (`web_trial_agent.py`)**
   - Replaced the fixed top Quick Demo Cases bar with a filterable **Suggested Prompts** dropdown (`#promptSuggestions`) above the typing bar, and added a column-level **SQL Query Lineage** modal (`#lineageModalBackdrop`) with live Snowflake metadata.
9. **WS2 Dynamic Mapping, OSI YAML Conversion & Parity Suite (`ws2_semantics/`)**
   - Replaced 18 manually seeded `LOCATION_CROSSWALK` rows with a data-driven discovery and steward approval workflow (`LOCATION_MAPPING_RULES`, `LOCATION_CROSSWALK_STAGING`, `V_CROSSWALK_APPROVAL_QUEUE`, `SP_DISCOVER_AND_PROPOSE_CROSSWALKS`, `SP_REVIEW_CROSSWALK_CANDIDATE`), plus `CALENDAR_MONTHS` (`36` months) and `V_NAME_LOOKUP`.
   - Converted all three Semantic Views (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) into Open Semantic Interchange (OSI `version: "0.1.1"`) YAML (`ws2_semantics/yaml/sv_*_osi.yaml`) and deployed/validated `*_OSI_PILOT` views via `SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML` and `SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW` (`0` diff rows across all 4 `EXCEPT` parity checks).
   - Added hand-written SQL vs. Semantic View parity script (`08_manual_sql_vs_semantic_views.sql` with `38.2%` / `44.5%` worked math and `VQ-01`–`VQ-10`), expanded `90_test_and_verify_ws2.sql` with edge-case tests (`TEST_6`–`TEST_14B`), and documented SQL vs. OSI YAML change workflows (`docs/SQL_SEMANTIC_VIEW_VS_OSI_YAML.md`).
10. **WS4 Fail-Fast Fallback, Badge Accuracy & Documentation Sync (`ws4_agents_search/`)**
   - Updated `local_trial_agent.py` to fail fast from Gemini `429`/hard-quota errors when Groq fallback is configured, and added `'ALL'` fallback in `data_freshness_check` when a specific filter returns 0 datasets.
   - Restored conditional `Semantics:` badge rendering and removed the artificial `CHECKED` freshness fallback in `web_trial_agent.py`.
   - Synced `ws4_agents_search/README.md`, `ws4_agents_search/docs/AGENT_TOOLS_AND_CONTRACTS.md`, and `ws4_agents_search/docs/SNOWFLAKE_ISSUES_AND_FIXES.md` with `sql_lineage.py`, `test_sql_lineage.py`, FastAPI endpoints, and fail-fast fallback behavior.

---

## 2026-12-22 — Decoupled React + TypeScript Frontend & Single-Command Launcher

1. **New Modular React UI (`frontend/`)**
   - Migrated the inline HTML/CSS/JS UI out of `web_trial_agent.py` into a structured **Vite + React + TypeScript + Tailwind CSS** project (`frontend/src/components/`).
   - Applied a crisp executive color theme (porcelain-slate canvas `#F8FAFC`, deep navy sidebar `#0F172A`, Snowflake sky-blue accent `#0284C7`, semantic emerald/amber/rose badges).
   - Preserved and surfaced all backend capabilities: NDJSON streaming progress stepper, Markdown tables (`react-markdown` + `remark-gfm`), confidence score, human-readable data freshness age, clickable SQL Lineage modal (`/api/lineage`), token/latency badges, role-restricted Audit Log & Feedback drawers (`GUNA` & `MAYANK`), and the 30-case Metrics Scorecard modal with expandable `Show Cases` table.
2. **Pure FastAPI Backend & Single-Command Launch (`run_app.py`)**
   - Slimmed `ws4_agents_search/scripts/web_trial_agent.py` to a pure FastAPI backend serving `/api/*` and `frontend/dist/`.
   - Added root `run_app.py` to auto-install/build `frontend/` if needed and start the server on `http://127.0.0.1:8000`.
   - Added root `.gitignore` excluding `.env`, `node_modules/`, `frontend/dist/`, and `__pycache__/`.

---

## 2026-12-23 — Full Rebrand, Architectural Sidebar & Auto-Rebuild Launcher

1. **Completed Lease Management Rebrand**
   - Removed all remaining `Northstar` references from `run_app.py`, `ws4_agents_search/scripts/web_trial_agent.py`, `ws4_agents_search/scripts/local_trial_agent.py` (refusal message, relevance classifier prompt, system instruction, regex, trace reasons), and `frontend/package.json` / `package-lock.json` (`lease-management-ui`).
2. **Architectural Skyline & Minimalist Sidebar Polish (`frontend/`)**
   - Rebuilt `frontend/dist/` to include commit `555eeca`'s `ArchitecturalBackdrop.tsx` skyline and frosted-glass card styling.
   - Redesigned `frontend/src/components/Sidebar.tsx` with minimalist brushed-slate elevator-shaft styling (guide-rail hairlines, floor-slab ticks, circular illuminated buttons, vertical cable track, and full non-truncated labels) while keeping all copy strictly enterprise-professional (`Active Snowflake Role`, `Governance & Evaluation`, `Quick Demo Cases`).
3. **Auto-Rebuild Launcher & Repository Conventions (`run_app.py`, `AGENTS.md`)**
   - Upgraded `run_app.py` with `_is_frontend_stale()` to automatically rebuild `frontend/dist/` whenever any frontend source/config file is newer than the last build.
   - Added root `AGENTS.md` documenting ongoing branding, rebuild, changelog, screenshot refresh, and secret-hygiene rules.
   - Refreshed all 3 UI screenshots in `docs/images/` and updated `README.md` and `ws4_agents_search/README.md`.
4. **Maintainability & Demo Polish Batch**
   - Modularized `ws4_agents_search/scripts/local_trial_agent.py` by extracting `confidence.py`, `token_usage.py`, and `memory_policy.py` with backwards-compatible re-exports (all 58 unit tests pass).
   - Removed redundant root `changes.md` and dead `docs/NEXT_STAGE_PLAN.md` links from `README.md`.
   - Added `typecheck` script (`tsc --noEmit`) to `frontend/package.json`.
   - Built custom frosted-glass `RoleSelector` popover dropdown in `Sidebar.tsx` with tier icons, user/role badges, scope descriptions, and credential-status indicators.
   - Added one-click **Export CSV** (`frontend/src/utils/exportCsv.ts`) in `AuditDrawer`, `FeedbackDrawer`, and `MetricsModal`.
   - Added automatic inline **ComparisonChart** horizontal bar charts below Markdown comparison tables (`>= 2` rows with numeric columns).
   - Added `python run_app.py --check` pre-demo readiness check (verifies Python, npm, required packages, `.env` keys without printing secrets, and frontend build freshness).
5. **Human-in-the-Loop (HITL) Low-Confidence Review & Inline Hover Citations**
   - Added a HITL review workflow (`ChatMessage.tsx`, `App.tsx`, `web_trial_agent.py`, `local_trial_agent.py`) for low-confidence answers (`confidence_label = LOW` or `confidence_score < 75`): users can mark an answer **Looks Right** (`HITL_VERIFIED`), **Try Again** up to 3 attempts with alternative retrieval strategies (`retry_attempt` 1–3), or **Flag Issue** on any attempt (`HITL_FLAGGED`).
   - Flagged responses display a polite confirmation to the user and surface a distinct **`FLAGGED`** badge across `AuditDrawer`, `FeedbackDrawer`, and `DetailModal`.
   - Restored **inline dotted-underline hover citations** in `MarkdownRenderer.tsx` with floating source-evidence popovers and stripped literal `[1]`, `[2]` bracket numbers from rendered prose.
6. **Comparison Chart Fix & Portal Citation Tooltips**
   - Fixed `ComparisonChart.tsx` to detect constant vs. varying non-numeric columns (moving shared values like `Tower A` to the subtitle and showing distinct labels like `Level 7` / `Level 8`) and scale percentage metrics honestly out of `0%–100%`.
   - Upgraded `MarkdownRenderer.tsx` citation popovers to render via `createPortal(..., document.body)` with `position: fixed` (fixing table overflow clipping) and simplified copy to plain-English Wikipedia-style summaries.
   - Refreshed and expanded `docs/images/` screenshots to include data visualization and low-confidence HITL review views.
7. **Persona Data Access Fix (`ws5_governance_evaluation/sql/07_persona_domain_separation.sql`, `local_trial_agent.py`)**
   - **Fixed:** Finance was told its role could not retrieve rent and utilisation. The role had access; the agent selected semantic view metrics without `AGG(...)` and reported the SQL error as a permission problem. The agent now has the correct query pattern, and tool errors are labelled `QUERY_ERROR`, `QUERY_REJECTED`, or `ACCESS_DENIED`.
   - **Fixed:** Finance could read lease clause text. `DT_LEASE_CHUNKS` now uses `RAP_LEASE_CLAUSE_ACCESS`, and document text columns are masked.
   - **Fixed:** Legal could read occupancy, utilisation, rent extracted from PDFs, and amounts inside clause text. Occupancy rows are now denied, extracted rent is masked, and `MP_MASK_CLAUSE_TEXT` redacts every monetary amount.
   - Added `scripts/verify_persona_scopes.py` (live checks across the three personas) and `ws4_agents_search/scripts/test_role_scope.py`. Policies deployed to `WORKPLACE_DEV`.
8. **Legal Access Switched to Region**
   - Legal now sees clauses and terms for every lease in its assigned region (`USER_REGION`), the same rule as Finance and Leadership, instead of only leases listed in `LEGAL_ASSIGNMENT`. Rent, amounts, occupancy and utilisation remain restricted.
   - Evaluation cases `EVAL-04`, `EVAL-11`, `EVAL-12`, `EVAL-19`, `EVAL-30` and the persona security harness now test an out-of-region lease (`LEASE-6002`, EMEA).
9. **Legal Restriction Wording, Regional Demo Case & Admin Scope**
   - **Fixed:** Legal was told that no Tower A floors were under 50% utilised, because hidden rows looked like an empty result. Queries on fields a role may not see are now refused before they run, so the answer states the restriction.
   - Added Quick Demo Case `09` (`Regional Access Check (EMEA)`, `LEASE-6002`): restricted for the APAC personas, answered for WS1 and WS5.
   - Confirmed WS1 and WS5 read all data in every region, and added both roles to `verify_persona_scopes.py`.

---

## 2026-12-28 — Bulk Lease Promotion (`104` Active Leases) & 10 Realistic Demo Cases

1. **Promoted All 100 Bulk Leases Into Structured & Semantic Layers (`ws3_data_freshness/sql/09_sync_bulk_leases_to_raw.sql`)**
   - Ran idempotent `MERGE` scripts promoting `LEASE-6001`–`LEASE-6100` from `CURATED.DT_LEASE_DOCUMENTS_STRUCTURED` into `RAW.LEASE_RECORDS` (`106` total rows) and mirroring their `LOCATION_CROSSWALK` rows under `SOURCE_SYSTEM = 'LEASE_RECORDS'`.
   - Refreshed `CURATED.DT_LEASES_CURRENT` (`104` active leases, `0` expired) and verified **104 / 104** resolve cleanly through `REFERENCE.V_LEASES_CURRENT_RESOLVED`, `SEMANTIC.SV_LEASING`, and `SEMANTIC.SV_WORKPLACE` across **15 global buildings** (`APAC`, `EMEA`, `AMER`).
   - Verified WS5 Row Access Policy enforcement automatically scopes `ROLE_PERSONA_LEADERSHIP_APAC` to its **`55 / 104`** APAC leases.
2. **Global Portfolio Context & 10 Executive Demo Cases (`local_trial_agent.py`, `Sidebar.tsx`)**
   - Updated `_SYSTEM_INSTRUCTION` with all 15 global buildings and explicit `CURRENCY_CODE` grouping guidance so global currencies (`AUD`, `JPY`, `HKD`, `SGD`, `NZD`, `CHF`, `GBP`, `EUR`, `AED`, `USD`, `CAD`) are never summed together incorrectly.
   - Upgraded `Quick Demo Cases` in `Sidebar.tsx` to **10 realistic cases (`10`–`01`)** covering regional rollups, Tower A utilisation, core cost vs. desks, APAC bulk leases (`Viaduct Harbour Precinct`, `Quay Quarter Commercial`), EMEA/AMER expiries (`Bishopsgate Exchange Tower`, `Hudson Yards North Spire`), `LEASE-5001` escalation clauses, `LEASE-6002` regional access check (`EMEA`), restricted lease RAP check, badge privacy refusal, and prompt-injection defense.
