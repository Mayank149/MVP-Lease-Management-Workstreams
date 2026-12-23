"""Token usage tracking helpers for Gemini and Groq LLM turns."""

from __future__ import annotations

from typing import Any


def _empty_token_usage() -> dict[str, Any]:
    return {
        "prompt_tokens": 0,
        "completion_tokens": 0,
        "total_tokens": 0,
        "is_estimated": False,
    }


def _add_token_usage(
    acc: dict[str, Any],
    prompt_tokens: int,
    completion_tokens: int,
    total_tokens: int,
    is_estimated: bool,
) -> None:
    acc["prompt_tokens"] += prompt_tokens
    acc["completion_tokens"] += completion_tokens
    acc["total_tokens"] += total_tokens
    if is_estimated:
        acc["is_estimated"] = True


def _extract_gemini_usage(resp: Any, contents: list[Any], answer_text: str = "") -> tuple[int, int, int, bool]:
    um = getattr(resp, "usage_metadata", None)
    if um is not None:
        p = int(getattr(um, "prompt_token_count", 0) or 0)
        c = int(getattr(um, "candidates_token_count", 0) or 0)
        t = int(getattr(um, "total_token_count", 0) or 0)
        if t > 0 or p > 0 or c > 0:
            return p, c, (t or (p + c)), False
    prompt_chars = sum(len(str(item)) for item in contents)
    p_est = max(1, prompt_chars // 4)
    c_est = max(1, len(answer_text) // 4) if answer_text else 0
    return p_est, c_est, p_est + c_est, True


def _extract_groq_usage(data: dict[str, Any], messages: list[dict[str, Any]], answer_text: str = "") -> tuple[int, int, int, bool]:
    u = data.get("usage")
    if isinstance(u, dict):
        p = int(u.get("prompt_tokens") or 0)
        c = int(u.get("completion_tokens") or 0)
        t = int(u.get("total_tokens") or 0)
        if t > 0 or p > 0 or c > 0:
            return p, c, (t or (p + c)), False
    prompt_chars = sum(len(str(m)) for m in messages)
    p_est = max(1, prompt_chars // 4)
    c_est = max(1, len(answer_text) // 4) if answer_text else 0
    return p_est, c_est, p_est + c_est, True
