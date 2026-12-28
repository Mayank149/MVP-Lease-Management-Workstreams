"""Authoritative WS2 4-dimension confidence scoring and hard-gate validation engine."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any

SCORING_VERSION = "ws2_confidence_v2"

DEFAULT_WEIGHTS: dict[str, float] = {
    "mapping_evidence": 0.40,
    "source_validity": 0.20,
    "cross_source_consistency": 0.25,
    "semantic_integrity": 0.15,
}

DEFAULT_THRESHOLDS: dict[str, float] = {
    "auto_approve_min": 90.0,
    "human_review_min": 70.0,
}

DOWNSTREAM_IMPACT_BY_SOURCE: dict[str, dict[str, list[str]]] = {
    "DESK_INVENTORY": {
        "resolved_views": ["REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED", "REFERENCE.V_OCCUPANCY_DAILY_RESOLVED", "REFERENCE.V_WORKPLACE_FLOOR_SUMMARY"],
        "semantic_views": ["SEMANTIC.SV_UTILISATION", "SEMANTIC.SV_WORKPLACE"],
    },
    "SENSOR_READING": {
        "resolved_views": ["REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED", "REFERENCE.V_OCCUPANCY_DAILY_RESOLVED", "REFERENCE.V_WORKPLACE_FLOOR_SUMMARY"],
        "semantic_views": ["SEMANTIC.SV_UTILISATION", "SEMANTIC.SV_WORKPLACE"],
    },
    "SPACE_MASTER": {
        "resolved_views": ["REFERENCE.V_OCCUPANCY_HOURLY_RESOLVED", "REFERENCE.V_OCCUPANCY_DAILY_RESOLVED", "REFERENCE.V_WORKPLACE_FLOOR_SUMMARY"],
        "semantic_views": ["SEMANTIC.SV_UTILISATION", "SEMANTIC.SV_WORKPLACE"],
    },
    "LEASE_RECORDS": {
        "resolved_views": ["REFERENCE.V_LEASES_CURRENT_RESOLVED", "REFERENCE.V_LEASE_RENT_HISTORY_RESOLVED", "REFERENCE.V_LEASE_STAGE_HISTORY_RESOLVED", "REFERENCE.V_WORKPLACE_FLOOR_SUMMARY"],
        "semantic_views": ["SEMANTIC.SV_LEASING", "SEMANTIC.SV_WORKPLACE"],
    },
    "LEASE_PDF_PARSED": {
        "resolved_views": ["REFERENCE.V_LEASE_DOCUMENTS_RESOLVED"],
        "semantic_views": ["SEMANTIC.SV_LEASING"],
    },
}


@dataclass
class ConfidenceEvaluation:
    """Result of evaluating a WS2 mapping candidate across 4 independent dimensions."""

    mapping_evidence: float | None
    source_validity: float | None
    cross_source_consistency: float | None
    semantic_integrity: float | None
    overall_confidence: float | None
    evaluation_complete: bool
    hard_gate_failed: bool
    failed_checks: list[str] = field(default_factory=list)
    recommended_status: str = "INCOMPLETE_EVALUATION"
    scoring_version: str = SCORING_VERSION
    evaluated_at: str = field(default_factory=lambda: datetime.now(timezone.utc).isoformat())
    weights: dict[str, float] = field(default_factory=lambda: dict(DEFAULT_WEIGHTS))

    def to_dict(self) -> dict[str, Any]:
        return {
            "mapping_evidence": self.mapping_evidence,
            "source_validity": self.source_validity,
            "cross_source_consistency": self.cross_source_consistency,
            "semantic_integrity": self.semantic_integrity,
            "overall_confidence": self.overall_confidence,
            "evaluation_complete": self.evaluation_complete,
            "hard_gate_failed": self.hard_gate_failed,
            "failed_checks": self.failed_checks,
            "recommended_status": self.recommended_status,
            "scoring_version": self.scoring_version,
            "evaluated_at": self.evaluated_at,
            "weights": self.weights,
        }


def compute_mapping_evidence_score(match_method: str | None, has_building: bool, has_floor: bool, rule_quality: float | None = None) -> float | None:
    """Evaluate strength of evidence connecting source identifier to canonical entity."""
    if not match_method:
        return None
    method = match_method.strip().upper()
    if method == "EXACT_MATCH":
        return 95.0 if (has_building and has_floor) else (70.0 if has_building else 30.0)
    if method in {"AUTO_DATA_ENRICHED", "RULE_BASED", "PATTERN_RULE"}:
        base = rule_quality if rule_quality is not None else 88.0
        if has_building and has_floor:
            return min(100.0, float(base))
        if has_building:
            return min(65.0, float(base) * 0.7)
        return 25.0
    if method in {"STEWARD_APPROVED", "MANUAL_APPROVED"}:
        return 92.0 if (has_building and has_floor) else 60.0
    if method in {"UNMATCHED_MANUAL_REVIEW", "UNMATCHED"}:
        return 20.0 if has_building else 0.0
    return 50.0


def compute_source_validity_score(source_system: str | None, source_code: str | None, source_building_name: str | None, source_floor_name: str | None) -> float | None:
    """Evaluate whether source identifiers and metadata fields are present and well-formed."""
    if source_system is None and source_code is None:
        return None
    score = 0.0
    if source_system and source_system.strip():
        score += 30.0
    if source_code and source_code.strip():
        score += 40.0
    if source_building_name and source_building_name.strip():
        score += 15.0
    if source_floor_name and source_floor_name.strip():
        score += 15.0
    return round(score, 2)


def evaluate_candidate(
    *,
    source_system: str | None,
    source_code: str | None,
    source_building_name: str | None,
    source_floor_name: str | None,
    proposed_building_id: str | None,
    proposed_floor_id: str | None,
    match_method: str | None,
    building_exists: bool,
    building_active: bool,
    floor_exists: bool,
    floor_active: bool,
    floor_belongs_to_building: bool,
    conflicting_mappings: bool = False,
    cross_source_support_count: int | None = None,
    rule_quality: float | None = None,
    weights: dict[str, float] | None = None,
    thresholds: dict[str, float] | None = None,
) -> ConfidenceEvaluation:
    """Compute 4-dimension confidence and hard-gate validation without fabricating missing dimensions."""
    w = dict(weights or DEFAULT_WEIGHTS)
    t = dict(thresholds or DEFAULT_THRESHOLDS)
    failed_checks: list[str] = []

    if not source_code or not source_code.strip():
        failed_checks.append("Missing source identifier (SOURCE_CODE)")
    if not proposed_building_id or not building_exists:
        failed_checks.append("Canonical building does not exist")
    elif not building_active:
        failed_checks.append("Canonical building is inactive")

    if not proposed_floor_id or not floor_exists:
        failed_checks.append("Canonical floor does not exist")
    elif not floor_active:
        failed_checks.append("Canonical floor is inactive")
    elif not floor_belongs_to_building:
        failed_checks.append("Floor does not belong to selected building")

    if conflicting_mappings:
        failed_checks.append("Conflicting canonical mappings detected")

    mapping_ev = compute_mapping_evidence_score(
        match_method,
        has_building=bool(proposed_building_id),
        has_floor=bool(proposed_floor_id),
        rule_quality=rule_quality,
    )
    source_val = compute_source_validity_score(source_system, source_code, source_building_name, source_floor_name)

    if cross_source_support_count is None:
        cross_cons = None
    elif cross_source_support_count >= 3:
        cross_cons = 95.0
    elif cross_source_support_count == 2:
        cross_cons = 85.0
    elif cross_source_support_count == 1:
        cross_cons = 70.0
    else:
        cross_cons = 30.0

    if not proposed_building_id or not proposed_floor_id:
        sem_int = 0.0
    elif building_exists and building_active and floor_exists and floor_active and floor_belongs_to_building and not conflicting_mappings:
        sem_int = 100.0
    else:
        sem_int = 20.0

    dims = [mapping_ev, source_val, cross_cons, sem_int]
    evaluation_complete = all(d is not None for d in dims)
    hard_gate_failed = len(failed_checks) > 0

    if not evaluation_complete:
        return ConfidenceEvaluation(
            mapping_evidence=mapping_ev,
            source_validity=source_val,
            cross_source_consistency=cross_cons,
            semantic_integrity=sem_int,
            overall_confidence=None,
            evaluation_complete=False,
            hard_gate_failed=hard_gate_failed,
            failed_checks=failed_checks,
            recommended_status="INCOMPLETE_EVALUATION",
            weights=w,
        )

    overall = round(
        (mapping_ev * w["mapping_evidence"])
        + (source_val * w["source_validity"])
        + (cross_cons * w["cross_source_consistency"])
        + (sem_int * w["semantic_integrity"]),
        2,
    )

    if hard_gate_failed:
        status = "HUMAN_REVIEW_REQUIRED" if overall >= t["human_review_min"] else "UNRESOLVED"
    elif overall >= t["auto_approve_min"]:
        status = "AUTO_APPROVED"
    elif overall >= t["human_review_min"]:
        status = "HUMAN_REVIEW_REQUIRED"
    else:
        status = "UNRESOLVED"

    return ConfidenceEvaluation(
        mapping_evidence=mapping_ev,
        source_validity=source_val,
        cross_source_consistency=cross_cons,
        semantic_integrity=sem_int,
        overall_confidence=overall,
        evaluation_complete=True,
        hard_gate_failed=hard_gate_failed,
        failed_checks=failed_checks,
        recommended_status=status,
        weights=w,
    )


def get_downstream_impact(source_system: str | None) -> dict[str, list[str]]:
    """Return resolved views and semantic views affected by a source system."""
    key = (source_system or "").strip().upper()
    return DOWNSTREAM_IMPACT_BY_SOURCE.get(
        key,
        {"resolved_views": ["REFERENCE.V_WORKPLACE_FLOOR_SUMMARY"], "semantic_views": ["SEMANTIC.SV_WORKPLACE"]},
    )
