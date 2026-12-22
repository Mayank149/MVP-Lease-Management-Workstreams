# WS4 Agent, Tools & Integration Contracts (Surya)

All WS4 objects reside in `WORKPLACE_DEV.AI` (owned by `ROLE_WS4_AGENTS`) and are registered into `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` (provisioned by WS1).

---

## 1. Delivered Objects in `WORKPLACE_DEV.AI`

| Object | Type | Execution Context | Purpose & Downstream Consumer |
| :--- | :--- | :--- | :--- |
| `AI.V_LEASE_CHUNKS_SEARCHABLE` | View | Caller's Session Role | Live zero-lag searchable view over `CURATED.DT_LEASE_CHUNKS` enforcing WS5 Row Access Policies (`SELECT` granted to `ROLE_PERSONA_BASE`, `ROLE_WS5_GOVERNANCE`) |
| `AI.FN_SCORE_LEASE_CHUNK` | Python UDF (`3.11`) | Caller's Session Role | In-Snowflake BM25 TF-saturation + suffix stemming + commercial-lease synonym scorer (`USAGE` granted to `ROLE_PERSONA_BASE`, `ROLE_WS5_GOVERNANCE`) |
| `AI.LEASE_CHUNKS_SEARCH` | Cortex Search Service | Owner's Rights (Index) | Semantic + keyword index over `CURATED.DT_LEASE_CHUNKS`; created on billable accounts and skipped cleanly on non-billable trials (`01_*`) |
| `AI.WORKPLACE_CONTEXT_AGENT` | Cortex Agent | Caller's Session Role | Main MVP agent registered in Snowflake Intelligence; combines custom tools + dynamic WS2 Cortex Analyst tools |
| `AI.SP_SEARCH_LEASE_CLAUSES` | Stored Procedure | `EXECUTE AS CALLER` | Caller-governed search wrapper; uses `SEARCH_PREVIEW` (`CORTEX_SEARCH`) when `LEASE_CHUNKS_SEARCH` exists or falls back to `AI.FN_SCORE_LEASE_CHUNK` (`TRIAL_BM25_SYNONYM`) directly over `CURATED.DT_LEASE_CHUNKS`, enforcing WS5 Row Access Policies |
| `AI.SP_GET_DATA_FRESHNESS` | Stored Procedure | `EXECUTE AS CALLER` | Exposes real-time business & ingestion timestamps from `CURATED.V_DATA_FRESHNESS_SUMMARY` |
| `AI.SP_LIST_SUPPORTED_CAPABILITIES` | Stored Procedure | `EXECUTE AS CALLER` | Inspects deployed WS2 Semantic Views so unsupported metric questions are refused honestly |
| `AI.SP_START_AGENT_THREAD` | Stored Procedure | `EXECUTE AS OWNER` | Creates a tracked multi-turn thread in `AI.AGENT_THREADS` tagged with `CURRENT_USER()` |
| `AI.SP_GET_MY_THREAD_HISTORY` | Stored Procedure | `EXECUTE AS OWNER` | Safely retrieves prior turns strictly for the caller's own `CURRENT_USER()` & `THREAD_ID` |
| `AI.SP_RUN_AGENT_WITH_TRACE` | Stored Procedure | `EXECUTE AS CALLER` | Executes `SNOWFLAKE.CORTEX.DATA_AGENT_RUN` under caller role, replays thread turns for follow-ups, logs `ANSWER_STATUS = 'ERROR'` on error/empty payloads, attaches freshness & logs trace |
| `AI.SP_LOG_AGENT_TRACE` | Stored Procedure | `EXECUTE AS OWNER` | Persists question, answer, `ANSWER_STATUS`, `TOOLS_INVOKED`, `SQL_QUERY_IDS`, `SEMANTIC_VERSION`, and freshness snapshot |
| `AI.SP_SUBMIT_AGENT_FEEDBACK` | Stored Procedure | `EXECUTE AS OWNER` | Captures positive/negative user feedback linked to `TRACE_ID` / `THREAD_ID` / `REQUEST_ID` |
| `AI.AGENT_THREADS` | Table | Restricted (`WS4`, `WS5`) | Conversation thread metadata |
| `AI.AGENT_INTERACTION_TRACES` | Table | Restricted (`WS4`, `WS5`) | Auditable trace log with `SQL_QUERY_IDS`, `REQUEST_ID`, `TOOLS_INVOKED`, `SEMANTIC_VERSION`, and `DATA_FRESHNESS_SNAPSHOT` |
| `AI.AGENT_FEEDBACK` | Table | Restricted (`WS4`, `WS5`) | User feedback records |
| `AI.V_AGENT_TRACE_EXPORT` | View | Granted to `ROLE_WS5_GOVERNANCE` | Unified trace + thread + feedback export for WS5 |
| `AI.V_AGENT_FEEDBACK_SUMMARY` | View | Granted to `ROLE_WS5_GOVERNANCE` | Aggregated feedback metrics by day, role, and category |
| `AI.V_WS5_EVALUATION_EVIDENCE` | View | Granted to `ROLE_WS5_GOVERNANCE` | Evaluation-ready trace evidence contract (includes `TURN_COUNT`, `SQL_QUERY_IDS`, `TOOLS_INVOKED`, freshness & feedback) for WS5 `GOVERNANCE.ANSWER_LOG` |

---

## 2. How Future Workstreams Plug Into WS4 Without Breaking Anything

### 2.1 WS2 · Ishita (Semantics & Reference) -> WS4
- WS2 deploys `WORKPLACE_DEV.SEMANTIC.SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE`.
- Run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` (or `deploy_ws4.ps1 -Phase ws2_upgrade`):
  - Automatically detects whichever of the 3 semantic views currently exist in `WORKPLACE_DEV.SEMANTIC`.
  - Attaches `UtilisationAnalyst`, `LeasingAnalyst`, and/or `WorkplaceAnalyst` (`cortex_analyst_text_to_sql`) onto `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT` while keeping all WS4 custom tools intact.

### 2.2 WS5 · Mayank (Governance & Evaluation) -> WS4
- **Row Access Policies on Lease Search (Section 6):**
  - WS5 attaches Row Access Policies onto `CURATED.DT_LEASE_CHUNKS` and `CURATED.DT_LEASES_CURRENT`.
  - WS5's Row Access Policy on `DT_LEASE_CHUNKS` should allow `ROLE_WS3_DATA` / `ROLE_WS4_AGENTS` to index chunks, while filtering `ROLE_PERSONA_*` callers via `GOVERNANCE.LEGAL_ASSIGNMENT` / `USER_REGION`.
  - Because `WORKPLACE_CONTEXT_AGENT` calls `SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`), unauthorized callers are blocked automatically before any chunk reaches the LLM.
- **Audit & Evaluation Traces (Section 4, Handoff 8):**
  - WS5 reads `WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE` (already granted `SELECT` to `ROLE_WS5_GOVERNANCE`) to populate `GOVERNANCE.ANSWER_LOG` and score evaluation cases.
  - On non-billable Snowflake trials where `DATA_AGENT_RUN` returns `code 399504`, `scripts/web_trial_agent.py` (Web UI) and `scripts/local_trial_agent.py` (CLI) run Gemini (`gemini-3.5-flash-lite`) with automatic Groq fallback (`openai/gpt-oss-120b` → `openai/gpt-oss-20b` → `qwen/qwen3.8-27b`) locally while executing all Snowflake tools & read-only SQL under the caller's role (`USE SECONDARY ROLES NONE` for `ROLE_PERSONA_*`) and logging traces/feedback directly into `AI.AGENT_THREADS`, `AI.AGENT_INTERACTION_TRACES`, `AI.AGENT_FEEDBACK`, and `GOVERNANCE.ANSWER_LOG`.

---

## 3. Local Trial Bridge Scripts & Web UI Endpoints (`scripts/`)

| Component | Surface | Purpose |
| :--- | :--- | :--- |
| `scripts/local_trial_agent.py` | CLI / `run_turn()` | Gemini primary + fail-fast Groq fallback on `429`/quota, `SP_GET_DATA_FRESHNESS` `'ALL'` fallback when a specific dataset filter matches 0 rows, token usage accounting, deterministic confidence scoring, and Snowflake trace/answer-log persistence |
| `scripts/web_trial_agent.py` | FastAPI (`:8000`) | Exposes `/health`, `/api/ask`, `/api/ask/stream` (NDJSON progress), `/api/feedback`, `/api/lineage`, `/api/traces`, `/api/feedbacks`, `/api/metrics`, `/api/metrics/run-eval`, and `/` (ChatGPT-style UI with Suggested Prompts, SQL Lineage modal, `Semantics` / `Freshness` / `LLM` / `Tokens` badges, and admin Audit/Feedback/Metrics drawers) |
| `scripts/sql_lineage.py` | Parser Module | Deterministic SQL & `SEMANTIC_VIEW(...)` table/column lineage parser (with `test_sql_lineage.py` pytest suite) backing `/api/lineage` |

---

## 4. Memory Management: Retention & Flushing

The agent has three memory layers. Each has its own retention rule and its own flush conditions.

| Layer | What it holds | Lifetime | Enforced by |
| :--- | :--- | :--- | :--- |
| Working memory | Tool results, LLM messages, citations for one question | Discarded at the end of every turn | `run_turn()` (new `SnowflakeAgentToolbox` per turn) |
| Thread memory | Earlier turns of the current thread, replayed to the LLM | Until the thread is flushed (below) | `MemoryPolicy` in `scripts/local_trial_agent.py` |
| Persisted memory | `AI.AGENT_THREADS`, `AI.AGENT_INTERACTION_TRACES`, `AI.AGENT_FEEDBACK` | 30 days after last activity, once preserved in WS5 audit logs | `AI.SP_APPLY_AGENT_MEMORY_RETENTION` (`sql/08_memory_retention.sql`) |

### 4.1 Thread memory retention (what the LLM sees each turn)
The same rules apply to Gemini and to the Groq fallback:

| Rule | Default | Env override |
| :--- | :--- | :--- |
| Turns with these statuses are never replayed (failed or hostile exchanges, e.g. refused prompt injection) | `ERROR`, `REFUSED_UNSUPPORTED` | `WS4_MEMORY_EXCLUDED_STATUSES` |
| Most recent eligible turns replayed | 6 | `WS4_MEMORY_MAX_TURNS` |
| Max characters per replayed question / answer | 1,000 / 1,500 | `WS4_MEMORY_MAX_QUESTION_CHARS` / `WS4_MEMORY_MAX_ANSWER_CHARS` |
| Max characters for the whole replayed history (oldest dropped first) | 8,000 | `WS4_MEMORY_MAX_TOTAL_CHARS` |

`REFUSED_UNAUTHORIZED` turns are kept, because "you don't have access to X" is useful context for the follow-up.

### 4.2 Thread flush conditions (start a new thread; the old one stays in the audit trail)

| Condition | Trigger | Default | Env override |
| :--- | :--- | :--- | :--- |
| `ROLE_CHANGED` | The thread's last turn ran under a different Snowflake role (prevents one role's Row-Access-filtered answers leaking into another role's context) | always on | — |
| `IDLE_TIMEOUT` | Last turn older than N minutes | 60 min | `WS4_THREAD_IDLE_MINUTES` (`0` disables) |
| `MAX_TURNS` | Thread already has N turns | 30 | `WS4_THREAD_MAX_TURNS` (`0` disables) |
| Explicit reset | UI **New Chat**, CLI `/new` or `/reset` | — | — |

Every `run_turn()` response includes a `memory` object: `thread_flushed`, `flush_reason`, `previous_thread_id`, `turns_in_thread`, `turns_excluded`, `turns_retained` and `turns_dropped`. On a flush, the response `thread_id` is the new thread, and the web UI switches to it automatically.

### 4.3 Persisted memory retention (Snowflake)
- **Expire:** threads idle for more than 24 h are marked `STATUS = 'EXPIRED'` (lifecycle reporting; visible in `AI.V_AGENT_MEMORY_LIFECYCLE`).
- **Purge:** threads idle for more than 30 days are deleted with their traces and feedback. A thread is only deleted when every trace and feedback row is already in `GOVERNANCE.ANSWER_LOG` / `FEEDBACK_LOG`, or is older than WS5's own retention for those logs (`GOVERNANCE.RETENTION_POLICY_CONFIG`, 90 days by default). Threads with unsynced rows are held back and counted as `threads_held_unsynced`.
- `CALL WORKPLACE_DEV.AI.SP_APPLY_AGENT_MEMORY_RETENTION(24, 30, TRUE)` is a dry run that reports counts. Pass `FALSE` to apply. The nightly task in section 3 of the SQL file is opt-in.
- **Prerequisite (WS5):** grant `SELECT` on `GOVERNANCE.ANSWER_LOG`, `FEEDBACK_LOG` and `RETENTION_POLICY_CONFIG` to `ROLE_WS4_AGENTS` (statements are in the file header).
