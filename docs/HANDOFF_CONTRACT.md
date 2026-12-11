# WS1 Platform Handoff Contract (WS1 -> WS2, WS3, WS4, WS5)

This contract defines the immutable names, boundaries, and access rules provisioned by **WS1 (Guna)** so future workstreams can build independently without modifying WS1 scripts.

---

## 1. Shared Environment Constants

| Component | Identifier | Notes |
| :--- | :--- | :--- |
| **Database** | `WORKPLACE_DEV` | `DATA_RETENTION_TIME_IN_DAYS = 1` |
| **App / BI / AI Warehouse** | `WH_WORKPLACE_APP_XS` | `XSMALL`, `AUTO_SUSPEND = 60`, `AUTO_RESUME = TRUE` |
| **Simulator / ETL Warehouse** | `WH_WORKPLACE_ETL_XS` | `XSMALL`, `AUTO_SUSPEND = 60`, `AUTO_RESUME = TRUE` |
| **Resource Monitor** | `RM_WORKPLACE_POC` | `50` monthly credits (`75%/90%` notify, `100%` suspend, `110%` suspend immediate) |
| **Intelligence Container** | `SNOWFLAKE_INTELLIGENCE.AGENTS` | Agent registry schema + `SNOWFLAKE_INTELLIGENCE_OBJECT_DEFAULT` |

---

## 2. Schema Ownership & Cross-Workstream Access Matrix

| Schema | Owner Role | Who Writes Here | Who Reads Here (via Future Grants) |
| :--- | :--- | :--- | :--- |
| `WORKPLACE_DEV.RAW` | `ROLE_WS3_DATA` | WS3 (Pawani) | WS5 (`SELECT` for classification/audit); **Personas blocked** |
| `WORKPLACE_DEV.CURATED` | `ROLE_WS3_DATA` | WS3 (Pawani) | WS2, WS4, WS5, `ROLE_PERSONA_BASE` (governed by WS5 policies) |
| `WORKPLACE_DEV.REFERENCE` | `ROLE_WS2_SEMANTICS` | WS2 (DDL) + WS3 (DDL & DML per Section 3.2) | WS4, WS5, `ROLE_PERSONA_BASE` |
| `WORKPLACE_DEV.SEMANTIC` | `ROLE_WS2_SEMANTICS` | WS2 (Ishita) | WS4, WS5, `ROLE_PERSONA_BASE` (`SELECT, REFERENCES` on semantic views) |
| `WORKPLACE_DEV.AI` | `ROLE_WS4_AGENTS` | WS4 (Surya) | WS5, `ROLE_PERSONA_BASE` (`USAGE` on search services, agents, tools) |
| `WORKPLACE_DEV.GOVERNANCE` | `ROLE_WS5_GOVERNANCE` | WS5 (Mayank) | WS4 (`USAGE` on logging/guardrail procs/funcs); **Personas blocked from raw entitlement tables** |

---

## 3. Identity & Persona Contract (WS1 + WS5)

- **Case-Normalized Policy Key:** `UPPER(TRIM(CURRENT_USER()))`
- WS5 entitlement tables (`GOVERNANCE.USER_REGION`, `GOVERNANCE.LEGAL_ASSIGNMENT`) must store `USER_NAME` normalized with `UPPER(TRIM(...))` matching Snowflake's `CURRENT_USER()`, **never** assumed email addresses.
- **Persona Roles:**
  - `ROLE_PERSONA_LEADERSHIP_APAC` (inherits `ROLE_PERSONA_BASE`)
  - `ROLE_PERSONA_LEGAL` (inherits `ROLE_PERSONA_BASE`)
  - `ROLE_PERSONA_FINANCE` (inherits `ROLE_PERSONA_BASE`)
- **Policy Execution Rule:** WS5 owns Row Access Policies and Masking Policies (`APPLY ... ON ACCOUNT` already granted to `ROLE_WS5_GOVERNANCE`). Because Snowflake policies execute lookups with policy-owner privileges while evaluating `CURRENT_USER()` / `CURRENT_ROLE()` against the caller, `ROLE_PERSONA_*` users do **not** need `SELECT` on `GOVERNANCE.USER_REGION` or `GOVERNANCE.LEGAL_ASSIGNMENT`.

---

## 4. Guidelines for Adding WS2–WS5 Without Breaking WS1

1. **Always start your script with your designated role & warehouse:**
   - WS2: `USE ROLE ROLE_WS2_SEMANTICS; USE WAREHOUSE WH_WORKPLACE_APP_XS;`
   - WS3: `USE ROLE ROLE_WS3_DATA; USE WAREHOUSE WH_WORKPLACE_ETL_XS;`
   - WS4: `USE ROLE ROLE_WS4_AGENTS; USE WAREHOUSE WH_WORKPLACE_APP_XS;`
   - WS5: `USE ROLE ROLE_WS5_GOVERNANCE; USE WAREHOUSE WH_WORKPLACE_APP_XS;`
2. **Never recreate `WORKPLACE_DEV`, schemas, or warehouses** inside WS2–WS5 scripts (`CREATE TABLE/VIEW/SEMANTIC VIEW/AGENT ...` inside the pre-provisioned schema only).
3. **Never add `COPY GRANTS` or `CREATE SCHEMA ... WITH MANAGED ACCESS`** that overrides WS1 future grants.
4. **Never hardcode `ACCOUNTADMIN`** in WS2–WS4 application/simulator scripts; WS1 has already delegated the required privileges to your workstream role.
