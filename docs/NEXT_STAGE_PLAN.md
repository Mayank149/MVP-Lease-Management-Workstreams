# Next Stage Plan: Live Snowflake Deployment and End-to-End Verification

All five workstreams (`WS1` through `WS5`) are implemented in SQL and PowerShell and have passed local offline validation. The next stage transitions the repository from **offline-ready** to **live Snowflake execution** across milestones **M0 through M4**.

---

## Stage 1: Snowflake Account Prerequisites (Owner: Guna / All)

1. **Confirm Account Edition and Region**
   - Verify the target Snowflake account is **Enterprise Edition** (required for WS5 Row Access Policies, Masking Policies, Object Tagging, and WS3 Data Metric Functions).
   - Run `sql/00_preflight_checks.sql` in Snowsight under `ACCOUNTADMIN`.
   - If Cortex models are unavailable in your region, enable cross-region inference as `ACCOUNTADMIN`:
     ```sql
     ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';
     ```
2. **Choose Execution Method**
   - **Snowsight Worksheets (Zero Local Install):** Execute each workstream's SQL scripts in numerical order.
   - **Snowflake CLI (`snow`):** Install via `winget install Snowflake.SnowflakeCLI`, configure connection `workplace_dev` (`snow connection add`), and run each workstream's `deploy_ws*.ps1` script.

---

## Stage 2: Sequential Workstream Deployment

Deploy in strict dependency order so cross-workstream objects and grants resolve cleanly.

### Step 2.1: WS1 Platform Foundation (`sql/`)
- **Role:** `ACCOUNTADMIN` / `SYSADMIN` / `SECURITYADMIN` (per script header)
- **Execute in order:** `00_preflight_checks.sql` -> `01_cost_controls.sql` -> `02_warehouses.sql` -> `03_database_and_schemas.sql` -> `04_roles_and_hierarchy.sql` -> `04b_user_role_assignments.sql` -> `05_grants_and_contracts.sql` -> `06_identity_verification.sql` -> `07_snowflake_intelligence.sql`
- **Action Required:** Update `sql/04b_user_role_assignments.sql` with actual Snowflake usernames from `SHOW USERS;` (using exact `NAME` identifiers, not email addresses).
- **Gate:** Run `sql/90_verify_ws1.sql` and confirm all 6 schemas, both X-Small warehouses, `RM_WORKPLACE_POC`, and persona role switching report `PASS`.

### Step 2.2: WS3 Data & Freshness (`ws3_data_freshness/`)
- **Role:** `ACCOUNTADMIN` (step `00` once), then `ROLE_WS3_DATA` (`01`–`08`)
- **Stage Upload:** Upload files from `sample_data/extracted/` into `@STG_WS3_CSV_FILES` and `@STG_WS3_LEASE_DOCS` before running `03_load_raw_sample_data.sql`.
- **Gate:** Run `ws3_data_freshness/sql/90_test_and_verify_ws3.sql` and confirm `RAW`, `CURATED` dynamic tables, SCD2 history, `AI_PARSE_DOCUMENT` chunks, and `V_DATA_FRESHNESS_SUMMARY` populate cleanly.

### Step 2.3: WS2 Semantics & Reference (`ws2_semantics_reference/`)
- **Role:** `ROLE_WS2_SEMANTICS` (`00`–`07`)
- **Cross-Workstream Hook:** After `02_reference_seed_and_crosswalk_rules.sql`, optionally enable `CURATED.V_OCCUPANCY_HOURLY_CANONICAL` in `ws3_data_freshness/sql/08_reference_integration_hooks.sql`.
- **Gate:** Run `ws2_semantics_reference/sql/90_test_and_verify_ws2.sql` and confirm `SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`, `METRIC_DEFINITIONS`, and `VERIFIED_TEST_QUESTIONS` pass with zero unmapped source codes.

### Step 2.4: WS4 Agents & Search (`ws4_agents_search/`)
- **Role:** `ACCOUNTADMIN` (step `00` once), then `ROLE_WS4_AGENTS` (`01`–`07`)
- **Important:** Include `05_attach_ws2_semantic_views.sql` so `WORKPLACE_CONTEXT_AGENT` attaches `UtilisationAnalyst`, `LeasingAnalyst`, and `WorkplaceAnalyst`.
- **Gate:** Run `ws4_agents_search/sql/90_test_and_verify_ws4.sql` and verify Cortex Search, freshness tool, multi-turn threads, trace capture, and `AI.V_WS5_EVALUATION_EVIDENCE`.

### Step 2.5: WS5 Governance & Evaluation (`ws5_governance_evaluation/`)
- **Role:** `ROLE_WS5_GOVERNANCE` (`00`–`06`)
- **Identity Binding:** Bind actual Snowflake `CURRENT_USER()` identities into `USER_REGION` and `LEGAL_ASSIGNMENT`:
  ```sql
  USE ROLE ROLE_WS5_GOVERNANCE;
  CALL WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT('<ACTUAL_LEADERSHIP_USER>', 'LEADERSHIP_APAC', 'APAC', NULL);
  CALL WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT('<ACTUAL_FINANCE_USER>', 'FINANCE', 'APAC', NULL);
  CALL WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT('<ACTUAL_LEGAL_USER>', 'LEGAL_ASSIGNED', 'APAC', 'LEASE-5001');
  ```
- **Gate:** Run `ws5_governance_evaluation/sql/90_test_and_verify_ws5.sql` and confirm:
  - `EVALUATION_CASES` contains >= 20 M2 baseline cases plus 4 M4 held-back cases.
  - `SP_RUN_SECURITY_BYPASS_TESTS()` returns `overall_security_gate = 'PASS'`.
  - `SP_RUN_EVALUATION_SUITE('WS5_VERIFY_M2', FALSE)` records `STATUS = 'PASSED'`.

---

## Stage 3: End-to-End Demo & Acceptance Checklist (M4 Gate)

1. **Primary Analytical Scenario:** As `ROLE_PERSONA_LEADERSHIP_APAC`, ask: *"Which floors at 121 Collins Street were below 50% utilisation last month? Show their monthly rent and the relevant lease information."* Verify SQL-backed metrics, canonical building resolution (`BLDG-MEL-A`), and data freshness timestamp.
2. **Security & Masking Demonstration:**
   - As `ROLE_PERSONA_LEGAL` (assigned only to `LEASE-5001`/`LEASE-5002`), query `LEASE-5003` via SQL and Cortex Search (`SP_SEARCH_LEASE_CLAUSES`) and confirm zero restricted rows or clauses are returned, and `MONTHLY_RENT` / `ANNUAL_RENT` are masked (`NULL`).
   - Repeat as an authorized user to confirm the permitted path works.
3. **Auditability & Feedback:** Run `CALL WORKPLACE_DEV.GOVERNANCE.SP_SYNC_ANSWER_AND_FEEDBACK_FROM_WS4();` and inspect `GOVERNANCE.V_ANSWER_AUDIT_TRAIL` to confirm user, role, question, answer, `PRIMARY_QUERY_ID`, `SEMANTIC_VERSION`, and freshness are recorded.
4. **Dynamic Building Extensibility:** Add a new synthetic building/floor in WS3/WS2 and run `SP_RUN_EVALUATION_SUITE('M4_FULL_RUN', TRUE)` to confirm held-back cases pass without hardcoded answers.
