"""Pre-ingestion completeness gate for lease documents (default threshold: 10% missing)."""

from __future__ import annotations

import json
import re
import uuid
from typing import Any

EXPECTED_FIELDS = (
    "lease_reference",
    "premises",
    "building",
    "floor",
    "currency",
    "monthly_rent",
    "commencement_date",
    "expiry_date",
    "rent_review",
    "premises_description",
)


def _extract_field(pattern: str, text: str) -> str:
    m = re.search(pattern, text, flags=re.IGNORECASE | re.MULTILINE)
    return m.group(1).strip() if m and m.group(1) else ""


def validate_lease_document(content_text: str, threshold_pct: float = 10.0) -> dict[str, Any]:
    """Check extracted lease fields and reject documents with >= threshold_pct missing."""
    text = content_text or ""
    missing: list[str] = []

    lease_ref = _extract_field(r"Lease reference:\s*([^\r\n]+)", text)
    if not lease_ref:
        missing.append("lease_reference")

    premises = _extract_field(r"Premises:\s*([^\r\n]+)", text)
    if not premises:
        missing.extend(["premises", "building", "floor"])
    else:
        parts = [p.strip() for p in premises.split(",")]
        if len(parts) < 1 or not parts[0]:
            missing.append("building")
        if len(parts) < 2 or not parts[1]:
            missing.append("floor")

    currency = _extract_field(r"Monthly rent:\s*([A-Z]{3})\s+[0-9,]+", text)
    if not currency:
        missing.append("currency")

    rent_str = _extract_field(r"Monthly rent:\s*[A-Z]{3}\s+([0-9,]+\.?[0-9]*)", text).replace(",", "")
    try:
        rent_ok = float(rent_str) > 0
    except ValueError:
        rent_ok = False
    if not rent_ok:
        missing.append("monthly_rent")

    if not _extract_field(r"Commencement date:\s*([^\r\n]+)", text):
        missing.append("commencement_date")

    if not _extract_field(r"Expiry date:\s*([^\r\n]+)", text):
        missing.append("expiry_date")

    rent_review = ""
    if "Rent review:" in text:
        after_rr = text.split("Rent review:", 1)[1]
        rent_review = after_rr.split("Premises description:", 1)[0].strip()
    if not rent_review:
        missing.append("rent_review")

    premises_desc = ""
    if "Premises description:" in text:
        premises_desc = text.split("Premises description:", 1)[1].strip()
    if not premises_desc:
        missing.append("premises_description")

    total = len(EXPECTED_FIELDS)
    missing_cnt = len(missing)
    missing_pct = round(100.0 * missing_cnt / total, 2)
    accepted = missing_pct < threshold_pct

    return {
        "accepted": accepted,
        "missing_pct": missing_pct,
        "threshold_pct": threshold_pct,
        "missing_fields": missing,
        "missing_field_count": missing_cnt,
        "total_expected_fields": total,
    }


def log_document_rejection(
    cur,
    file_name: str,
    source_path: str,
    validation: dict[str, Any],
) -> str:
    """Persist a blocked document record in GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS."""
    rejection_id = f"REJ-{uuid.uuid4()}"
    missing_fields_json = json.dumps(validation["missing_fields"])
    reason = (
        f"Blocked from database: {validation['missing_pct']:.2f}% of required fields missing "
        f"(threshold {validation['threshold_pct']:.2f}%). "
        f"Missing: {', '.join(validation['missing_fields'])}"
    )
    cur.execute(
        """
        INSERT INTO WORKPLACE_DEV.GOVERNANCE.DOCUMENT_INGESTION_REJECTIONS (
            REJECTION_ID, FILE_NAME, SOURCE_STAGE_OR_PATH,
            MISSING_PCT, THRESHOLD_PCT, MISSING_FIELDS,
            TOTAL_EXPECTED_FIELDS, MISSING_FIELD_COUNT,
            STATUS, REASON
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, 'REJECTED_NOT_WRITTEN_TO_DB', %s)
        """,
        (
            rejection_id,
            file_name,
            source_path,
            validation["missing_pct"],
            validation["threshold_pct"],
            missing_fields_json,
            validation["total_expected_fields"],
            validation["missing_field_count"],
            reason,
        ),
    )
    return rejection_id
