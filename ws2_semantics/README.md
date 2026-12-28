# WS2 · Ishita · Semantics and Reference

Implements the canonical location and capacity reference layer in `WORKPLACE_DEV.REFERENCE` and governed Snowflake Semantic Views (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) in `WORKPLACE_DEV.SEMANTIC`, strictly following WS1's platform contract and consuming WS3's `WORKPLACE_DEV.CURATED` outputs.

---

## Live Snowflake Architecture (`WORKPLACE_DEV`)

Executed under `ROLE_WS2_SEMANTICS` using `WH_WORKPLACE_APP_XS`:

### 1. Canonical Reference Layer (`WORKPLACE_DEV.REFERENCE`)
- **Dimension & Master Tables (`01_reference_tables.sql`, `02_seed_reference_and_resolved_views.sql`):**
  - `REFERENCE.BUILDINGS` — Canonical buildings (`BLD-TWR-A` *Tower A*, `BLD-BLDG-C` *Building C*, `BLD-TWR-D` *Tower D*, region `APAC`).
  - `REFERENCE.FLOORS` — Canonical floors (`FLR-TWR-A-07` *Level 7*, `FLR-TWR-A-08` *Level 8*, `FLR-BLDG-C-03` *Floor 3*, `FLR-TWR-D-02` *Level 2*).
  - `REFERENCE.SPACE_MASTER` — Current desk capacity (`TOTAL_DESKS`, `BOOKABLE_DESKS`, `CLOSURES`) synced dynamically from WS3 `CURATED.DT_SPACE_CAPACITY` (`IS_CURRENT_RECORD = TRUE`).
  - `REFERENCE.LOCATION_MAPPING_RULES`, `REFERENCE.LOCATION_CROSSWALK_STAGING`, `REFERENCE.LOCATION_MAPPING_VALIDATION_HISTORY`, `REFERENCE.V_CROSSWALK_APPROVAL_QUEUE` — Data-driven 4-checkpoint confidence scoring (`0.20*S + 0.35*M + 0.25*X + 0.20*V`, `ws2_mapping_v1`) with mandatory hard-failure gates and steward approval queue (`SP_DISCOVER_AND_PROPOSE_CROSSWALKS`, `SP_REVIEW_CROSSWALK_CANDIDATE`).
  - `REFERENCE.LOCATION_CROSSWALK` & `REFERENCE.V_LOCATION_CROSSWALK_LINEAGE` — Active approved source-to-canonical mappings with typed confidence/provenance columns consumed by resolved views, WS5 Row Access Policies, and the WS4 SQL Lineage UI.
- **Guardrail & Resolved Views:**
  - `REFERENCE.V_UNMAPPED_SOURCE_CODES` — Detects any new unmapped codes in `CURATED.V_SOURCE_LOCATION_IDENTIFIERS` (verified `0` unmapped rows).
  - `REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED` & `V_OCCUPANCY_DAILY_RESOLVED` — Hourly/daily UTC occupancy enriched with `BUILDING_ID`, `FLOOR_ID`, `PLANNED_CLOSURES`, and `EFFECTIVE_AVAILABLE_DESK_HOURS`.
  - `REFERENCE.V_LEASES_CURRENT_RESOLVED`, `V_LEASE_RENT_HISTORY_RESOLVED`, `V_LEASE_STAGE_HISTORY_RESOLVED`, `V_LEASE_DOCUMENTS_RESOLVED` — Canonicalized lease state, SCD2 history, and parsed PDF metadata.
  - `REFERENCE.V_WORKPLACE_FLOOR_SUMMARY` — Pre-aggregated 1:1 canonical floor summary combining occupancy, `SPACE_MASTER` capacity, and latest lease rent (prevents rent fan-out when joining hourly occupancy with leases).

### 2. Governed Semantic Views (`WORKPLACE_DEV.SEMANTIC`)
- `SEMANTIC.SV_UTILISATION` (**M1 Priority · `03_semantic_view_utilisation.sql`**): Connects `BUILDINGS`, `FLOORS`, `SPACE_MASTER`, and `V_OCCUPANCY_HOURLY_RESOLVED`. Exposes `utilisation_pct`, `total_occupied_desk_hours`, `total_available_desk_hours`, `total_valid_events`, and `total_bookable_desks` with Cortex Analyst synonyms.
- `SEMANTIC.SV_LEASING` (**M3 · `04_semantic_view_leasing.sql`**): Connects `BUILDINGS`, `FLOORS`, `V_LEASES_CURRENT_RESOLVED`, `V_LEASE_RENT_HISTORY_RESOLVED`, and `V_LEASE_STAGE_HISTORY_RESOLVED`. Exposes `lease_count`, `total_monthly_rent`, `total_annual_rent`, and `avg_monthly_rent`.
- `SEMANTIC.SV_WORKPLACE` (**M3 Cross-Domain · `05_semantic_view_workplace.sql`**): Connects `BUILDINGS`, `FLOORS`, and `V_WORKPLACE_FLOOR_SUMMARY`. Exposes `utilisation_pct`, `capacity_utilisation_pct`, `total_bookable_desks`, `total_monthly_rent`, `total_annual_rent`, and `rent_per_bookable_desk`.

---

## Execution Order (Under `ROLE_WS2_SEMANTICS` & `WH_WORKPLACE_APP_XS`)

| Order | Script | Purpose |
| :---: | :--- | :--- |
| 1 | [`sql/01_reference_tables.sql`](sql/01_reference_tables.sql) | Creates `BUILDINGS`, `FLOORS`, `SPACE_MASTER`, `LOCATION_CROSSWALK`, and `V_UNMAPPED_SOURCE_CODES` |
| 2 | [`sql/02_seed_reference_and_resolved_views.sql`](sql/02_seed_reference_and_resolved_views.sql) | Seeds canonical dimensions & crosswalk, populates `SPACE_MASTER` from WS3, and creates 7 resolved views |
| 3 | [`sql/03_semantic_view_utilisation.sql`](sql/03_semantic_view_utilisation.sql) | Creates `SEMANTIC.SV_UTILISATION` (M1) |
| 4 | [`sql/04_semantic_view_leasing.sql`](sql/04_semantic_view_leasing.sql) | Creates `SEMANTIC.SV_LEASING` (M3) |
| 5 | [`sql/05_semantic_view_workplace.sql`](sql/05_semantic_view_workplace.sql) | Creates `SEMANTIC.SV_WORKPLACE` (M3 cross-domain, zero rent fan-out) |
| 6 | [`sql/06_osi_yaml_pilot_utilisation.sql`](sql/06_osi_yaml_pilot_utilisation.sql) | OSI YAML pilot (`yaml/sv_utilisation_osi.yaml`) -> `SV_UTILISATION_OSI_PILOT` + parity validation vs `SV_UTILISATION` |
| 7 | [`sql/07_osi_yaml_leasing_and_workplace.sql`](sql/07_osi_yaml_leasing_and_workplace.sql) | OSI YAML conversion (`yaml/sv_leasing_osi.yaml`, `yaml/sv_workplace_osi.yaml`) -> `SV_LEASING_OSI_PILOT` & `SV_WORKPLACE_OSI_PILOT` + parity checks |
| 8 | [`sql/08_manual_sql_vs_semantic_views.sql`](sql/08_manual_sql_vs_semantic_views.sql) | Worked `38.2%` / `44.5%` math, hand-written SQL vs Semantic View `EXCEPT` comparisons, and 10 verified queries + `V_NAME_LOOKUP` |
| 90 | [`sql/90_test_and_verify_ws2.sql`](sql/90_test_and_verify_ws2.sql) | Crosswalk integrity, duplicate/inactive/spaces/unmapped/multi-lease/zero-denom/no-occ/rent fan-out/known-value tests |

---

## What Each SQL File Does (Simple Guide)

- **`01_reference_tables.sql`:** Creates the master lookup tables (`BUILDINGS`, `FLOORS`, `SPACE_MASTER`, `LOCATION_CROSSWALK`) and a view (`V_UNMAPPED_SOURCE_CODES`) that flags any unknown building/floor codes coming from WS3.
- **`02_seed_reference_and_resolved_views.sql`:** Fills in the canonical buildings, floors, and all 18 source-code mappings, syncs desk capacity from WS3, and creates clean resolved views (including `V_WORKPLACE_FLOOR_SUMMARY` to prevent rent double-counting).
- **`03_semantic_view_utilisation.sql`:** Creates `SV_UTILISATION` so AI and BI tools know the exact approved formula for floor utilisation percentage and bookable desk hours.
- **`04_semantic_view_leasing.sql`:** Creates `SV_LEASING` so AI and BI tools can query current leases, monthly/annual rent, and rent/stage history consistently.
- **`05_semantic_view_workplace.sql`:** Creates `SV_WORKPLACE`, combining occupancy utilisation and lease rent at the floor level without fan-out errors.
- **`90_test_and_verify_ws2.sql`:** Runs verification queries confirming zero unmapped location codes and validating all three Semantic Views.

---

## Live Verification Summary (`90_test_and_verify_ws2.sql`)
- `V_UNMAPPED_SOURCE_CODES` = `0` (`3` buildings, `4` floors, `4` `SPACE_MASTER` rows).
- Verified `SV_WORKPLACE` output on sample dataset:
  - **Building C:** `20` bookable desks · `AUD 9,800.00` monthly rent · `AUD 490.00` / desk
  - **Tower A:** `76` bookable desks · `AUD 33,400.00` monthly rent · `AUD 439.47` / desk
  - **Tower D:** `18` bookable desks · `AUD 7,500.00` monthly rent · `AUD 416.67` / desk

---

## Documentation
- [`docs/CANONICAL_MODEL_AND_CROSSWALK.md`](docs/CANONICAL_MODEL_AND_CROSSWALK.md) — Canonical IDs and source-to-canonical mappings
- [`docs/METRIC_DEFINITIONS.md`](docs/METRIC_DEFINITIONS.md) — Formal formulas, denominators, closures, synonyms, and test questions
- [`docs/SQL_SEMANTIC_VIEW_VS_OSI_YAML.md`](docs/SQL_SEMANTIC_VIEW_VS_OSI_YAML.md) — How SQL Semantic Views and OSI YAML work, how to make changes with examples, and the agreed change process
- [`docs/SNOWFLAKE_ISSUES_AND_FIXES.md`](docs/SNOWFLAKE_ISSUES_AND_FIXES.md) — Semantic View syntax, schema-grant, and grain notes
