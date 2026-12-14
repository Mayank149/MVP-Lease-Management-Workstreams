# Snowflake Issues & Exact Action Guide (WS2 · Semantics and Reference)

This guide lists Snowflake prerequisites, syntax rules, or trial/edition constraints relevant to WS2—and exact actions to resolve each one.

---

## 1. `CREATE SEMANTIC VIEW` Syntax or Release Availability
**Symptom:** Running `03_semantic_view_utilisation.sql` (`CREATE OR REPLACE SEMANTIC VIEW ...`) fails with a syntax error or `Unsupported feature 'SEMANTIC VIEW'`.

**Why:**
- Native `SEMANTIC VIEW` DDL requires a Snowflake release where Semantic Views are enabled (WS1 already verified `FUTURE SEMANTIC VIEWS` grants in `05_grants_and_contracts.sql`).
- In `CREATE SEMANTIC VIEW`, every logical table in `TABLES (...)` must declare a `PRIMARY KEY (...)`, and `RELATIONSHIPS` must reference a `PRIMARY KEY` column with matching data types.
- In `SEMANTIC_VIEW(...)` queries, `WHERE` filters reference the exposed dimension column aliases (not aggregate expressions), and `METRICS` must use valid aggregations (`SUM`, `AVG`, `COUNT`).

**What to do:**
1. Verify Semantic Views work in your account by running `03_semantic_view_utilisation.sql` first.
2. If your account release does **not** support `CREATE SEMANTIC VIEW` yet, `02_seed_reference_and_resolved_views.sql` already creates canonical relational views in `WORKPLACE_DEV.REFERENCE` (`V_OCCUPANCY_HOURLY_RESOLVED`, `V_LEASES_CURRENT_RESOLVED`, `V_WORKPLACE_FLOOR_SUMMARY`), which WS4 can expose via a Cortex Analyst YAML semantic model on a stage until native `SEMANTIC VIEW` is enabled.

---

## 2. Never Use `CREATE OR REPLACE SCHEMA` in `REFERENCE` or `SEMANTIC`
**Symptom:** WS3 loses DML grants on `REFERENCE`, or WS4/WS5/Personas lose `SELECT`/`REFERENCES` on `SEMANTIC` views.

**Why:** WS1's `05_grants_and_contracts.sql` set `FUTURE` grants on `WORKPLACE_DEV.REFERENCE` and `WORKPLACE_DEV.SEMANTIC`. Recreating a schema wipes those future grants.

**What to do:**
- Only run `CREATE TABLE / VIEW / SEMANTIC VIEW` inside the pre-existing `WORKPLACE_DEV.REFERENCE` and `WORKPLACE_DEV.SEMANTIC` schemas.
- Never add `COPY GRANTS` on schema objects in a way that blocks WS1 future grants.

---

## 3. Unmapped New Building / Floor Codes from Future Datasets
**Symptom:** A future WS3 load adds a new building or floor, and resolved views show `FLOOR_ID IS NULL` or `'UNMAPPED'`.

**What to do:**
1. Query `SELECT * FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES;` — any unmapped `(SOURCE_SYSTEM, SOURCE_CODE)` appears immediately.
2. Add the new canonical row to `REFERENCE.BUILDINGS`, `REFERENCE.FLOORS`, `REFERENCE.SPACE_MASTER`, and `REFERENCE.LOCATION_CROSSWALK` (using `ROLE_WS2_SEMANTICS` for schema changes or `ROLE_WS3_DATA` for approved DML loads).

---

## 4. `SV_WORKPLACE` Cross-Domain Grain Warning (Avoiding Fan-Out Double Counting)
**Symptom:** Joining hourly occupancy (`N` hours per floor) directly to `DT_LEASES_CURRENT` (`1` row per floor) and summing `monthly_rent` would multiply monthly rent by `N` hours!

**How WS2 prevents this:**
- `REFERENCE.V_WORKPLACE_FLOOR_SUMMARY` aggregates occupancy (`DT_OCCUPANCY_DAILY`) to the **canonical floor grain (`FLOOR_ID`)** BEFORE joining `REFERENCE.SPACE_MASTER` and `CURATED.DT_LEASES_CURRENT`, so `monthly_rent`, `bookable_desks`, and `occupied_desk_hours` all sit cleanly at 1:1 floor grain with **zero rent fan-out**.
