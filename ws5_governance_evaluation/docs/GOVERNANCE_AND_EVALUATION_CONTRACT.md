# WS5 Governance & Evaluation Contract

## 1. Cross-Workstream Integration Interfaces

| Interface | Upstream / Downstream | Object / Contract | Notes |
| :--- | :--- | :--- | :--- |
| **WS1 -> WS5** | Platform & Access | `WORKPLACE_DEV.GOVERNANCE` owned by `ROLE_WS5_GOVERNANCE`; `APPLY ROW ACCESS POLICY / MASKING POLICY / TAG ON ACCOUNT`; `ROLE_PERSONA_*` hierarchy | WS5 never recreates `WORKPLACE_DEV`, schemas, warehouses, or roles. |
| **WS2 -> WS5** | Semantics & Reference | `REFERENCE.BUILDINGS(REGION)`, `REFERENCE.FLOOR_CROSSWALK`, `REFERENCE.LEASE_METADATA(LEASE_NUMBER, LANDLORD)`, `REFERENCE.METRIC_DEFINITIONS`, `REFERENCE.VERIFIED_TEST_QUESTIONS` | Policies on `REFERENCE` and `CURATED` propagate automatically through `SEMANTIC.V_*` and `SEMANTIC.SV_*`. |
| **WS3 -> WS5** | Data & Freshness | `RAW.DESK_LOGON(PERSON_REF)`, `CURATED.DT_OCCUPANCY_*`, `CURATED.DT_LEASES_CURRENT`, `CURATED.LEASE_*_HISTORY`, `CURATED.DT_LEASE_CHUNKS`, `CURATED.V_DATA_FRESHNESS_SUMMARY` | `PERSON_REF` is masked in `RAW` and omitted from `CURATED`; `DT_LEASE_CHUNKS` is RAP-protected on `LEASE_NUMBER`. |
| **WS4 -> WS5** | Agents & Search | `AI.V_WS5_EVALUATION_EVIDENCE`, `AI.SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`), `GOVERNANCE.SP_RECORD_ANSWER_LOG(...)` | WS5 syncs traces/feedback into `ANSWER_LOG` & `FEEDBACK_LOG`; WS4 can also push directly via `SP_RECORD_ANSWER_LOG`. |

---

## 2. Role-Permission Matrix Summary

| Role | `RAW.*` | Occupancy Scope | Lease / Rent Scope | Lease Chunks (Search) | Rent Masking | Landlord Masking |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `ROLE_PERSONA_LEADERSHIP_APAC` | Blocked | `USER_REGION` | `USER_REGION` | `USER_REGION` | Unmasked | Masked |
| `ROLE_PERSONA_LEGAL` | Blocked | **Denied (`0 rows`)** | `USER_REGION` | `USER_REGION` (amounts redacted) | **Masked (`NULL`)** | Unmasked |
| `ROLE_PERSONA_FINANCE` | Blocked | `USER_REGION` | `USER_REGION` | Blocked | Unmasked | Unmasked |
| `ROLE_PERSONA_BASE` | Blocked | Denied (`0 rows`) | Denied (`0 rows`) | Denied (`0 rows`) | Masked | Masked |
| `ROLE_WS1..ROLE_WS5` | WS3 Full / WS5 Audit | Full | Full | Full | Unmasked | Unmasked |

---

## 3. Pending Deployment Dependencies (Not Yet Connected to Snowflake)

Because Snowflake is not yet connected from this workspace, the following steps are pending live execution:
1. Run WS1 (`sql/00`–`07`), WS3 (`00`–`08`), WS2 (`00`–`07`), and WS4 (`00`–`07`) in order before running WS5 `02_classification_tags_and_masking.sql` and `03_row_access_policies.sql` (since `ALTER TABLE` attaches policies to WS2/WS3 objects).
2. Confirm Snowflake account is **Enterprise Edition** (required for Row Access Policies, Masking Policies, and Object Tags).
3. Bind actual Snowflake `CURRENT_USER()` logins via:
   ```sql
   CALL WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT('<ACTUAL_CURRENT_USER>', 'LEADERSHIP_APAC', 'APAC', NULL);
   CALL WORKPLACE_DEV.GOVERNANCE.SP_REGISTER_DEMO_USER_ENTITLEMENT('<ACTUAL_LEGAL_USER>', 'LEGAL_ASSIGNED', 'APAC', 'LEASE-5001');
   ```
4. Execute `ws5_governance_evaluation/sql/90_test_and_verify_ws5.sql` (structural SQL verification) **and** `ws5_governance_evaluation/scripts/run_persona_security_eval.ps1` (live multi-session persona & adversarial security tests).

---

## 4. Architecture Decisions & Known Limitations

### 4.1 `IS_ROLE_IN_SESSION()` and Secondary Role Hygiene
- All WS5 Row Access Policies (`RAP_REGION_ACCESS`, `RAP_OCCUPANCY_FLOOR_REGION`, `RAP_LEASE_ACCESS`) and Masking Policies (`MP_MASK_*`) use `IS_ROLE_IN_SESSION()` instead of `CURRENT_ROLE()` so role hierarchies and multi-role Cortex Agent sessions evaluate consistently while denying access by default.
- `RAP_LEASE_ACCESS` limits all three personas to the regions in `USER_REGION`. `LEGAL_ASSIGNMENT` no longer drives access. In `RAP_LEASE_CLAUSE_ACCESS`, Finance is denied first, and in `RAP_OCCUPANCY_FLOOR_REGION`, Legal is denied first, so the restriction wins if multiple persona roles are active in a session.
- **Strict Rule:** Demo persona users must **never** be granted builder/admin roles (`ROLE_WS1`–`ROLE_WS5`, `SYSADMIN`, `ACCOUNTADMIN`), and test sessions must execute `USE SECONDARY ROLES NONE;` before switching to persona roles.

### 4.2 Cortex Search Security Design (`SEARCH_PREVIEW` vs. Native Governance Inheritance)
- WS4's `SP_SEARCH_LEASE_CLAUSES` wraps `SNOWFLAKE.CORTEX.SEARCH_PREVIEW` in `EXECUTE AS CALLER` with pre-filtering and post-filtering against `CURATED.DT_LEASE_CHUNKS` (which is protected by `RAP_LEASE_CLAUSE_ACCESS` and `MP_MASK_CLAUSE_TEXT`).
- Snowflake's native **Cortex Search data-governance inheritance** (Public Preview) enforces base-table Row Access and Masking policies for supported SQL retrieval functions, **but does not apply to `SEARCH_PREVIEW` or REST/Python APIs**.
- **MVP Decision:** Retain the `EXECUTE AS CALLER` pre/post-filter wrapper as the mandatory enforcement boundary for `SEARCH_PREVIEW`, validate it adversarially via `run_persona_security_eval.ps1`, and evaluate migrating to native Cortex Search governance inheritance post-MVP if all retrieval paths move to supported SQL functions.

### 4.3 Structural SQL Runner vs. Live Persona Test Harness
- `GOVERNANCE.SP_RUN_EVALUATION_SUITE` executes under the caller's session (`EXECUTION_MODE = 'STRUCTURAL_SQL'`) to validate data contracts, metric definitions, and policy presence—it does **not** prove persona isolation.
- True persona isolation, masking, Cortex Search restriction, and prompt-injection resistance must be proven using `ws5_governance_evaluation/scripts/run_persona_security_eval.ps1` across separate persona sessions (`EXECUTION_MODE = 'LIVE_PERSONA_SESSION'`).
