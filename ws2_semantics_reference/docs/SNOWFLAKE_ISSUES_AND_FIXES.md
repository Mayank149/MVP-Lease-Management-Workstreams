# Snowflake Issues & Exact Action Guide (WS2 · Semantics and Reference)

This guide lists every Snowflake prerequisite, syntax/version issue, privilege gap, or runtime error you may encounter while deploying WS2—and **exactly what to do** for each without modifying WS1, WS3, or WS4 scripts.

---

## 1. Local CLI Not Installed (`snow` / `snowsql` missing on Windows)
**Symptom:** Running `deploy_ws2.ps1` reports `Neither Snowflake CLI ('snow') nor 'snowsql' was found in PATH`.

**What to do:**
- **Fastest option (Zero local install):** Open **Snowsight** in your browser -> **Projects -> Worksheets** -> run `ws2_semantics_reference/sql/00_ws2_prereq_checks_and_grants.sql` through `07_ws3_ws4_ws5_integration_hooks.sql` (and `90_test_and_verify_ws2.sql`) in numerical order.
- **CLI option:** Install Snowflake CLI (`winget install Snowflake.SnowflakeCLI` or `pip install snowflake-cli`), configure your connection with `snow connection add`, and re-run `.\ws2_semantics_reference\scripts\deploy_ws2.ps1 -Connection "<name>"`.

---

## 2. `CURATED.*` Objects Do Not Exist Yet (WS3 Dependency)
**Symptom:** Running `03_semantic_base_views.sql` fails with `Object 'WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY' does not exist or not authorized`.

**Why:** WS2's `REFERENCE` tables (`01`–`02`) can be created independently, but `03`–`06` (`SEMANTIC` base views and Semantic Views) depend on WS3's `CURATED` dynamic tables and SCD2 history tables.

**What to do:**
1. Confirm WS1 (`sql/01`–`07`) and WS3 (`ws3_data_freshness/sql/00`–`07`) have been executed first.
2. Run `00_ws2_prereq_checks_and_grants.sql` to verify `ROLE_WS2_SEMANTICS` sees all 7 `CURATED` objects.
3. If `SP_SYNC_SPACE_MASTER_FROM_CURATED()` in step `02` fails before WS3 is deployed, deploy WS3 first (or comment out the `CALL` at line 255 of `02_reference_seed_and_crosswalk_rules.sql` and run it after WS3 loads).

---

## 3. `CREATE SEMANTIC VIEW` / `AI_VERIFIED_QUERIES` / `AI_SQL_GENERATION` Release Compatibility
**Symptom:** Running `04_semantic_view_utilisation.sql`, `05_semantic_view_leasing.sql`, or `06_semantic_view_workplace.sql` fails with:
- `Unsupported feature 'SEMANTIC VIEW'` or `Syntax error near 'SEMANTIC VIEW'`, OR
- `Syntax error near 'AI_VERIFIED_QUERIES'` / `'AI_SQL_GENERATION'`.

**Why:** Native `CREATE SEMANTIC VIEW` and inline `AI_SQL_GENERATION` / `AI_VERIFIED_QUERIES` clauses depend on your Snowflake account's release bundle and region.

**What to do:**
1. Check `SELECT CURRENT_VERSION(), CURRENT_REGION();` in `00_ws2_prereq_checks_and_grants.sql`.
2. **If only `AI_SQL_GENERATION` / `AI_VERIFIED_QUERIES` fails:** Remove the `AI_SQL_GENERATION` and `AI_VERIFIED_QUERIES (...)` blocks at the bottom of `04`/`05`/`06` (ending after `COMMENT = '...'`). Your verified queries and metric contracts remain safely stored in `REFERENCE.METRIC_DEFINITIONS` and `REFERENCE.VERIFIED_TEST_QUESTIONS`.
3. **If `CREATE SEMANTIC VIEW` itself is not enabled in your account release:**
   - Enable Cortex cross-region or check Snowflake release notes/bundle status as `ACCOUNTADMIN`.
   - As a temporary SQL fallback, all 5 governed base views in `WORKPLACE_DEV.SEMANTIC` (`V_UTILISATION_HOURLY`, `V_LEASES_CANONICAL`, `V_WORKPLACE_FLOOR_MONTHLY`, etc.) still execute cleanly, and you can also generate Cortex Analyst YAML semantic models from `04`–`06` on an internal stage (`@WORKPLACE_DEV.SEMANTIC.SEMANTIC_MODELS`) if your account uses stage YAML instead of native `SEMANTIC VIEW`.

---

## 4. `SQL compilation error: Querying FACTS with DIMENSIONS in a semantic view is not supported`
**Symptom:** A custom query using `SELECT * FROM SEMANTIC_VIEW(... DIMENSIONS ... FACTS ...)` fails at compile time.

**Why:** Snowflake behavior change (`2026_07`) blocks mixing `FACTS` and `DIMENSIONS` in `SEMANTIC_VIEW(...)` queries to prevent non-deterministic fan/chasm traps.

**What to do:**
- Always query **`METRICS` with `DIMENSIONS`** in `SEMANTIC_VIEW(...)` (e.g., `DIMENSIONS BUILDINGS.BUILDING_NAME, FLOORS.FLOOR_NAME METRICS OCCUPANCY.UTILISATION_PCT`), never `FACTS` with `DIMENSIONS`. All WS2 `AI_VERIFIED_QUERIES` and `90_test_and_verify_ws2.sql` queries already follow this rule.

---

## 5. Missing `FUTURE SEMANTIC VIEWS` Grants or Granular Cortex Analyst Role
**Symptom:**
- WS4 (`05_attach_ws2_semantic_views.sql`) or a Persona (`ROLE_PERSONA_*`) cannot see or query `WORKPLACE_DEV.SEMANTIC.SV_*`, OR
- Cortex Analyst returns `Insufficient privileges on database role CORTEX_ANALYST_USER` / `Cortex is not available in your region`.

**What to do:**
1. Run `07_ws3_ws4_ws5_integration_hooks.sql` (Section 2 explicitly grants `SELECT, REFERENCES` on `SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE` to `ROLE_WS4_AGENTS`, `ROLE_WS5_GOVERNANCE`, and `ROLE_PERSONA_BASE` even if WS1 step `05` had skipped `FUTURE SEMANTIC VIEWS`).
2. If your account uses granular Cortex roles or regional restrictions, run the `ACCOUNTADMIN` block at the bottom of `00_ws2_prereq_checks_and_grants.sql`:
   ```sql
   USE ROLE ACCOUNTADMIN;
   ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';
   GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_WS2_SEMANTICS;
   GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_WS4_AGENTS;
   GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE ROLE_PERSONA_BASE;
   ```

---

## 6. WS4 Agent Does Not Use `SV_*` After Deploying WS2
**Symptom:** `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT` still says WS2 semantic views are not deployed.

**Why:** WS4's baseline agent (`04_cortex_agent_baseline.sql`) runs before WS2 exists and only attaches `UtilisationAnalyst`, `LeasingAnalyst`, and `WorkplaceAnalyst` when `05_attach_ws2_semantic_views.sql` is re-run.

**What to do:**
Run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` in Snowsight as `ROLE_WS4_AGENTS` (or run `.\ws4_agents_search\scripts\deploy_ws4.ps1 -Connection "<name>" -Phase ws2_upgrade`), then verify with `CALL WORKPLACE_DEV.AI.SP_LIST_SUPPORTED_CAPABILITIES();`.

---

## 7. `V_UNMAPPED_SOURCE_IDENTIFIERS` Shows `UNMAPPED` Rows After New Data Arrives
**Symptom:** After WS3 loads a new building/floor CSV or PDF, `Test 2` in `90_test_and_verify_ws2.sql` reports `UNMAPPED` rows, and those rows don't appear in `V_UTILISATION_HOURLY`.

**What to do:**
1. Query `SELECT * FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS WHERE MAPPING_STATUS = 'UNMAPPED';`.
2. Add the new canonical building/floor/space/crosswalk rows via `MERGE` into `REFERENCE.BUILDINGS`, `REFERENCE.FLOORS`, `REFERENCE.SPACE_MASTER`, and `REFERENCE.FLOOR_CROSSWALK` (no changes to `SEMANTIC` views or `SV_*` DDLs needed!).
