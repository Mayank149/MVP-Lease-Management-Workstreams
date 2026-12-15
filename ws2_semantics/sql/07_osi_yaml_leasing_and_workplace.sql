-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 07_osi_yaml_leasing_and_workplace.sql
-- Purpose: Complete OSI YAML conversion for SV_LEASING & SV_WORKPLACE:
--   1. Exports SQL Semantic Views SV_LEASING and SV_WORKPLACE as OSI YAML.
--   2. Deploys SV_LEASING_OSI_PILOT and SV_WORKPLACE_OSI_PILOT via
--      SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML(...).
--   3. Validates parity (EXCEPT = 0 diff rows) against SQL Semantic Views.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

-- ----------------------------------------------------------------------------
-- 1. Export existing SQL Semantic Views as OSI YAML
-- ----------------------------------------------------------------------------
SELECT SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW('WORKPLACE_DEV.SEMANTIC.SV_LEASING')   AS exported_sv_leasing_osi_yaml;
SELECT SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW('WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE') AS exported_sv_workplace_osi_yaml;

-- ----------------------------------------------------------------------------
-- 2. Deploy SV_LEASING_OSI_PILOT from OSI YAML
-- ----------------------------------------------------------------------------
CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML(
    'WORKPLACE_DEV.SEMANTIC',
    $$
version: "0.1.1"
semantic_model:
  - name: SV_LEASING_OSI_PILOT
    description: "WS2 OSI YAML (M3): Lease portfolio, rent, and lifecycle history."
    datasets:
      - name: buildings
        source: WORKPLACE_DEV.REFERENCE.BUILDINGS
        primary_key:
          - building_id
        fields:
          - name: building_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_ID
            dimension:
              is_time: false
          - name: building_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_NAME
            dimension:
              is_time: false
          - name: region
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: REGION
            dimension:
              is_time: false

      - name: floors
        source: WORKPLACE_DEV.REFERENCE.FLOORS
        primary_key:
          - floor_id
        fields:
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
          - name: building_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_ID
            dimension:
              is_time: false
          - name: floor_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_NAME
            dimension:
              is_time: false

      - name: leases
        source: WORKPLACE_DEV.REFERENCE.V_LEASES_CURRENT_RESOLVED
        primary_key:
          - lease_number
        fields:
          - name: lease_number
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: LEASE_NUMBER
            dimension:
              is_time: false
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
          - name: property_code
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: PROPERTY_CODE
            dimension:
              is_time: false
          - name: stage_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: STAGE_NAME
            dimension:
              is_time: false
          - name: currency_code
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: CURRENCY_CODE
            dimension:
              is_time: false
          - name: commencement_date
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: COMMENCEMENT_DATE
            dimension:
              is_time: true
          - name: expiry_date
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: EXPIRY_DATE
            dimension:
              is_time: true
          - name: monthly_rent
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: MONTHLY_RENT
          - name: annual_rent
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: ANNUAL_RENT

      - name: rent_history
        source: WORKPLACE_DEV.REFERENCE.V_LEASE_RENT_HISTORY_RESOLVED
        primary_key:
          - rent_history_id
        fields:
          - name: rent_history_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: RENT_HISTORY_ID
            dimension:
              is_time: false
          - name: lease_number
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: LEASE_NUMBER
            dimension:
              is_time: false
          - name: valid_from
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: VALID_FROM
            dimension:
              is_time: true
          - name: valid_to
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: VALID_TO
            dimension:
              is_time: true
          - name: is_current
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: IS_CURRENT
            dimension:
              is_time: false
          - name: hist_monthly_rent
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: MONTHLY_RENT

      - name: stage_history
        source: WORKPLACE_DEV.REFERENCE.V_LEASE_STAGE_HISTORY_RESOLVED
        primary_key:
          - stage_history_id
        fields:
          - name: stage_history_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: STAGE_HISTORY_ID
            dimension:
              is_time: false
          - name: lease_number
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: LEASE_NUMBER
            dimension:
              is_time: false
          - name: hist_stage_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: STAGE_NAME
            dimension:
              is_time: false

    relationships:
      - name: floors_to_buildings
        from: floors
        to: buildings
        from_columns:
          - building_id
        to_columns:
          - building_id
      - name: leases_to_floors
        from: leases
        to: floors
        from_columns:
          - floor_id
        to_columns:
          - floor_id
      - name: rent_hist_to_leases
        from: rent_history
        to: leases
        from_columns:
          - lease_number
        to_columns:
          - lease_number
      - name: stage_hist_to_leases
        from: stage_history
        to: leases
        from_columns:
          - lease_number
        to_columns:
          - lease_number

    metrics:
      - name: lease_count
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: COUNT(leases.lease_number)
      - name: total_monthly_rent
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(leases.monthly_rent), 2)
      - name: total_annual_rent
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(leases.annual_rent), 2)
      - name: avg_monthly_rent
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(AVG(leases.monthly_rent), 2)
    $$
);

-- ----------------------------------------------------------------------------
-- 3. Deploy SV_WORKPLACE_OSI_PILOT from OSI YAML
-- ----------------------------------------------------------------------------
CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML(
    'WORKPLACE_DEV.SEMANTIC',
    $$
version: "0.1.1"
semantic_model:
  - name: SV_WORKPLACE_OSI_PILOT
    description: "WS2 OSI YAML (M3): Cross-domain workplace utilisation, capacity & rent."
    datasets:
      - name: buildings
        source: WORKPLACE_DEV.REFERENCE.BUILDINGS
        primary_key:
          - building_id
        fields:
          - name: building_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_ID
            dimension:
              is_time: false
          - name: building_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_NAME
            dimension:
              is_time: false
          - name: region
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: REGION
            dimension:
              is_time: false

      - name: floors
        source: WORKPLACE_DEV.REFERENCE.FLOORS
        primary_key:
          - floor_id
        fields:
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
          - name: building_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_ID
            dimension:
              is_time: false
          - name: floor_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_NAME
            dimension:
              is_time: false

      - name: workplace
        source: WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY
        primary_key:
          - floor_id
        fields:
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
          - name: lease_number
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: LEASE_NUMBER
            dimension:
              is_time: false
          - name: stage_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: STAGE_NAME
            dimension:
              is_time: false
          - name: currency_code
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: CURRENCY_CODE
            dimension:
              is_time: false
          - name: expiry_date
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: EXPIRY_DATE
            dimension:
              is_time: true
          - name: latest_event_at_utc
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: LATEST_EVENT_AT_UTC
            dimension:
              is_time: true
          - name: occupied_desk_hours
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: OCCUPIED_DESK_HOURS
          - name: available_desk_hours
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: AVAILABLE_DESK_HOURS
          - name: capacity_desk_hours
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: CAPACITY_DESK_HOURS
          - name: bookable_desks
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BOOKABLE_DESKS
          - name: total_desks
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: TOTAL_DESKS
          - name: monthly_rent
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: MONTHLY_RENT
          - name: annual_rent
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: ANNUAL_RENT

    relationships:
      - name: floors_to_buildings
        from: floors
        to: buildings
        from_columns:
          - building_id
        to_columns:
          - building_id
      - name: workplace_to_floors
        from: workplace
        to: floors
        from_columns:
          - floor_id
        to_columns:
          - floor_id

    metrics:
      - name: utilisation_pct
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(100.0 * SUM(workplace.occupied_desk_hours) / NULLIF(SUM(workplace.available_desk_hours), 0), 2)
      - name: capacity_utilisation_pct
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(100.0 * SUM(workplace.occupied_desk_hours) / NULLIF(SUM(workplace.capacity_desk_hours), 0), 2)
      - name: total_bookable_desks
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: SUM(workplace.bookable_desks)
      - name: total_monthly_rent
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(workplace.monthly_rent), 2)
      - name: total_annual_rent
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(workplace.annual_rent), 2)
      - name: rent_per_bookable_desk
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(workplace.monthly_rent) / NULLIF(SUM(workplace.bookable_desks), 0), 2)
    $$
);

-- ----------------------------------------------------------------------------
-- 4. Parity Validation: SV_LEASING & SV_WORKPLACE vs OSI YAML Pilots
-- ----------------------------------------------------------------------------
WITH sql_l AS (
    SELECT * FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_LEASING
        DIMENSIONS buildings.building_name, floors.floor_name, leases.lease_number
        METRICS leases.lease_count, leases.total_monthly_rent, leases.total_annual_rent
    )
),
osi_l AS (
    SELECT * FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_LEASING_OSI_PILOT
        DIMENSIONS buildings.building_name, floors.floor_name, leases.lease_number
        METRICS lease_count, total_monthly_rent, total_annual_rent
    )
),
diff_l AS (
    (SELECT * FROM sql_l EXCEPT SELECT * FROM osi_l)
    UNION ALL
    (SELECT * FROM osi_l EXCEPT SELECT * FROM sql_l)
)
SELECT 'OSI_PARITY_SV_LEASING' AS check_name, COUNT(*) AS diff_rows, IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff_l;

WITH sql_w AS (
    SELECT * FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS workplace.utilisation_pct, workplace.total_bookable_desks, workplace.total_monthly_rent, workplace.rent_per_bookable_desk
    )
),
osi_w AS (
    SELECT * FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE_OSI_PILOT
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS utilisation_pct, total_bookable_desks, total_monthly_rent, rent_per_bookable_desk
    )
),
diff_w AS (
    (SELECT * FROM sql_w EXCEPT SELECT * FROM osi_w)
    UNION ALL
    (SELECT * FROM osi_w EXCEPT SELECT * FROM sql_w)
)
SELECT 'OSI_PARITY_SV_WORKPLACE' AS check_name, COUNT(*) AS diff_rows, IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff_w;
