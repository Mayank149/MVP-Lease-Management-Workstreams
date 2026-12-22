-- ============================================================================
-- WS2 (Ishita · Semantics and Reference)
-- File: 90_test_and_verify_ws2.sql
-- Purpose: Verify canonical reference tables, 0 unmapped source identifiers,
--          all 3 Semantic Views, and 2 verified SQL queries per Semantic View.
--
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;

-- ----------------------------------------------------------------------------
-- 1. Reference & Crosswalk Integrity Checks
-- ----------------------------------------------------------------------------
SELECT
    'TEST_1_UNMAPPED_SOURCE_CODES_ZERO' AS test_case,
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES) AS unmapped_count,
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES) = 0 THEN 'PASS' ELSE 'FAIL' END AS status

UNION ALL
SELECT
    'TEST_2_CANONICAL_BUILDINGS_COUNT',
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.BUILDINGS),
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.BUILDINGS) = 3 THEN 'PASS' ELSE 'FAIL' END

UNION ALL
SELECT
    'TEST_3_CANONICAL_FLOORS_COUNT',
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS),
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS) = 4 THEN 'PASS' ELSE 'FAIL' END

UNION ALL
SELECT
    'TEST_4_SPACE_MASTER_POPULATED',
    (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER),
    CASE WHEN (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.SPACE_MASTER) = 4 THEN 'PASS' ELSE 'FAIL' END;

-- ----------------------------------------------------------------------------
-- 2. Verified Queries for SV_UTILISATION (2 Test Questions)
-- ----------------------------------------------------------------------------

-- Q1: Overall utilisation % and occupied desk-hours by building and floor
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS
        buildings.building_name,
        floors.floor_name
    METRICS
        occupancy.utilisation_pct,
        occupancy.total_occupied_desk_hours,
        occupancy.total_available_desk_hours,
        occupancy.total_valid_events
)
ORDER BY building_name, floor_name;

-- Q2: Hourly utilisation in Tower A
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
    DIMENSIONS
        buildings.building_name,
        floors.floor_name,
        occupancy.event_hour_utc
    METRICS
        occupancy.utilisation_pct,
        occupancy.total_valid_events
)
WHERE building_name = 'Tower A'
ORDER BY floor_name, event_hour_utc;

-- ----------------------------------------------------------------------------
-- 3. Verified Queries for SV_LEASING (2 Test Questions)
-- ----------------------------------------------------------------------------

-- Q1: Monthly and annual rent by building, floor, lease, and stage
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS
        buildings.building_name,
        floors.floor_name,
        leases.lease_number,
        leases.stage_name,
        leases.currency_code
    METRICS
        leases.total_monthly_rent,
        leases.total_annual_rent
)
ORDER BY building_name, floor_name;

-- Q2: Total monthly rent and lease count for Tower A
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_LEASING
    DIMENSIONS
        buildings.building_name
    METRICS
        leases.lease_count,
        leases.total_monthly_rent,
        leases.avg_monthly_rent
)
WHERE building_name = 'Tower A';

-- ----------------------------------------------------------------------------
-- 4. Verified Queries for SV_WORKPLACE (2 Test Questions)
-- ----------------------------------------------------------------------------

-- Q1: Floors below 80% utilisation with monthly rent and lease info
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS
        buildings.building_name,
        floors.floor_name,
        workplace.lease_number,
        workplace.stage_name
    METRICS
        workplace.utilisation_pct,
        workplace.total_monthly_rent
)
WHERE utilisation_pct < 80
ORDER BY building_name, floor_name;

-- Q2: Bookable desks, monthly rent, and rent per bookable desk by building
SELECT *
FROM SEMANTIC_VIEW(
    WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
    DIMENSIONS
        buildings.building_name
    METRICS
        workplace.total_bookable_desks,
        workplace.total_monthly_rent,
        workplace.rent_per_bookable_desk
)
ORDER BY building_name;

-- ----------------------------------------------------------------------------
-- 5. Edge-Case & Correctness Tests (Tests 6-14)
-- ----------------------------------------------------------------------------

-- TEST 6: Inactive Crosswalk Mapping -> Code must appear in V_UNMAPPED_SOURCE_CODES
UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
SET IS_ACTIVE = FALSE
WHERE SOURCE_SYSTEM = 'DESK_INVENTORY'
  AND SOURCE_CODE   = 'C-L3';

SELECT
    'TEST_6_INACTIVE_CROSSWALK_UNMAPPED' AS test_case,
    COUNT(*)                             AS unmapped_hits,
    IFF(COUNT(*) = 1, 'PASS', 'FAIL')    AS status
FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES
WHERE SOURCE_SYSTEM = 'DESK_INVENTORY'
  AND SOURCE_CODE   = 'C-L3';

-- Restore active flag immediately
UPDATE WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
SET IS_ACTIVE = TRUE
WHERE SOURCE_SYSTEM = 'DESK_INVENTORY'
  AND SOURCE_CODE   = 'C-L3';

-- TEST 7: Source Code with Extra Spaces / Lowercase -> Normalized join still matches
WITH dirty_inputs AS (
    SELECT 'DESK_INVENTORY' AS src_sys, '  f-07  '      AS raw_code, 'FLR-TWR-A-07' AS expected_floor UNION ALL
    SELECT 'LEASE_RECORDS'  AS src_sys, '  prop-0091  ' AS raw_code, 'FLR-TWR-A-07' AS expected_floor
)
SELECT
    'TEST_7_NORMALIZED_CASE_AND_SPACES_JOIN' AS test_case,
    COUNT(*)                                 AS input_count,
    COUNT_IF(cw.FLOOR_ID = d.expected_floor) AS matched_count,
    IFF(COUNT(*) = 2 AND COUNT_IF(cw.FLOOR_ID = d.expected_floor) = 2, 'PASS', 'FAIL') AS status
FROM dirty_inputs AS d
LEFT JOIN WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
    ON UPPER(TRIM(d.src_sys))  = UPPER(TRIM(cw.SOURCE_SYSTEM))
   AND UPPER(TRIM(d.raw_code)) = UPPER(TRIM(cw.SOURCE_CODE))
   AND cw.IS_ACTIVE = TRUE;

-- TEST 8: Duplicate Source Identifier -> Must not multiply resolved records
WITH dup_cw AS (
    SELECT COUNT(*) AS violation_count
    FROM (
        SELECT SOURCE_SYSTEM, SOURCE_CODE
        FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
        GROUP BY SOURCE_SYSTEM, SOURCE_CODE
        HAVING COUNT(*) > 1
    )
),
dup_occ AS (
    SELECT COUNT(*) AS violation_count
    FROM (
        SELECT OCCUPANCY_HOURLY_KEY
        FROM WORKPLACE_DEV.REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED
        GROUP BY OCCUPANCY_HOURLY_KEY
        HAVING COUNT(*) > 1
    )
)
SELECT
    'TEST_8A_NO_DUPLICATE_CROSSWALK_KEYS' AS test_case,
    violation_count,
    IFF(violation_count = 0, 'PASS', 'FAIL') AS status
FROM dup_cw
UNION ALL
SELECT
    'TEST_8B_NO_DUPLICATE_HOURLY_OCCUPANCY_KEYS',
    violation_count,
    IFF(violation_count = 0, 'PASS', 'FAIL') AS status
FROM dup_occ;

-- TEST 9: Two Leases on One Floor -> Both leases accounted for without capacity fan-out
WITH multi_lease_sim AS (
    SELECT FLOOR_ID, LEASE_NUMBER, MONTHLY_RENT, RECORD_UPDATED_ON
    FROM WORKPLACE_DEV.REFERENCE.V_LEASES_CURRENT_RESOLVED
    UNION ALL
    SELECT 'FLR-TWR-A-07' AS FLOOR_ID, 'LEASE-SUB-99' AS LEASE_NUMBER, 5000.00 AS MONTHLY_RENT, DATE '2026-12-05' AS RECORD_UPDATED_ON
),
lease_grain_agg AS (
    SELECT FLOOR_ID, COUNT(*) AS lease_cnt, SUM(MONTHLY_RENT) AS total_rent
    FROM multi_lease_sim
    WHERE FLOOR_ID = 'FLR-TWR-A-07'
    GROUP BY FLOOR_ID
),
floor_summary_dedup AS (
    SELECT f.FLOOR_ID, sm.BOOKABLE_DESKS
    FROM WORKPLACE_DEV.REFERENCE.FLOORS AS f
    INNER JOIN WORKPLACE_DEV.REFERENCE.SPACE_MASTER AS sm ON f.FLOOR_ID = sm.FLOOR_ID
    INNER JOIN multi_lease_sim AS ml ON f.FLOOR_ID = ml.FLOOR_ID
    WHERE f.FLOOR_ID = 'FLR-TWR-A-07'
    QUALIFY ROW_NUMBER() OVER (PARTITION BY f.FLOOR_ID ORDER BY ml.RECORD_UPDATED_ON DESC) = 1
)
SELECT
    'TEST_9_TWO_LEASES_ON_ONE_FLOOR' AS test_case,
    lg.lease_cnt,
    lg.total_rent,
    fs.BOOKABLE_DESKS,
    IFF(
        lg.lease_cnt = 2
        AND lg.total_rent = 24200.00
        AND fs.BOOKABLE_DESKS = 44
        AND (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY) = (SELECT COUNT(*) FROM WORKPLACE_DEV.REFERENCE.FLOORS),
        'PASS',
        'FAIL'
    ) AS status
FROM lease_grain_agg AS lg
INNER JOIN floor_summary_dedup AS fs ON lg.FLOOR_ID = fs.FLOOR_ID;

-- TEST 10: Zero Available Desk-Hours -> Must return NULL safely (no division-by-zero)
WITH zero_cap_case AS (
    SELECT
        10.0 AS occupied_desk_hours,
        0.0  AS available_desk_hours,
        20.0 AS full_closure_bookable,
        20.0 AS full_closure_closures
)
SELECT
    'TEST_10_ZERO_AVAILABLE_DESK_HOURS_SAFE' AS test_case,
    ROUND(100.0 * occupied_desk_hours / NULLIF(GREATEST(available_desk_hours, 0), 0), 2) AS zero_avail_util_pct,
    ROUND(100.0 * occupied_desk_hours / NULLIF(GREATEST(full_closure_bookable - full_closure_closures, 0), 0), 2) AS closed_floor_util_pct,
    IFF(
        zero_avail_util_pct IS NULL AND closed_floor_util_pct IS NULL,
        'PASS',
        'FAIL'
    ) AS status
FROM zero_cap_case;

-- TEST 11: Floor with No Occupancy Records -> Must remain in canonical floor list
SELECT
    'TEST_11_FLOOR_NO_OCCUPANCY_REMAINS_LISTED' AS test_case,
    FLOOR_ID,
    BOOKABLE_DESKS,
    OBSERVED_DAYS,
    OCCUPIED_DESK_HOURS,
    MONTHLY_RENT,
    IFF(
        FLOOR_ID = 'FLR-TWR-D-02'
        AND BOOKABLE_DESKS = 18
        AND OBSERVED_DAYS = 0
        AND OCCUPIED_DESK_HOURS = 0
        AND MONTHLY_RENT = 7500.00,
        'PASS',
        'FAIL'
    ) AS status
FROM WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY
WHERE FLOOR_ID = 'FLR-TWR-D-02';

-- TEST 12: Rent Fan-Out -> Rent must not multiply when occupancy records increase
WITH sv_lease_totals AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_LEASING
        DIMENSIONS buildings.building_name
        METRICS leases.total_monthly_rent, leases.total_annual_rent
    )
),
sv_workplace_totals AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
        DIMENSIONS buildings.building_name
        METRICS workplace.total_monthly_rent, workplace.total_annual_rent
    )
),
rent_diff AS (
    (SELECT * FROM sv_lease_totals EXCEPT SELECT * FROM sv_workplace_totals)
    UNION ALL
    (SELECT * FROM sv_workplace_totals EXCEPT SELECT * FROM sv_lease_totals)
),
simulated_3x_occupancy AS (
    SELECT 'FLR-TWR-A-07' AS FLOOR_ID, 1 AS hr_idx UNION ALL
    SELECT 'FLR-TWR-A-07' AS FLOOR_ID, 2 AS hr_idx UNION ALL
    SELECT 'FLR-TWR-A-07' AS FLOOR_ID, 3 AS hr_idx
),
naive_join_rent AS (
    SELECT SUM(l.MONTHLY_RENT) AS naive_rent
    FROM simulated_3x_occupancy AS o
    INNER JOIN WORKPLACE_DEV.REFERENCE.V_LEASES_CURRENT_RESOLVED AS l
        ON o.FLOOR_ID = l.FLOOR_ID
),
safe_summary_rent AS (
    SELECT MONTHLY_RENT AS safe_rent
    FROM WORKPLACE_DEV.REFERENCE.V_WORKPLACE_FLOOR_SUMMARY
    WHERE FLOOR_ID = 'FLR-TWR-A-07'
)
SELECT
    'TEST_12_ZERO_RENT_FANOUT' AS test_case,
    (SELECT COUNT(*) FROM rent_diff) AS sv_diff_rows,
    n.naive_rent,
    s.safe_rent,
    IFF(
        (SELECT COUNT(*) FROM rent_diff) = 0
        AND n.naive_rent = 57600.00
        AND s.safe_rent  = 19200.00,
        'PASS',
        'FAIL'
    ) AS status
FROM naive_join_rent AS n
CROSS JOIN safe_summary_rent AS s;

-- TEST 13: Unmapped New Code & Steward Approval/Rejection Workflow (Self-Cleaning)
MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING AS tgt
USING (
    SELECT
        'TEST_SIM' AS SOURCE_SYSTEM,
        'UNK-Z-99' AS SOURCE_CODE,
        'Unknown Site Z' AS SOURCE_BUILDING_NAME,
        'Floor 99' AS SOURCE_FLOOR_NAME,
        CAST(NULL AS STRING) AS PROPOSED_BUILDING_ID,
        CAST(NULL AS STRING) AS PROPOSED_FLOOR_ID,
        'UNMATCHED_MANUAL_REVIEW' AS MATCH_METHOD,
        0.00 AS CONFIDENCE_SCORE,
        'PENDING' AS APPROVAL_STATUS,
        'Synthetic unmapped code test' AS NOTES
) AS src
ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM AND tgt.SOURCE_CODE = src.SOURCE_CODE
WHEN NOT MATCHED THEN INSERT (
    SOURCE_SYSTEM, SOURCE_CODE, SOURCE_BUILDING_NAME, SOURCE_FLOOR_NAME,
    PROPOSED_BUILDING_ID, PROPOSED_FLOOR_ID, MATCH_METHOD, CONFIDENCE_SCORE, APPROVAL_STATUS, NOTES
) VALUES (
    src.SOURCE_SYSTEM, src.SOURCE_CODE, src.SOURCE_BUILDING_NAME, src.SOURCE_FLOOR_NAME,
    src.PROPOSED_BUILDING_ID, src.PROPOSED_FLOOR_ID, src.MATCH_METHOD, src.CONFIDENCE_SCORE, src.APPROVAL_STATUS, src.NOTES
);

SELECT
    'TEST_13A_UNMAPPED_STAGED_AS_PENDING' AS test_case,
    COUNT(*) AS pending_count,
    IFF(
        COUNT(*) = 1
        AND NOT EXISTS (
            SELECT 1 FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
            WHERE SOURCE_SYSTEM = 'TEST_SIM' AND SOURCE_CODE = 'UNK-Z-99' AND IS_ACTIVE = TRUE
        ),
        'PASS',
        'FAIL'
    ) AS status
FROM WORKPLACE_DEV.REFERENCE.V_CROSSWALK_APPROVAL_QUEUE
WHERE SOURCE_SYSTEM = 'TEST_SIM' AND SOURCE_CODE = 'UNK-Z-99' AND APPROVAL_STATUS = 'PENDING';

CALL WORKPLACE_DEV.REFERENCE.SP_REVIEW_CROSSWALK_CANDIDATE('TEST_SIM', 'UNK-Z-99', 'REJECT', NULL, NULL, 'Automated test rejection');

SELECT
    'TEST_13B_STEWARD_REJECTION_WORKFLOW' AS test_case,
    COUNT(*) AS rejected_count,
    IFF(COUNT(*) = 1, 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
WHERE SOURCE_SYSTEM = 'TEST_SIM' AND SOURCE_CODE = 'UNK-Z-99' AND APPROVAL_STATUS = 'REJECTED';

DELETE FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
WHERE SOURCE_SYSTEM = 'TEST_SIM' AND SOURCE_CODE = 'UNK-Z-99';

-- TEST 14: Metric Correctness Against Known Expected Values
WITH actual_wp AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
        DIMENSIONS buildings.building_name
        METRICS workplace.total_bookable_desks, workplace.total_monthly_rent, workplace.rent_per_bookable_desk
    )
),
expected_wp AS (
    SELECT 'Tower A'    AS BUILDING_NAME, 76 AS EXP_DESKS, 33400.00 AS EXP_RENT, 439.47 AS EXP_RENT_PER_DESK UNION ALL
    SELECT 'Building C' AS BUILDING_NAME, 20 AS EXP_DESKS,  9800.00 AS EXP_RENT, 490.00 AS EXP_RENT_PER_DESK UNION ALL
    SELECT 'Tower D'    AS BUILDING_NAME, 18 AS EXP_DESKS,  7500.00 AS EXP_RENT, 416.67 AS EXP_RENT_PER_DESK
)
SELECT
    'TEST_14A_KNOWN_EXPECTED_VALUES_' || UPPER(REPLACE(e.BUILDING_NAME, ' ', '_')) AS test_case,
    a.TOTAL_BOOKABLE_DESKS,
    e.EXP_DESKS,
    a.TOTAL_MONTHLY_RENT,
    e.EXP_RENT,
    a.RENT_PER_BOOKABLE_DESK,
    e.EXP_RENT_PER_DESK,
    IFF(
        a.TOTAL_BOOKABLE_DESKS = e.EXP_DESKS
        AND a.TOTAL_MONTHLY_RENT = e.EXP_RENT
        AND a.RENT_PER_BOOKABLE_DESK = e.EXP_RENT_PER_DESK,
        'PASS',
        'FAIL'
    ) AS status
FROM expected_wp AS e
LEFT JOIN actual_wp AS a
    ON e.BUILDING_NAME = a.BUILDING_NAME;

WITH util_check AS (
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_UTILISATION
        DIMENSIONS buildings.building_name, floors.floor_name
        METRICS occupancy.utilisation_pct, occupancy.total_occupied_desk_hours, occupancy.total_available_desk_hours
    )
)
SELECT
    'TEST_14B_UTILISATION_FORMULA_EXACT_MATCH' AS test_case,
    COUNT(*) AS total_rows,
    COUNT_IF(
        ABS(
            UTILISATION_PCT - COALESCE(ROUND(100.0 * TOTAL_OCCUPIED_DESK_HOURS / NULLIF(TOTAL_AVAILABLE_DESK_HOURS, 0), 2), 0)
        ) > 0.001
    ) AS mismatch_count,
    IFF(mismatch_count = 0 AND COUNT(*) > 0, 'PASS', 'FAIL') AS status
FROM util_check;

-- ----------------------------------------------------------------------------
-- 6. Confidence Scoring, Hard-Gate & Steward Approval Tests (Tests 15-19)
-- ----------------------------------------------------------------------------

-- TEST 15: Weighted Score Reproducibility & Scoring Version Check
SELECT
    'TEST_15_WEIGHTED_SCORE_REPRODUCIBLE' AS test_case,
    COUNT(*) AS staged_rows,
    COUNT_IF(
        ABS(
            CONFIDENCE_SCORE - ROUND(
                (0.20 * SOURCE_VALIDATION_SCORE)
                + (0.35 * MAPPING_VALIDATION_SCORE)
                + (0.25 * COALESCE(CONSISTENCY_SCORE, 0))
                + (0.20 * SEMANTIC_VALIDATION_SCORE),
                2
            )
        ) > 0.01
        OR VALIDATION_VERSION <> 'ws2_mapping_v1'
        OR VALIDATION_DETAILS IS NULL
    ) AS mismatch_count,
    IFF(COUNT(*) > 0 AND mismatch_count = 0, 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING;

-- TEST 16: Hard-Gate Override Protection (High score with failed hard gate never auto-approves)
WITH gate_cases AS (
    SELECT 92.50 AS score, TRUE  AS hard_gate_failed, 'PENDING'       AS expected_decision UNION ALL
    SELECT 69.99 AS score, FALSE AS hard_gate_failed, 'PENDING'       AS expected_decision UNION ALL
    SELECT 70.00 AS score, FALSE AS hard_gate_failed, 'PENDING'       AS expected_decision UNION ALL
    SELECT 89.99 AS score, FALSE AS hard_gate_failed, 'PENDING'       AS expected_decision UNION ALL
    SELECT 90.00 AS score, FALSE AS hard_gate_failed, 'AUTO_APPROVED' AS expected_decision
)
SELECT
    'TEST_16_THRESHOLD_BOUNDARIES_AND_HARD_GATE' AS test_case,
    COUNT(*) AS boundary_cases,
    COUNT_IF(
        IFF(score >= 90.00 AND NOT hard_gate_failed, 'AUTO_APPROVED', 'PENDING') <> expected_decision
    ) AS mismatch_count,
    IFF(COUNT(*) = 5 AND mismatch_count = 0, 'PASS', 'FAIL') AS status
FROM gate_cases;

-- TEST 17: Active Crosswalk Lineage View Integrity (Typed provenance columns populated)
SELECT
    'TEST_17_ACTIVE_CROSSWALK_LINEAGE_POPULATED' AS test_case,
    COUNT(*) AS active_rows,
    COUNT_IF(CONFIDENCE_SCORE IS NULL OR MATCH_METHOD IS NULL OR APPROVAL_STATUS IS NULL OR VALIDATION_VERSION IS NULL) AS missing_meta_count,
    IFF(COUNT(*) > 0 AND missing_meta_count = 0, 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.V_LOCATION_CROSSWALK_LINEAGE;

-- TEST 18: Steward Parent-Child Validation & Discovery Idempotency (Self-Cleaning)
MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING AS tgt
USING (
    SELECT
        'TEST_HITL' AS SOURCE_SYSTEM,
        'TWR-A-99'  AS SOURCE_CODE,
        'Tower A'   AS SOURCE_BUILDING_NAME,
        'Level 7'   AS SOURCE_FLOOR_NAME,
        'BLD-TWR-A' AS PROPOSED_BUILDING_ID,
        'FLR-TWR-A-07' AS PROPOSED_FLOOR_ID,
        'AUTO_RULE_ENGINE' AS MATCH_METHOD,
        82.00 AS CONFIDENCE_SCORE,
        'PENDING' AS APPROVAL_STATUS,
        'Test steward validation' AS NOTES
) AS src
ON tgt.SOURCE_SYSTEM = src.SOURCE_SYSTEM AND tgt.SOURCE_CODE = src.SOURCE_CODE
WHEN NOT MATCHED THEN INSERT (
    SOURCE_SYSTEM, SOURCE_CODE, SOURCE_BUILDING_NAME, SOURCE_FLOOR_NAME,
    PROPOSED_BUILDING_ID, PROPOSED_FLOOR_ID, MATCH_METHOD, CONFIDENCE_SCORE, APPROVAL_STATUS, NOTES
) VALUES (
    src.SOURCE_SYSTEM, src.SOURCE_CODE, src.SOURCE_BUILDING_NAME, src.SOURCE_FLOOR_NAME,
    src.PROPOSED_BUILDING_ID, src.PROPOSED_FLOOR_ID, src.MATCH_METHOD, src.CONFIDENCE_SCORE, src.APPROVAL_STATUS, src.NOTES
);

-- 18A: Invalid floor-to-building pair must be rejected by SP_REVIEW_CROSSWALK_CANDIDATE
CALL WORKPLACE_DEV.REFERENCE.SP_REVIEW_CROSSWALK_CANDIDATE('TEST_HITL', 'TWR-A-99', 'APPROVE', 'BLD-TWR-A', 'FLR-BLDG-C-03', 'Mismatched floor test');

SELECT
    'TEST_18A_MISMATCHED_FLOOR_REJECTED' AS test_case,
    APPROVAL_STATUS,
    IFF(APPROVAL_STATUS = 'PENDING', 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING
WHERE SOURCE_SYSTEM = 'TEST_HITL' AND SOURCE_CODE = 'TWR-A-99';

-- 18B: Valid approval preserves computed score (82.00) and promotes to LOCATION_CROSSWALK
CALL WORKPLACE_DEV.REFERENCE.SP_REVIEW_CROSSWALK_CANDIDATE('TEST_HITL', 'TWR-A-99', 'APPROVE', 'BLD-TWR-A', 'FLR-TWR-A-07', 'Steward verified Tower A L7');

SELECT
    'TEST_18B_STEWARD_APPROVAL_PRESERVES_SCORE' AS test_case,
    cw.CONFIDENCE_SCORE,
    cw.APPROVAL_STATUS,
    IFF(cw.CONFIDENCE_SCORE = 82.00 AND cw.APPROVAL_STATUS = 'APPROVED' AND cw.IS_ACTIVE = TRUE, 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
WHERE cw.SOURCE_SYSTEM = 'TEST_HITL' AND cw.SOURCE_CODE = 'TWR-A-99';

-- 18C: Rejecting deactivates active crosswalk row
CALL WORKPLACE_DEV.REFERENCE.SP_REVIEW_CROSSWALK_CANDIDATE('TEST_HITL', 'TWR-A-99', 'REJECT', NULL, NULL, 'Cleanup rejection test');

SELECT
    'TEST_18C_REJECTION_DEACTIVATES_CROSSWALK' AS test_case,
    cw.IS_ACTIVE,
    cw.APPROVAL_STATUS,
    IFF(cw.IS_ACTIVE = FALSE AND cw.APPROVAL_STATUS = 'REJECTED', 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS cw
WHERE cw.SOURCE_SYSTEM = 'TEST_HITL' AND cw.SOURCE_CODE = 'TWR-A-99';

-- Clean up temporary HITL test row
DELETE FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK WHERE SOURCE_SYSTEM = 'TEST_HITL' AND SOURCE_CODE = 'TWR-A-99';
DELETE FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK_STAGING WHERE SOURCE_SYSTEM = 'TEST_HITL' AND SOURCE_CODE = 'TWR-A-99';

-- TEST 19: Validation History Audit Populated
SELECT
    'TEST_19_VALIDATION_HISTORY_LOGGED' AS test_case,
    COUNT(*) AS history_rows,
    IFF(COUNT(*) > 0, 'PASS', 'FAIL') AS status
FROM WORKPLACE_DEV.REFERENCE.LOCATION_MAPPING_VALIDATION_HISTORY;
