# WS2 · Ishita · Semantics and Reference

Implements the **Semantics and Reference** workstream of the Snowflake Context Layer MVP inside `WORKPLACE_DEV.REFERENCE` and `WORKPLACE_DEV.SEMANTIC`, following [`docs/HANDOFF_CONTRACT.md`](../docs/HANDOFF_CONTRACT.md) without modifying WS1, WS3, or WS4 scripts.

---

## Architecture Overview

1. **Canonical Reference Model & Crosswalks (`01_reference_canonical_tables.sql`, `02_reference_seed_and_crosswalk_rules.sql`)**:
   - `REFERENCE.BUILDINGS`, `REFERENCE.FLOORS`, `REFERENCE.SPACE_MASTER` (explicitly tracks `TOTAL_DESKS`, `BOOKABLE_DESKS`, `CLOSURES`, `IS_FLOOR_CLOSED`, and `TIMEZONE_IANA`).
   - `REFERENCE.FLOOR_CROSSWALK` & `REFERENCE.NAME_CROSSWALK` (reconciles all disparate WS3 identifiers such as `FL-07`, `F-07`, `MEL-A-07`, `PROP-0091`, `FLOOR-8`, `BLDG-C-L3`, `C-L3`, `121 Collins Street`, `Tower A`, `Level Eight`).
   - `REFERENCE.LEASE_METADATA` (canonical lease-to-floor & landlord reference).
   - `REFERENCE.METRIC_DEFINITIONS` & `REFERENCE.VERIFIED_TEST_QUESTIONS` (approved business formulas, versions, and `>= 2` verified test questions per metric).
   - `REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS` & `REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED` (QA audit & WS3 pipeline sync hook).
2. **Governed Canonical Base Views (`03_semantic_base_views.sql`)**:
   - `SEMANTIC.V_UTILISATION_HOURLY` (strictly deduplicated `(EVENT_HOUR_UTC, FLOOR_ID)` grain with explicit closure & denominator logic + UTC & local building time).
   - `SEMANTIC.V_LEASES_CANONICAL`, `V_LEASE_RENT_HISTORY_CANONICAL`, `V_LEASE_STAGE_HISTORY_CANONICAL`, and `V_WORKPLACE_FLOOR_MONTHLY`.
   - All views read directly from `CURATED.*` so WS5 Row Access and Masking Policies automatically enforce against the querying caller's identity and role.
3. **Three Modular Semantic Views (`04`–`06`)**:
   - `SEMANTIC.SV_UTILISATION` (M1 · First working answer)
   - `SEMANTIC.SV_LEASING` (M3 · Leasing & SCD2 rent/stage history)
   - `SEMANTIC.SV_WORKPLACE` (M3 · Unified cross-domain workplace & leasing star schema)
4. **Integration & Verification (`07_*`, `90_*`)**:
   - Grants `SP_SYNC_SPACE_MASTER_FROM_CURATED` to `ROLE_WS3_DATA`, reinforces `SELECT, REFERENCES` on `SV_*` for WS4/WS5/Personas, and runs end-to-end `SEMANTIC_VIEW()` + extensibility checks.

---

## Execution Order

| Order | Script | Purpose | Required Role |
| :---: | :--- | :--- | :--- |
| 0 | [`sql/00_ws2_prereq_checks_and_grants.sql`](sql/00_ws2_prereq_checks_and_grants.sql) | Preflight checks & optional admin grants guide | `ROLE_WS2_SEMANTICS` |
| 1 | [`sql/01_reference_canonical_tables.sql`](sql/01_reference_canonical_tables.sql) | Creates canonical `REFERENCE` tables & metric registry | `ROLE_WS2_SEMANTICS` |
| 2 | [`sql/02_reference_seed_and_crosswalk_rules.sql`](sql/02_reference_seed_and_crosswalk_rules.sql) | Seeds canonical IDs, crosswalks, metric contracts & sync proc | `ROLE_WS2_SEMANTICS` |
| 3 | [`sql/03_semantic_base_views.sql`](sql/03_semantic_base_views.sql) | Creates governed canonical base views in `SEMANTIC` | `ROLE_WS2_SEMANTICS` |
| 4 | [`sql/04_semantic_view_utilisation.sql`](sql/04_semantic_view_utilisation.sql) | Creates `WORKPLACE_DEV.SEMANTIC.SV_UTILISATION` (M1) | `ROLE_WS2_SEMANTICS` |
| 5 | [`sql/05_semantic_view_leasing.sql`](sql/05_semantic_view_leasing.sql) | Creates `WORKPLACE_DEV.SEMANTIC.SV_LEASING` (M3) | `ROLE_WS2_SEMANTICS` |
| 6 | [`sql/06_semantic_view_workplace.sql`](sql/06_semantic_view_workplace.sql) | Creates `WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE` (M3) | `ROLE_WS2_SEMANTICS` |
| 7 | [`sql/07_ws3_ws4_ws5_integration_hooks.sql`](sql/07_ws3_ws4_ws5_integration_hooks.sql) | Cross-workstream grants & handoff readiness view | `ROLE_WS2_SEMANTICS` |
| 90 | [`sql/90_test_and_verify_ws2.sql`](sql/90_test_and_verify_ws2.sql) | Automated verification, completion gate & extensibility tests | `ROLE_WS2_SEMANTICS` |

---

## Documentation & Helpers

- [`docs/SEMANTIC_CONTRACT_AND_METRICS.md`](docs/SEMANTIC_CONTRACT_AND_METRICS.md) — Canonical IDs, crosswalk rules, metric formulas, and WS3/WS4/WS5 handoffs
- [`docs/SNOWFLAKE_ISSUES_AND_FIXES.md`](docs/SNOWFLAKE_ISSUES_AND_FIXES.md) — Exact Snowflake troubleshooting & action guide for WS2
- [`scripts/deploy_ws2.ps1`](scripts/deploy_ws2.ps1) & [`scripts/verify_ws2.ps1`](scripts/verify_ws2.ps1) — Dry-run & CLI runners

---

## How WS2 Connects to WS1, WS3, WS4, and WS5

| Connected Workstream | How WS2 Connects | Activation / Verification |
| :--- | :--- | :--- |
| **WS1 (Platform)** | Runs inside WS1's `WORKPLACE_DEV.REFERENCE` & `SEMANTIC` under `ROLE_WS2_SEMANTICS` + `WH_WORKPLACE_APP_XS`; exposes `SV_UTILISATION` & `SV_LEASING` for optional MCP (`sql/optional_m3/09_mcp_server_setup.sql`). | `00_ws2_prereq_checks_and_grants.sql` & `07_ws3_ws4_ws5_integration_hooks.sql` |
| **WS3 (Data)** | Reads `CURATED.DT_*`, `LEASE_*_HISTORY`, `V_SOURCE_LOCATION_IDENTIFIERS`; exports `FLOOR_CROSSWALK`, `BUILDINGS`, `FLOORS`, `SPACE_MASTER`, and `SP_SYNC_SPACE_MASTER_FROM_CURATED()` to WS3. | Run WS3 `00`–`08` before WS2 `03`–`06`; optionally uncomment `V_OCCUPANCY_HOURLY_CANONICAL` in `ws3_data_freshness/sql/08_reference_integration_hooks.sql` |
| **WS4 (Agents)** | Exposes `SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE` (`SELECT, REFERENCES` granted to `ROLE_WS4_AGENTS`). | Run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` (or `deploy_ws2.ps1 -AttachWs4`) |
| **WS5 (Governance)** | Provides `REFERENCE.BUILDINGS(REGION)`, `FLOOR_CROSSWALK`, `LEASE_METADATA(LEASE_NUMBER, LANDLORD)`, `METRIC_DEFINITIONS`, `VERIFIED_TEST_QUESTIONS`, and `SEMANTIC.V_*` views so WS5 Row Access & Masking policies propagate automatically. | Run WS5 `02_classification_tags_and_masking.sql` & `03_row_access_policies.sql` after WS2 |

### Quick Local Validation (PowerShell)
```powershell
.\ws2_semantics_reference\scripts\deploy_ws2.ps1 -DryRun -AttachWs4
.\ws2_semantics_reference\scripts\verify_ws2.ps1 -DryRun
```
