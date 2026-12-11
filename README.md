# WS1 · Guna · Platform and Access

Owns the shared Snowflake foundation (`WORKPLACE_DEV`), compute & cost controls, RBAC & workstream ownership grants, identity verification, Snowflake Intelligence access surface, and optional M3 OAuth/MCP integrations.

## Execution Order

| Order | Script | Purpose | Required Role |
| :---: | :--- | :--- | :--- |
| 0 | `sql/00_preflight_checks.sql` | Read-only check for edition, region, Cortex & roles | Current user / `ACCOUNTADMIN` |
| 1 | `sql/01_cost_controls.sql` | Creates `RM_WORKPLACE_POC` (50 credits/month cap) | `ACCOUNTADMIN` |
| 2 | `sql/02_warehouses.sql` | Creates `WH_WORKPLACE_APP_XS` & `WH_WORKPLACE_ETL_XS` | `ACCOUNTADMIN` / `SYSADMIN` |
| 3 | `sql/03_database_and_schemas.sql` | Creates `WORKPLACE_DEV` + 6 schemas | `SYSADMIN` |
| 4 | `sql/04_roles_and_hierarchy.sql` | Creates WS1–WS5 & Persona roles + hierarchy | `SECURITYADMIN` |
| 4b | `sql/04b_user_role_assignments.sql` | Binds actual Snowflake usernames (`CURRENT_USER()`) | `SECURITYADMIN` |
| 5 | `sql/05_grants_and_contracts.sql` | Transfers schema ownership & sets future grants | `ACCOUNTADMIN` / `SYSADMIN` / `SECURITYADMIN` |
| 6 | `sql/06_identity_verification.sql` | Validates `UPPER(TRIM(CURRENT_USER()))` & persona switch | `ROLE_WS1_PLATFORM_ADMIN` |
| 7 | `sql/07_snowflake_intelligence.sql` | Initializes `SNOWFLAKE_INTELLIGENCE` & agent grants | `ACCOUNTADMIN` |
| 90 | `sql/90_verify_ws1.sql` | Non-destructive M0–M4 completion check | `ACCOUNTADMIN` / `ROLE_WS1_PLATFORM_ADMIN` |

### Optional M3 Modules (Only If Required)
- `sql/optional_m3/08_oauth_ask_panel.sql`: OAuth / External OAuth security integration for an external Ask panel.
- `sql/optional_m3/09_mcp_server_setup.sql`: Snowflake-managed MCP server exposing WS2/WS4 tools.

## Completion Test (Section 2)
Run `sql/90_verify_ws1.sql` and confirm:
1. All 6 schemas report `PASS` with their assigned workstream role owners.
2. Both X-Small warehouses report `PASS` (`AUTO_SUSPEND <= 60`, bound to `RM_WORKPLACE_POC`).
3. A signed-in user can switch to a persona role and execute under their actual `CURRENT_USER()` identity.
