import { X } from "lucide-react";
import type { AuditRecord } from "../types";
import { MarkdownRenderer } from "./MarkdownRenderer";

interface DetailModalProps {
  record: AuditRecord | null;
  onClose: () => void;
}

export function DetailModal({ record, onClose }: DetailModalProps) {
  if (!record) return null;

  const semViews = Array.isArray(record.SEMANTIC_VIEWS_USED)
    ? record.SEMANTIC_VIEWS_USED.join(", ")
    : record.SEMANTIC_VIEWS_USED || "None";
  const tools = Array.isArray(record.TOOLS_INVOKED)
    ? record.TOOLS_INVOKED.join(", ")
    : record.TOOLS_INVOKED || "None";
  const qids = Array.isArray(record.SQL_QUERY_IDS)
    ? record.SQL_QUERY_IDS.join("\n")
    : record.SQL_QUERY_IDS || record.PRIMARY_QUERY_ID || "None";
  const fbText =
    record.FEEDBACK_CATEGORY === "HITL_FLAGGED"
      ? "FLAGGED (Human-in-the-Loop)"
      : record.FEEDBACK_IS_POSITIVE === true
      ? "Helpful (Positive)"
      : record.FEEDBACK_IS_POSITIVE === false
      ? "Issue (Negative)"
      : "None";

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <div
        className="fixed inset-0 bg-slate-900/50 backdrop-blur-[2px]"
        onClick={onClose}
      />
      <div className="relative z-50 w-full max-w-3xl max-h-[88vh] bg-white rounded-2xl border border-slate-200 shadow-2xl flex flex-col overflow-hidden">
        <div className="px-6 py-4 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-4">
          <h3 className="text-[15px] font-semibold text-slate-900">
            Audit Record Details
          </h3>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-md border border-slate-200 bg-white text-slate-600 hover:bg-slate-100"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="p-6 overflow-y-auto clean-scroll space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3">
            {[
              ["Trace ID", record.TRACE_ID || "-"],
              [
                "User / Role",
                `${record.USER_NAME || "-"} · ${record.USER_ROLE || "-"}`,
              ],
              [
                "LLM Provider & Model",
                `${(record.LLM_PROVIDER || "gemini").toUpperCase()} · ${
                  record.LLM_MODEL || "unknown"
                }`,
              ],
              [
                "Status & Latency",
                `${record.ANSWER_STATUS || "-"} (${record.LATENCY_MS ?? "?"} ms)`,
              ],
              [
                "Timestamp (UTC)",
                record.CREATED_AT_UTC || record.FEEDBACK_AT_UTC || "-",
              ],
              [
                "Freshness & Feedback",
                `${record.FRESHNESS_STATUS || "CHECKED"} · ${fbText}`,
              ],
            ].map(([label, val]) => (
              <div
                key={label}
                className="rounded-lg bg-slate-50 border border-slate-200 px-3 py-2.5"
              >
                <div className="text-[10px] font-semibold uppercase tracking-wider text-slate-500 mb-0.5">
                  {label}
                </div>
                <div className="text-[12.5px] font-semibold text-slate-900 break-all">
                  {val}
                </div>
              </div>
            ))}
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="rounded-lg border border-slate-200 p-3">
              <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 mb-1">
                Semantic Views ({record.SEMANTIC_VERSION || "v1.0.0"})
              </div>
              <div className="text-[13px] text-slate-700">{semViews || "None"}</div>
            </div>
            <div className="rounded-lg border border-slate-200 p-3">
              <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 mb-1">
                Tools Invoked
              </div>
              <div className="text-[13px] text-slate-700">{tools || "None"}</div>
            </div>
          </div>

          <div className="rounded-lg border border-slate-200 p-3 bg-slate-50/70">
            <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 mb-1">
              Snowflake SQL Query IDs
            </div>
            <pre className="text-[12px] font-mono text-slate-800 whitespace-pre-wrap break-all m-0">
              {qids}
            </pre>
          </div>

          <div className="rounded-lg border border-slate-200 p-3.5">
            <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 mb-1">
              Question
            </div>
            <div className="text-sm text-slate-900">
              {record.QUESTION_TEXT || ""}
            </div>
          </div>

          <div className="rounded-lg border border-slate-200 p-3.5 bg-white">
            <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 mb-2">
              Recorded Answer
            </div>
            <MarkdownRenderer
              content={record.ANSWER_TEXT || "(no answer recorded)"}
            />
          </div>
        </div>
      </div>
    </div>
  );
}
