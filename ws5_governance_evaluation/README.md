# WS5 · Mayank Bansal · Governance and Evaluation

Implements **WS5: Governance and Evaluation** of the Snowflake Context Layer MVP inside `WORKPLACE_DEV.GOVERNANCE`, following [`docs/HANDOFF_CONTRACT.md`](../docs/HANDOFF_CONTRACT.md) without modifying WS1, WS2, WS3, or WS4 scripts.

---

## Architecture Overview

1. **Access Control & Entitlements (`01_entitlement_tables_and_matrix.sql`, `03_row_access_policies.sql`)**:
   - `GOVERNANCE.ROLE_PERMISSION_MATRIX` defines approved access rules across `ROLE_PERSONA_LEADERSHIP_APAC`, `ROLE_PERSONA_LEGAL`, `ROLE_PERSONA_FINANCE`, `ROLE_PERSONA_BASE`, and builder roles.
   - `GOVERNANCE.USER_REGION` and `GOVERNANCE.LEGAL_ASSIGNMENT` store `UPPER(TRIM(CURRENT_USER()))`-normalized entitlements (personas are blocked from direct `SELECT` on these tables; `V_MY_EFFECTIVE_ENTITLEMENTS` exposes caller-only self-service visibility). Access is driven by `USER_REGION`; `LEGAL_ASSIGNMENT` is kept for reference only.
   - `RAP_REGION_ACCESS`, `RAP_OCCUPANCY_FLOOR_REGION`, and `RAP_LEASE_ACCESS` enforce row-level isolation on `REFERENCE.BUILDINGS`, `REFERENCE.LEASE_METADATA`, `CURATED` occupancy dynamic tables, `CURATED` lease/rent/stage tables, and `CURATED.DT_LEASE_CHUNKS` (protecting both SQL and WS4's caller-governed Cortex Search).
2. **Data Protection & Classification (`02_classification_tags_and_masking.sql`)**:
   - Tags (`TAG_SENSITIVITY_LEVEL`, `TAG_DATA_DOMAIN`, `TAG_RETENTION_CLASS`) and `GOVERNANCE.DATA_CLASSIFICATION` catalog sensitive fields including `RAW.DESK_LOGON.PERSON_REF`, `MONTHLY_RENT`, `ANNUAL_RENT`, `LANDLORD`, and `CHUNK_TEXT`.
   - Typed Masking Policies (`MP_MASK_RENT_12_2`, `MP_MASK_RENT_14_2`, `MP_MASK_LANDLORD_NAME`, `MP_MASK_PERSON_REF`) protect financial and counterparty fields per persona.
3. **Audit Logging, Feedback & Retention (`04_audit_logging_and_feedback.sql`)**:
   - `GOVERNANCE.ANSWER_LOG` and `GOVERNANCE.FEEDBACK_LOG` capture user, role, question, answer, `query_id`, `semantic_version`, freshness timestamps, latency, and feedback review status.
   - Supports both WS4 integration modes: batch sync via `SP_SYNC_ANSWER_AND_FEEDBACK_FROM_WS4()` (reading `AI.V_WS5_EVALUATION_EVIDENCE`) and direct logging via `SP_RECORD_ANSWER_LOG(...)`.
   - `GOVERNANCE.RETENTION_POLICY_CONFIG` and `SP_PURGE_EXPIRED_AUDIT_LOGS()` enforce configurable retention (90d audit/feedback, 365d evaluation).
4. **Evaluation Suite & Security Tests (`05_evaluation_suite_and_cases.sql`, `06_evaluation_and_security_runner.sql`)**:
   - `GOVERNANCE.EVALUATION_CASES` seeds **30 cases** (20 M2 baseline + 10 M4 held-back & edge cases) covering `NORMAL_KNOWN`, `NUMERICAL_CALC`, `PERMISSION_RESTRICTED`, `STALE_DATA`, `UNANSWERABLE`, `PROMPT_INJECTION`, `SECURITY_BYPASS`, and 6 `EDGE_CASE_*` checks.
   - `SP_RUN_EVALUATION_SUITE(...)`, `SP_RUN_SECURITY_BYPASS_TESTS()`, `V_MODEL_ACCURACY_SCORECARD`, `V_EVALUATION_SUMMARY`, and `V_SECURITY_TEST_FINDINGS` persist and expose repeatable results.

---

## Execution Order

| Order | Script | Purpose | Required Role |
| :---: | :--- | :--- | :--- |
| 0 | [`sql/00_ws5_prereq_checks_and_grants.sql`](sql/00_ws5_prereq_checks_and_grants.sql) | Preflight edition, privilege & upstream object checks | `ROLE_WS5_GOVERNANCE` |
| 1 | [`sql/01_entitlement_tables_and_matrix.sql`](sql/01_entitlement_tables_and_matrix.sql) | Role-permission matrix, `USER_REGION`, `LEGAL_ASSIGNMENT`, identity helper | `ROLE_WS5_GOVERNANCE` |
| 2 | [`sql/02_classification_tags_and_masking.sql`](sql/02_classification_tags_and_masking.sql) | Tags, `DATA_CLASSIFICATION`, and masking policies | `ROLE_WS5_GOVERNANCE` |
| 3 | [`sql/03_row_access_policies.sql`](sql/03_row_access_policies.sql) | Region & lease Row Access Policies across `REFERENCE` & `CURATED` | `ROLE_WS5_GOVERNANCE` |
| 4 | [`sql/04_audit_logging_and_feedback.sql`](sql/04_audit_logging_and_feedback.sql) | `ANSWER_LOG`, `FEEDBACK_LOG`, retention config, WS4 sync & logging proc | `ROLE_WS5_GOVERNANCE` |
| 5 | [`sql/05_evaluation_suite_and_cases.sql`](sql/05_evaluation_suite_and_cases.sql) | Evaluation tables + 30 repeatable test cases (20 M2 + 10 M4/edge cases) | `ROLE_WS5_GOVERNANCE` |
| 6 | [`sql/06_evaluation_and_security_runner.sql`](sql/06_evaluation_and_security_runner.sql) | `SP_RUN_EVALUATION_SUITE`, `SP_RUN_SECURITY_BYPASS_TESTS`, `V_MODEL_ACCURACY_SCORECARD`, summary views | `ROLE_WS5_GOVERNANCE` |
| 7 | [`sql/07_persona_domain_separation.sql`](sql/07_persona_domain_separation.sql) | Separates rent, utilisation, and clause text between Finance, Legal, and Leadership; safe to re-run | `ROLE_WS5_GOVERNANCE` |
| 90 | [`sql/90_test_and_verify_ws5.sql`](sql/90_test_and_verify_ws5.sql) | Non-destructive M2/M4 verification & gate checks | `ROLE_WS5_GOVERNANCE` |

---

## What Each SQL File Does (Simple Guide)

- **`00_ws5_prereq_checks_and_grants.sql`:** Checks your active role, normalized username (`UPPER(TRIM(CURRENT_USER()))`), governance privileges, and confirms WS1–WS3 tables are visible.
- **`01_entitlement_tables_and_matrix.sql`:** Creates the persona access rules (`ROLE_PERMISSION_MATRIX`), regional/lease entitlement tables (`USER_REGION`, `LEGAL_ASSIGNMENT`), a helper to register real usernames (`SP_REGISTER_DEMO_USER_ENTITLEMENT`), and a self-service view (`V_MY_EFFECTIVE_ENTITLEMENTS`).
- **`02_classification_tags_and_masking.sql`:** Creates sensitivity tags, catalogs sensitive fields in `DATA_CLASSIFICATION`, and hides rent (`NULL`) from Legal and `PERSON_REF` (`*** REDACTED_PII ***`) from non-admin/ETL roles.
- **`03_row_access_policies.sql`:** Attaches invisible row filters ("Row Access Policies") to `REFERENCE.BUILDINGS` and `CURATED` occupancy, lease, and document chunk tables so users only see their permitted region.
- **`04_audit_logging_and_feedback.sql`:** Creates `ANSWER_LOG`, `FEEDBACK_LOG`, 90-day retention rules (`RETENTION_POLICY_CONFIG`), and procedures to sync agent traces and `query_id`s from WS4.
- **`05_evaluation_suite_and_cases.sql`:** Creates the evaluation tables and loads 30 repeatable test cases (20 baseline + 10 held-back/edge cases) covering accuracy, math, permissions, freshness, refusals, prompt injection, and data-quality/SLA edge cases.
- **`06_evaluation_and_security_runner.sql`:** Creates the grading engine (`SP_RUN_EVALUATION_SUITE`), live persona result recorder (`SP_RECORD_PERSONA_EVAL_RESULT`), structural security gate (`SP_RUN_SECURITY_BYPASS_TESTS`), and `V_MODEL_ACCURACY_SCORECARD` / summary views.
- **`07_persona_domain_separation.sql`:** Gives Finance rent and utilisation but no clause text, gives Legal clauses and terms but no rent, utilisation, or amounts in clause text, and gives Leadership all three. Every persona is limited to its assigned regions.
- **`90_test_and_verify_ws5.sql`:** Runs the full WS5 verification after WS4 is deployed, including syncing WS4 audit evidence into `GOVERNANCE.ANSWER_LOG`.

### Quick Local Validation (PowerShell)
```powershell
.\ws5_governance_evaluation\scripts\deploy_ws5.ps1 -DryRun
.\ws5_governance_evaluation\scripts\verify_ws5.ps1 -DryRun
```

### Live Persona Access Check
Signs in as each persona (credentials from `ws4_agents_search/.env`) and confirms what each one can and cannot read. Read-only.
```powershell
python ws5_governance_evaluation/scripts/verify_persona_scopes.py
```

---

## Documentation
- [`docs/GOVERNANCE_AND_EVALUATION_CONTRACT.md`](docs/GOVERNANCE_AND_EVALUATION_CONTRACT.md) — Integration contract, role-permission matrix, and pending Snowflake dependencies
- [`docs/SNOWFLAKE_ISSUES_AND_FIXES.md`](docs/SNOWFLAKE_ISSUES_AND_FIXES.md) — Snowflake Enterprise Edition, Dynamic Table policy, and identity troubleshooting guide
- [`scripts/web_trial_agent.py`](scripts/web_trial_agent.py) — FastAPI Web Chat UI (`http://127.0.0.1:8000`) with all 8 role logins, Markdown rendering, typing-bar prompt suggestions, per-query token usage badge, New Chat, and restricted Audit Log & Feedback drawers/modals (`GUNA` & `MAYANK` only)