# WS3 Source Data Inventory

This inventory documents the synthetic raw source files provided in `sample_data/WS3_synthetic_raw_sample (1).zip` (extracted to `sample_data/extracted/`) and how each file maps into `WORKPLACE_DEV.RAW` and `WORKPLACE_DEV.CURATED`.

---

## 1. Structured CSV Sources (`WORKPLACE_DEV.RAW`)

| File | Target RAW Table | Row Count (Sample) | Primary / Natural Key | Intentional Data Quality & Format Quirks | Privacy / Handling Rule |
| :--- | :--- | :---: | :--- | :--- | :--- |
| `sensor_reading.csv` | `RAW.SENSOR_READING` | 12 | `event_ref` | • Exact duplicate row `SEN-9006` (appears twice)<br>• 4 timestamp formats: `...Z`, `...+00:00`, `YYYY-MM-DD HH:MI:SS`, `DD/MM/YYYY HH:MI:SS` (`SEN-9008`)<br>• Mixed boolean tokens: `true`, `false`, `1`, `0`, `Y`, `N`, `occupied`, and empty/NULL (`SEN-9011`)<br>• Missing `floor_code` on `SEN-9007` (`D-104`)<br>• Unreconciled floor codes (`FL-07`, `FLOOR-8`, `BLDG-C-L3`) | Retain all rows as-is in `RAW`. Deduplicate, standardize timestamps/booleans, enrich `floor_ref` via `desk_code`, and flag invalid rows in `CURATED`. |
| `desk_logon.csv` | `RAW.DESK_LOGON` | 10 | `access_event_id` | • Contains synthetic `person_ref` (`EMP-1007`, etc.)<br>• Duplicate business event with different ID (`ACC-005` & `ACC-010` share `D-202`, `LOGIN`, `2026-12-10T09:01:10Z`, `badge-reader-04`)<br>• Mixed timestamps: `YYYY-MM-DD HH:MI:SS` and `...Z` | **CRITICAL:** Retain `person_ref` in `RAW.DESK_LOGON` only. **Drop/exclude `person_ref` completely from all `CURATED` tables.** |
| `desk_inventory.csv` | `RAW.DESK_INVENTORY` | 8 | `desk_code` | • Inconsistent status casing (`ACTIVE` vs `active`, `IN_USE`, `OUT_OF_SERVICE`)<br>• Inconsistent floor labels (`Level 7` vs `L7`, `Level 8` vs `Level Eight`, `Floor 3`)<br>• Floor refs (`F-07`, `FLOOR-8`, `C-L3`) differ from `sensor_reading.csv` & `space_master.csv` | Normalize `desk_status` casing; preserve raw labels & `floor_ref` for WS2 canonical mapping. |
| `space_master.csv` | `RAW.SPACE_MASTER` | 5 | `(space_record_id, effective_date)` | • Effective-dated capacity update on `SPACE-7781` (`2026-01-01`: 48/42 -> `2026-12-01`: 50/44) with label change (`Level 7` -> `L7`)<br>• Mixed date formats (`2026-01-01` vs `2026/01/01`)<br>• Missing `total_desks` on `SPACE-9000` | Maintain SCD Type 2 history in `CURATED.SPACE_CAPACITY_HISTORY` via Stream + Task and latest/windowed view in `CURATED.DT_SPACE_CAPACITY`. |
| `lease_records.csv` | `RAW.LEASE_RECORDS` | 6 | `(lease_number, record_updated_on)` | • Historical update for `LEASE-5001` (`ACTIVE` @ 18,500 -> `RENEWAL DISCUSSION` @ 19,200)<br>• Case/numeric-format duplicate for `LEASE-5002` (`In Review` / `14200` vs `IN_REVIEW` / `14200.00` on `2026-03-01`)<br>• Lowercase `draft` and missing `commencement_date` on `LEASE-5004` | Deduplicate same-day casing variants; maintain SCD Type 2 rent & stage history via Streams + Tasks (`CURATED.LEASE_RENT_HISTORY`, `CURATED.LEASE_STAGE_HISTORY`). |
| `lease_document_manifest.csv` | `RAW.LEASE_DOCUMENT_MANIFEST` | 5 | `file_name` | • `document_version` mixes integers (`1`, `2`) and text (`draft`)<br>• `source_folder` (`/incoming/leases/`) is a logical source path | Join against `AI_PARSE_DOCUMENT` output in `CURATED.DT_LEASE_DOCUMENTS_STRUCTURED` and `CURATED.DT_LEASE_CHUNKS`. |

---

## 2. Unstructured PDF Sources (`@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS`)

| PDF File | Linked `lease_number` | Version | Extracted Key Terms | Notable Edge Cases |
| :--- | :--- | :---: | :--- | :--- |
| `lease_towerA_level7_v1.pdf` | `LEASE-5001` | `1` | Tower A, Level 7 · AUD 18,500/mo · 1 Jan 2026 – 31 Dec 2027 | Superseded version (v1) retained for document history. |
| `lease_towerA_level7_v2.pdf` | `LEASE-5001` | `2` | Tower A, Level 7 · AUD 19,200/mo · 1 Dec 2026 – 31 Dec 2028 | Latest version (v2) reflects renewal rent & dates. |
| `lease_towerA_level8_signed.pdf` | `LEASE-5002` | `1` | Tower A, Level 8 · AUD 14,200/mo · 1 Mar 2026 – 29 Feb 2028 | Matches `lease_records.csv` (`2028-02-29` leap-year date). |
| `buildingC_floor3_lease.pdf` | `LEASE-5003` | `1` | Building C, Floor 3 · AUD 9,800/mo · 1 Jul 2025 – 30 Jun 2027 | Building C naming differs from `Tower A` / `Tower D`. |
| `towerD_draft_lease.pdf` | `LEASE-5004` | `draft` | Tower D, Level 2 · AUD 7,500/mo · `Not specified` – 31 Dec 2027 | `Commencement date: Not specified` -> must parse cleanly as `NULL` date. |

---

## 3. Workstream Boundary Notes

- **WS2 Handoff:** Unreconciled floor identifiers (`FL-07`, `F-07`, `MEL-A-07`, `Level 7`, `L7`, `FLOOR-8`, `Level Eight`, `C-L3`, `BLDG-C-L3`) are intentionally preserved in `CURATED` as standardized source attributes. WS2 owns canonical ID design and crosswalk rules in `WORKPLACE_DEV.REFERENCE`.
- **WS5 Handoff:** `RAW.DESK_LOGON.PERSON_REF` is flagged as a sensitive synthetic identifier candidate in `RAW` (readable by `ROLE_WS5_GOVERNANCE` for classification/audit) and strictly omitted from `CURATED`.
