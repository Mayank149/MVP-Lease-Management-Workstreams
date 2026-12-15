-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 06_osi_yaml_pilot_utilisation.sql
-- Purpose: OSI YAML Pilot for SV_UTILISATION:
--   1. Exports existing SQL Semantic View SV_UTILISATION as OSI YAML using
--      SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW(...) for inspection.
--   2. Creates SV_UTILISATION_OSI_PILOT in WORKPLACE_DEV.SEMANTIC using
--      SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML(...) without disturbing
--      production SV_UTILISATION.
--   3. Validates metrics & relationships of SV_UTILISATION_OSI_PILOT against
--      the existing SQL Semantic View SV_UTILISATION (expects 0 row diffs).
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

-- ----------------------------------------------------------------------------
-- 1. Export current SQL Semantic View SV_UTILISATION to OSI YAML (for diffing)
-- ----------------------------------------------------------------------------
SELECT SYSTEM$READ_OSI_YAML_FROM_SEMANTIC_VIEW('WORKPLACE_DEV.SEMANTIC.SV_UTILISATION') AS exported_sv_utilisation_osi_yaml;

-- ----------------------------------------------------------------------------
-- 2. Deploy SV_UTILISATION_OSI_PILOT from OSI YAML (version 0.1.1)
-- ----------------------------------------------------------------------------
CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_OSI_YAML(
    'WORKPLACE_DEV.SEMANTIC',
    $$
version: "0.1.1"
semantic_model:
  - name: SV_UTILISATION_OSI_PILOT
    description: "WS2 OSI YAML Pilot (M1): Workplace occupancy & utilisation metrics."
    datasets:
      - name: buildings
        source: WORKPLACE_DEV.REFERENCE.BUILDINGS
        primary_key:
          - building_id
        description: "Canonical workplace buildings"
        fields:
          - name: building_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_ID
            dimension:
              is_time: false
            description: "Canonical building identifier"
          - name: building_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_NAME
            dimension:
              is_time: false
            description: "Canonical building name (Tower A, Building C, Tower D)"
          - name: region
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: REGION
            dimension:
              is_time: false
            description: "Workplace region (e.g. APAC)"

      - name: floors
        source: WORKPLACE_DEV.REFERENCE.FLOORS
        primary_key:
          - floor_id
        description: "Canonical workplace floors"
        fields:
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
            description: "Canonical floor identifier"
          - name: building_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BUILDING_ID
            dimension:
              is_time: false
            description: "Parent canonical building identifier"
          - name: floor_name
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_NAME
            dimension:
              is_time: false
            description: "Canonical floor label (Level 7, Level 8, Floor 3)"
          - name: floor_number
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_NUMBER
            dimension:
              is_time: false
            description: "Numeric floor level"

      - name: space_master
        source: WORKPLACE_DEV.REFERENCE.SPACE_MASTER
        primary_key:
          - floor_id
        description: "Floor desk capacity and planned closures"
        fields:
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
            description: "Canonical floor identifier"
          - name: total_desks
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: TOTAL_DESKS
            description: "Total physical desks on floor"
          - name: bookable_desks
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: BOOKABLE_DESKS
            description: "Bookable desks on floor"
          - name: closures
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: CLOSURES
            description: "Planned closed desks on floor"

      - name: occupancy
        source: WORKPLACE_DEV.REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED
        primary_key:
          - occupancy_hourly_key
        description: "Hourly floor occupancy and utilisation metrics in UTC"
        fields:
          - name: occupancy_hourly_key
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: OCCUPANCY_HOURLY_KEY
            dimension:
              is_time: false
            description: "Hourly floor surrogate key"
          - name: floor_id
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: FLOOR_ID
            dimension:
              is_time: false
            description: "Canonical floor identifier"
          - name: event_hour_utc
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: EVENT_HOUR_UTC
            dimension:
              is_time: true
            description: "Hourly UTC timestamp bucket"
          - name: event_date_utc
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: EVENT_DATE_UTC
            dimension:
              is_time: true
            description: "UTC calendar date of occupancy"
          - name: latest_event_at_utc
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: LATEST_EVENT_AT_UTC
            dimension:
              is_time: true
            description: "Latest valid occupancy event timestamp in UTC"
          - name: occupied_desk_hours
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: OCCUPIED_DESK_HOURS
            description: "Sum of desk-level occupied hour ratios on the floor in that UTC hour"
          - name: available_desk_hours
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: EFFECTIVE_AVAILABLE_DESK_HOURS
            description: "Available bookable desk-hours minus planned floor closures"
          - name: valid_events
            expression:
              dialects:
                - dialect: ANSI_SQL
                  expression: VALID_EVENTS
            description: "Count of valid non-out-of-service occupancy readings"

    relationships:
      - name: floors_to_buildings
        from: floors
        to: buildings
        from_columns:
          - building_id
        to_columns:
          - building_id
      - name: space_to_floors
        from: space_master
        to: floors
        from_columns:
          - floor_id
        to_columns:
          - floor_id
      - name: occ_to_floors
        from: occupancy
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
              expression: ROUND(100.0 * SUM(occupancy.occupied_desk_hours) / NULLIF(SUM(occupancy.available_desk_hours), 0), 2)
        description: "100 * SUM(occupied_desk_hours) / SUM(effective_available_desk_hours)"
      - name: total_occupied_desk_hours
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(occupancy.occupied_desk_hours), 4)
        description: "Total occupied desk-hours"
      - name: total_available_desk_hours
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: ROUND(SUM(occupancy.available_desk_hours), 4)
        description: "Total available desk-hours after closures"
      - name: total_valid_events
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: SUM(occupancy.valid_events)
        description: "Total valid sensor and logon events"
      - name: total_bookable_desks
        expression:
          dialects:
            - dialect: ANSI_SQL
              expression: SUM(space_master.bookable_desks)
        description: "Total bookable desks across selected floors"
    $$
);

-- ----------------------------------------------------------------------------
-- 3. Side-by-Side Parity Validation: SV_UTILISATION vs SV_UTILISATION_OSI_PILOT
-- ----------------------------------------------------------------------------
DESCRIBE SEMANTIC VIEW WORKPLACE_DEV.SEMANTIC.SV_UTILISATION_OSI_PILOT;

-- 3A. Building x Floor Occupancy Metrics Parity (expects 0 diff rows)
WITH sql_sv AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS occupancy.utilisation_pct, occupancy.total_occupied_desk_hours, occupancy.total_available_desk_hours, occupancy.total_valid_events
    )
),
osi_sv AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_UTILISATION_OSI_PILOT
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS utilisation_pct, total_occupied_desk_hours, total_available_desk_hours, total_valid_events
    )
),
diff_rows AS (
    (SELECT * FROM sql_sv EXCEPT SELECT * FROM osi_sv)
    UNION ALL
    (SELECT * FROM osi_sv EXCEPT SELECT * FROM sql_sv)
)
SELECT
    'OSI_PILOT_OCCUPANCY_PARITY' AS check_name,
    COUNT(*)                     AS diff_row_count,
    IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff_rows;

-- 3B. Building x Floor Capacity Relationship Parity (expects 0 diff rows)
WITH sql_cap AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS space_master.total_bookable_desks
    )
),
osi_cap AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_UTILISATION_OSI_PILOT
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS total_bookable_desks
    )
),
diff_rows AS (
    (SELECT * FROM sql_cap EXCEPT SELECT * FROM osi_cap)
    UNION ALL
    (SELECT * FROM osi_cap EXCEPT SELECT * FROM sql_cap)
)
SELECT
    'OSI_PILOT_CAPACITY_PARITY' AS check_name,
    COUNT(*)                    AS diff_row_count,
    IFF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM diff_rows;
