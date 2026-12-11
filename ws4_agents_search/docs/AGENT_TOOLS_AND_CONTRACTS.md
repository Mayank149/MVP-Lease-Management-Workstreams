# WS4 Agent, Tools & Integration Contracts (Surya)

All WS4 objects reside in `WORKPLACE_DEV.AI` (owned by `ROLE_WS4_AGENTS`) and are registered into `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` (provisioned by WS1).

---

## 1. Delivered Objects in `WORKPLACE_DEV.AI`

| Object | Type | Execution Context | Purpose & Downstream Consumer |
| :--- | :--- | :--- | :--- |
| `AI.LEASE_CHUNKS_SEARCH` | Cortex Search Service | Owner's Rights (Index) | Semantic + keyword index over `CURATED.DT_LEASE_CHUNKS` (`CHUNK_TEXT`, filterable by `LEASE_NUMBER`, `IS_LATEST_VERSION`, `BUILDING_EXTRACTED`, `FLOOR_EXTRACTED`) |
| `AI.WORKPLACE_CONTEXT_AGENT` | Cortex Agent | Caller's Session Role | Main MVP agent registered in Snowflake Intelligence; combines custom tools + dynamic WS2 Cortex Analyst tools |
| `AI.SP_SEARCH_LEASE_CLAUSES` | Stored Procedure | `EXECUTE AS CALLER` | Caller-governed search wrapper; enforces WS5 Row Access Policies on `CURATED.DT_LEASE_CHUNKS` before & after `SEARCH_PREVIEW` |
| `AI.SP_GET_DATA_FRESHNESS` | Stored Procedure | `EXECUTE AS CALLER` | Exposes real-time business & ingestion timestamps from `CURATED.V_DATA_FRESHNESS_SUMMARY` |
| `AI.SP_LIST_SUPPORTED_CAPABILITIES` | Stored Procedure | `EXECUTE AS CALLER` | Inspects deployed WS2 Semantic Views so unsupported metric questions are refused honestly |
| `AI.SP_START_AGENT_THREAD` | Stored Procedure | `EXECUTE AS OWNER` | Creates a tracked multi-turn thread in `AI.AGENT_THREADS` tagged with `CURRENT_USER()` |
| `AI.SP_GET_MY_THREAD_HISTORY` | Stored Procedure | `EXECUTE AS OWNER` | Safely retrieves prior turns strictly for the caller's own `CURRENT_USER()` & `THREAD_ID` |
| `AI.SP_RUN_AGENT_WITH_TRACE` | Stored Procedure | `EXECUTE AS CALLER` | Executes `SNOWFLAKE.CORTEX.DATA_AGENT_RUN` under caller role, replays thread turns for follow-ups, attaches freshness & logs trace |
| `AI.SP_LOG_AGENT_TRACE` | Stored Procedure | `EXECUTE AS OWNER` | Persists question, answer, `ANSWER_STATUS`, `TOOLS_INVOKED`, `SQL_QUERY_IDS`, `SEMANTIC_VERSION`, and freshness snapshot |
| `AI.SP_SUBMIT_AGENT_FEEDBACK` | Stored Procedure | `EXECUTE AS OWNER` | Captures positive/negative user feedback linked to `TRACE_ID` / `THREAD_ID` / `REQUEST_ID` |
| `AI.AGENT_THREADS` | Table | Restricted (`WS4`, `WS5`) | Conversation thread metadata |
| `AI.AGENT_INTERACTION_TRACES` | Table | Restricted (`WS4`, `WS5`) | Auditable trace log with `SQL_QUERY_IDS`, `REQUEST_ID`, `TOOLS_INVOKED`, `SEMANTIC_VERSION`, and `DATA_FRESHNESS_SNAPSHOT` |
| `AI.AGENT_FEEDBACK` | Table | Restricted (`WS4`, `WS5`) | User feedback records |
| `AI.V_AGENT_TRACE_EXPORT` | View | Granted to `ROLE_WS5_GOVERNANCE` | Unified trace + thread + feedback export for WS5 |
| `AI.V_AGENT_FEEDBACK_SUMMARY` | View | Granted to `ROLE_WS5_GOVERNANCE` | Aggregated feedback metrics by day, role, and category |
| `AI.V_WS5_EVALUATION_EVIDENCE` | View | Granted to `ROLE_WS5_GOVERNANCE` | Evaluation-ready trace evidence contract for WS5 `GOVERNANCE.ANSWER_LOG` |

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
