# WS2 Business Metric Definitions & Verified Queries

Defines the official business metrics, formulas, grain, denominator rules, synonyms, and verified SQL test queries for `WORKPLACE_DEV.SEMANTIC` (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`).

---

## 1. Metric Catalog

### 1.1 `SV_UTILISATION` (M1 Priority)
- **Grain:** Hourly floor occupancy (`EVENT_HOUR_UTC`, `FLOOR_ID`) joined to canonical `FLOORS`, `BUILDINGS`, and `SPACE_MASTER`.
- **Timezone:** `UTC` (`EVENT_HOUR_UTC`, `EVENT_DATE_UTC`).
- **Utilisation Percentage (`utilisation_pct`):**
  $$\text{Utilisation \%} = 100 \times \frac{\sum \text{occupied\_desk\_hours}}{\sum \max(\text{available\_desk\_hours} - \text{closures},\, 0)}$$
  - **Treatment of closures:** Planned floor-level `CLOSURES` from `REFERENCE.SPACE_MASTER` are subtracted from available capacity (desk-level `OUT_OF_SERVICE` desks like `D-302` are already excluded in `CURATED.DT_OCCUPANCY_EVENTS`).
  - **Denominator note:** `DT_OCCUPANCY_HOURLY.AVAILABLE_DESK_HOURS` reflects inventoried bookable desks observed on the floor (or `SPACE_MASTER.BOOKABLE_DESKS` when full floor capacity is evaluated in `SV_WORKPLACE`).
  - **Synonyms:** `utilization rate`, `desk utilization`, `space utilization`, `occupancy percentage`, `occupancy rate`.
- **Total Occupied Desk-Hours (`total_occupied_desk_hours`):** `SUM(occupied_desk_hours)`
- **Total Available Desk-Hours (`total_available_desk_hours`):** `SUM(available_desk_hours)`
- **Valid Occupancy Events (`total_valid_events`):** `SUM(valid_events)`

### 1.2 `SV_LEASING` (M3)
- **Grain:** Canonical lease (`LEASE_NUMBER`) linked to `FLOORS` and `BUILDINGS`.
- **Total Monthly Rent (`total_monthly_rent`):** `SUM(monthly_rent)` (in `CURRENCY_CODE`, e.g. `AUD`)
  - **Synonyms:** `monthly rent`, `rent per month`, `lease cost`
- **Total Annual Rent (`total_annual_rent`):** `SUM(annual_rent)` (`monthly_rent * 12`)
  - **Synonyms:** `annual rent`, `yearly rent`, `annualised rent`
- **Lease Count (`lease_count`):** `COUNT(lease_number)`
- **Average Monthly Rent (`avg_monthly_rent`):** `AVG(monthly_rent)`

### 1.3 `SV_WORKPLACE` (M3 Cross-Domain)
- **Grain:** Canonical floor (`FLOOR_ID`, `BUILDING_ID`) combining daily occupancy, space capacity (`SPACE_MASTER`), and latest lease rent (`DT_LEASES_CURRENT`).
- **Metrics:**
  - `utilisation_pct` (`100 * SUM(occupied_desk_hours) / NULLIF(SUM(available_desk_hours), 0)`)
  - `capacity_utilisation_pct` (`100 * SUM(occupied_desk_hours) / NULLIF(SUM(effective_capacity_desk_hours), 0)` where `effective_capacity_desk_hours = active_hours * GREATEST(bookable_desks - closures, 0)`)
  - `total_monthly_rent` (`SUM(monthly_rent)`)
  - `rent_per_bookable_desk` (`SUM(monthly_rent) / NULLIF(SUM(bookable_desks), 0)`)
  - `total_bookable_desks` (`SUM(bookable_desks)`)

---

## 2. Verified Test Questions (At Least 2 Per Semantic View)

### `SV_UTILISATION`
1. **Q1:** *"What is the overall utilisation percentage and occupied desk-hours by building and floor?"*
   - Uses `SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS buildings.building_name, floors.floor_name METRICS occupancy.utilisation_pct, occupancy.total_occupied_desk_hours, occupancy.total_available_desk_hours)`.
2. **Q2:** *"Which floors in Tower A had valid events on 2026-12-10 and what was their hourly utilisation?"*
   - Uses `SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_UTILISATION DIMENSIONS buildings.building_name, floors.floor_name, occupancy.event_hour_utc METRICS occupancy.utilisation_pct, occupancy.total_valid_events)` filtered by `building_name = 'Tower A'`.

### `SV_LEASING`
1. **Q1:** *"Show monthly and annual rent by building, floor, and lease stage."*
   - Uses `SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS buildings.building_name, floors.floor_name, leases.lease_number, leases.stage_name, leases.currency_code METRICS leases.total_monthly_rent, leases.total_annual_rent)`.
2. **Q2:** *"What is the total monthly rent and count of leases in Tower A?"*
   - Uses `SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_LEASING DIMENSIONS buildings.building_name METRICS leases.lease_count, leases.total_monthly_rent)` filtered by `building_name = 'Tower A'`.

### `SV_WORKPLACE`
1. **Q1:** *"Which floors were below 80% utilisation and what is their monthly rent and lease stage?"*
   - Uses `SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE DIMENSIONS buildings.building_name, floors.floor_name, workplace.lease_number, workplace.stage_name METRICS workplace.utilisation_pct, workplace.total_monthly_rent)`.
2. **Q2:** *"What is the bookable desk count and monthly rent per bookable desk by building?"*
   - Uses `SEMANTIC_VIEW(WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE DIMENSIONS buildings.building_name METRICS workplace.total_bookable_desks, workplace.total_monthly_rent, workplace.rent_per_bookable_desk)`.
