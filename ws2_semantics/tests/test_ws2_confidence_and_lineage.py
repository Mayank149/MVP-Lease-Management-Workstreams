"""Unit tests for WS2 4-dimension confidence scoring, hard gates, and downstream lineage."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ws4_agents_search" / "scripts"))

from ws2_confidence import evaluate_candidate, get_downstream_impact


def test_exact_match_independent_dimensions():
    res = evaluate_candidate(
        source_system="DESK_INVENTORY",
        source_code="F-07",
        source_building_name="Tower A",
        source_floor_name="Level 7",
        proposed_building_id="BLD-TWR-A",
        proposed_floor_id="FLR-TWR-A-07",
        match_method="EXACT_MATCH",
        building_exists=True,
        building_active=True,
        floor_exists=True,
        floor_active=True,
        floor_belongs_to_building=True,
        cross_source_support_count=3,
    )
    assert res.evaluation_complete is True
    assert res.hard_gate_failed is False
    assert res.mapping_evidence == 95.0
    assert res.source_validity == 100.0
    assert res.cross_source_consistency == 95.0
    assert res.semantic_integrity == 100.0
    assert res.overall_confidence == 96.75
    assert res.recommended_status == "AUTO_APPROVED"


def test_rule_based_mapping_mid_confidence_requires_human_review():
    res = evaluate_candidate(
        source_system="LEASE_RECORDS",
        source_code="PROP-0092",
        source_building_name="Tower A",
        source_floor_name=None,
        proposed_building_id="BLD-TWR-A",
        proposed_floor_id="FLR-TWR-A-08",
        match_method="RULE_BASED",
        rule_quality=80.0,
        building_exists=True,
        building_active=True,
        floor_exists=True,
        floor_active=True,
        floor_belongs_to_building=True,
        cross_source_support_count=1,
    )
    assert res.evaluation_complete is True
    assert 70.0 <= res.overall_confidence < 90.0
    assert res.recommended_status == "HUMAN_REVIEW_REQUIRED"


def test_hard_gate_missing_source_id():
    res = evaluate_candidate(
        source_system="LEASE_RECORDS",
        source_code="",
        source_building_name="Tower A",
        source_floor_name="Level 7",
        proposed_building_id="BLD-TWR-A",
        proposed_floor_id="FLR-TWR-A-07",
        match_method="EXACT_MATCH",
        building_exists=True,
        building_active=True,
        floor_exists=True,
        floor_active=True,
        floor_belongs_to_building=True,
        cross_source_support_count=3,
    )
    assert res.hard_gate_failed is True
    assert any("Missing source identifier" in c for c in res.failed_checks)
    assert res.recommended_status != "AUTO_APPROVED"


def test_hard_gate_inactive_building_and_floor_mismatch():
    res = evaluate_candidate(
        source_system="SENSOR_READING",
        source_code="FL-07",
        source_building_name="Tower A",
        source_floor_name="Level 7",
        proposed_building_id="BLD-TWR-A",
        proposed_floor_id="FLR-BLDG-C-03",
        match_method="EXACT_MATCH",
        building_exists=True,
        building_active=False,
        floor_exists=True,
        floor_active=True,
        floor_belongs_to_building=False,
        conflicting_mappings=True,
        cross_source_support_count=2,
    )
    assert res.hard_gate_failed is True
    assert "Canonical building is inactive" in res.failed_checks
    assert "Floor does not belong to selected building" in res.failed_checks
    assert "Conflicting canonical mappings detected" in res.failed_checks
    assert res.recommended_status != "AUTO_APPROVED"


def test_incomplete_validation_evidence_not_fabricated():
    res = evaluate_candidate(
        source_system="DESK_INVENTORY",
        source_code="F-07",
        source_building_name="Tower A",
        source_floor_name="Level 7",
        proposed_building_id="BLD-TWR-A",
        proposed_floor_id="FLR-TWR-A-07",
        match_method="EXACT_MATCH",
        building_exists=True,
        building_active=True,
        floor_exists=True,
        floor_active=True,
        floor_belongs_to_building=True,
        cross_source_support_count=None,
    )
    assert res.evaluation_complete is False
    assert res.cross_source_consistency is None
    assert res.overall_confidence is None
    assert res.recommended_status == "INCOMPLETE_EVALUATION"


def test_downstream_impact_mapping():
    occ = get_downstream_impact("DESK_INVENTORY")
    assert "SEMANTIC.SV_UTILISATION" in occ["semantic_views"]
    lease = get_downstream_impact("LEASE_RECORDS")
    assert "SEMANTIC.SV_LEASING" in lease["semantic_views"]
