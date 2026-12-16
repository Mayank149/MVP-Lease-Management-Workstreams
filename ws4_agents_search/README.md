# WS4 · Surya · Agents and Search

Implements the **Agents and Search** workstream of the Snowflake Context Layer MVP inside `WORKPLACE_DEV.AI` and `SNOWFLAKE_INTELLIGENCE`, following `docs/HANDOFF_CONTRACT.md` without modifying WS1 or WS3 scripts or crossing into WS2/WS5 ownership.

---

## Architecture Overview

1. **Lease Search Service + Trial-Native BM25/Synonym Layer (`01_cortex_search_lease_chunks.sql`)**:
   - Creates live zero-lag view `WORKPLACE_DEV.AI.V_LEASE_CHUNKS_SEARCHABLE` over WS3's `CURATED.DT_LEASE_CHUNKS` and Python 3.11 UDF `WORKPLACE_DEV.AI.FN_SCORE_LEASE_CHUNK` (BM25 term-frequency saturation, suffix stemming, section/metadata boosts, and commercial-lease synonym expansion such as *CPI escalation* → `RENT_REVIEW`).
   - Attempts guarded creation of `WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH` (`ON CHUNK_TEXT`, filterable by `LEASE_NUMBER`, `IS_LATEST_VERSION`, `BUILDING_EXTRACTED`, `FLOOR_EXTRACTED`, `CHUNK_SECTION`), skipping cleanly on non-billable trial accounts where `EMBED_TEXT_768` is restricted.
2. **Caller-Governed Custom Tools (`02_custom_tools_freshness_and_search.sql`)**:
   - `WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`): Uses `LEASE_CHUNKS_SEARCH` (`CORTEX_SEARCH`) when present, or automatically falls back to `AI.FN_SCORE_LEASE_CHUNK` (`TRIAL_BM25_SYNONYM`) directly over `CURATED.DT_LEASE_CHUNKS` under the caller's identity so WS5 Row Access Policies are enforced on document retrieval as well as SQL.
   - `WORKPLACE_DEV.AI.SP_GET_DATA_FRESHNESS` (`EXECUTE AS CALLER`): Exposes real-time business and ingestion timestamps from WS3 `CURATED.V_DATA_FRESHNESS_SUMMARY`.
   - `WORKPLACE_DEV.AI.SP_LIST_SUPPORTED_CAPABILITIES` (`EXECUTE AS CALLER`): Inspects live WS2 Semantic Views and tools so unsupported questions are refused honestly.
3. **Conversation Threads, Traces & Feedback (`03_threads_traces_and_feedback.sql`)**:
   - Tables `AGENT_THREADS`, `AGENT_INTERACTION_TRACES`, `AGENT_FEEDBACK` plus export views (`V_AGENT_TRACE_EXPORT`, `V_AGENT_FEEDBACK_SUMMARY`) granted to `ROLE_WS5_GOVERNANCE`.
   - Procedures `SP_START_AGENT_THREAD`, `SP_GET_MY_THREAD_HISTORY`, `SP_RUN_AGENT_WITH_TRACE`, `SP_LOG_AGENT_TRACE`, and `SP_SUBMIT_AGENT_FEEDBACK` supporting multi-turn follow-ups, `query_id` capture, freshness snapshots, and feedback logging.
4. **Modular Cortex Agent (`04_cortex_agent_baseline.sql` + `05_attach_ws2_semantic_views.sql`)**:
   - `04` deploys `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT` immediately using WS3 + WS4 tools (zero dependency on WS2).
   - `05` dynamically detects `SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE` in `WORKPLACE_DEV.SEMANTIC` and attaches `cortex_analyst_text_to_sql` tools as WS2 delivers them.
5. **Snowflake Intelligence & WS5 Governance Hooks (`06_*`, `07_*`)**:
   - Registers `WORKPLACE_CONTEXT_AGENT` into `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` and exposes `V_WS5_EVALUATION_EVIDENCE` for WS5 evaluation and `GOVERNANCE.ANSWER_LOG`.

---

## Execution Order

| Order | Script | Purpose | Required Role |
| :---: | :--- | :--- | :--- |
| 0 | [`sql/00_ws4_prereq_grants_by_admin.sql`](sql/00_ws4_prereq_grants_by_admin.sql) | One-time admin grants (`MODIFY` on Snowflake Intelligence + `CHANGE_TRACKING` on `DT_LEASE_CHUNKS`) | `ACCOUNTADMIN` |
| 1 | [`sql/01_cortex_search_lease_chunks.sql`](sql/01_cortex_search_lease_chunks.sql) | Creates `AI.V_LEASE_CHUNKS_SEARCHABLE`, `AI.FN_SCORE_LEASE_CHUNK`, and guarded `AI.LEASE_CHUNKS_SEARCH` | `ROLE_WS4_AGENTS` |
| 2 | [`sql/02_custom_tools_freshness_and_search.sql`](sql/02_custom_tools_freshness_and_search.sql) | Creates `SP_GET_DATA_FRESHNESS`, `SP_SEARCH_LEASE_CLAUSES`, `SP_LIST_SUPPORTED_CAPABILITIES` | `ROLE_WS4_AGENTS` |
| 3 | [`sql/03_threads_traces_and_feedback.sql`](sql/03_threads_traces_and_feedback.sql) | Creates thread, trace, `query_id`, and feedback tables, procs & WS5 views | `ROLE_WS4_AGENTS` |
| 4 | [`sql/04_cortex_agent_baseline.sql`](sql/04_cortex_agent_baseline.sql) | Deploys baseline `AI.WORKPLACE_CONTEXT_AGENT` (runs before WS2) | `ROLE_WS4_AGENTS` |
| 5 | [`sql/05_attach_ws2_semantic_views.sql`](sql/05_attach_ws2_semantic_views.sql) | Dynamically attaches WS2 `SV_UTILISATION` / `SV_LEASING` / `SV_WORKPLACE` (safe skip if absent) | `ROLE_WS4_AGENTS` |
| 6 | [`sql/06_register_snowflake_intelligence.sql`](sql/06_register_snowflake_intelligence.sql) | Adds `WORKPLACE_CONTEXT_AGENT` to `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` | `ROLE_WS4_AGENTS` |
| 7 | [`sql/07_ws5_governance_hooks.sql`](sql/07_ws5_governance_hooks.sql) | Exposes `AI.V_WS5_EVALUATION_EVIDENCE` for WS5 governance & evaluation | `ROLE_WS4_AGENTS` |
| 90 | [`sql/90_test_and_verify_ws4.sql`](sql/90_test_and_verify_ws4.sql) | End-to-end verification (search, freshness, follow-up, refusal, feedback, personas) | `ROLE_WS4_AGENTS` |

---

## What Each SQL File Does (Simple Guide)

- **`00_ws4_prereq_grants_by_admin.sql`:** One-time `ACCOUNTADMIN` grants allowing `ROLE_WS4_AGENTS` to register agents in `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` and use Cortex Agent/Embed roles.
- **`01_cortex_search_lease_chunks.sql`:** Creates the live searchable view (`AI.V_LEASE_CHUNKS_SEARCHABLE`), in-Snowflake Python BM25 + lease-synonym scorer (`AI.FN_SCORE_LEASE_CHUNK`), and guarded Cortex Search index (`AI.LEASE_CHUNKS_SEARCH`) over WS3's lease PDF chunks.
- **`02_custom_tools_freshness_and_search.sql`:** Creates three caller-governed (`EXECUTE AS CALLER`) tools: live freshness check (`SP_GET_DATA_FRESHNESS`), permission-filtered lease search (`SP_SEARCH_LEASE_CLAUSES`, supporting both Cortex Search and `TRIAL_BM25_SYNONYM`), and honest out-of-scope refusal (`SP_LIST_SUPPORTED_CAPABILITIES`).
- **`03_threads_traces_and_feedback.sql`:** Creates conversation thread history, interaction trace logging (`query_id`, tools, freshness), and user feedback tables and procedures.
- **`04_cortex_agent_baseline.sql`:** Deploys `AI.WORKPLACE_CONTEXT_AGENT` with the search, freshness, and capability tools.
- **`05_attach_ws2_semantic_views.sql`:** Connects WS2's `SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE` semantic views as Cortex Analyst tools on the agent.
- **`06_register_snowflake_intelligence.sql`:** Registers `WORKPLACE_CONTEXT_AGENT` into Snowflake Intelligence so end users can chat with it in Snowsight.
- **`07_ws5_governance_hooks.sql`:** Exposes `AI.V_WS5_EVALUATION_EVIDENCE` so WS5 can audit every answer and feedback entry.
- **`90_test_and_verify_ws4.sql`:** Tests search, freshness, multi-turn threads, refusals, and feedback end-to-end.

---

## Documentation & Helpers

- [`docs/AGENT_TOOLS_AND_CONTRACTS.md`](docs/AGENT_TOOLS_AND_CONTRACTS.md) — Tool specifications, execution rights, and WS2/WS5 integration contracts
- [`docs/SNOWFLAKE_ISSUES_AND_FIXES.md`](docs/SNOWFLAKE_ISSUES_AND_FIXES.md) — Snowflake troubleshooting & action guide
- [`scripts/deploy_ws4.ps1`](scripts/deploy_ws4.ps1) & [`scripts/verify_ws4.ps1`](scripts/verify_ws4.ps1) — Dry-run & CLI runners
- [`scripts/local_trial_agent.py`](scripts/local_trial_agent.py) — Local CLI agent bridge (Gemini primary + fail-fast Groq fallback on `429`/quota with `openai/gpt-oss-120b` → `openai/gpt-oss-20b` → `qwen/qwen3.8-27b` cascade, mid-turn tool-result preservation, per-query token usage tracking, `SP_GET_DATA_FRESHNESS` `'ALL'` fallback, progress callbacks, deterministic confidence scoring, and Rules 8–9 prompt discipline) executing governed Snowflake tools under `CURRENT_ROLE()` and logging to `AI.AGENT_INTERACTION_TRACES` and `GOVERNANCE.ANSWER_LOG`
- [`scripts/web_trial_agent.py`](scripts/web_trial_agent.py) — Local FastAPI web chat UI (`http://127.0.0.1:8000`) with NDJSON live progress streaming (`/api/ask/stream`), typing-bar Suggested Prompts dropdown (`#promptSuggestions`), underlined hover citations (`#citeTooltip`), conditional `Semantics:` / `Freshness:` / `LLM:` / `Tokens:` badges, SQL Query Lineage modal (`/api/lineage`), answer confidence footer, per-role Snowflake credential routing (`USE SECONDARY ROLES NONE` for personas), Audit Log & Feedback drawers, and WS5 Model Accuracy Scorecard (`ROLE_WS1_PLATFORM_ADMIN` / `ROLE_WS5_GOVERNANCE`)
- [`scripts/sql_lineage.py`](scripts/sql_lineage.py) & [`scripts/test_sql_lineage.py`](scripts/test_sql_lineage.py) — Deterministic SQL lineage parser (tables, CTEs, joins, filters, `SEMANTIC_VIEW(...)`, column-level lineage, write targets) and pytest unit tests powering `/api/lineage`

### Non-Billable Trial Web Chat UI (Optional Local Bridge)
On unverified 30-day Snowflake trials where `EMBED_TEXT_768`, `AI_COMPLETE`, and `DATA_AGENT_RUN` (`code 399504`) are disabled:
```powershell
pip install -r .\ws4_agents_search\scripts\requirements_local_agent.txt
copy .\ws4_agents_search\.env.example .\ws4_agents_search\.env
# Fill in SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PASSWORD, GEMINI_API_KEY
# Optional fallback & per-role switching: GROQ_API_KEY, GROQ_MODEL, SNOWFLAKE_USER_<ROLE>
python .\ws4_agents_search\scripts\web_trial_agent.py
```
Then open `http://127.0.0.1:8000` (or use `python .\ws4_agents_search\scripts\local_trial_agent.py` for CLI mode).

### Quick Local Validation (PowerShell)
```powershell
.\ws4_agents_search\scripts\deploy_ws4.ps1 -DryRun
.\ws4_agents_search\scripts\verify_ws4.ps1 -DryRun
python -m pytest .\ws4_agents_search\scripts\test_sql_lineage.py -v
```
