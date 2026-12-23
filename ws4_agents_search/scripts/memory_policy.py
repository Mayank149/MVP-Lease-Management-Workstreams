"""Conversational memory retention & thread flush policies for Lease Management Assistant."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
import os
from typing import Any


@dataclass(frozen=True)
class MemoryPolicy:
    """Limits for conversational memory. Every value can be overridden with the WS4_MEMORY_* / WS4_THREAD_* env vars."""

    max_turns: int = 6                # most recent eligible turns replayed to the LLM
    max_question_chars: int = 1000    # per replayed question
    max_answer_chars: int = 1500      # per replayed answer
    max_total_chars: int = 8000       # whole replayed history; oldest turns are dropped first
    thread_idle_minutes: int = 60     # flush: no activity for this long -> new thread
    thread_max_turns: int = 30        # flush: thread reached this many turns -> new thread
    excluded_statuses: frozenset[str] = frozenset({"ERROR", "REFUSED_UNSUPPORTED"})

    @classmethod
    def from_env(cls) -> "MemoryPolicy":
        def _int(name: str, default: int) -> int:
            try:
                return max(0, int(os.getenv(name, str(default))))
            except ValueError:
                return default

        d = cls()
        excluded = os.getenv("WS4_MEMORY_EXCLUDED_STATUSES")
        return cls(
            max_turns=_int("WS4_MEMORY_MAX_TURNS", d.max_turns),
            max_question_chars=_int("WS4_MEMORY_MAX_QUESTION_CHARS", d.max_question_chars),
            max_answer_chars=_int("WS4_MEMORY_MAX_ANSWER_CHARS", d.max_answer_chars),
            max_total_chars=_int("WS4_MEMORY_MAX_TOTAL_CHARS", d.max_total_chars),
            thread_idle_minutes=_int("WS4_THREAD_IDLE_MINUTES", d.thread_idle_minutes),
            thread_max_turns=_int("WS4_THREAD_MAX_TURNS", d.thread_max_turns),
            excluded_statuses=(
                frozenset(s.strip().upper() for s in excluded.split(",") if s.strip())
                if excluded is not None
                else d.excluded_statuses
            ),
        )


def _parse_utc(value: Any) -> datetime | None:
    """Parse a Snowflake TIMESTAMP_NTZ (stored as UTC) from thread history JSON."""
    if isinstance(value, datetime):
        return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
    text = str(value or "").strip().replace("T", " ").rstrip("Z")
    if not text:
        return None
    try:
        parsed = datetime.fromisoformat(text)
    except ValueError:
        try:
            parsed = datetime.strptime(text[:19], "%Y-%m-%d %H:%M:%S")
        except ValueError:
            return None
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def evaluate_thread_flush(
    history: Any,
    current_role: str | None,
    policy: MemoryPolicy,
    now: datetime | None = None,
) -> str | None:
    """Return why the thread must be flushed (a new thread started), or None to keep it.

    Flush conditions, checked in order:
      1. ROLE_CHANGED   - the thread was built under a different Snowflake role (its answers reflect that
                          role's Row Access Policies, so they must not leak into another role's context).
      2. IDLE_TIMEOUT   - the last turn is older than thread_idle_minutes.
      3. MAX_TURNS      - the thread already holds thread_max_turns turns.
    Explicit resets (UI "New Chat", CLI "/new") simply send no thread_id.
    """
    turns = [t for t in history if isinstance(t, dict)] if isinstance(history, list) else []
    if not turns:
        return None
    last = turns[-1]
    thread_role = str(last.get("user_role") or "").strip().upper()
    if current_role and thread_role and thread_role != current_role.strip().upper():
        return "ROLE_CHANGED"
    if policy.thread_idle_minutes > 0:
        last_at = _parse_utc(last.get("created_at_utc"))
        now_utc = now or datetime.now(timezone.utc)
        if last_at and (now_utc - last_at).total_seconds() > policy.thread_idle_minutes * 60:
            return "IDLE_TIMEOUT"
    if policy.thread_max_turns > 0 and len(turns) >= policy.thread_max_turns:
        return "MAX_TURNS"
    return None


def select_memory_turns(history: Any, policy: MemoryPolicy) -> tuple[list[dict[str, Any]], dict[str, int]]:
    """Apply the retention rules to a thread's turns and return (turns for the LLM, stats).

    Retention rules:
      - drop turns whose answer_status is in excluded_statuses (errors, off-topic / injection refusals) or
        whose answer is empty, so failed or hostile exchanges are not replayed;
      - keep at most max_turns of the most recent remaining turns;
      - truncate each question/answer to its character cap;
      - drop the oldest kept turns until the total fits max_total_chars.
    """
    turns = [t for t in history if isinstance(t, dict) and t.get("question")] if isinstance(history, list) else []
    eligible = [
        t for t in turns
        if str(t.get("answer_status") or "").upper() not in policy.excluded_statuses
        and str(t.get("answer") or "").strip()
    ]
    recent = eligible[-policy.max_turns:] if policy.max_turns else []
    kept = [
        {
            "question": str(t["question"])[: policy.max_question_chars],
            "answer": str(t.get("answer") or "")[: policy.max_answer_chars],
        }
        for t in recent
    ]
    while kept and sum(len(t["question"]) + len(t["answer"]) for t in kept) > policy.max_total_chars:
        kept.pop(0)
    stats = {
        "turns_in_thread": len(turns),
        "turns_excluded": len(turns) - len(eligible),
        "turns_retained": len(kept),
        "turns_dropped": len(eligible) - len(kept),
    }
    return kept, stats
