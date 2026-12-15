# SQL Semantic Views vs. OSI YAML — How Changes Work (WS2 Guide)

This guide explains the difference between Snowflake's **native SQL Semantic View DDL** (`CREATE OR REPLACE SEMANTIC VIEW ...`) and **Open Semantic Interchange (OSI) YAML** (`SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML`), and how to safely make changes in both.

---

## 1. Side-by-Side Comparison

| Aspect | Native SQL Semantic View (`03`–`05`) | OSI YAML (`yaml/*.yaml` + `06`–`07`) |
| :--- | :--- | :--- |
| **Format** | Snowflake SQL DDL (`TABLES`, `RELATIONSHIPS`, `FACTS`, `DIMENSIONS`, `METRICS`) | Vendor-neutral YAML (`version: "0.1.1"`, `datasets`, `relationships`, `metrics`) |
| **Where Metrics Live** | Scoped under a table (`occupancy.utilisation_pct`) | Scoped at the **model level** (`DERIVED_METRIC` -> queried unqualified as `utilisation_pct`) |
| **Deployment Command** | `CREATE OR REPLACE SEMANTIC VIEW ...` | `CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML('WORKPLACE_DEV.SEMANTIC', $$ ... $$)` |
| **Export / Round-Trip** | `DESCRIBE SEMANTIC VIEW ...` or `SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW(...)` | Git-diffable `.yaml` files (`ws2_semantics/yaml/*.yaml`) |
| **Governance & RBAC** | Inherits WS5 Row Access & Masking Policies from base tables/views | Identical — Snowflake compiles OSI YAML into a native Semantic View object |

---

## 2. How Changes Work in Both Formats (With Examples)

### Example A: Adding or Updating a Metric Formula
Suppose you want to add `occupancy_rate_per_event` or adjust `utilisation_pct` rounding.

- **In Normal SQL Semantic View (`03_semantic_view_utilisation.sql`):**
  1. Edit the `METRICS (...)` block:
     ```sql
     METRICS (
         occupancy.utilisation_pct AS ROUND(100.0 * SUM(occupancy.occupied_desk_hours) / NULLIF(SUM(occupancy.available_desk_hours), 0), 2)
             WITH SYNONYMS = ('utilization percentage', 'occupancy rate')
             COMMENT = '100 * SUM(occupied_desk_hours) / SUM(effective_available_desk_hours)'
     )
     ```
  2. Re-run `03_semantic_view_utilisation.sql` (`CREATE OR REPLACE SEMANTIC VIEW`).
  3. **Important:** Re-grant `SELECT, REFERENCES` if your schema lacks `FUTURE SEMANTIC VIEWS` grants (already handled by WS1 `05_grants_and_contracts.sql`).

- **In OSI YAML (`yaml/sv_utilisation_osi.yaml` + `06_osi_yaml_pilot_utilisation.sql`):**
  1. Edit the model-level `metrics:` list in YAML:
     ```yaml
     metrics:
       - name: utilisation_pct
         expression:
           dialects:
             - dialect: ANSI_SQL
               expression: ROUND(100.0 * SUM(occupancy.occupied_desk_hours) / NULLIF(SUM(occupancy.available_desk_hours), 0), 2)
         description: "100 * SUM(occupied_desk_hours) / SUM(effective_available_desk_hours)"
     ```
  2. Re-run `CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML('WORKPLACE_DEV.SEMANTIC', $$ ... $$)`.
  3. Notice how `metrics:` in OSI YAML sits at the **model root** (outside `datasets:`), so any metric can cleanly reference columns across related datasets (e.g., `SUM(workplace.monthly_rent) / NULLIF(SUM(workplace.bookable_desks), 0)`).

---

### Example B: Adding a New Table / Relationship (e.g., `CALENDAR_MONTHS`)
- **In Normal SQL Semantic View:**
  1. Add the table to `TABLES (...)` with `PRIMARY KEY (...)`.
  2. Add the foreign-key join to `RELATIONSHIPS (...)`:
     ```sql
     occ_to_months AS occupancy (event_month_start) REFERENCES calendar_months (month_start_date)
     ```
  3. Expose dimensions in `DIMENSIONS (...)`.

- **In OSI YAML:**
  1. Add a new entry under `datasets:` with `source:`, `primary_key:`, and `fields:`.
  2. Add the equi-join under `relationships:` using `from:`, `to:`, `from_columns:`, `to_columns:`:
     ```yaml
     relationships:
       - name: occ_to_floors
         from: occupancy
         to: floors
         from_columns:
           - floor_id
         to_columns:
           - floor_id
     ```

---

### Example C: Adding a New Building or Source Code (Zero Semantic View Changes!)
Because `SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE` read from `REFERENCE.BUILDINGS`, `FLOORS`, `SPACE_MASTER`, and `LOCATION_CROSSWALK`:
1. WS3 ingests the new building/floor data into `CURATED`.
2. WS2 runs `CALL WORKPLACE_DEV.REFERENCE.SP_DISCOVER_AND_PROPOSE_CROSSWALKS(90);`.
3. If confidence is `< 90`, a steward approves via `SP_REVIEW_CROSSWALK_CANDIDATE(...)`.
4. **No changes** to SQL Semantic Views or OSI YAML files are needed!

---

## 3. Agreed Change Process (Checklist Step 10)
1. **Propose & Approve Definition:** Update `docs/METRIC_DEFINITIONS.md` first (formula, grain, denominator, closures, owner sign-off).
2. **Update Model:** Update the SQL Semantic View (`03`–`05`) and matching OSI YAML (`yaml/*.yaml` + `06`–`07`).
3. **Validate Parity:** Run `06_osi_yaml_pilot_utilisation.sql`, `07_osi_yaml_leasing_and_workplace.sql`, and `08_manual_sql_vs_semantic_views.sql` (`EXCEPT` = `0` diff rows).
4. **Run Regression Suite:** Run `90_test_and_verify_ws2.sql` (all `TEST_1`–`TEST_14B` must return `PASS`).
5. **Re-attach WS4 & Re-run WS5:** If any metric/view name changed, re-run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` and WS5 `90_test_and_verify_ws5.sql`.
