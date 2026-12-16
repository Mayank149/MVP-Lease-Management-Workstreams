# Technical Change Log — WS2 (Semantics & Reference) & UI Citations

**Owner:** Ishita (`ROLE_WS2_SEMANTICS`)<br>
**Repository:** `MVP-Lease-Management-Workstreams`<br>
**Database / Schemas:** `WORKPLACE_DEV.REFERENCE`, `WORKPLACE_DEV.SEMANTIC`, `WORKPLACE_DEV.AI` (UI bridge)

---

## 1. Dynamic Crosswalk Mapping & Steward Approval Workflow
- **Problem:** `02_seed_reference_and_resolved_views.sql` originally relied on 18 manually hardcoded `LOCATION_CROSSWALK` rows, which did not scale to new buildings or unmapped source codes.
- **Implementation:**
  - Added `REFERENCE.LOCATION_MAPPING_RULES`, `REFERENCE.LOCATION_CROSSWALK_STAGING`, and `REFERENCE.V_CROSSWALK_APPROVAL_QUEUE` in `ws2_semantics/sql/01_reference_tables.sql`.
  - Built `SP_DISCOVER_AND_PROPOSE_CROSSWALKS(AUTO_APPROVE_THRESHOLD)` to dynamically discover source codes from WS3 `CURATED.V_SOURCE_LOCATION_IDENTIFIERS` and `CURATED.DT_OCCUPANCY_EVENTS`, resolve buildings and floor numbers via POSIX-compliant regex rules, auto-approve high-confidence matches (`>= 90`), and queue low-confidence/unknown codes as `PENDING`.
  - Built `SP_REVIEW_CROSSWALK_CANDIDATE(...)` for steward `APPROVE`/`REJECT` decisions with user/timestamp audit fields.
  - Added `REFERENCE.CALENDAR_MONTHS` (36 months, `2025-01` to `2027-12`) and `REFERENCE.V_NAME_LOOKUP`.
- **Snowflake Fixes Resolved:**
  - Fixed `CREATE PROCEDURE` syntax (`COMMENT = '...'` placed before `EXECUTE AS CALLER`).
  - Converted PCRE regexes (`(?:...)`, `\s`, `\b`) to Snowflake POSIX ERE (`(...)`, `[[:space:]]`, `(^|[^A-Z0-9])...([^A-Z0-9]|$)`).

---

## 2. Full OSI YAML Conversion & Parity Validation
- **Implementation:**
  - Converted all three Semantic Views into Open Semantic Interchange (OSI `version: "0.1.1"`) YAML files:
    - `ws2_semantics/yaml/sv_utilisation_osi.yaml`
    - `ws2_semantics/yaml/sv_leasing_osi.yaml`
    - `ws2_semantics/yaml/sv_workplace_osi.yaml`
  - Added `ws2_semantics/sql/06_osi_yaml_pilot_utilisation.sql` and `07_osi_yaml_leasing_and_workplace.sql` to export SQL views via `SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW(...)`, deploy `*_OSI_PILOT` views via `SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML(...)`, and validate parity against the SQL Semantic Views.
  - Authored `ws2_semantics/docs/SQL_SEMANTIC_VIEW_VS_OSI_YAML.md` documenting how SQL Semantic Views vs. OSI YAML handle model changes and the 5-step change-management process.
- **Snowflake Fix & Live Verification:**
  - Resolved `invalid identifier` on OSI `DERIVED_METRIC`s by referencing model-level metrics unqualified inside `SEMANTIC_VIEW(...)`.
  - All 4 live Snowflake `EXCEPT` parity checks passed with `0` diff rows (`OSI_PILOT_OCCUPANCY_PARITY`, `OSI_PILOT_CAPACITY_PARITY`, `OSI_PARITY_SV_LEASING`, `OSI_PARITY_SV_WORKPLACE`).

---

## 3. Manual SQL Parity, Edge-Case Regression Suite & Worked Math
- **Manual SQL Comparison (`ws2_semantics/sql/08_manual_sql_vs_semantic_views.sql`):**
  - Documented the worked utilisation calculation (`38.20%` and `44.50%` over 20 working days).
  - Verified hand-written SQL directly against `CURATED` + `REFERENCE` matches `SV_UTILISATION`, `SV_LEASING`, and `SV_WORKPLACE` (`0` diff rows via `EXCEPT`), plus 10 verified queries (`VQ-01`–`VQ-10`).
- **Expanded Edge-Case Tests (`ws2_semantics/sql/90_test_and_verify_ws2.sql`):**
  - Added automated `PASS`/`FAIL` assertions for inactive crosswalks (`TEST_6`), extra spaces/lowercase normalization (`TEST_7`), duplicate source keys (`TEST_8A`/`8B`), multiple leases on one floor (`TEST_9`), zero available desk-hours division-by-zero safety (`TEST_10`), floors with zero occupancy (`TEST_11`), rent fan-out prevention (`TEST_12`), steward approval/rejection (`TEST_13A`/`13B`), and known expected values (`TEST_14A`/`14B`).

---

## 4. Clean `[1]` Hover Citations in Local Web UI
- **Implementation (`ws4_agents_search/scripts/local_trial_agent.py`, `web_trial_agent.py`):**
  - Added sequential `citations` (`[1]`, `[2]`, ...) grounded directly in tool outputs (`LeaseClauseSearch`, `RunGovernedSQL`, `DataFreshnessCheck`) with `title`, `description`, `source_object`, and `source_truth`.
  - Rendered interactive `[1]` pills and a **Citations (hover to inspect)** strip in the Web UI with hover/focus popovers showing the exact source truth without cluttering answers.
  - Verified clean Python compilation (`python -m py_compile` -> `PY_COMPILE_OK`).
