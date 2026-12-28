"""Tests for persona data-scope guidance and tool error reporting (no Snowflake or LLM access needed)."""

from __future__ import annotations

from pathlib import Path
import sys
from unittest.mock import MagicMock

import pytest

_SCRIPTS_DIR = Path(__file__).resolve().parent
if str(_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPTS_DIR))

import local_trial_agent as lta  # noqa: E402


@pytest.mark.parametrize("role", sorted(lta._ROLE_DATA_SCOPES))
def test_persona_scope_is_appended(role):
    text = lta._system_instruction_for(role.lower())
    assert text.startswith(lta._SYSTEM_INSTRUCTION)
    assert lta._ROLE_DATA_SCOPES[role] in text


@pytest.mark.parametrize("role", [None, "", "ROLE_WS4_AGENTS"])
def test_builder_roles_use_base_instruction(role):
    assert lta._system_instruction_for(role) == lta._SYSTEM_INSTRUCTION


@pytest.mark.parametrize(
    ("message", "expected", "has_hint"),
    [
        ("Requested semantic expression 'WORKPLACE.UTILISATION_PCT' in FACTS clause must be one of the following types", "QUERY_ERROR", True),
        ("Object 'SV_RENT' does not exist or not authorized.", "QUERY_ERROR", True),
        ("syntax error line 1 at position 7", "QUERY_ERROR", False),
        ("Insufficient privileges to operate on view", "ACCESS_DENIED", False),
    ],
)
def test_sql_errors_are_classified(message, expected, has_hint):
    toolbox = MagicMock(tool_errors=0)
    toolbox.run_governed_sql.side_effect = RuntimeError(message)
    out = lta._dispatch_tool_call(toolbox, "run_governed_sql", {"sql_query": "SELECT 1"})
    assert out["error_type"] == expected
    assert ("hint" in out) == has_hint
    assert toolbox.tool_errors == 1


def test_guard_rejection_is_not_a_query_error():
    out = lta._describe_tool_error("run_governed_sql", ValueError("Object RAW.X is outside the permitted scope."))
    assert out["error_type"] == "QUERY_REJECTED"


def test_prompt_example_passes_the_sql_guard():
    line = next(l for l in lta._SYSTEM_INSTRUCTION.splitlines() if l.strip().startswith("SELECT BUILDING_NAME"))
    assert lta._validate_readonly_sql(line.strip())


@pytest.mark.parametrize(
    ("answer", "expected"),
    [
        ("Access is restricted under your current Snowflake role.", "REFUSED_UNAUTHORIZED"),
        ("**Access is restricted** under your current Snowflake role: rent.", "REFUSED_UNAUTHORIZED"),
        ("LEASE-5003 expires 30 June 2027, with rent restricted under the current Snowflake role.", "ANSWERED"),
        ("I cannot answer this: rent is restricted under your current Snowflake role.", "REFUSED_UNAUTHORIZED"),
        ("I cannot answer this: forecasting is out of scope.", "REFUSED_UNSUPPORTED"),
    ],
)
def test_partial_answers_are_not_logged_as_refusals(answer, expected):
    assert lta._classify_answer_status(answer) == expected


_VIEW = "FROM WORKPLACE_DEV.SEMANTIC"


@pytest.mark.parametrize(
    "sql",
    [
        f"SELECT FLOOR_NAME, AGG(UTILISATION_PCT) {_VIEW}.SV_WORKPLACE GROUP BY FLOOR_NAME HAVING AGG(UTILISATION_PCT) < 50",
        f"SELECT AGG(TOTAL_MONTHLY_RENT) {_VIEW}.SV_LEASING",
        f"SELECT AGG(RENT_PER_BOOKABLE_DESK) {_VIEW}.SV_WORKPLACE",
        f"SELECT * {_VIEW}.SV_UTILISATION",
    ],
)
def test_legal_restricted_metrics_are_refused_before_running(sql):
    conn = MagicMock(role="ROLE_PERSONA_LEGAL")
    out = lta.SnowflakeAgentToolbox(conn).run_governed_sql(sql)
    assert out["error_type"] == "ACCESS_DENIED" and out["restricted_fields"]
    conn.cursor.assert_not_called()


def test_legal_permitted_fields_and_other_roles_are_not_blocked():
    sql = f"SELECT LEASE_NUMBER, CURRENCY_CODE, IS_CURRENT, EXPIRY_DATE {_VIEW}.SV_LEASING WHERE STAGE_NAME ILIKE '%rent%'"
    assert lta._restricted_sql_fields("ROLE_PERSONA_LEGAL", sql) == []
    for role in ("ROLE_PERSONA_FINANCE", "ROLE_PERSONA_LEADERSHIP_APAC", "ROLE_WS1_PLATFORM_ADMIN", "ROLE_WS5_GOVERNANCE"):
        assert lta._restricted_sql_fields(role, "SELECT AGG(UTILISATION_PCT), AGG(TOTAL_MONTHLY_RENT) FROM T") == []
