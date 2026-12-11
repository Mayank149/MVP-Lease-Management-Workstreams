# WS2 Semantic Contract, Canonical IDs & Metric Definitions (Ishita)

All WS2 objects live in `WORKPLACE_DEV.REFERENCE` and `WORKPLACE_DEV.SEMANTIC` under `ROLE_WS2_SEMANTICS`.

---

## 1. Canonical Location Hierarchy & Crosswalk Rules

| Canonical Building ID | Building Name | Display Name / Street Address | Region | Timezone | Canonical Floor ID | Floor Name | Reconciled WS3 Source Codes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `BLDG-MEL-A` | `Tower A` | `121 Collins Street (Tower A)` / `121 Collins Street` | `APAC` | `Australia/Melbourne` | `FLR-MEL-A-07` | `Level 7` | `FL-07`, `F-07`, `MEL-A-07`, `PROP-0091`, `LEASE-5001` |
| `BLDG-MEL-A` | `Tower A` | `121 Collins Street (Tower A)` / `121 Collins Street` | `APAC` | `Australia/Melbourne` | `FLR-MEL-A-08` | `Level 8` | `FLOOR-8`, `MEL-A-08`, `PROP-0092`, `LEASE-5002` |
| `BLDG-MEL-C` | `Building C` | `Building C (450 Bourke St)` / `450 Bourke Street` | `APAC` | `Australia/Melbourne` | `FLR-MEL-C-03` | `Floor 3` | `C-L3`, `BLDG-C-L3`, `PROP-0093`, `LEASE-5003` |
| `BLDG-MEL-D` | `Tower D` | `Tower D (800 Collins St)` / `800 Collins Street` | `APAC` | `Australia/Melbourne` | `FLR-MEL-D-02` | `Level 2` | `TWR-D-02`, `PROP-0104`, `LEASE-5004` |

### Extensibility Rule (M4: Adding a New Building)
No building names, floor IDs, or percentages are hardcoded in `SEMANTIC` views or `SV_*` definitions. To onboard a new synthetic building:
1. Insert into `REFERENCE.BUILDINGS`, `REFERENCE.FLOORS`, `REFERENCE.SPACE_MASTER`, and `REFERENCE.FLOOR_CROSSWALK` (and `REFERENCE.LEASE_METADATA` if leased).
2. All `V_*` base views and `SV_UTILISATION` / `SV_LEASING` / `SV_WORKPLACE` immediately query the new building without SQL edits.

---

## 2. Approved Business Metric Contracts (`v1.0.0`)

| Metric | Semantic View | Formula | Grain | Denominator & Closure Rule | Timezone Rule |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `UTILISATION_PCT` | `SV_UTILISATION`, `SV_WORKPLACE` | `ROUND(100.0 * SUM(OCCUPIED_DESK_HOURS) / NULLIF(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 0), 2)` | `(EVENT_HOUR_UTC, FLOOR_ID)` | `REFERENCE.SPACE_MASTER.BOOKABLE_DESKS` per active hour (excludes `CLOSURES` and `OUT_OF_SERVICE` desks; `0` if `IS_FLOOR_CLOSED = TRUE`) | Stored in UTC (`EVENT_HOUR_UTC`); local dates exposed via `BUILDINGS.TIMEZONE_IANA` |
| `TOTAL_OCCUPIED_DESK_HOURS` | `SV_UTILISATION`, `SV_WORKPLACE` | `ROUND(SUM(OCCUPIED_DESK_HOURS), 4)` | `(EVENT_HOUR_UTC, FLOOR_ID)` | Summed desk-level occupancy ratios across valid WS3 events | UTC + local calendar attributes |
| `TOTAL_AVAILABLE_DESK_HOURS` | `SV_UTILISATION`, `SV_WORKPLACE` | `ROUND(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 4)` | `(EVENT_HOUR_UTC, FLOOR_ID)` | `BOOKABLE_DESKS` per active hour on open floors | UTC + local calendar attributes |
| `TOTAL_MONTHLY_RENT` | `SV_LEASING`, `SV_WORKPLACE` | `ROUND(SUM(MONTHLY_RENT), 2)` | `LEASE_NUMBER` | Contractual monthly rent (not reduced for desk closures) | Calendar `DATE` (`RECORD_UPDATED_ON`, `COMMENCEMENT_DATE`, `EXPIRY_DATE`) |
| `TOTAL_ANNUAL_RENT` | `SV_LEASING`, `SV_WORKPLACE` | `ROUND(SUM(ANNUAL_RENT), 2)` | `LEASE_NUMBER` | `MONTHLY_RENT * 12` | Calendar `DATE` |

All metric contracts and `>= 2` verified test questions per metric are stored in `WORKPLACE_DEV.REFERENCE.METRIC_DEFINITIONS` and `WORKPLACE_DEV.REFERENCE.VERIFIED_TEST_QUESTIONS`.

---

## 3. Cross-Workstream Integration Handoffs

- **WS3 (Pawani) -> WS2 -> WS3:**
  - WS2 reads WS3 `CURATED.*` objects and audits unmapped codes via `REFERENCE.V_UNMAPPED_SOURCE_IDENTIFIERS`.
  - WS3 can call `REFERENCE.SP_SYNC_SPACE_MASTER_FROM_CURATED()` to refresh `REFERENCE.SPACE_MASTER` and uncomment `CURATED.V_OCCUPANCY_HOURLY_CANONICAL` in `ws3_data_freshness/sql/08_reference_integration_hooks.sql`.
- **WS2 -> WS4 (Surya):**
  - After deploying `04`–`06`, run `ws4_agents_search/sql/05_attach_ws2_semantic_views.sql` (or `deploy_ws4.ps1 -Phase ws2_upgrade`) to attach `UtilisationAnalyst`, `LeasingAnalyst`, and `WorkplaceAnalyst` to `WORKPLACE_DEV.AI.WORKPLACE_CONTEXT_AGENT`.
- **WS2 <-> WS5 (Mayank):**
  - WS5 attaches Row Access & Masking Policies to `CURATED.*` (`LEASE_NUMBER`, floor/building keys) and/or `REFERENCE.BUILDINGS` (`REGION`) & `REFERENCE.LEASE_METADATA` (`LEASE_NUMBER`). All `SEMANTIC.V_*` and `SEMANTIC.SV_*` views propagate caller policies automatically.
