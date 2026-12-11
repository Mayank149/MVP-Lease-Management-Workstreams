# Snowflake Issues & Exact Action Guide (WS5)

This guide lists every Snowflake issue you may encounter when deploying **WS5 (Governance and Evaluation)** and exactly what to do for each.

---

## 1. `Unsupported feature 'ROW_ACCESS_POLICY'` or `'MASKING_POLICY'` or `'TAG'`
**Symptom:** Scripts `02_classification_tags_and_masking.sql` or `03_row_access_policies.sql` fail with `Enterprise Edition required` or `Unsupported feature`.

**Why:** Snowflake Row Access Policies, Dynamic Data Masking, and Object Tagging require **Enterprise Edition** (or higher).

**What to do:**
1. Check your edition in Snowsight (**Admin -> Billing & Terms**) or run `ws5_governance_evaluation/sql/00_ws5_prereq_checks_and_grants.sql`.
2. If you are on a 30-day trial or corporate account on **Standard Edition**:
   - **Recommended:** Provision or switch the POC account to **Enterprise Edition**.
   - **Fallback (Standard Edition):** Skip `02` (Masking/Tags) and `03` (Row Access Policies) and instead expose `CREATE SECURE VIEW` wrappers in `GOVERNANCE` / `SEMANTIC` filtering on `GOVERNANCE.USER_REGION` and `GOVERNANCE.LEGAL_ASSIGNMENT`.

---

## 2. `Insufficient privileges to operate on account` / `APPLY ROW ACCESS POLICY`
**Symptom:** `CREATE ROW ACCESS POLICY` or `ALTER TABLE ... ADD ROW ACCESS POLICY` fails with insufficient privileges.

**What to do:**
1. Ensure WS1 `sql/05_grants_and_contracts.sql` ran under `ACCOUNTADMIN` (lines 22–24 grant `APPLY ROW ACCESS POLICY`, `APPLY MASKING POLICY`, and `APPLY TAG ON ACCOUNT` to `ROLE_WS5_GOVERNANCE`).
2. Or uncomment and run Section 2 of `ws5_governance_evaluation/sql/00_ws5_prereq_checks_and_grants.sql` as `ACCOUNTADMIN`.

---

## 3. Upstream Object Does Not Exist (`DT_LEASES_CURRENT`, `BUILDINGS`, `V_WS5_EVALUATION_EVIDENCE`)
**Symptom:** `02` or `03` fails on `ALTER TABLE WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT ...` or `04` fails on `V_WS5_EVALUATION_EVIDENCE`.

**Why:** WS5 attaches policies to tables/dynamic tables owned by WS2 (`REFERENCE`) and WS3 (`RAW`, `CURATED`), and syncs traces from WS4 (`AI`).

**What to do:**
- Deploy in workstream order: **WS1 -> WS3 -> WS2 -> WS4 -> WS5**.
- Note: `01_entitlement_tables_and_matrix.sql` and `05_evaluation_suite_and_cases.sql` have zero upstream DDL dependencies and can be deployed immediately after WS1.

---

## 4. Persona Sees 0 Rows After Row Access Policy Attachment (`CURRENT_USER()` Mismatch)
**Symptom:** A signed-in user switches to `ROLE_PERSONA_LEADERSHIP_APAC` or `ROLE_PERSONA_LEGAL` and gets 0 rows.

**Why:** `USER_REGION` and `LEGAL_ASSIGNMENT` match `UPPER(TRIM(CURRENT_USER()))`—not email addresses.

**What to do:**
1. Have the user run `SELECT CURRENT_USER(), UPPER(TRIM(CURRENT_USER())), CURRENT_ROLE();`.
2. Register their exact normalized username:
   ```sql
   USE ROLE ROLE_WS5_GOVERNANCE;
   CALL WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT('<EXACT_CURRENT_USER>', 'LEADERSHIP_APAC', 'APAC', NULL);
   ```
3. Verify via `SELECT * FROM WORKPLACE_DEV.GOVERNANCE.V_MY_EFFECTIVE_ENTITLEMENTS;`.

---

## 5. `snow` / `snowsql` CLI Not Installed Locally
**Symptom:** Running `deploy_ws5.ps1` without `-DryRun` reports neither `snow` nor `snowsql` is in `PATH`.

**What to do:**
- **Fastest option:** Open **Snowsight -> Projects -> Worksheets**, switch to `ROLE_WS5_GOVERNANCE`, and run `ws5_governance_evaluation/sql/00_ws5_prereq_checks_and_grants.sql` through `06_evaluation_and_security_runner.sql` and `90_test_and_verify_ws5.sql` in order.
- **CLI option:** Install Snowflake CLI (`winget install Snowflake.SnowflakeCLI`), configure `workplace_dev` with `snow connection add`, and run `.\ws5_governance_evaluation\scripts\deploy_ws5.ps1 -Connection "workplace_dev"`.
