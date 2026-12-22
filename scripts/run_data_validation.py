"""Unified Upstream & Downstream Data Validation Runner (WS1 / WS3 / WS5).

Deploys (optional) and runs the Snowflake upstream RAW quarantine checks,
midstream RAW<->CURATED reconciliation checks, and downstream Semantic View /
Freshness SLA checks on WH_WORKPLACE_ETL_XS, then prints results and
RM_WORKPLACE_POC credit consumption.

Usage:
    python scripts/run_data_validation.py --deploy
    python scripts/run_data_validation.py --label POST_BULK_CHECK
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_WS4 = ROOT / "ws4_agents_search" / "scripts"
sys.path.insert(0, str(SCRIPTS_WS4))

load_dotenv(ROOT / "ws4_agents_search" / ".env", override=True)
import local_trial_agent as agent  # noqa: E402


def _execute_sql_file(role: str, sql_path: Path) -> None:
    sql_text = sql_path.read_text(encoding="utf-8")
    conn = agent.connect_snowflake(role)
    try:
        for cur in conn.execute_string(sql_text):
            cur.fetchall()
    finally:
        conn.close()


def _get_credit_snapshot(conn) -> dict[str, str]:
    with conn.cursor() as cur:
        cur.execute("SHOW RESOURCE MONITORS LIKE 'RM_WORKPLACE_POC'")
        cols = [d[0] for d in cur.description]
        row = cur.fetchone()
        if not row:
            return {}
        d = dict(zip(cols, row))
        return {
            "quota": str(d.get("credit_quota", "")),
            "used": str(d.get("used_credits", "")),
            "remaining": str(d.get("remaining_credits", "")),
        }


def main() -> None:
    parser = argparse.ArgumentParser(description="Run Upstream & Downstream Data Validation Suite")
    parser.add_argument("--deploy", action="store_true", help="Deploy SQL views, table, and procedure first")
    parser.add_argument("--label", default="MANUAL_VALIDATION_RUN", help="Run label for GOVERNANCE.DATA_VALIDATION_LOG")
    parser.add_argument("--sla-minutes", type=int, default=1440, help="Freshness SLA threshold in minutes")
    args = parser.parse_args()

    if args.deploy:
        ws3_sql = ROOT / "ws3_data_freshness" / "sql" / "09_upstream_and_reconciliation_validation.sql"
        ws5_sql = ROOT / "ws5_governance_evaluation" / "sql" / "07_data_validation_suite.sql"
        print(f"[deploy] Running {ws3_sql.name} as ROLE_WS3_DATA...")
        _execute_sql_file("ROLE_WS3_DATA", ws3_sql)
        print(f"[deploy] Running {ws5_sql.name} as ROLE_WS5_GOVERNANCE...")
        _execute_sql_file("ROLE_WS5_GOVERNANCE", ws5_sql)

    conn = agent.connect_snowflake("ROLE_WS1_PLATFORM_ADMIN")
    try:
        credits_before = _get_credit_snapshot(conn)
        with conn.cursor() as cur:
            cur.execute("USE WAREHOUSE WH_WORKPLACE_ETL_XS")
            cur.execute(
                "CALL WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(%s, %s)",
                (args.label, args.sla_minutes),
            )
            summary_raw = cur.fetchone()[0]
            summary = json.loads(summary_raw) if isinstance(summary_raw, str) else summary_raw

            print("\n=== VALIDATION RUN SUMMARY ===")
            print(json.dumps(summary, indent=2))

            cur.execute(
                """
                SELECT LAYER, CHECK_NAME, STATUS, FAILED_COUNT, DETAILS
                FROM WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG
                WHERE RUN_ID = %s
                ORDER BY
                    CASE LAYER WHEN 'UPSTREAM' THEN 1 WHEN 'MIDSTREAM' THEN 2 ELSE 3 END,
                    CHECK_NAME
                """,
                (summary["run_id"],),
            )
            print("\n=== CHECK BREAKDOWN ===")
            for layer, name, status, failed_cnt, details in cur.fetchall():
                print(f"[{layer:10s}] {status:4s} | {name} (failed={failed_cnt}) -> {details}")

        credits_after = _get_credit_snapshot(conn)
        print("\n=== RM_WORKPLACE_POC CREDITS ===")
        print(f"Before: {credits_before} | After: {credits_after}")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
