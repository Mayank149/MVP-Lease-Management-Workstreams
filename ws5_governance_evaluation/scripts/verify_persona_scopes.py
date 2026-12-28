"""Live, read-only check that each persona and admin role sees exactly its approved data domains.

Signs in with the role credentials in ws4_agents_search/.env and checks the enforced
Snowflake policies directly (no LLM involved). Exits non-zero if any check fails.

    python ws5_governance_evaluation/scripts/verify_persona_scopes.py
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import sys

from dotenv import load_dotenv

_WS4 = Path(__file__).resolve().parents[2] / "ws4_agents_search"
sys.path.insert(0, str(_WS4 / "scripts"))

from local_trial_agent import connect_snowflake  # noqa: E402

_DB = "WORKPLACE_DEV"
_AMOUNT = r"(AUD|NZD|USD|CAD|SGD|HKD|GBP|EUR|CHF|JPY)\\s*[0-9]"
# name -> SQL returning one count
_COUNTS = {
    "rent": f"SELECT COUNT(MONTHLY_RENT) + COUNT(ANNUAL_RENT) FROM {_DB}.CURATED.DT_LEASES_CURRENT",
    "rent history": f"SELECT COUNT(MONTHLY_RENT) FROM {_DB}.CURATED.LEASE_RENT_HISTORY",
    "rent from PDFs": f"SELECT COUNT(MONTHLY_RENT_EXTRACTED) + COUNT(ANNUAL_RENT_EXTRACTED) FROM {_DB}.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED",
    "rent (semantic view)": f"SELECT COUNT(R) FROM (SELECT FLOOR_NAME, AGG(TOTAL_MONTHLY_RENT) AS R FROM {_DB}.SEMANTIC.SV_WORKPLACE GROUP BY FLOOR_NAME)",
    "utilisation": f"SELECT (SELECT COUNT(*) FROM {_DB}.CURATED.DT_OCCUPANCY_EVENTS) + (SELECT COUNT(*) FROM {_DB}.CURATED.DT_OCCUPANCY_HOURLY) + (SELECT COUNT(*) FROM {_DB}.CURATED.DT_OCCUPANCY_DAILY)",
    "utilisation (semantic view)": f"SELECT COUNT(U) FROM (SELECT FLOOR_NAME, AGG(UTILISATION_PCT) AS U FROM {_DB}.SEMANTIC.SV_WORKPLACE GROUP BY FLOOR_NAME)",
    "clause text": f"SELECT COUNT(CHUNK_TEXT) FROM {_DB}.CURATED.DT_LEASE_CHUNKS",
    "document text": f"SELECT COUNT(CONTENT_TEXT) + COUNT(RENT_REVIEW_CLAUSE) FROM {_DB}.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED",
    "amounts in clause text": f"SELECT COUNT_IF(REGEXP_INSTR(CHUNK_TEXT, '{_AMOUNT}') > 0) FROM {_DB}.CURATED.DT_LEASE_CHUNKS",
    "amounts in document text": f"SELECT COUNT_IF(REGEXP_INSTR(CONTENT_TEXT, '{_AMOUNT}') > 0) FROM {_DB}.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED",
    # LEASE-6002 is in EMEA; the persona users are assigned to APAC
    "clauses outside region": f"SELECT COUNT(*) FROM {_DB}.CURATED.DT_LEASE_CHUNKS WHERE LEASE_NUMBER = 'LEASE-6002'",
    "documents outside region": f"SELECT COUNT(*) FROM {_DB}.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED WHERE LEASE_NUMBER = 'LEASE-6002'",
    "clauses for LEASE-5003": f"SELECT COUNT(*) FROM {_DB}.CURATED.DT_LEASE_CHUNKS WHERE LEASE_NUMBER = 'LEASE-5003'",
    "lease dates and terms": f"SELECT COUNT(EXPIRY_DATE) FROM {_DB}.CURATED.DT_LEASES_CURRENT",
}
_CLAUSES = {"clause text", "document text", "clause search", "clauses for LEASE-5003"}
_AMOUNTS = {"amounts in clause text", "amounts in document text"}
_ALL = (set(_COUNTS) | {"clause search"}) - {"clauses outside region", "documents outside region"}
_VISIBLE = {
    # Platform admin and governance: everything, in every region
    "ROLE_WS1_PLATFORM_ADMIN": set(_COUNTS) | {"clause search"},
    "ROLE_WS5_GOVERNANCE": set(_COUNTS) | {"clause search"},
    "ROLE_PERSONA_LEADERSHIP_APAC": _ALL,
    "ROLE_PERSONA_FINANCE": _ALL - _CLAUSES - _AMOUNTS,
    "ROLE_PERSONA_LEGAL": _CLAUSES | {"lease dates and terms"},
}


def check_role(role: str) -> list[tuple[str, str, bool, int]]:
    conn = connect_snowflake(role)
    try:
        found = {name: int(conn.cursor().execute(sql).fetchone()[0] or 0) for name, sql in _COUNTS.items()}
        raw = conn.cursor().execute(
            f"CALL {_DB}.AI.SP_SEARCH_LEASE_CLAUSES('termination', 'LEASE-5001', NULL, TRUE, 5)"
        ).fetchone()[0]
        found["clause search"] = len((json.loads(raw) if isinstance(raw, str) else raw).get("results") or [])
    finally:
        conn.close()
    return [(role, name, name in _VISIBLE[role], count) for name, count in found.items()]


def main() -> int:
    load_dotenv(_WS4 / ".env", override=True)
    failures = 0
    with ThreadPoolExecutor(len(_VISIBLE)) as pool:
        for rows in pool.map(check_role, _VISIBLE):
            for role, name, visible, count in rows:
                ok = (count > 0) == visible
                failures += not ok
                print(f"{'PASS' if ok else 'FAIL'}  {role:<30} {name:<28} expected={'visible' if visible else 'blocked':<8} count={count}")
    print(f"\n{failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
