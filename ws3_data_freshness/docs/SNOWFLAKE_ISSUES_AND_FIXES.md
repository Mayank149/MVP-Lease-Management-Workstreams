# Snowflake Issues & Exact Action Guide (WS3 · Data and Freshness)

This guide lists every Snowflake prerequisite, privilege gap, edition constraint, or runtime issue relevant to WS3—and the exact actions to resolve each one **without modifying WS1 scripts**.

---

## 1. `AI_PARSE_DOCUMENT` Blocked on Trial Accounts & Missing `CORTEX_USER`
**Symptom A (Observed on 30-day Trial):**
`AI function _AI_PARSE_DOCUMENT is not available for trial accounts.`

**Symptom B (Privilege Error):**
`SQL access control error: Insufficient privileges to operate on database role 'CORTEX_USER'` or `Unknown function AI_PARSE_DOCUMENT / not authorized`.

**Why:**
- Snowflake disables `AI_PARSE_DOCUMENT` (`_AI_PARSE_DOCUMENT`) on 30-day free trial accounts without billing.
- Additionally, WS1's `sql/05_grants_and_contracts.sql` granted `SNOWFLAKE.CORTEX_USER` to WS1, WS2, WS4, WS5, and `ROLE_PERSONA_BASE`, **but omitted `ROLE_WS3_DATA`**.

**What to do:**
1. **For native `AI_PARSE_DOCUMENT`:** Upgrade the Snowflake trial account (attach billing or use a paid Snowflake account), ask `ACCOUNTADMIN` to run `ws3_data_freshness/sql/00_ws3_prereq_grants_by_admin.sql`, and enable cross-region inference if needed:
   ```sql
   USE ROLE ACCOUNTADMIN;
   GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER TO ROLE ROLE_WS3_DATA;
   ALTER ACCOUNT SET CORTEX_ENABLED_CROSS_REGION = 'ANY_REGION';
   ```
2. **Immediate trial check:** Test whether `SNOWFLAKE.CORTEX.PARSE_DOCUMENT(@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS, 'buildingC_floor3_lease.pdf', {'mode': 'LAYOUT'})` works on your trial region.
3. **Trial workaround (unblocks WS3/WS4/WS5 today):** Run [`ws3_data_freshness/sql/04b_lease_pdf_trial_fallback.sql`](../sql/04b_lease_pdf_trial_fallback.sql) instead of `04_lease_pdf_ai_parse.sql`. It verifies the 5 PDFs exist in `@STG_WS3_LEASE_DOCS` and loads their exact text tagged `AI_PARSE_MODE = 'LAYOUT_TRIAL_FALLBACK'` so downstream Dynamic Tables and WS4 Cortex Search work cleanly on trial accounts.

---

## 2. Missing `EXECUTE TASK ON ACCOUNT` on `ROLE_WS3_DATA` (Blocks `ALTER TASK ... RESUME`)
**Symptom:** Creating tasks in `RAW` succeeds, but `ALTER TASK ... RESUME` fails with:
`SQL access control error: Insufficient privileges to operate on account` or `User does not have privilege EXECUTE TASK`.

**Why:** Owning a schema allows `CREATE TASK`, but resuming/running tasks requires the account-level `EXECUTE TASK` privilege.

**What to do:**
Included in `00_ws3_prereq_grants_by_admin.sql` (run once as `ACCOUNTADMIN`):
```sql
USE ROLE ACCOUNTADMIN;
GRANT EXECUTE TASK ON ACCOUNT TO ROLE ROLE_WS3_DATA;
```

---

## 3. Data Metric Functions (DMFs): `FRESHNESS$V1` Type Rule, Privileges & Enterprise Edition
**Symptom:** Running `07_dmf_and_freshness_monitoring.sql` fails with one of:
- `Function 'FRESHNESS$V1' does not exist or not authorized` (even when `DATA_METRIC_USER` is granted!)
- `Insufficient privileges to operate on account` (`EXECUTE DATA METRIC FUNCTION`)
- `Unknown database role DATA_METRIC_USER` / `DATA_QUALITY_MONITORING_VIEWER`
- `Unsupported feature 'DATA_METRIC_FUNCTION'` or `Enterprise Edition required`

**Why & What to do:**
1. **`FRESHNESS$V1` on `TIMESTAMP_NTZ` columns:** Snowflake's built-in `SNOWFLAKE.CORE.FRESHNESS` only supports `DATE`, `TIMESTAMP_LTZ`, or `TIMESTAMP_TZ` (not `TIMESTAMP_NTZ`), or no-argument DML freshness `ON ()`. `07_dmf_and_freshness_monitoring.sql` handles this by using:
   - `SNOWFLAKE.CORE.FRESHNESS ON ()` on `RAW.SENSOR_READING` and `RAW.DESK_LOGON`,
   - `CURATED.DMF_FRESHNESS_NTZ_SECONDS` directly on `TIMESTAMP_NTZ` columns, and
   - `V_OCCUPANCY_EVENTS_TZ` / `V_OCCUPANCY_HOURLY_TZ` (`TIMESTAMP_TZ`) for built-in `SNOWFLAKE.CORE.FRESHNESS`.
2. **Privilege gap (Enterprise Edition):** Note `DATA_QUALITY_MONITORING_VIEWER` is an **`APPLICATION ROLE`**, not a `DATABASE ROLE`. Run `00_ws3_prereq_grants_by_admin.sql` as `ACCOUNTADMIN`:
   ```sql
   USE ROLE ACCOUNTADMIN;
   GRANT EXECUTE DATA METRIC FUNCTION ON ACCOUNT TO ROLE ROLE_WS3_DATA;
   GRANT DATABASE ROLE SNOWFLAKE.DATA_METRIC_USER TO ROLE ROLE_WS3_DATA;
   GRANT APPLICATION ROLE SNOWFLAKE.DATA_QUALITY_MONITORING_VIEWER TO ROLE ROLE_WS3_DATA;
   ```
3. **If your account is Standard Edition:**
   - System/scheduled DMFs (`ADD DATA METRIC FUNCTION` / `DATA_METRIC_SCHEDULE`) require **Snowflake Enterprise Edition**.
   - **Built-in fallback included:** `07_dmf_and_freshness_monitoring.sql` places `CURATED.V_DATA_FRESHNESS_SUMMARY` and `CURATED.V_DATA_QUALITY_AUDIT` **before** the `ADD DATA METRIC FUNCTION` statements, so real-time freshness and data-quality checks still work on Standard Edition! You can simply skip Section B/C of `07_dmf_and_freshness_monitoring.sql` on Standard Edition.

---

## 4. Uploading Local Sample Files (`CSV` + `PDF`) to Snowflake Internal Stages
**Symptom:** `PUT file://...` works in SnowSQL / Snowflake CLI (`snow`), **not** in a Snowsight SQL Worksheet (`Unsupported command 'PUT'` in Snowsight SQL worksheets).

**What to do:**
Choose either option:
- **Option A (Snowsight UI — Zero CLI install):**
  1. Run `01_raw_stages_and_file_formats.sql` in a Snowsight Worksheet.
  2. In Snowsight left menu, go to **Data -> Databases -> WORKPLACE_DEV -> RAW -> Stages**:
     - Open `STG_WS3_CSV_FILES` -> click **+ Files** -> upload all 6 `.csv` files from `sample_data/extracted/`.
     - Open `STG_WS3_LEASE_DOCS` -> click **+ Files** -> upload all 5 `.pdf` files from `sample_data/extracted/`.
  3. Run `ALTER STAGE WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS REFRESH;` (already included at the top of `04_lease_pdf_ai_parse.sql`).
- **Option B (CLI):** Install Snowflake CLI (`winget install Snowflake.SnowflakeCLI` or `pip install snowflake-cli`), configure connection, and run `.\ws3_data_freshness\scripts\deploy_ws3.ps1 -Connection "<name>" -IncludeDataUpload`.

---

## 5. `REFERENCE` Schema Ownership (WS2 Integration Boundary)
**Symptom:** WS3 needs to load `REFERENCE.BUILDINGS`, `REFERENCE.FLOORS`, and `REFERENCE.SPACE_MASTER` once WS2 defines them, OR `08_reference_integration_hooks.sql` notices `REFERENCE` tables don't exist yet because WS2 hasn't run.

**What to do:**
- WS3's `01`–`07` and `90` scripts run **100% independently** of WS2 without creating unapproved canonical IDs in `REFERENCE`.
- Once Ishita (WS2) creates `WORKPLACE_DEV.REFERENCE.BUILDINGS`, `FLOORS`, and `SPACE_MASTER` (or crosswalk tables), use `08_reference_integration_hooks.sql` as the clean integration point.

---

## 6. Dynamic Table Initial Refresh Lag & Warehouse Auto-Suspend
**Symptom:** After inserting new `RAW` rows, `CURATED.DT_*` has not updated yet when queried 5 seconds later.

**Why:** Dynamic Tables refresh according to their `TARGET_LAG` (`1 minute` / `2 minutes` / `5 minutes`).

**What to do:**
- Wait for `TARGET_LAG`, or force an immediate synchronous refresh during testing/demo:
  ```sql
  ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_EVENTS REFRESH;
  ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY REFRESH;
  ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_OCCUPANCY_DAILY REFRESH;
  ```
- Cost control: When idle between demos, suspend Dynamic Tables (`ALTER DYNAMIC TABLE ... SUSPEND`) or leave `TARGET_LAG` at `5 minutes`+ and run `WH_WORKPLACE_ETL_XS` with `AUTO_SUSPEND = 60`.
