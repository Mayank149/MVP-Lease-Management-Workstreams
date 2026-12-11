-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 03_semantic_base_views.sql
-- Purpose: Create governed canonical SQL base views in WORKPLACE_DEV.SEMANTIC
--          bridging WS3 CURATED dynamic/history tables with WS2 REFERENCE
--          canonical locations, crosswalks, closures, and timezones:
--            1. V_UTILISATION_HOURLY          : Canonical (EVENT_HOUR_UTC, FLOOR_ID) grain
--            2. V_LEASES_CANONICAL            : Canonical current leases + landlord + location
--            3. V_LEASE_RENT_HISTORY_CANONICAL: Canonical SCD2 lease rent transitions
--            4. V_LEASE_STAGE_HISTORY_CANONICAL: Canonical SCD2 lease stage transitions
--            5. V_WORKPLACE_FLOOR_MONTHLY     : Monthly cross-domain summary view
--
-- Security & Governance Guarantee:
--   - All views read directly from WORKPLACE_DEV.CURATED.* so WS5 Row Access
--     and Masking Policies on CURATED tables automatically enforce against
--     the querying caller's CURRENT_USER() / CURRENT_ROLE().
--   - No PII (person_ref) is ever present.
--   - No hardcoded building/floor names in joins; adding a new building in
--     REFERENCE automatically flows into every semantic view.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA SEMANTIC;

-- ----------------------------------------------------------------------------
-- 1. V_UTILISATION_HOURLY
--    Canonical hourly floor occupancy view:
--      - Resolves unreconciled ENRICHED_FLOOR_REF via REFERENCE.FLOOR_CROSSWALK
--      - Aggregates strictly to (EVENT_HOUR_UTC, FLOOR_ID) to prevent fan-out
--      - Applies REFERENCE.SPACE_MASTER bookable_desks & closures denominator
--      - Exposes both UTC and building-local (TIMEZONE_IANA) time attributes
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_UTILISATION_HOURLY
  COMMENT = 'WS2 SEMANTIC Base View: Canonical hourly floor occupancy with explicit closure & denominator rules.'
AS
SELECT
    oh.EVENT_HOUR_UTC,
    CAST(oh.EVENT_HOUR_UTC AS DATE)                                        AS EVENT_DATE_UTC,
    DATE_TRUNC('MONTH', oh.EVENT_HOUR_UTC)::DATE                           AS EVENT_MONTH_UTC,
    CONVERT_TIMEZONE('UTC', b.TIMEZONE_IANA, oh.EVENT_HOUR_UTC)::TIMESTAMP_NTZ
                                                                           AS EVENT_HOUR_LOCAL,
    CAST(CONVERT_TIMEZONE('UTC', b.TIMEZONE_IANA, oh.EVENT_HOUR_UTC) AS DATE)
                                                                           AS EVENT_DATE_LOCAL,
    DATE_TRUNC('MONTH', CONVERT_TIMEZONE('UTC', b.TIMEZONE_IANA, oh.EVENT_HOUR_UTC))::DATE
                                                                           AS EVENT_MONTH_LOCAL,
    f.FLOOR_ID,
    f.BUILDING_ID,
    ROUND(SUM(oh.OCCUPIED_DESK_HOURS), 4)                                  AS OCCUPIED_DESK_HOURS,
    ROUND(
        CASE
            WHEN COALESCE(sm.IS_FLOOR_CLOSED, FALSE) = TRUE THEN 0.0000
            ELSE GREATEST(
                COALESCE(sm.BOOKABLE_DESKS, MAX(oh.AVAILABLE_DESK_HOURS), 0),
                0
            )
        END,
        4
    )                                                                      AS EFFECTIVE_AVAILABLE_DESK_HOURS,
    ROUND(
        100.0 * SUM(oh.OCCUPIED_DESK_HOURS) /
        NULLIF(
            CASE
                WHEN COALESCE(sm.IS_FLOOR_CLOSED, FALSE) = TRUE THEN 0.0000
                ELSE GREATEST(
                    COALESCE(sm.BOOKABLE_DESKS, MAX(oh.AVAILABLE_DESK_HOURS), 0),
                    0
                )
            END,
            0
        ),
        2
    )                                                                      AS HOURLY_UTILISATION_PCT,
    SUM(oh.TOTAL_EVENTS)                                                   AS TOTAL_EVENTS,
    SUM(oh.VALID_EVENTS)                                                   AS VALID_EVENTS,
    SUM(oh.INVALID_EVENTS)                                                 AS INVALID_EVENTS,
    SUM(oh.OCCUPIED_EVENTS)                                                AS OCCUPIED_EVENTS,
    SUM(oh.VACANT_EVENTS)                                                  AS VACANT_EVENTS,
    MAX(oh.OBSERVED_DESKS_COUNT)                                           AS OBSERVED_DESKS_COUNT,
    MAX(oh.OCCUPIED_DESKS_COUNT)                                           AS OCCUPIED_DESKS_COUNT,
    MAX(oh.LATEST_EVENT_AT_UTC)                                            AS LATEST_EVENT_AT_UTC,
    MAX(oh.LAST_INGESTED_AT)                                               AS LAST_INGESTED_AT
FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY AS oh
INNER JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw
    ON UPPER(TRIM(oh.ENRICHED_FLOOR_REF)) = UPPER(TRIM(cw.SOURCE_FLOOR_CODE))
   AND cw.IS_ACTIVE = TRUE
INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
    ON cw.CANONICAL_FLOOR_ID = f.FLOOR_ID
INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
    ON f.BUILDING_ID = b.BUILDING_ID
LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm
    ON f.FLOOR_ID = sm.FLOOR_ID
   AND sm.IS_CURRENT = TRUE
GROUP BY
    oh.EVENT_HOUR_UTC,
    f.FLOOR_ID,
    f.BUILDING_ID,
    b.TIMEZONE_IANA,
    sm.BOOKABLE_DESKS,
    sm.IS_FLOOR_CLOSED;

-- ----------------------------------------------------------------------------
-- 2. V_LEASES_CANONICAL
--    Resolves property_code / lease_number to canonical BUILDING_ID & FLOOR_ID
--    and enriches LANDLORD & LEASE_TYPE from REFERENCE.LEASE_METADATA.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_LEASES_CANONICAL
  COMMENT = 'WS2 SEMANTIC Base View: Canonical current leases linked to canonical buildings and floors.'
AS
SELECT
    l.LEASE_NUMBER,
    COALESCE(cw_prop.CANONICAL_FLOOR_ID, cw_lease.CANONICAL_FLOOR_ID, lm.CANONICAL_FLOOR_ID)
                                                                           AS FLOOR_ID,
    COALESCE(cw_prop.CANONICAL_BUILDING_ID, cw_lease.CANONICAL_BUILDING_ID, lm.CANONICAL_BUILDING_ID)
                                                                           AS BUILDING_ID,
    l.PROPERTY_CODE,
    l.PROPERTY_NAME,
    l.STAGE_NAME,
    l.CURRENCY_CODE,
    l.MONTHLY_RENT,
    l.ANNUAL_RENT,
    l.COMMENCEMENT_DATE,
    l.EXPIRY_DATE,
    l.HAS_MISSING_COMMENCEMENT_DATE,
    l.RECORD_UPDATED_ON,
    COALESCE(lm.LANDLORD, 'Unassigned Landlord')                           AS LANDLORD,
    COALESCE(lm.LEASE_TYPE, 'COMMERCIAL_OFFICE')                           AS LEASE_TYPE,
    l.INGESTED_AT
FROM WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT AS l
LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw_prop
    ON UPPER(TRIM(l.PROPERTY_CODE)) = UPPER(TRIM(cw_prop.SOURCE_FLOOR_CODE))
   AND cw_prop.IS_ACTIVE = TRUE
LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw_lease
    ON UPPER(TRIM(l.LEASE_NUMBER)) = UPPER(TRIM(cw_lease.SOURCE_FLOOR_CODE))
   AND cw_lease.IS_ACTIVE = TRUE
LEFT JOIN WORKPLACE_DEV.REFERENCE.LEASE_METADATA AS lm
    ON UPPER(TRIM(l.LEASE_NUMBER)) = UPPER(TRIM(lm.LEASE_NUMBER));

-- ----------------------------------------------------------------------------
-- 3. V_LEASE_RENT_HISTORY_CANONICAL
--    Canonical SCD2 lease rent history view.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_LEASE_RENT_HISTORY_CANONICAL
  COMMENT = 'WS2 SEMANTIC Base View: Canonical SCD Type 2 lease rent history.'
AS
SELECT
    rh.RENT_HISTORY_ID,
    rh.LEASE_NUMBER,
    COALESCE(cw_prop.CANONICAL_FLOOR_ID, lm.CANONICAL_FLOOR_ID)            AS FLOOR_ID,
    COALESCE(cw_prop.CANONICAL_BUILDING_ID, lm.CANONICAL_BUILDING_ID)      AS BUILDING_ID,
    rh.PROPERTY_CODE,
    rh.CURRENCY_CODE,
    rh.MONTHLY_RENT,
    rh.ANNUAL_RENT,
    rh.COMMENCEMENT_DATE,
    rh.EXPIRY_DATE,
    rh.VALID_FROM,
    rh.VALID_TO,
    rh.IS_CURRENT,
    rh.CREATED_AT,
    rh.UPDATED_AT
FROM WORKPLACE_DEV.CURATED.LEASE_RENT_HISTORY AS rh
LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw_prop
    ON UPPER(TRIM(rh.PROPERTY_CODE)) = UPPER(TRIM(cw_prop.SOURCE_FLOOR_CODE))
   AND cw_prop.IS_ACTIVE = TRUE
LEFT JOIN WORKPLACE_DEV.REFERENCE.LEASE_METADATA AS lm
    ON UPPER(TRIM(rh.LEASE_NUMBER)) = UPPER(TRIM(lm.LEASE_NUMBER));

-- ----------------------------------------------------------------------------
-- 4. V_LEASE_STAGE_HISTORY_CANONICAL
--    Canonical SCD2 lease stage history view.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_LEASE_STAGE_HISTORY_CANONICAL
  COMMENT = 'WS2 SEMANTIC Base View: Canonical SCD Type 2 lease stage history.'
AS
SELECT
    sh.STAGE_HISTORY_ID,
    sh.LEASE_NUMBER,
    COALESCE(cw_prop.CANONICAL_FLOOR_ID, lm.CANONICAL_FLOOR_ID)            AS FLOOR_ID,
    COALESCE(cw_prop.CANONICAL_BUILDING_ID, lm.CANONICAL_BUILDING_ID)      AS BUILDING_ID,
    sh.PROPERTY_CODE,
    sh.STAGE_NAME,
    sh.VALID_FROM,
    sh.VALID_TO,
    sh.IS_CURRENT,
    sh.CREATED_AT,
    sh.UPDATED_AT
FROM WORKPLACE_DEV.CURATED.LEASE_STAGE_HISTORY AS sh
LEFT JOIN WORKPLACE_DEV.REFERENCE.FLOOR_CROSSWALK AS cw_prop
    ON UPPER(TRIM(sh.PROPERTY_CODE)) = UPPER(TRIM(cw_prop.SOURCE_FLOOR_CODE))
   AND cw_prop.IS_ACTIVE = TRUE
LEFT JOIN WORKPLACE_DEV.REFERENCE.LEASE_METADATA AS lm
    ON UPPER(TRIM(sh.LEASE_NUMBER)) = UPPER(TRIM(lm.LEASE_NUMBER));

-- ----------------------------------------------------------------------------
-- 5. V_WORKPLACE_FLOOR_MONTHLY
--    Governed monthly cross-domain SQL summary joining occupancy, capacity,
--    and current lease terms at (EVENT_MONTH_UTC, FLOOR_ID) grain.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW WORKPLACE_DEV.SEMANTIC.V_WORKPLACE_FLOOR_MONTHLY
  COMMENT = 'WS2 SEMANTIC Summary View: Monthly floor utilisation paired with capacity and current lease terms.'
AS
WITH monthly_occ AS (
    SELECT
        EVENT_MONTH_UTC,
        FLOOR_ID,
        BUILDING_ID,
        COUNT(*)                                                           AS ACTIVE_HOURS_COUNT,
        ROUND(SUM(OCCUPIED_DESK_HOURS), 4)                               AS OCCUPIED_DESK_HOURS,
        ROUND(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 4)                    AS AVAILABLE_DESK_HOURS,
        ROUND(
            100.0 * SUM(OCCUPIED_DESK_HOURS) /
            NULLIF(SUM(EFFECTIVE_AVAILABLE_DESK_HOURS), 0),
            2
        )                                                                  AS UTILISATION_PCT,
        MAX(LATEST_EVENT_AT_UTC)                                           AS LATEST_EVENT_AT_UTC
    FROM WORKPLACE_DEV.SEMANTIC.V_UTILISATION_HOURLY
    GROUP BY EVENT_MONTH_UTC, FLOOR_ID, BUILDING_ID
)
SELECT
    mo.EVENT_MONTH_UTC,
    b.BUILDING_ID,
    b.BUILDING_NAME,
    b.BUILDING_DISPLAY_NAME,
    b.STREET_ADDRESS,
    b.REGION,
    b.TIMEZONE_IANA,
    f.FLOOR_ID,
    f.FLOOR_CODE,
    f.FLOOR_NAME,
    sm.TOTAL_DESKS,
    sm.BOOKABLE_DESKS,
    sm.CLOSURES,
    sm.IS_FLOOR_CLOSED,
    mo.ACTIVE_HOURS_COUNT,
    mo.OCCUPIED_DESK_HOURS,
    mo.AVAILABLE_DESK_HOURS,
    mo.UTILISATION_PCT,
    l.LEASE_NUMBER,
    l.STAGE_NAME                                                           AS LEASE_STAGE,
    l.CURRENCY_CODE,
    l.MONTHLY_RENT,
    l.ANNUAL_RENT,
    l.LANDLORD,
    l.COMMENCEMENT_DATE,
    l.EXPIRY_DATE,
    mo.LATEST_EVENT_AT_UTC
FROM monthly_occ AS mo
INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
    ON mo.FLOOR_ID = f.FLOOR_ID
INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
    ON f.BUILDING_ID = b.BUILDING_ID
LEFT JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm
    ON f.FLOOR_ID = sm.FLOOR_ID
   AND sm.IS_CURRENT = TRUE
LEFT JOIN WORKPLACE_DEV.SEMANTIC.V_LEASES_CANONICAL AS l
    ON f.FLOOR_ID = l.FLOOR_ID;

SHOW VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;
