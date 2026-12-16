"""Unit tests for deterministic SQL lineage extraction (sql_lineage.py)."""

from __future__ import annotations

import sys
from pathlib import Path

_SCRIPTS_DIR = Path(__file__).resolve().parent
if str(_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPTS_DIR))

from sql_lineage import parse_sql_lineage


def test_semantic_view_query() -> None:
    sql = """
    SELECT *
    FROM SEMANTIC_VIEW(
        WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE
        DIMENSIONS
            buildings.building_name,
            floors.floor_name,
            workplace.lease_number
        METRICS
            workplace.utilisation_pct,
            workplace.total_monthly_rent
    )
    WHERE utilisation_pct < 50
    ORDER BY building_name
    """
    res = parse_sql_lineage(sql)
    assert res["output"]["kind"] == "QUERY_OUTPUT"
    assert len(res["source_tables"]) == 1
    src = res["source_tables"][0]
    assert src["name"] == "WORKPLACE_DEV.SEMANTIC.SV_WORKPLACE"
    assert src["object_type"] == "SEMANTIC_VIEW"
    assert "WHERE" in src["usage"]
    assert "WHERE: utilisation_pct < 50" in res["filters"]
    assert "buildings.building_name" in res["output"]["columns"]
    assert "workplace.total_monthly_rent" in res["output"]["columns"]
    assert any(c["output_col"] == "building_name" and c["sources"][0]["column"] == "buildings.building_name" for c in res["column_lineage"])
    assert any(c["name"] == "total_monthly_rent" for c in res["output"]["column_items"])


def test_multi_join_with_cte_and_aggregations() -> None:
    sql = """
    WITH base AS (
        SELECT FLOOR_ID, OCCUPIED_DESK_HOURS, AVAILABLE_DESK_HOURS
        FROM WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY
        WHERE EVENT_DATE_UTC >= '2026-11-01'
    )
    SELECT
        b.BUILDING_NAME,
        f.FLOOR_NAME,
        ROUND(100.0 * SUM(o.OCCUPIED_DESK_HOURS) / NULLIF(SUM(o.AVAILABLE_DESK_HOURS), 0), 2) AS UTIL_PCT
    FROM base o
    INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS f ON o.FLOOR_ID = f.FLOOR_ID
    LEFT JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS b ON f.BUILDING_ID = b.BUILDING_ID
    WHERE b.REGION = 'APAC'
    GROUP BY b.BUILDING_NAME, f.FLOOR_NAME
    ORDER BY UTIL_PCT ASC
    LIMIT 10
    """
    res = parse_sql_lineage(sql)
    names = [t["name"] for t in res["source_tables"]]
    assert "WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY" in names
    assert "WORKPLACE_DEV.REFERENCE.FLOORS" in names
    assert "WORKPLACE_DEV.REFERENCE.BUILDINGS" in names
    # CTE 'base' must not be listed as a physical source table
    assert "base" not in [n.lower() for n in names]
    assert len(res["joins"]) == 2
    assert res["output"]["kind"] == "QUERY_OUTPUT"
    assert "ROUND" in res["aggregations"]["functions"]
    assert "SUM" in res["aggregations"]["functions"]
    assert len(res["intermediate_tables"]) == 1
    assert res["intermediate_tables"][0]["name"] == "BASE"
    assert len(res["edges"]) >= 4
    util_lineage = next(c for c in res["column_lineage"] if c["output_col"] == "UTIL_PCT")
    assert util_lineage["is_derived"] is True
    assert "SUM(o.OCCUPIED_DESK_HOURS)" in util_lineage["expression"]
    src_cols = {(s["table_name"], s["column"]) for s in util_lineage["sources"]}
    assert ("WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY", "OCCUPIED_DESK_HOURS") in src_cols
    assert ("WORKPLACE_DEV.CURATED.DT_OCCUPANCY_HOURLY", "AVAILABLE_DESK_HOURS") in src_cols
    inter_cols = {(i["table_name"], i["column"]) for i in util_lineage["intermediates"]}
    assert ("BASE", "OCCUPIED_DESK_HOURS") in inter_cols
    assert ("BASE", "AVAILABLE_DESK_HOURS") in inter_cols


def test_write_query_detects_target_table() -> None:
    sql = """
    INSERT INTO WORKPLACE_DEV.CURATED.LEASE_RENT_HISTORY
    SELECT l.LEASE_NUMBER, l.MONTHLY_RENT
    FROM WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT l
    WHERE l.STAGE_NAME = 'ACTIVE'
    """
    res = parse_sql_lineage(sql)
    assert res["output"]["kind"] == "TARGET_TABLE"
    assert res["output"]["label"] == "WORKPLACE_DEV.CURATED.LEASE_RENT_HISTORY"
    assert res["source_tables"][0]["name"] == "WORKPLACE_DEV.CURATED.DT_LEASES_CURRENT"


if __name__ == "__main__":
    test_semantic_view_query()
    test_multi_join_with_cte_and_aggregations()
    test_write_query_detects_target_table()
    print("All sql_lineage tests PASSED.")
