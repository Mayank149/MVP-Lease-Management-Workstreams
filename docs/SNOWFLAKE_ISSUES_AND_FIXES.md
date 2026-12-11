# Snowflake Issues & Exact Action Guide (WS1)

This guide lists every Snowflake prerequisite, environment gap, or permission/edition issue you may encounter while running WS1—and exactly what to do for each.

---

## 1. Local CLI Not Installed (`snow` / `snowsql` missing on Windows)
**Symptom:** Running `deploy_ws1.ps1` reports `Neither Snowflake CLI ('snow') nor 'snowsql' was found in PATH` (observed on this machine: neither CLI nor Python is currently installed).

**What to do:**
- **Fastest option (Zero local install):** Open **Snowsight** in your browser -> **Projects -> Worksheets** -> run `ws1_platform/sql/00_preflight_checks.sql` through `07_snowflake_intelligence.sql` and `90_verify_ws1.sql` in numerical order.
- **CLI option:** Install Snowflake CLI (`winget install Snowflake.SnowflakeCLI` or install Python + `pip install snowflake-cli`), configure your connection with `snow connection add`, and re-run `.\ws1_platform\scripts\deploy_ws1.ps1 -Connection "<name>"`.

---

## 2. Insufficient Privileges for Resource Monitor or Account Grants
**Symptom:** `SQL access control error: Insufficient privileges to operate on account` when running `01_cost_controls.sql`, `05_grants_and_contracts.sql`, or `07_snowflake_intelligence.sql`.

**Why:** Snowflake restricts `CREATE RESOURCE MONITOR`, `GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER`, `GRANT APPLY ROW ACCESS POLICY ON ACCOUNT`, and `CREATE SNOWFLAKE INTELLIGENCE` to `ACCOUNTADMIN`.

**What to do:**
- Switch your Snowsight worksheet role (top-right / `USE ROLE ACCOUNTADMIN;`) to `ACCOUNTADMIN` for scripts `01`, `02`, `05`, and `07`.
- If you do **not** have `ACCOUNTADMIN` in a shared corporate/POC account, ask your Snowflake Org/Account Admin to run `01`, `05` (Section 1), and `07` once—or grant you `ACCOUNTADMIN` on the dedicated `WORKPLACE_DEV` trial/sandbox account.

---

## 3. Standard Edition vs. Enterprise Edition (Impacts WS5 in M2)
**Symptom:** When WS5 (Mayank) tries to create `ROW ACCESS POLICY`, `MASKING POLICY`, or `TAG` in M2, Snowflake fails with `Unsupported feature 'ROW_ACCESS_POLICY'` or `Enterprise Edition required`.

**What to do:**
1. Run `00_preflight_checks.sql` and check your account edition in **Snowsight -> Admin -> Billing & Terms**.
2. If the account is **Standard Edition**:
   - Either upgrade/create the POC trial account as **Enterprise Edition** (recommended—30-day Snowflake trial accounts allow choosing Enterprise at signup).
   - Or coordinate with WS5 + WS2 to enforce row/column filtering via **Secure Views** (`CREATE SECURE VIEW`) instead of Row Access / Masking Policies.

---

## 4. Cortex Features or Models Unavailable in Your Region
**Symptom:** `00_preflight_checks.sql` shows no Cortex roles, or WS4/WS2 get `Cortex is not available in your region` / `Model not available`.

**What to do:**
1. Check `CURRENT_REGION()` from `00_preflight_checks.sql`.
2. As `ACCOUNTADMIN`, enable cross-region inference (if allowed by your organization's data residency rules):
   ```sql
   USE ROLE ACCOUNTADMIN;
   ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';
   -- Or restrict to your geography, e.g. 'AWS_US', 'AWS_EU', 'AWS_APJ'
   ```
3. If your account still lacks `SNOWFLAKE.CORTEX_USER`, verify you are on a paid/trial Snowflake account (not a restricted reader account) and check `SHOW DATABASE ROLES IN DATABASE SNOWFLAKE;` for `CORTEX_AGENT_USER` / `CORTEX_ANALYST_USER` if your account uses granular Cortex roles.

---

## 5. `CREATE SNOWFLAKE INTELLIGENCE` Syntax or UI Not Enabled
**Symptom:** `07_snowflake_intelligence.sql` fails on `CREATE SNOWFLAKE INTELLIGENCE IF NOT EXISTS SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` or `SHOW SNOWFLAKE INTELLIGENCES`.

**Why:** Snowflake Intelligence availability and SQL DDL syntax vary slightly across Snowflake account releases/clouds.

**What to do:**
1. Keep the `SNOWFLAKE_INTELLIGENCE.AGENTS` database/schema created by lines 12–34 of `07_snowflake_intelligence.sql` (that works on all Snowflake versions).
2. In Snowsight, navigate to **AI & ML -> Snowflake Intelligence** (or **Agents**) as `ACCOUNTADMIN` and enable Snowflake Intelligence in the UI if prompted.
3. Verify `ROLE_PERSONA_BASE` and `ROLE_WS4_AGENTS` have `USAGE` on `SNOWFLAKE_INTELLIGENCE`, `SNOWFLAKE_INTELLIGENCE.AGENTS`, and `WH_WORKPLACE_APP_XS`.

---

## 6. Identity Mismatch (`CURRENT_USER()` vs Email Address)
**Symptom:** In M2/M4, a user logs in and WS5's Row Access Policy returns 0 rows even though they are listed in `USER_REGION` or `LEGAL_ASSIGNMENT`.

**Why:** Snowflake's `CURRENT_USER()` returns the `NAME` identifier (usually UPPERCASE, e.g., `GUNA` or `JDOE`), whereas SSO/emails look like `guna@company.com`.

**What to do:**
1. Have every user run `SELECT CURRENT_USER(), UPPER(TRIM(CURRENT_USER()));`.
2. Populate `ws1_platform/sql/04b_user_role_assignments.sql` using the exact `NAME` column from `SHOW USERS;`.
3. Ensure WS5 uses `UPPER(TRIM(CURRENT_USER()))` in all entitlement table inserts and policy comparisons.

---

## 7. Future Grants Error on `FUTURE SEMANTIC VIEWS` or `FUTURE AGENTS`
**Symptom:** `05_grants_and_contracts.sql` throws a syntax/unsupported object error on `FUTURE SEMANTIC VIEWS` or `FUTURE AGENTS`.

**Why:** Account is on an older Snowflake bundle/release where Semantic Views or Cortex Agents are not yet enabled.

**What to do:**
1. Check `CURRENT_VERSION()` in `00_preflight_checks.sql`.
2. Temporarily comment out the specific `FUTURE SEMANTIC VIEWS` / `FUTURE AGENTS` lines in `05_grants_and_contracts.sql` so all other grants (`TABLES`, `VIEWS`, `CORTEX SEARCH SERVICES`, `FUNCTIONS`, `PROCEDURES`) apply immediately.
3. Once Semantic Views / Agents are enabled on the account, re-run those lines (or grant directly on the created object).
