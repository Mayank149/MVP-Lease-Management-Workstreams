"""WS4/WS5 FastAPI Backend for Lease Management Assistant.

Serves the governed Snowflake API endpoints (over local_trial_agent.py and
sql_lineage.py) and the built React frontend from `<repo_root>/frontend/dist`.

Recommended single-command launch from repo root:
    python run_app.py
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import queue
import sys
import threading
import time
from typing import Any

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse, HTMLResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from google import genai
from pydantic import BaseModel, Field
import uvicorn

_SCRIPTS_DIR = Path(__file__).resolve().parent
_REPO_ROOT = _SCRIPTS_DIR.parents[1]
_FRONTEND_DIST = _REPO_ROOT / "frontend" / "dist"

if str(_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPTS_DIR))

from local_trial_agent import (  # noqa: E402
    build_irrelevant_question_response,
    check_question_relevance,
    connect_snowflake,
    list_role_statuses,
    run_turn,
)
from sql_lineage import enrich_lineage_with_snowflake, parse_sql_lineage  # noqa: E402

load_dotenv(_SCRIPTS_DIR.parent / ".env", override=True)
load_dotenv(override=True)

AUDIT_ALLOWED_ROLES = {"ROLE_WS1_PLATFORM_ADMIN", "ROLE_WS5_GOVERNANCE"}

app = FastAPI(title="Lease Management Assistant")


class AskRequest(BaseModel):
    question: str = Field(..., min_length=1, max_length=4000)
    thread_id: str | None = None
    role: str | None = None
    retry_attempt: int = Field(default=1, ge=1, le=3)
    previous_answer: str | None = None


class FeedbackRequest(BaseModel):
    trace_id: str = Field(..., min_length=1)
    thread_id: str | None = None
    is_positive: bool = True
    category: str = "USER_UI"
    comment: str | None = None
    role: str | None = None


class LineageRequest(BaseModel):
    sql: str = Field(..., min_length=1, max_length=20000)
    role: str | None = None
    columns: list[str] | None = None
    row_count: int | None = None
    query_id: str | None = None


def _get_optional_llm_config() -> tuple[genai.Client | None, str, str, str]:
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    groq_key = os.environ.get("GROQ_API_KEY", "").strip()
    gemini_model = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
    groq_model = os.getenv("GROQ_MODEL", "openai/gpt-oss-120b")
    client = genai.Client(api_key=api_key) if api_key else None
    return client, gemini_model, groq_key, groq_model


def _get_llm_config() -> tuple[genai.Client | None, str, str, str]:
    client, gemini_model, groq_key, groq_model = _get_optional_llm_config()
    if client is None and not groq_key:
        raise HTTPException(
            status_code=500,
            detail="Set GEMINI_API_KEY and/or GROQ_API_KEY in ws4_agents_search/.env or environment.",
        )
    return client, gemini_model, groq_key, groq_model


def _parse_json_col(val: Any) -> Any:
    if isinstance(val, str):
        s = val.strip()
        if (s.startswith("[") and s.endswith("]")) or (s.startswith("{") and s.endswith("}")):
            try:
                return json.loads(s)
            except Exception:
                return val
    return val


def _parse_agent_provider_model(agent_name: str | None) -> tuple[str, str]:
    """Extract (llm_provider, llm_model) from AGENT_NAME tag 'LOCAL_TRIAL_AGENT|provider|model'."""
    raw = str(agent_name or "")
    if raw.startswith("LOCAL_TRIAL_AGENT|"):
        parts = raw.split("|", 2)
        provider = parts[1].strip() if len(parts) > 1 and parts[1].strip() else "gemini"
        model = parts[2].strip() if len(parts) > 2 and parts[2].strip() else "unknown"
        return provider, model
    return "gemini", os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")


def _sync_governance_feedback_logs() -> None:
    """Best-effort immediate sync from AI.V_WS5_EVALUATION_EVIDENCE into GOVERNANCE logs."""
    for gov_role in ("ROLE_WS5_GOVERNANCE", "ROLE_WS1_PLATFORM_ADMIN"):
        gov_conn = None
        try:
            gov_conn = connect_snowflake(gov_role)
            with gov_conn.cursor() as cur:
                cur.execute("CALL WORKPLACE_DEV.GOVERNANCE.SP_SYNC_ANSWER_AND_FEEDBACK_FROM_WS4()")
            return
        except Exception:
            continue
        finally:
            if gov_conn is not None:
                gov_conn.close()


@app.get("/health")
def health() -> dict[str, Any]:
    """Return local server readiness and role metadata without exposing secrets."""
    return {
        "status": "ok",
        "model": os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite"),
        "groq_model": os.getenv("GROQ_MODEL", "openai/gpt-oss-120b"),
        "default_role": os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS"),
        "snowflake_configured": bool(os.getenv("SNOWFLAKE_ACCOUNT") and os.getenv("SNOWFLAKE_USER")),
        "gemini_configured": bool(os.getenv("GEMINI_API_KEY", "").strip()),
        "groq_configured": bool(os.getenv("GROQ_API_KEY", "").strip()),
        "roles": list_role_statuses(),
        "audit_allowed_roles": sorted(AUDIT_ALLOWED_ROLES),
    }


@app.post("/api/ask")
def ask_agent(req: AskRequest) -> dict[str, Any]:
    """Execute one agent turn against Snowflake and log to AI + GOVERNANCE.ANSWER_LOG."""
    question = req.question.strip()
    eff_role = req.role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")
    client, model, groq_key, groq_model = _get_optional_llm_config()
    guard = check_question_relevance(
        question,
        client=client,
        model=model,
        groq_api_key=groq_key,
        groq_model=groq_model,
        has_thread=bool(req.thread_id),
    )
    if not guard["relevant"]:
        out = build_irrelevant_question_response(
            question=question,
            thread_id=req.thread_id or None,
            reason=guard["reason"],
            llm_provider=guard.get("classifier_provider"),
            llm_model=guard.get("classifier_model"),
            token_usage=guard.get("token_usage"),
            latency_ms=guard.get("latency_ms", 0),
        )
        out["role"] = eff_role
        return out

    if client is None and not groq_key:
        raise HTTPException(
            status_code=500,
            detail="Set GEMINI_API_KEY and/or GROQ_API_KEY in ws4_agents_search/.env or environment.",
        )

    conn = None
    try:
        conn = connect_snowflake(req.role or None)
        out = run_turn(
            conn,
            client,
            model,
            question,
            req.thread_id or None,
            groq_api_key=groq_key,
            groq_model=groq_model,
            retry_attempt=req.retry_attempt,
            previous_answer=req.previous_answer,
            _skip_preflight=True,
        )
        out["role"] = eff_role
        return out
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.post("/api/ask/stream")
def ask_agent_stream(req: AskRequest) -> StreamingResponse:
    """Stream real-time background progress events (NDJSON) followed by final answer."""
    question = req.question.strip()
    client, model, groq_key, groq_model = _get_optional_llm_config()
    eff_role = req.role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")
    event_q: queue.Queue[dict[str, Any] | None] = queue.Queue()
    started = time.perf_counter()

    def push_progress(stage: str, message: str) -> None:
        event_q.put(
            {
                "type": "progress",
                "stage": stage,
                "message": message,
                "elapsed_ms": int((time.perf_counter() - started) * 1000),
            }
        )

    def worker() -> None:
        conn = None
        try:
            guard = check_question_relevance(
                question,
                client=client,
                model=model,
                groq_api_key=groq_key,
                groq_model=groq_model,
                has_thread=bool(req.thread_id),
            )
            if not guard["relevant"]:
                out = build_irrelevant_question_response(
                    question=question,
                    thread_id=req.thread_id or None,
                    reason=guard["reason"],
                    llm_provider=guard.get("classifier_provider"),
                    llm_model=guard.get("classifier_model"),
                    token_usage=guard.get("token_usage"),
                    latency_ms=guard.get("latency_ms", 0),
                )
                out["role"] = eff_role
                event_q.put({"type": "result", "data": out})
                return

            if client is None and not groq_key:
                raise RuntimeError("Set GEMINI_API_KEY and/or GROQ_API_KEY in ws4_agents_search/.env or environment.")

            push_progress("connecting", f"Connecting to Snowflake under {eff_role}...")
            conn = connect_snowflake(req.role or None)
            out = run_turn(
                conn,
                client,
                model,
                question,
                req.thread_id or None,
                groq_api_key=groq_key,
                groq_model=groq_model,
                on_progress=push_progress,
                retry_attempt=req.retry_attempt,
                previous_answer=req.previous_answer,
                _skip_preflight=True,
            )
            out["role"] = eff_role
            event_q.put({"type": "result", "data": out})
        except Exception as exc:
            event_q.put({"type": "error", "detail": str(exc)})
        finally:
            if conn is not None:
                conn.close()
            event_q.put(None)

    threading.Thread(target=worker, daemon=True).start()

    def ndjson_iter():
        while True:
            item = event_q.get()
            if item is None:
                break
            yield json.dumps(item, default=str) + "\n"

    return StreamingResponse(
        ndjson_iter(),
        media_type="application/x-ndjson",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@app.post("/api/feedback")
def submit_feedback(req: FeedbackRequest) -> dict[str, Any]:
    """Persist positive/negative feedback in AI and sync immediately to GOVERNANCE.FEEDBACK_LOG."""
    conn = None
    try:
        conn = connect_snowflake(req.role or None)
        with conn.cursor() as cur:
            cur.execute(
                "CALL WORKPLACE_DEV.AI.SP_SUBMIT_AGENT_FEEDBACK(%s, %s, NULL, %s, %s, %s, CURRENT_ROLE())",
                (req.trace_id, req.thread_id, req.is_positive, req.category, req.comment),
            )
            row = cur.fetchone()
        _sync_governance_feedback_logs()
        return json.loads(row[0]) if row and isinstance(row[0], str) else (row[0] if row else {"status": "OK"})
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.post("/api/lineage")
def get_sql_lineage(req: LineageRequest) -> dict[str, Any]:
    """Parse an actual SQL query and enrich it with live Snowflake catalog & Semantic View metadata."""
    try:
        lineage = parse_sql_lineage(req.sql)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc

    conn = None
    try:
        if os.getenv("SNOWFLAKE_ACCOUNT") and os.getenv("SNOWFLAKE_USER"):
            conn = connect_snowflake(req.role or None)
            lineage = enrich_lineage_with_snowflake(
                lineage,
                conn,
                query_columns=req.columns,
                row_count=req.row_count,
                query_id=req.query_id,
            )
    except Exception as exc:
        lineage.setdefault("snowflake_notes", []).append(f"Metadata lookup skipped: {exc}")
    finally:
        if conn is not None:
            conn.close()
    return lineage


WS2_STEWARD_ROLES = {"ROLE_WS2_SEMANTICS", "ROLE_WS1_PLATFORM_ADMIN", "ROLE_WS5_GOVERNANCE"}


class Ws2DecisionRequest(BaseModel):
    decision: str = Field(..., min_length=1)
    building_id: str | None = None
    floor_id: str | None = None
    notes: str = Field(..., min_length=1)
    role: str | None = None


@app.get("/api/ws2/mappings/approval-queue")
def get_ws2_approval_queue(role: str | None = None) -> dict[str, Any]:
    """Read WS2 crosswalk approval queue and canonical building/floor options under caller role."""
    conn = None
    try:
        conn = connect_snowflake(role or None)
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT *
                FROM WORKPLACE_DEV.REFERENCE.V_CROSSWALK_APPROVAL_QUEUE
                ORDER BY
                    CASE APPROVAL_STATUS
                        WHEN 'PENDING' THEN 0
                        WHEN 'AUTO_APPROVED' THEN 1
                        WHEN 'APPROVED' THEN 2
                        ELSE 3
                    END,
                    UPDATED_AT DESC
                """
            )
            cols = [d[0].lower() for d in cur.description]
            items = []
            for row in cur.fetchall():
                rec = dict(zip(cols, row))
                for k in ("confidence_score", "source_validation_score", "mapping_validation_score", "consistency_score", "semantic_validation_score"):
                    if rec.get(k) is not None:
                        rec[k] = float(rec[k])
                for k in ("reviewed_at", "updated_at"):
                    if rec.get(k) is not None:
                        rec[k] = str(rec[k])
                rec["validation_details"] = _parse_json_col(rec.get("validation_details"))
                items.append(rec)

            cur.execute("SELECT BUILDING_ID, BUILDING_NAME FROM WORKPLACE_DEV.REFERENCE.BUILDINGS WHERE IS_ACTIVE = TRUE ORDER BY BUILDING_ID")
            buildings = [{"building_id": r[0], "building_name": r[1]} for r in cur.fetchall()]
            cur.execute("SELECT FLOOR_ID, BUILDING_ID, FLOOR_NAME FROM WORKPLACE_DEV.REFERENCE.FLOORS WHERE IS_ACTIVE = TRUE ORDER BY BUILDING_ID, FLOOR_NUMBER")
            floors = [{"floor_id": r[0], "building_id": r[1], "floor_name": r[2]} for r in cur.fetchall()]

        eff_role = (role or os.getenv("SNOWFLAKE_ROLE") or "").upper()
        return {
            "can_decide": eff_role in WS2_STEWARD_ROLES,
            "role": eff_role,
            "items": items,
            "buildings": buildings,
            "floors": floors,
        }
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/ws2/mappings/{source_system}/{source_code}")
def get_ws2_mapping_detail(source_system: str, source_code: str, role: str | None = None) -> dict[str, Any]:
    """Read staged candidate checkpoint evidence and active crosswalk mapping if present."""
    conn = None
    try:
        conn = connect_snowflake(role or None)
        sys_u = source_system.strip().upper()
        code_u = source_code.strip().upper()
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT *
                FROM WORKPLACE_DEV.REFERENCE.V_CROSSWALK_APPROVAL_QUEUE
                WHERE UPPER(TRIM(SOURCE_SYSTEM)) = %s AND UPPER(TRIM(SOURCE_CODE)) = %s
                """,
                (sys_u, code_u),
            )
            cols = [d[0].lower() for d in cur.description]
            row = cur.fetchone()
            if not row:
                raise HTTPException(status_code=404, detail=f"Mapping candidate {sys_u}/{code_u} not found.")
            staged = dict(zip(cols, row))
            staged["validation_details"] = _parse_json_col(staged.get("validation_details"))

            cur.execute(
                """
                SELECT SOURCE_SYSTEM, SOURCE_CODE, BUILDING_ID, FLOOR_ID, CONFIDENCE_SCORE, MATCH_METHOD, APPROVAL_STATUS, VALIDATION_VERSION, IS_ACTIVE
                FROM WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK
                WHERE UPPER(TRIM(SOURCE_SYSTEM)) = %s AND UPPER(TRIM(SOURCE_CODE)) = %s
                """,
                (sys_u, code_u),
            )
            acols = [d[0].lower() for d in cur.description]
            arow = cur.fetchone()
            active = dict(zip(acols, arow)) if arow else None
        return {"staged": staged, "active": active}
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.post("/api/ws2/mappings/{source_system}/{source_code}/decision")
def post_ws2_mapping_decision(source_system: str, source_code: str, req: Ws2DecisionRequest) -> dict[str, Any]:
    """Steward decision endpoint wrapping SP_REVIEW_CROSSWALK_CANDIDATE under caller role."""
    eff_role = (req.role or os.getenv("SNOWFLAKE_ROLE") or "").upper()
    if eff_role not in WS2_STEWARD_ROLES:
        raise HTTPException(status_code=403, detail=f"Role {eff_role or 'UNKNOWN'} is read-only for WS2 mapping approvals.")
    decision = req.decision.strip().upper()
    if decision not in {"APPROVE", "REJECT"}:
        raise HTTPException(status_code=400, detail="decision must be APPROVE or REJECT.")
    if not req.notes.strip():
        raise HTTPException(status_code=400, detail="A review reason/comment is required.")

    conn = None
    try:
        conn = connect_snowflake(eff_role)
        with conn.cursor() as cur:
            cur.execute(
                "CALL WORKPLACE_DEV.REFERENCE.SP_REVIEW_CROSSWALK_CANDIDATE(%s, %s, %s, %s, %s, %s)",
                (
                    source_system.strip().upper(),
                    source_code.strip().upper(),
                    decision,
                    req.building_id.strip() if req.building_id else None,
                    req.floor_id.strip() if req.floor_id else None,
                    req.notes.strip(),
                ),
            )
            res_row = cur.fetchone()
        msg = str(res_row[0]) if res_row and res_row[0] is not None else "OK"
        if msg.startswith("ERROR:"):
            raise HTTPException(status_code=400, detail=msg)
        return {"status": "OK", "message": msg}
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/traces")
def list_recent_traces(limit: int = 25, role: str | None = None) -> dict[str, Any]:
    """Fetch persisted audit records from GOVERNANCE.ANSWER_LOG (GUNA / WS5 only)."""
    active_role = (role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")).strip()
    if active_role not in AUDIT_ALLOWED_ROLES:
        raise HTTPException(
            status_code=403,
            detail="Audit Log access is restricted to WS1 Admin (GUNA) and WS5 Governance (MAYANK).",
        )

    capped = max(1, min(limit, 50))
    conn = None
    try:
        conn = connect_snowflake(active_role)
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    a.TRACE_ID,
                    a.THREAD_ID,
                    a.USER_NAME,
                    a.USER_ROLE,
                    a.AGENT_NAME,
                    a.QUESTION_TEXT,
                    a.ANSWER_TEXT,
                    a.ANSWER_STATUS,
                    a.TOOLS_INVOKED,
                    a.SQL_QUERY_IDS,
                    a.PRIMARY_QUERY_ID,
                    a.SEMANTIC_VIEWS_USED,
                    a.SEMANTIC_VERSION,
                    a.FRESHNESS_STATUS,
                    a.LATENCY_MS,
                    a.ANSWERED_AT_UTC AS CREATED_AT_UTC,
                    f.IS_POSITIVE AS FEEDBACK_IS_POSITIVE,
                    f.FEEDBACK_CATEGORY,
                    f.FEEDBACK_COMMENT,
                    f.REVIEW_STATUS AS FEEDBACK_REVIEW_STATUS
                FROM WORKPLACE_DEV.GOVERNANCE.ANSWER_LOG AS a
                LEFT JOIN WORKPLACE_DEV.GOVERNANCE.FEEDBACK_LOG AS f
                    ON a.TRACE_ID = f.TRACE_ID
                WHERE a.AGENT_NAME = 'WORKPLACE_DEV.AI.LOCAL_TRIAL_AGENT'
                   OR a.AGENT_NAME LIKE 'LOCAL_TRIAL_AGENT|%%'
                ORDER BY a.ANSWERED_AT_UTC DESC
                LIMIT %s
                """,
                (capped,),
            )
            cols = [d[0] for d in cur.description]
            rows = cur.fetchall()

        traces: list[dict[str, Any]] = []
        for r in rows:
            item: dict[str, Any] = {}
            for k, v in zip(cols, r):
                if v is None:
                    item[k] = None
                elif k in {"TOOLS_INVOKED", "SQL_QUERY_IDS", "SEMANTIC_VIEWS_USED"}:
                    item[k] = _parse_json_col(v)
                elif isinstance(v, (bool, int, float)):
                    item[k] = v
                else:
                    item[k] = str(v)
            provider, model_name = _parse_agent_provider_model(item.get("AGENT_NAME"))
            item["LLM_PROVIDER"] = provider
            item["LLM_MODEL"] = model_name
            traces.append(item)

        return {"traces": traces, "role": active_role}
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/feedbacks")
def list_recent_feedbacks(limit: int = 25, role: str | None = None) -> dict[str, Any]:
    """Fetch persisted user feedback from GOVERNANCE.FEEDBACK_LOG (GUNA / WS5 only)."""
    active_role = (role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")).strip()
    if active_role not in AUDIT_ALLOWED_ROLES:
        raise HTTPException(
            status_code=403,
            detail="Feedback Log access is restricted to WS1 Admin (GUNA) and WS5 Governance (MAYANK).",
        )

    capped = max(1, min(limit, 50))
    conn = None
    try:
        conn = connect_snowflake(active_role)
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    f.FEEDBACK_LOG_ID,
                    f.SOURCE_FEEDBACK_ID,
                    f.TRACE_ID,
                    f.USER_NAME,
                    f.USER_ROLE,
                    f.IS_POSITIVE AS FEEDBACK_IS_POSITIVE,
                    f.FEEDBACK_CATEGORY,
                    f.FEEDBACK_COMMENT,
                    f.REVIEW_STATUS AS FEEDBACK_REVIEW_STATUS,
                    f.CREATED_AT_UTC AS FEEDBACK_AT_UTC,
                    a.THREAD_ID,
                    a.AGENT_NAME,
                    a.QUESTION_TEXT,
                    a.ANSWER_TEXT,
                    a.ANSWER_STATUS,
                    a.TOOLS_INVOKED,
                    a.SQL_QUERY_IDS,
                    a.PRIMARY_QUERY_ID,
                    a.SEMANTIC_VIEWS_USED,
                    a.SEMANTIC_VERSION,
                    a.FRESHNESS_STATUS,
                    a.LATENCY_MS,
                    a.ANSWERED_AT_UTC AS CREATED_AT_UTC
                FROM WORKPLACE_DEV.GOVERNANCE.FEEDBACK_LOG AS f
                LEFT JOIN WORKPLACE_DEV.GOVERNANCE.ANSWER_LOG AS a
                    ON f.TRACE_ID = a.TRACE_ID
                ORDER BY f.CREATED_AT_UTC DESC
                LIMIT %s
                """,
                (capped,),
            )
            cols = [d[0] for d in cur.description]
            rows = cur.fetchall()

        feedbacks: list[dict[str, Any]] = []
        for r in rows:
            item: dict[str, Any] = {}
            for k, v in zip(cols, r):
                if v is None:
                    item[k] = None
                elif k in {"TOOLS_INVOKED", "SQL_QUERY_IDS", "SEMANTIC_VIEWS_USED"}:
                    item[k] = _parse_json_col(v)
                elif isinstance(v, (bool, int, float)):
                    item[k] = v
                else:
                    item[k] = str(v)
            provider, model_name = _parse_agent_provider_model(item.get("AGENT_NAME"))
            item["LLM_PROVIDER"] = provider
            item["LLM_MODEL"] = model_name
            feedbacks.append(item)

        return {"feedbacks": feedbacks, "role": active_role}
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/metrics")
def get_model_metrics(role: str | None = None) -> dict[str, Any]:
    """Return Model Accuracy & Governance Scorecard from WS5 views (GUNA / WS5 only)."""
    active_role = (role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")).strip()
    if active_role not in AUDIT_ALLOWED_ROLES:
        raise HTTPException(
            status_code=403,
            detail="Metrics Scorecard is restricted to WS1 Admin (GUNA) and WS5 Governance (MAYANK).",
        )

    conn = None
    try:
        conn = connect_snowflake(active_role)
        with conn.cursor() as cur:
            cur.execute("SELECT * FROM WORKPLACE_DEV.GOVERNANCE.V_MODEL_ACCURACY_SCORECARD")
            sc_cols = [d[0] for d in cur.description]
            sc_row = cur.fetchone()
            scorecard = (
                dict(
                    zip(
                        sc_cols,
                        [
                            float(v)
                            if str(type(v).__name__) == "Decimal"
                            else (str(v) if v is not None and not isinstance(v, (bool, int, float)) else v)
                            for v in sc_row
                        ],
                    )
                )
                if sc_row
                else {}
            )

            run_id = scorecard.get("RUN_ID")
            categories: list[dict[str, Any]] = []
            cases: list[dict[str, Any]] = []
            if run_id:
                cur.execute(
                    """
                    SELECT
                        CASE_CATEGORY,
                        TOTAL_CASES,
                        PASSED_CASES,
                        FAILED_CASES,
                        SKIPPED_CASES
                    FROM WORKPLACE_DEV.GOVERNANCE.V_EVALUATION_SUMMARY
                    WHERE RUN_ID = %s
                    ORDER BY CASE_CATEGORY
                    """,
                    (run_id,),
                )
                cat_cols = [d[0] for d in cur.description]
                for r in cur.fetchall():
                    categories.append(dict(zip(cat_cols, r)))

                cur.execute(
                    """
                    SELECT
                        res.CASE_ID,
                        res.CASE_CATEGORY,
                        res.TARGET_PERSONA_ROLE,
                        c.QUESTION_TEXT,
                        res.OBSERVED_OUTCOME,
                        res.ACTUAL_SUMMARY
                    FROM WORKPLACE_DEV.GOVERNANCE.EVALUATION_RESULTS AS res
                    LEFT JOIN WORKPLACE_DEV.GOVERNANCE.EVALUATION_CASES AS c
                        ON res.CASE_ID = c.CASE_ID
                    WHERE res.RUN_ID = %s
                    ORDER BY res.CASE_ID
                    """,
                    (run_id,),
                )
                case_cols = [d[0] for d in cur.description]
                for r in cur.fetchall():
                    cases.append(dict(zip(case_cols, [str(v) if v is not None else None for v in r])))

        return {"scorecard": scorecard, "categories": categories, "cases": cases, "role": active_role}
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.post("/api/metrics/run-eval")
def run_evaluation_benchmark(role: str | None = None) -> dict[str, Any]:
    """Execute all 30 WS5 evaluation cases (including M4 held-back) and return updated scorecard."""
    active_role = (role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")).strip()
    if active_role not in AUDIT_ALLOWED_ROLES:
        raise HTTPException(
            status_code=403,
            detail="Running evaluation benchmarks is restricted to WS1 Admin (GUNA) and WS5 Governance (MAYANK).",
        )

    conn = None
    try:
        conn = connect_snowflake(active_role)
        with conn.cursor() as cur:
            cur.execute("CALL WORKPLACE_DEV.GOVERNANCE.SP_RUN_EVALUATION_SUITE('UI_30_CASE_SHOWCASE', TRUE)")
            row = cur.fetchone()
        run_res = json.loads(row[0]) if row and isinstance(row[0], str) else (row[0] if row else {})
        metrics = get_model_metrics(role=active_role)
        metrics["run_result"] = run_res
        return metrics
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/data-validation")
def get_data_validation(role: str | None = None) -> dict[str, Any]:
    """Return latest upstream/midstream/downstream Data Validation run and RAW quarantine rows."""
    active_role = (role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")).strip()
    if active_role not in AUDIT_ALLOWED_ROLES:
        raise HTTPException(
            status_code=403,
            detail="Data Validation is restricted to WS1 Admin and WS5 Governance.",
        )

    conn = None
    try:
        conn = connect_snowflake(active_role)
        checks: list[dict[str, Any]] = []
        quarantine: list[dict[str, Any]] = []
        summary: dict[str, Any] = {}

        with conn.cursor() as cur:
            cur.execute("USE WAREHOUSE WH_WORKPLACE_ETL_XS")
            cur.execute(
                """
                SELECT RUN_ID, RUN_LABEL, MAX(EXECUTED_AT_UTC) AS LATEST_AT
                FROM WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG
                GROUP BY RUN_ID, RUN_LABEL
                ORDER BY LATEST_AT DESC
                LIMIT 1
                """
            )
            latest = cur.fetchone()
            if latest:
                run_id, run_label, latest_at = latest[0], latest[1], str(latest[2])
                cur.execute(
                    """
                    SELECT
                        LAYER,
                        CHECK_NAME,
                        STATUS,
                        FAILED_COUNT,
                        DETAILS,
                        WAREHOUSE_NAME,
                        EXECUTED_BY_ROLE,
                        EXECUTED_AT_UTC
                    FROM WORKPLACE_DEV.GOVERNANCE.DATA_VALIDATION_LOG
                    WHERE RUN_ID = %s
                    ORDER BY
                        CASE LAYER WHEN 'UPSTREAM' THEN 1 WHEN 'MIDSTREAM' THEN 2 ELSE 3 END,
                        CHECK_NAME
                    """,
                    (run_id,),
                )
                chk_cols = [d[0] for d in cur.description]
                for r in cur.fetchall():
                    checks.append(
                        dict(
                            zip(
                                chk_cols,
                                [
                                    int(v)
                                    if isinstance(v, (int,)) or str(type(v).__name__) == "Decimal"
                                    else (str(v) if v is not None else None)
                                    for v in r
                                ],
                            )
                        )
                    )

                passed = sum(1 for c in checks if c.get("STATUS") == "PASS")
                warned = sum(1 for c in checks if c.get("STATUS") == "WARN")
                failed = sum(1 for c in checks if c.get("STATUS") == "FAIL")
                overall = "FAIL" if failed > 0 else ("WARN" if warned > 0 else "PASS")
                summary = {
                    "run_id": run_id,
                    "run_label": run_label,
                    "executed_at_utc": latest_at,
                    "total_checks": len(checks),
                    "passed": passed,
                    "warned": warned,
                    "failed": failed,
                    "overall_status": overall,
                }

            cur.execute(
                """
                SELECT
                    SOURCE_TABLE,
                    RECORD_KEY,
                    VALIDATION_ERROR_REASON,
                    SEVERITY,
                    INGESTED_AT
                FROM WORKPLACE_DEV.RAW.V_UPSTREAM_VALIDATION_ERRORS
                ORDER BY SEVERITY, SOURCE_TABLE, RECORD_KEY
                LIMIT 50
                """
            )
            q_cols = [d[0] for d in cur.description]
            for r in cur.fetchall():
                quarantine.append(dict(zip(q_cols, [str(v) if v is not None else None for v in r])))

        return {
            "summary": summary,
            "checks": checks,
            "quarantine": quarantine,
            "role": active_role,
        }
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.post("/api/data-validation/run")
def run_data_validation(role: str | None = None, sla_minutes: int = 1440) -> dict[str, Any]:
    """Execute SP_RUN_DATA_VALIDATION_SUITE on WH_WORKPLACE_ETL_XS and return latest results."""
    active_role = (role or os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS")).strip()
    if active_role not in AUDIT_ALLOWED_ROLES:
        raise HTTPException(
            status_code=403,
            detail="Running Data Validation is restricted to WS1 Admin and WS5 Governance.",
        )

    conn = None
    try:
        conn = connect_snowflake(active_role)
        with conn.cursor() as cur:
            cur.execute("USE WAREHOUSE WH_WORKPLACE_ETL_XS")
            cur.execute(
                "CALL WORKPLACE_DEV.GOVERNANCE.SP_RUN_DATA_VALIDATION_SUITE(%s, %s)",
                ("UI_DATA_VALIDATION", sla_minutes),
            )
            row = cur.fetchone()
        run_res = json.loads(row[0]) if row and isinstance(row[0], str) else (row[0] if row else {})
        payload = get_data_validation(role=active_role)
        payload["run_result"] = run_res
        return payload
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


# Serve built React frontend assets from frontend/dist
if (_FRONTEND_DIST / "assets").is_dir():
    app.mount("/assets", StaticFiles(directory=_FRONTEND_DIST / "assets"), name="assets")


@app.get("/{full_path:path}")
def serve_spa(full_path: str):
    """Serve the built React SPA from frontend/dist."""
    if full_path.startswith("api/") or full_path == "health":
        raise HTTPException(status_code=404, detail="Not found")
    candidate = _FRONTEND_DIST / full_path
    if full_path and candidate.is_file():
        return FileResponse(candidate)
    index_file = _FRONTEND_DIST / "index.html"
    if index_file.is_file():
        return FileResponse(
            index_file,
            headers={
                "Cache-Control": "no-store, no-cache, must-revalidate, max-age=0",
                "Pragma": "no-cache",
            },
        )
    return HTMLResponse(
        "<h2>Frontend not built yet.</h2><p>Run <code>python run_app.py</code> from the repository root.</p>",
        status_code=503,
    )


if __name__ == "__main__":
    host = os.getenv("WS4_WEB_HOST", "127.0.0.1")
    port = int(os.getenv("WS4_WEB_PORT", "8000"))
    uvicorn.run(app, host=host, port=port)
