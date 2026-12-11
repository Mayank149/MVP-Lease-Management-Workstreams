# Snowflake Context Layer MVP

## 30-Second Executive Summary

This repository implements an end-to-end **Snowflake Context Layer MVP** for workplace utilisation and commercial lease intelligence inside a single shared Snowflake database (`WORKPLACE_DEV`). Five connected workstreams deliver the full stack—from cost-controlled platform provisioning (`WS1`) and real-time ingestion/document parsing (`WS3`), through canonical reference models and Cortex Analyst semantic views (`WS2`), to a caller-governed Cortex Agent with Cortex Search (`WS4`), all protected by Row Access Policies, Dynamic Data Masking, audit logging, and a 24-case evaluation suite (`WS5`).

**Key Capabilities Demonstrated:**
- Natural-language analytical queries backed by governed SQL (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`).
- Identity-aware access control across three personas (`Leadership APAC`, `Legal`, `Finance`) enforced identically on SQL and Cortex Search.
- Live data freshness exposure, multi-turn conversation threads, `query_id` traceability, and repeatable security/accuracy evaluation.

> **Key References:** [Integration Plan PDF](snowflake_context_layer_mvp_integration_plan.pdf) | [Handoff Contract](docs/HANDOFF_CONTRACT.md) | [Next Stage Plan](docs/NEXT_STAGE_PLAN.md)

---

## Workstream Ownership & Status

| Workstream | Owner | Scope | Schemas / Surfaces | Status | Module Root |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **WS1** | Guna | Platform and Access | `WORKPLACE_DEV`, Warehouses, Roles, `SNOWFLAKE_INTELLIGENCE` | Implemented | [sql/](sql/) & [scripts/](scripts/) |
| **WS2** | Ishita | Semantics and Reference | `REFERENCE.*`, `SEMANTIC.*` (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) | Implemented | [ws2_semantics_reference/](ws2_semantics_reference/README.md) |
| **WS3** | Pawani | Data and Freshness | `RAW.*`, `CURATED.*`, `AI_PARSE_DOCUMENT`, DMFs | Implemented | [ws3_data_freshness/](ws3_data_freshness/README.md) |
| **WS4** | Surya | Agents and Search | `AI.*`, Cortex Search, Custom Tools, Cortex Agent, Traces | Implemented | [ws4_agents_search/](ws4_agents_search/README.md) |
| **WS5** | Mayank Bansal | Governance and Evaluation | `GOVERNANCE.*`, RAPs, Masking, Tags, Audit Log, 24 Eval Cases | Implemented | [ws5_governance_evaluation/](ws5_governance_evaluation/README.md) |

---

## WS1: Platform and Access (Guna)

**30-Second Summary:** Provisions the shared `WORKPLACE_DEV` database, six modular schemas, two cost-capped X-Small warehouses (`WH_WORKPLACE_APP_XS`, `WH_WORKPLACE_ETL_XS` under `RM_WORKPLACE_POC` at 50 credits/month), workstream builder roles (`ROLE_WS1`–`ROLE_WS5`), consumer persona roles (`ROLE_PERSONA_BASE`, `LEADERSHIP_APAC`, `LEGAL`, `FINANCE`), future grants, and the `SNOWFLAKE_INTELLIGENCE` access surface.

- **Important Components:** `00_preflight_checks.sql`, `01_cost_controls.sql`, `02_warehouses.sql`, `03_database_and_schemas.sql`, `04_roles_and_hierarchy.sql`, `04b_user_role_assignments.sql`, `05_grants_and_contracts.sql`, `06_identity_verification.sql`, `07_snowflake_intelligence.sql`, `90_verify_ws1.sql`.
- **Optional M3 Modules:** `sql/optional_m3/08_oauth_ask_panel.sql`, `sql/optional_m3/09_mcp_server_setup.sql`.
- **Troubleshooting:** [docs/SNOWFLAKE_ISSUES_AND_FIXES.md](docs/SNOWFLAKE_ISSUES_AND_FIXES.md).

---

## WS2: Semantics and Reference (Ishita)

**30-Second Summary:** Reconciles inconsistent source building/floor/property codes into a canonical location model (`BUILDINGS`, `FLOORS`, `SPACE_MASTER`, `FLOOR_CROSSWALK`, `LEASE_METADATA`) and exposes three versioned (`v1.0.0`) Cortex Analyst Semantic Views (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`) backed by approved metric formulas (`METRIC_DEFINITIONS`) and verified SQL test questions (`VERIFIED_TEST_QUESTIONS`).

- **Important Components:** `REFERENCE` canonical tables and `SP_SYNC_SPACE_MASTER_FROM_CURATED`, governed base views (`SEMANTIC.V_*`), three Semantic Views (`SV_UTILISATION`, `SV_LEASING`, `SV_WORKPLACE`), and `V_WS2_HANDOFF_STATUS`.
- **Execution Order:** `00_ws2_prereq_checks_and_grants.sql` through `07_ws3_ws4_ws5_integration_hooks.sql`, then `90_test_and_verify_ws2.sql`.
- **Local Validation:**
  ```powershell
  .\ws2_semantics_reference\scripts\deploy_ws2.ps1 -DryRun
  .\ws2_semantics_reference\scripts\verify_ws2.ps1 -DryRun
  ```

---

## WS3: Data and Freshness (Pawani)

**30-Second Summary:** Ingests synthetic occupancy sensor/badge CSVs and lease PDFs into `WORKPLACE_DEV.RAW`, parses PDFs into clause chunks with `AI_PARSE_DOCUMENT`, transforms data via Dynamic Tables (`DT_OCCUPANCY_EVENTS`, `DT_OCCUPANCY_HOURLY`, `DT_LEASES_CURRENT`, `DT_LEASE_CHUNKS`), maintains SCD Type 2 rent/stage/capacity history via Streams and Tasks, and exposes live freshness and data quality via `V_DATA_FRESHNESS_SUMMARY` and DMFs.

- **Important Components:** `RAW` tables (including `DESK_LOGON.PERSON_REF`, excluded from `CURATED`), `CURATED` Dynamic Tables, SCD2 history tables, `V_DATA_FRESHNESS_SUMMARY`, `V_DATA_QUALITY_AUDIT`, `V_DMF_MONITORING_RESULTS`, and `08_reference_integration_hooks.sql`.
- **Execution Order:** `00_ws3_prereq_grants_by_admin.sql` through `08_reference_integration_hooks.sql`, then `90_test_and_verify_ws3.sql`.
- **Local Validation:**
  ```powershell
  .\ws3_data_freshness\scripts\deploy_ws3.ps1 -DryRun
  .\ws3_data_freshness\scripts\verify_ws3.ps1 -DryRun
  ```

---

## WS4: Agents and Search (Surya)

**30-Second Summary:** Builds the `WORKPLACE_CONTEXT_AGENT` in `WORKPLACE_DEV.AI` and registers it in `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT`. Combines Cortex Analyst tools (dynamically attached from WS2 Semantic Views), a caller-governed Cortex Search wrapper (`SP_SEARCH_LEASE_CLAUSES` over `LEASE_CHUNKS_SEARCH`), live freshness (`SP_GET_DATA_FRESHNESS`), capability refusal (`SP_LIST_SUPPORTED_CAPABILITIES`), and full thread/trace/feedback logging (`V_WS5_EVALUATION_EVIDENCE`).

- **Important Components:** `LEASE_CHUNKS_SEARCH`, `SP_SEARCH_LEASE_CLAUSES` (`EXECUTE AS CALLER`), `SP_GET_DATA_FRESHNESS`, `SP_LIST_SUPPORTED_CAPABILITIES`, `AGENT_THREADS`, `AGENT_INTERACTION_TRACES`, `AGENT_FEEDBACK`, `WORKPLACE_CONTEXT_AGENT`, and `V_WS5_EVALUATION_EVIDENCE`.
- **Execution Order:** `00_ws4_prereq_grants_by_admin.sql` through `07_ws5_governance_hooks.sql`, then `90_test_and_verify_ws4.sql`.
- **Local Validation:**
  ```powershell
  .\ws4_agents_search\scripts\deploy_ws4.ps1 -DryRun
  .\ws4_agents_search\scripts\verify_ws4.ps1 -DryRun
  ```

---

## WS5: Governance and Evaluation (Mayank Bansal)

**30-Second Summary:** Enforces cross-cutting security, auditability, and repeatable testing in `WORKPLACE_DEV.GOVERNANCE`. Maps normalized `UPPER(TRIM(CURRENT_USER()))` identities to regions (`USER_REGION`) and leases (`LEGAL_ASSIGNMENT`), applies Row Access Policies (`RAP_REGION_ACCESS`, `RAP_OCCUPANCY_FLOOR_REGION`, `RAP_LEASE_ACCESS`) and Masking Policies (`MP_MASK_RENT_*`, `MP_MASK_LANDLORD_NAME`, `MP_MASK_PERSON_REF`), records auditable runs in `ANSWER_LOG` and `FEEDBACK_LOG`, and runs a 24-case evaluation and security-bypass suite.

- **Important Components:** `ROLE_PERMISSION_MATRIX`, `USER_REGION`, `LEGAL_ASSIGNMENT`, `DATA_CLASSIFICATION`, classification tags, Row Access and Masking Policies, `ANSWER_LOG`, `FEEDBACK_LOG`, `RETENTION_POLICY_CONFIG`, `EVALUATION_CASES` (20 M2 + 4 M4 held-back), `SP_RUN_EVALUATION_SUITE`, and `SP_RUN_SECURITY_BYPASS_TESTS`.
- **Execution Order:** `00_ws5_prereq_checks_and_grants.sql` through `06_evaluation_and_security_runner.sql`, then `90_test_and_verify_ws5.sql`.
- **Local Validation:**
  ```powershell
  .\ws5_governance_evaluation\scripts\deploy_ws5.ps1 -DryRun
  .\ws5_governance_evaluation\scripts\verify_ws5.ps1 -DryRun
  ```

---

## Next Stage

For live Snowflake deployment order, identity binding commands, and M0–M4 acceptance verification, see [docs/NEXT_STAGE_PLAN.md](docs/NEXT_STAGE_PLAN.md).
