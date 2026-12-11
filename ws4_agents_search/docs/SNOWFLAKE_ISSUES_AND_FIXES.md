# Snowflake Issues & Exact Action Guide (WS4 · Agents and Search)

This guide lists every Snowflake prerequisite, privilege gap, Cortex limitation, or runtime issue relevant to WS4—and exactly what to do for each **without modifying WS1 or WS3 scripts**.

---

## 1. Local CLI Not Installed (`snow` / `snowsql` missing on Windows)
**Symptom:** Running `deploy_ws4.ps1` reports `Neither Snowflake CLI ('snow') nor 'snowsql' was found in PATH`.

**What to do:**
- **Fastest option (Zero local install):** Open **Snowsight** -> **Projects -> Worksheets** -> run `ws4_agents_search/sql/00_ws4_prereq_grants_by_admin.sql` through `07_ws5_governance_hooks.sql` (and `90_test_and_verify_ws4.sql`) in numerical order.
- **CLI option:** Install Snowflake CLI (`winget install Snowflake.SnowflakeCLI` or `pip install snowflake-cli`), configure your connection (`snow connection add`), and re-run `.\ws4_agents_search\scripts\deploy_ws4.ps1 -Connection "<name>"`.

---

## 2. Missing `MODIFY` Privilege on `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT`
**Symptom:** Running `06_register_snowflake_intelligence.sql` as `ROLE_WS4_AGENTS` fails with:
`SQL access control error: Insufficient privileges to operate on snowflake intelligence 'SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT'`.

**Why:** WS1's `sql/07_snowflake_intelligence.sql` granted `USAGE` on `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` to `ROLE_WS4_AGENTS`, but `ALTER SNOWFLAKE INTELLIGENCE ... ADD AGENT` requires `MODIFY`.

**What to do:**
- Run `ws4_agents_search/sql/00_ws4_prereq_grants_by_admin.sql` once as `ACCOUNTADMIN` (or have Guna/Account Admin run):
  ```sql
  USE ROLE ACCOUNTADMIN;
  GRANT MODIFY ON SNOWFLAKE INTELLIGENCE SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT TO ROLE ROLE_WS4_AGENTS;
  ```
- **Fallback if `CREATE/ALTER SNOWFLAKE INTELLIGENCE` is unsupported on your release:** In Snowsight, navigate to **AI & ML -> Snowflake Intelligence** as `ACCOUNTADMIN` and attach `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT` in the UI.

---

## 3. `CREATE CORTEX SEARCH SERVICE` Fails on `CHANGE_TRACKING` for `CURATED.DT_LEASE_CHUNKS`
**Symptom:** Running `01_cortex_search_lease_chunks.sql` as `ROLE_WS4_AGENTS` fails with:
`Insufficient privileges to operate on base table of Dynamic Table to automatically enable CHANGE_TRACKING` (or `Change tracking is not enabled on WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS`).

**Why:** `DT_LEASE_CHUNKS` is owned by `ROLE_WS3_DATA`, whereas `ROLE_WS4_AGENTS` only holds `SELECT` on `CURATED`.

**What to do:**
- Included in `00_ws4_prereq_grants_by_admin.sql` (or run as `ROLE_WS3_DATA` / `ACCOUNTADMIN` once):
  ```sql
  ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS SET CHANGE_TRACKING = TRUE;
  ```
- Also verify WS3 step `04_lease_pdf_ai_parse.sql` and `05_curated_dynamic_tables.sql` have been run so `CURATED.DT_LEASE_CHUNKS` exists and is populated before running WS4 step `01`.

---

## 4. Cortex Search Owner's Rights vs. Row Access Policies (Section 6 Security Risk)
**Symptom / Risk:** In Snowflake, Cortex Search services index data and serve `SEARCH_PREVIEW` using **Owner's Rights**. If a Cortex Agent queries `LEASE_CHUNKS_SEARCH` directly as a `cortex_search` tool without caller filtering, a Row Access Policy attached by WS5 on `CURATED.DT_LEASE_CHUNKS` would **not** automatically filter search results for `ROLE_PERSONA_LEGAL`.

**How WS4 prevents this & what WS5 must know:**
1. `WORKPLACE_CONTEXT_AGENT` does **not** expose raw `LEASE_CHUNKS_SEARCH` directly to the LLM; instead it calls `WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`), which filters authorized `LEASE_NUMBER`s and post-verifies `CHUNK_ID`s against `CURATED.DT_LEASE_CHUNKS` under the caller's role.
2. **Important for WS5 (Mayank):** When attaching a Row Access Policy to `CURATED.DT_LEASE_CHUNKS`, include `IS_ROLE_IN_SESSION('ROLE_WS3_DATA') OR IS_ROLE_IN_SESSION('ROLE_WS4_AGENTS')` (or `CURRENT_ROLE() IN ('ROLE_WS3_DATA', 'ROLE_WS4_AGENTS')`) so Cortex Search index refreshes continue uninterrupted while `ROLE_PERSONA_*` roles remain strictly filtered.
3. **Hardening note:** WS1's `sql/05_grants_and_contracts.sql` granted `USAGE ON FUTURE CORTEX SEARCH SERVICES IN SCHEMA WORKPLACE_DEV.AI TO ROLE ROLE_PERSONA_BASE`. If you want to block Personas from calling `SNOWFLAKE.CORTEX.SEARCH_PREVIEW` directly in SQL worksheets outside the Agent, run as `ROLE_WS4_AGENTS` or `SECURITYADMIN`:
   ```sql
   REVOKE USAGE ON CORTEX SEARCH SERVICE WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH FROM ROLE ROLE_PERSONA_BASE;
   ```
   (`SP_SEARCH_LEASE_CLAUSES` still works for Personas if `SP_SEARCH_LEASE_CLAUSES` delegates `SEARCH_PREVIEW` to an owner helper or if `ROLE_PERSONA_BASE` calls the agent via Snowflake Intelligence—test before revoking if Personas call `SP_SEARCH_LEASE_CLAUSES` via `EXECUTE AS CALLER`!).

---

## 5. `Cortex is not available in your region` / `Model not available` / Granular Cortex Roles
**Symptom:** `01_cortex_search_lease_chunks.sql`, `04_cortex_agent_baseline.sql`, or `DATA_AGENT_RUN` fails with `Cortex is not available in your region`, `Model 'auto' / orchestration model not available`, or `Insufficient privileges on database role CORTEX_AGENT_USER`.

**What to do:**
1. Run as `ACCOUNTADMIN`:
   ```sql
   USE ROLE ACCOUNTADMIN;
   ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';
   ```
2. Check granular Cortex database roles (`SHOW DATABASE ROLES IN DATABASE SNOWFLAKE;` for `CORTEX_AGENT_USER`, `CORTEX_ANALYST_USER`, `CORTEX_EMBED_USER`) and uncomment the grants at the bottom of `00_ws4_prereq_grants_by_admin.sql` if required by your account version.

---

## 6. WS2 Semantic Views Not Deployed Yet (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`)
**Symptom:** You want to deploy WS4 now even though WS2 (Ishita) has not created `WORKPLACE_DEV.SEMANTIC.SV_*` yet.

**What to do:**
- Run `01`–`04` and `06`–`07`: `04_cortex_agent_baseline.sql` deploys `WORKPLACE_CONTEXT_AGENT` immediately with `LeaseClauseSearch`, `DataFreshnessCheck`, and `SupportedCapabilitiesCheck` (no WS2 dependency).
- `05_attach_ws2_semantic_views.sql` safely skips if no semantic views exist yet.
- Whenever Ishita deploys `SV_UTILISATION` (M1) or `SV_LEASING` & `SV_WORKPLACE` (M3), simply re-run `05_attach_ws2_semantic_views.sql` (or `.\ws4_agents_search\scripts\deploy_ws4.ps1 -Phase ws2_upgrade`) to attach them seamlessly.

---

## 7. `PRIMARY KEY` or `DATA_AGENT_RUN` Availability on Older Snowflake Releases
**Symptom:**
- `CREATE CORTEX SEARCH SERVICE ... PRIMARY KEY (CHUNK_ID)` reports syntax unsupported on an older Snowflake bundle, OR
- `SNOWFLAKE.CORTEX.DATA_AGENT_RUN` is unavailable in SQL on your release.

**What to do:**
- **For `PRIMARY KEY`:** Remove the single `PRIMARY KEY (CHUNK_ID)` line in `01_cortex_search_lease_chunks.sql` (Cortex Search works without it; `CHUNK_ID` remains an attribute).
- **For `DATA_AGENT_RUN`:** Test `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT` interactively in **Snowsight -> AI & ML -> Snowflake Intelligence** or via the Cortex Agents REST API (`/api/v2/databases/WORKPLACE_DEV/schemas/AI/agents/WORKPLACE_CONTEXT_AGENT:run`), and record test traces via `SP_LOG_AGENT_TRACE`.

---

## 8. Persona Verification in `90_test_and_verify_ws4.sql`
**Symptom:** Test 6 (`USE ROLE ROLE_PERSONA_LEGAL;`) fails with `Role 'ROLE_PERSONA_LEGAL' does not exist or not authorized`.

**Why:** Persona roles are assigned to specific demo users in WS1's `sql/04b_user_role_assignments.sql` (and rolled up to `ROLE_WS1_PLATFORM_ADMIN`, not `ROLE_WS4_AGENTS`).

**What to do:**
- Ensure your Snowflake username is mapped to the Persona roles in `sql/04b_user_role_assignments.sql` (or test Persona queries via `ROLE_WS1_PLATFORM_ADMIN` / dedicated demo user accounts).
