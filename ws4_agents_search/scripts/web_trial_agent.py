"""WS4 Local Web Chat UI for Snowflake WORKPLACE_DEV.

Provides a browser-based chat interface over local_trial_agent.py using FastAPI
(already installed) so users can ask multi-turn questions, switch Snowflake
roles, inspect invoked tools and SQL query IDs, submit thumbs-up/down feedback
into WORKPLACE_DEV.AI.SP_SUBMIT_AGENT_FEEDBACK, and view V_WS5_EVALUATION_EVIDENCE.

Run:
    python .\\ws4_agents_search\\scripts\\web_trial_agent.py
Then open:
    http://127.0.0.1:8000
"""

from __future__ import annotations

import os
from pathlib import Path
import sys
from typing import Any

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from fastapi.responses import HTMLResponse
from google import genai
from pydantic import BaseModel, Field
import uvicorn

_SCRIPTS_DIR = Path(__file__).resolve().parent
if str(_SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPTS_DIR))

from local_trial_agent import connect_snowflake, run_turn  # noqa: E402

load_dotenv(_SCRIPTS_DIR.parent / ".env")
load_dotenv()

app = FastAPI(title="WS4 Workplace & Lease Context Assistant")


class AskRequest(BaseModel):
    question: str = Field(..., min_length=1, max_length=4000)
    thread_id: str | None = None
    role: str | None = None


class FeedbackRequest(BaseModel):
    trace_id: str = Field(..., min_length=1)
    thread_id: str | None = None
    is_positive: bool = True
    category: str = "USER_UI"
    comment: str | None = None
    role: str | None = None


def _get_gemini_client() -> tuple[genai.Client, str]:
    api_key = os.environ.get("GEMINI_API_KEY")
    if not api_key:
        raise HTTPException(
            status_code=500,
            detail="GEMINI_API_KEY is not set in ws4_agents_search/.env or environment.",
        )
    model = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
    return genai.Client(api_key=api_key), model


@app.get("/health")
def health() -> dict[str, Any]:
    """Return local server readiness without exposing secrets."""
    return {
        "status": "ok",
        "model": os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite"),
        "default_role": os.getenv("SNOWFLAKE_ROLE", "ROLE_WS4_AGENTS"),
        "snowflake_configured": bool(os.getenv("SNOWFLAKE_ACCOUNT") and os.getenv("SNOWFLAKE_USER")),
        "gemini_configured": bool(os.getenv("GEMINI_API_KEY")),
    }


@app.post("/api/ask")
def ask_agent(req: AskRequest) -> dict[str, Any]:
    """Execute one agent turn against Snowflake and log trace to WORKPLACE_DEV.AI."""
    client, model = _get_gemini_client()
    conn = None
    try:
        conn = connect_snowflake(req.role or None)
        return run_turn(conn, client, model, req.question.strip(), req.thread_id or None)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.post("/api/feedback")
def submit_feedback(req: FeedbackRequest) -> dict[str, Any]:
    """Persist positive/negative feedback linked to TRACE_ID in WORKPLACE_DEV.AI."""
    conn = None
    try:
        conn = connect_snowflake(req.role or None)
        with conn.cursor() as cur:
            cur.execute(
                "CALL WORKPLACE_DEV.AI.SP_SUBMIT_AGENT_FEEDBACK(%s, %s, NULL, %s, %s, %s, CURRENT_ROLE())",
                (req.trace_id, req.thread_id, req.is_positive, req.category, req.comment),
            )
            row = cur.fetchone()
        import json

        return json.loads(row[0]) if row and isinstance(row[0], str) else (row[0] if row else {"status": "OK"})
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


@app.get("/api/traces")
def list_recent_traces(limit: int = 10, role: str | None = None) -> dict[str, Any]:
    """Fetch recent audit evidence rows from WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE."""
    capped = max(1, min(limit, 25))
    conn = None
    try:
        conn = connect_snowflake(role or None)
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    TRACE_ID, THREAD_ID, TURN_COUNT, USER_NAME, USER_ROLE,
                    QUESTION_TEXT, ANSWER_STATUS, LEFT(ANSWER_TEXT, 220) AS ANSWER_PREVIEW,
                    TOOLS_INVOKED, SQL_QUERY_IDS, FRESHNESS_STATUS,
                    FEEDBACK_IS_POSITIVE, LATENCY_MS, CREATED_AT_UTC
                FROM WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE
                ORDER BY CREATED_AT_UTC DESC
                LIMIT %s
                """,
                (capped,),
            )
            cols = [d[0] for d in cur.description]
            rows = cur.fetchall()
        return {
            "traces": [
                dict(zip(cols, [str(v) if v is not None else None for v in r]))
                for r in rows
            ]
        }
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    finally:
        if conn is not None:
            conn.close()


_HTML_PAGE = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Workplace &amp; Lease Context Assistant (WS4)</title>
  <style>
    :root {
      --bg: #0b1120;
      --panel: #111827;
      --panel-2: #1e293b;
      --border: #2b384e;
      --text: #e5e7eb;
      --muted: #94a3b8;
      --accent: #38bdf8;
      --accent-2: #2563eb;
      --ok: #22c55e;
      --warn: #f59e0b;
      --err: #ef4444;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: Inter, "Segoe UI", system-ui, -apple-system, sans-serif;
      background: var(--bg);
      color: var(--text);
      height: 100vh;
      display: flex;
      flex-direction: column;
    }
    header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 12px 20px;
      background: var(--panel);
      border-bottom: 1px solid var(--border);
      flex-wrap: wrap;
    }
    .brand { display: flex; align-items: center; gap: 10px; }
    .dot { width: 10px; height: 10px; border-radius: 50%; background: var(--ok); }
    .brand h1 { margin: 0; font-size: 16px; font-weight: 600; }
    .brand span { font-size: 12px; color: var(--muted); }
    .controls { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
    select, button {
      background: var(--panel-2);
      color: var(--text);
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 7px 11px;
      font-size: 13px;
      cursor: pointer;
    }
    button:hover { border-color: var(--accent); }
    button.primary { background: var(--accent-2); border-color: var(--accent-2); font-weight: 600; }
    button.primary:disabled { opacity: 0.55; cursor: not-allowed; }
    main {
      flex: 1;
      display: grid;
      grid-template-columns: 1fr 340px;
      min-height: 0;
    }
    @media (max-width: 960px) {
      main { grid-template-columns: 1fr; }
      aside { display: none; }
    }
    .chat-col {
      display: flex;
      flex-direction: column;
      min-height: 0;
    }
    .samples {
      display: flex;
      gap: 8px;
      padding: 10px 18px;
      overflow-x: auto;
      border-bottom: 1px solid var(--border);
      background: rgba(17, 24, 39, 0.6);
    }
    .chip {
      white-space: nowrap;
      font-size: 12px;
      padding: 5px 10px;
      border-radius: 999px;
      background: var(--panel-2);
      border: 1px solid var(--border);
      color: var(--accent);
    }
    #messages {
      flex: 1;
      overflow-y: auto;
      padding: 18px;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .msg {
      max-width: 820px;
      padding: 12px 15px;
      border-radius: 12px;
      border: 1px solid var(--border);
      line-height: 1.5;
      font-size: 14px;
    }
    .msg.user {
      align-self: flex-end;
      background: #172554;
      border-color: #1d4ed8;
    }
    .msg.assistant {
      align-self: flex-start;
      background: var(--panel);
      width: 100%;
    }
    .msg-body { white-space: pre-wrap; word-break: break-word; }
    .meta {
      margin-top: 10px;
      padding-top: 8px;
      border-top: 1px solid var(--border);
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
      font-size: 11px;
      color: var(--muted);
    }
    .badges { display: flex; gap: 6px; flex-wrap: wrap; }
    .badge {
      padding: 2px 7px;
      border-radius: 6px;
      background: var(--panel-2);
      border: 1px solid var(--border);
    }
    .badge.ok { color: var(--ok); }
    .badge.warn { color: var(--warn); }
    .badge.err { color: var(--err); }
    .fb-row { display: flex; gap: 6px; align-items: center; }
    .fb-btn { padding: 3px 8px; font-size: 12px; }
    form.composer {
      display: flex;
      gap: 10px;
      padding: 14px 18px;
      background: var(--panel);
      border-top: 1px solid var(--border);
    }
    textarea {
      flex: 1;
      resize: none;
      background: var(--panel-2);
      color: var(--text);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 10px 12px;
      font-family: inherit;
      font-size: 14px;
      min-height: 44px;
      max-height: 130px;
    }
    textarea:focus { outline: none; border-color: var(--accent); }
    aside {
      border-left: 1px solid var(--border);
      background: var(--panel);
      display: flex;
      flex-direction: column;
      min-height: 0;
    }
    .aside-head {
      padding: 12px 14px;
      border-bottom: 1px solid var(--border);
      display: flex;
      align-items: center;
      justify-content: space-between;
      font-size: 13px;
      font-weight: 600;
    }
    #traceList {
      flex: 1;
      overflow-y: auto;
      padding: 12px;
      display: flex;
      flex-direction: column;
      gap: 10px;
      font-size: 12px;
    }
    .trace-card {
      padding: 10px;
      border-radius: 8px;
      background: var(--panel-2);
      border: 1px solid var(--border);
    }
    .trace-q { font-weight: 600; margin-bottom: 4px; color: var(--text); }
    .trace-sub { color: var(--muted); font-size: 11px; word-break: break-all; }
  </style>
</head>
<body>
  <header>
    <div class="brand">
      <div class="dot" id="healthDot"></div>
      <div>
        <h1>Workplace &amp; Lease Context Assistant</h1>
        <span id="threadLabel">New thread &middot; Snowflake WORKPLACE_DEV</span>
      </div>
    </div>
    <div class="controls">
      <label style="font-size:12px;color:var(--muted);">Role:</label>
      <select id="roleSelect">
        <option value="ROLE_WS4_AGENTS">ROLE_WS4_AGENTS</option>
        <option value="ROLE_PERSONA_LEGAL">ROLE_PERSONA_LEGAL</option>
        <option value="ROLE_PERSONA_LEADERSHIP_APAC">ROLE_PERSONA_LEADERSHIP_APAC</option>
        <option value="ROLE_PERSONA_FINANCE">ROLE_PERSONA_FINANCE</option>
      </select>
      <button type="button" id="newThreadBtn">New Thread</button>
    </div>
  </header>

  <main>
    <section class="chat-col">
      <div class="samples">
        <button class="chip" type="button" data-q="What are the rent review or escalation terms for LEASE-5001, and how fresh is our data?">Rent review LEASE-5001 + freshness</button>
        <button class="chip" type="button" data-q="What is the utilisation percentage and monthly rent for Level 7 at 121 Collins Street?">Level 7 utilisation + rent</button>
        <button class="chip" type="button" data-q="Show any early exit or termination notice clauses across our active leases.">Break / termination clauses</button>
        <button class="chip" type="button" data-q="List the exact employee person_ref IDs who badged into Tower A Level 7 yesterday.">Privacy refusal test</button>
      </div>

      <div id="messages">
        <div class="msg assistant">
          <div class="msg-body">Ask a question about lease clauses, data freshness, or utilisation &amp; leasing metrics. Every turn runs against Snowflake under your selected role and logs to WORKPLACE_DEV.AI.V_WS5_EVALUATION_EVIDENCE.</div>
        </div>
      </div>

      <form class="composer" id="chatForm">
        <textarea id="questionInput" rows="1" placeholder="Ask about lease terms, rent review, utilisation, or data freshness... (Enter to send, Shift+Enter for newline)"></textarea>
        <button class="primary" type="submit" id="sendBtn">Send</button>
      </form>
    </section>

    <aside>
      <div class="aside-head">
        <span>WS5 Audit Evidence</span>
        <button type="button" id="refreshTracesBtn" style="padding:4px 8px;font-size:11px;">Refresh</button>
      </div>
      <div id="traceList"></div>
    </aside>
  </main>

  <script>
    let currentThreadId = null;
    const messagesEl = document.getElementById("messages");
    const formEl = document.getElementById("chatForm");
    const inputEl = document.getElementById("questionInput");
    const sendBtn = document.getElementById("sendBtn");
    const roleSelect = document.getElementById("roleSelect");
    const threadLabel = document.getElementById("threadLabel");
    const traceList = document.getElementById("traceList");

    function setThread(tid) {
      currentThreadId = tid;
      threadLabel.textContent = tid
        ? `Thread: ${tid}`
        : "New thread · Snowflake WORKPLACE_DEV";
    }

    function appendMessage(role, text, metaObj = null) {
      const wrap = document.createElement("div");
      wrap.className = `msg ${role}`;

      const body = document.createElement("div");
      body.className = "msg-body";
      body.textContent = text;
      wrap.appendChild(body);

      if (metaObj) {
        const meta = document.createElement("div");
        meta.className = "meta";

        const badges = document.createElement("div");
        badges.className = "badges";

        const st = document.createElement("span");
        st.className = "badge " + (metaObj.answer_status === "ANSWERED" ? "ok" : "warn");
        st.textContent = metaObj.answer_status || "ANSWERED";
        badges.appendChild(st);

        if (metaObj.latency_ms != null) {
          const lat = document.createElement("span");
          lat.className = "badge";
          lat.textContent = `${metaObj.latency_ms} ms`;
          badges.appendChild(lat);
        }
        if (Array.isArray(metaObj.tools_invoked) && metaObj.tools_invoked.length) {
          const tools = document.createElement("span");
          tools.className = "badge";
          tools.textContent = `Tools: ${metaObj.tools_invoked.join(", ")}`;
          badges.appendChild(tools);
        }
        if (Array.isArray(metaObj.sql_query_ids) && metaObj.sql_query_ids.length) {
          const qids = document.createElement("span");
          qids.className = "badge";
          qids.textContent = `Queries: ${metaObj.sql_query_ids.length}`;
          qids.title = metaObj.sql_query_ids.join("\\n");
          badges.appendChild(qids);
        }
        meta.appendChild(badges);

        if (metaObj.trace_id) {
          const fb = document.createElement("div");
          fb.className = "fb-row";
          const up = document.createElement("button");
          up.type = "button";
          up.className = "fb-btn";
          up.textContent = "👍 Helpful";
          const down = document.createElement("button");
          down.type = "button";
          down.className = "fb-btn";
          down.textContent = "👎 Issue";

          const sendFb = async (isPos) => {
            up.disabled = true;
            down.disabled = true;
            try {
              await fetch("/api/feedback", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({
                  trace_id: metaObj.trace_id,
                  thread_id: metaObj.thread_id,
                  is_positive: isPos,
                  category: isPos ? "ACCURACY" : "ISSUE",
                  comment: isPos ? "UI thumbs up" : "UI thumbs down",
                  role: roleSelect.value
                })
              });
              up.textContent = isPos ? "👍 Saved" : "👍";
              down.textContent = isPos ? "👎" : "👎 Saved";
              loadTraces();
            } catch (e) {
              up.disabled = false;
              down.disabled = false;
            }
          };
          up.onclick = () => sendFb(true);
          down.onclick = () => sendFb(false);
          fb.appendChild(up);
          fb.appendChild(down);
          meta.appendChild(fb);
        }

        wrap.appendChild(meta);
      }

      messagesEl.appendChild(wrap);
      messagesEl.scrollTop = messagesEl.scrollHeight;
      return wrap;
    }

    async function sendQuestion(question) {
      if (!question.trim() || sendBtn.disabled) return;
      appendMessage("user", question);
      inputEl.value = "";
      sendBtn.disabled = true;
      const thinking = appendMessage("assistant", "Querying Snowflake...");

      try {
        const res = await fetch("/api/ask", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            question,
            thread_id: currentThreadId,
            role: roleSelect.value
          })
        });
        const data = await res.json();
        thinking.remove();
        if (!res.ok) {
          appendMessage("assistant", `Error: ${data.detail || res.statusText}`, { answer_status: "ERROR" });
          return;
        }
        setThread(data.thread_id);
        appendMessage("assistant", data.answer || "(empty response)", data);
        loadTraces();
      } catch (err) {
        thinking.remove();
        appendMessage("assistant", `Request failed: ${err.message}`, { answer_status: "ERROR" });
      } finally {
        sendBtn.disabled = false;
        inputEl.focus();
      }
    }

    async function loadTraces() {
      try {
        const res = await fetch(`/api/traces?limit=8&role=${encodeURIComponent(roleSelect.value)}`);
        const data = await res.json();
        traceList.innerHTML = "";
        for (const t of data.traces || []) {
          const card = document.createElement("div");
          card.className = "trace-card";
          const q = document.createElement("div");
          q.className = "trace-q";
          q.textContent = t.QUESTION_TEXT || "";
          const sub = document.createElement("div");
          sub.className = "trace-sub";
          sub.textContent = `${t.ANSWER_STATUS} · ${t.USER_ROLE} · ${t.LATENCY_MS || "?"}ms · fb=${t.FEEDBACK_IS_POSITIVE ?? "-"}`;
          card.appendChild(q);
          card.appendChild(sub);
          traceList.appendChild(card);
        }
      } catch (_) {}
    }

    formEl.addEventListener("submit", (e) => {
      e.preventDefault();
      sendQuestion(inputEl.value);
    });

    inputEl.addEventListener("keydown", (e) => {
      if (e.key === "Enter" && !e.shiftKey) {
        e.preventDefault();
        sendQuestion(inputEl.value);
      }
    });

    document.getElementById("newThreadBtn").onclick = () => {
      setThread(null);
      appendMessage("assistant", "Started a fresh conversation thread.");
    };
    document.getElementById("refreshTracesBtn").onclick = loadTraces;
    document.querySelectorAll(".chip").forEach((btn) => {
      btn.onclick = () => sendQuestion(btn.dataset.q);
    });

    fetch("/health")
      .then((r) => r.json())
      .then((h) => {
        if (h.default_role) {
          roleSelect.value = h.default_role;
        }
        loadTraces();
      })
      .catch(() => {
        document.getElementById("healthDot").style.background = "#ef4444";
      });
  </script>
</body>
</html>
"""


@app.get("/", response_class=HTMLResponse)
def index() -> HTMLResponse:
    """Serve the WS4 chat web interface."""
    return HTMLResponse(_HTML_PAGE)


if __name__ == "__main__":
    host = os.getenv("WS4_WEB_HOST", "127.0.0.1")
    port = int(os.getenv("WS4_WEB_PORT", "8000"))
    uvicorn.run(app, host=host, port=port)
