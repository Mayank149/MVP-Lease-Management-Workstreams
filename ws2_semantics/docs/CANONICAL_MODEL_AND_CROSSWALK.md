# WS2 Canonical Model & Crosswalk Design

Defines canonical identifiers, name-resolution rules, and source-to-canonical mappings in `WORKPLACE_DEV.REFERENCE` to reconcile all unreconciled identifiers observed in `WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS`.

---

## 1. Canonical Location Hierarchy

### 1.1 `REFERENCE.BUILDINGS`
| `BUILDING_ID` | `BUILDING_NAME` | `BUILDING_CODE` | `REGION` | `COUNTRY` | `TIMEZONE` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `BLD-TWR-A` | `Tower A` | `TWR-A` | `APAC` | `AU` | `UTC` |
| `BLD-BLDG-C` | `Building C` | `BLDG-C` | `APAC` | `AU` | `UTC` |
| `BLD-TWR-D` | `Tower D` | `TWR-D` | `APAC` | `AU` | `UTC` |

### 1.2 `REFERENCE.FLOORS`
| `FLOOR_ID` | `BUILDING_ID` | `FLOOR_NAME` | `FLOOR_NUMBER` | `IS_ACTIVE` |
| :--- | :--- | :--- | :---: | :---: |
| `FLR-TWR-A-07` | `BLD-TWR-A` | `Level 7` | 7 | `TRUE` |
| `FLR-TWR-A-08` | `BLD-TWR-A` | `Level 8` | 8 | `TRUE` |
| `FLR-BLDG-C-03` | `BLD-BLDG-C` | `Floor 3` | 3 | `TRUE` |
| `FLR-TWR-D-02` | `BLD-TWR-D` | `Level 2` | 2 | `TRUE` |

### 1.3 `REFERENCE.SPACE_MASTER` (Effective Current Capacity per Canonical Floor)
| `FLOOR_ID` | `SPACE_RECORD_ID` | `TOTAL_DESKS` | `BOOKABLE_DESKS` | `CLOSURES` | `EFFECTIVE_DATE` |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `FLR-TWR-A-07` | `SPACE-7781` | 50 | 44 | 0 | `2026-12-01` |
| `FLR-TWR-A-08` | `SPACE-7782` | 36 | 32 | 0 | `2026-01-01` |
| `FLR-BLDG-C-03` | `BLDC-003-L03` | 24 | 20 | 0 | `2026-01-01` |
| `FLR-TWR-D-02` | `SPACE-9000` | `NULL` | 18 | 0 | `2026-04-01` |

*(Note: `CLOSURES` tracks planned floor-level closed desk-days/desks = `0` in initial sample; `D-302` desk-level `OUT_OF_SERVICE` is already excluded from `CURATED.DT_OCCUPANCY_EVENTS` valid events and `BOOKABLE_INVENTORY_DESKS`.)*

---

## 2. Source-to-Canonical Crosswalk (`REFERENCE.LOCATION_CROSSWALK`)

Reconciles every distinct `SOURCE_SYSTEM` + `SOURCE_CODE` observed in `CURATED.V_SOURCE_LOCATION_IDENTIFIERS`:

| `SOURCE_SYSTEM` | `SOURCE_CODE` | Canonical `FLOOR_ID` | Canonical `BUILDING_ID` | Resolution Rule |
| :--- | :--- | :--- | :--- | :--- |
| `DESK_INVENTORY` | `F-07` | `FLR-TWR-A-07` | `BLD-TWR-A` | `Tower A` + `Level 7` / `L7` |
| `DESK_INVENTORY` | `FLOOR-8` | `FLR-TWR-A-08` | `BLD-TWR-A` | `Tower A` + `Level 8` / `Level Eight` |
| `DESK_INVENTORY` | `C-L3` | `FLR-BLDG-C-03` | `BLD-BLDG-C` | `Building C` + `Floor 3` |
| `SENSOR_READING` | `FL-07` | `FLR-TWR-A-07` | `BLD-TWR-A` | Sensor floor ref for Tower A L7 |
| `SENSOR_READING` | `FLOOR-8` | `FLR-TWR-A-08` | `BLD-TWR-A` | Sensor floor ref for Tower A L8 |
| `SENSOR_READING` | `BLDG-C-L3` | `FLR-BLDG-C-03` | `BLD-BLDG-C` | Sensor floor ref for Building C F3 |
| `SPACE_MASTER` | `MEL-A-07` | `FLR-TWR-A-07` | `BLD-TWR-A` | Space code for `SPACE-7781` |
| `SPACE_MASTER` | `MEL-A-08` | `FLR-TWR-A-08` | `BLD-TWR-A` | Space code for `SPACE-7782` |
| `SPACE_MASTER` | `BLDG-C-L3` | `FLR-BLDG-C-03` | `BLD-BLDG-C` | Space code for `BLDC-003-L03` |
| `SPACE_MASTER` | `TWR-D-02` | `FLR-TWR-D-02` | `BLD-TWR-D` | Space code for `SPACE-9000` |
| `LEASE_RECORDS` | `PROP-0091` | `FLR-TWR-A-07` | `BLD-TWR-A` | Property `Tower A - Level 7` (`LEASE-5001`) |
| `LEASE_RECORDS` | `PROP-0092` | `FLR-TWR-A-08` | `BLD-TWR-A` | Property `Tower A Level Eight` (`LEASE-5002`) |
| `LEASE_RECORDS` | `PROP-0093` | `FLR-BLDG-C-03` | `BLD-BLDG-C` | Property `Building C / Floor 3` (`LEASE-5003`) |
| `LEASE_RECORDS` | `PROP-0104` | `FLR-TWR-D-02` | `BLD-TWR-D` | Property `Tower D L2` (`LEASE-5004`) |
| `LEASE_PDF_PARSED` | `LEASE-5001` | `FLR-TWR-A-07` | `BLD-TWR-A` | Premises `Tower A, Level 7` |
| `LEASE_PDF_PARSED` | `LEASE-5002` | `FLR-TWR-A-08` | `BLD-TWR-A` | Premises `Tower A, Level 8` |
| `LEASE_PDF_PARSED` | `LEASE-5003` | `FLR-BLDG-C-03` | `BLD-BLDG-C` | Premises `Building C, Floor 3` |
| `LEASE_PDF_PARSED` | `LEASE-5004` | `FLR-TWR-D-02` | `BLD-TWR-D` | Premises `Tower D, Level 2` |

---

## 3. Name-Resolution & Extensibility Rules

1. **Label Normalization:** All label variants (`L7` -> `Level 7`, `Level Eight` -> `Level 8`, `L2` -> `Level 2`) resolve to a single canonical `FLOOR_ID` and `FLOOR_NAME`.
2. **Unmapped Guardrail:** `REFERENCE.V_UNMAPPED_SOURCE_CODES` automatically compares `CURATED.V_SOURCE_LOCATION_IDENTIFIERS` against `REFERENCE.LOCATION_CROSSWALK` so any newly added building/floor in future datasets is surfaced immediately.
3. **WS3 Load Contract:** Per Integration Plan Section 3.2, WS2 owns the `REFERENCE` schema/DDL and rules, while `ROLE_WS3_DATA` holds DML grants (`INSERT/UPDATE/DELETE`) on `REFERENCE` tables to load approved updates as part of the data pipeline.
