"""Deterministic evidence-based confidence scoring for Lease Management Assistant."""

from __future__ import annotations

from typing import Any


def _compute_confidence_score(
    toolbox: Any,
    status: str,
    freshness_summary: str | None,
    fallback_used: bool,
    llm_called_tools: bool,
) -> tuple[int, str, list[str]]:
    """Compute a deterministic 0-100 confidence score from actual tool, SQL, and freshness evidence."""
    reasons: list[str] = []

    if status in {"REFUSED_UNAUTHORIZED", "REFUSED_UNSUPPORTED"}:
        score = 65
        if llm_called_tools:
            score += 20
            reasons.append("Policy/capability verified via Snowflake tools")
        else:
            score += 15
            reasons.append("Strict domain/privacy boundary enforced")
        if toolbox.tool_errors == 0:
            score += 10
            reasons.append("0 tool errors")
        else:
            score -= min(20, toolbox.tool_errors * 10)
            reasons.append(f"{toolbox.tool_errors} tool error(s)")
    else:
        score = 0
        # 1. Grounded data evidence (0-45)
        if toolbox.nonempty_sql_rows > 0 or toolbox.nonempty_clause_hits > 0:
            score += 45
            parts = []
            if toolbox.nonempty_sql_rows > 0:
                parts.append(f"{toolbox.nonempty_sql_rows} SQL row(s)")
            if toolbox.nonempty_clause_hits > 0:
                parts.append(f"{toolbox.nonempty_clause_hits} clause match(es)")
            reasons.append("Grounded in " + " & ".join(parts))
        elif "RunGovernedSQL" in toolbox.tools_invoked or "LeaseClauseSearch" in toolbox.tools_invoked:
            score += 25
            reasons.append("Queried Snowflake cleanly (0 matching rows)")
        elif llm_called_tools and ("DataFreshnessCheck" in toolbox.tools_invoked or "SupportedCapabilitiesCheck" in toolbox.tools_invoked):
            score += 40
            reasons.append("Verified via Snowflake metadata/freshness check")
        else:
            score += 10
            reasons.append("No primary data tool output")

        # 2. Semantic / governed tool layer (0-20)
        if toolbox.semantic_views_used:
            score += 20
            reasons.append(f"Semantic view: {', '.join(sorted(toolbox.semantic_views_used))}")
        elif "LeaseClauseSearch" in toolbox.tools_invoked or (llm_called_tools and ("DataFreshnessCheck" in toolbox.tools_invoked or "SupportedCapabilitiesCheck" in toolbox.tools_invoked)):
            score += 15
            reasons.append("Caller-governed Snowflake procedure")
        elif "RunGovernedSQL" in toolbox.tools_invoked:
            score += 10
            reasons.append("Read-only governed SQL")

        # 3. Freshness verification (0-15)
        if freshness_summary == "FRESH":
            score += 15
            reasons.append("Freshness: FRESH")
        elif freshness_summary:
            score += 8
            reasons.append(f"Freshness: {freshness_summary}")

        # 4. Traceability & execution health (0-20)
        if toolbox.sql_query_ids:
            score += 10
            reasons.append(f"{len(toolbox.sql_query_ids)} Snowflake query ID(s)")
        if toolbox.tool_errors == 0:
            score += 10
            reasons.append("0 tool errors")
        else:
            score += max(0, 10 - 5 * toolbox.tool_errors)
            reasons.append(f"{toolbox.tool_errors} tool error(s)")

        if fallback_used:
            score -= 5
            reasons.append("Groq fallback used")

    score = max(0, min(100, int(score)))
    label = "HIGH" if score >= 85 else ("MEDIUM" if score >= 60 else "LOW")
    return score, label, reasons
