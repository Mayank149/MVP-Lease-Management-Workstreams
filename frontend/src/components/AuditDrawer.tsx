import { Download, RefreshCw, ShieldCheck, X } from "lucide-react";
import type { AuditRecord } from "../types";
import { exportRecordsToCsv } from "../utils/exportCsv";

interface AuditDrawerProps {
  open: boolean;
  traces: AuditRecord[];
  loading: boolean;
  onRefresh: () => void;
  onClose: () => void;
  onSelect: (rec: AuditRecord) => void;
}

export function AuditDrawer({
  open,
  traces,
  loading,
  onRefresh,
  onClose,
  onSelect,
}: AuditDrawerProps) {
  if (!open) return null;

  return (
    <div className="fixed inset-0 z-40 flex justify-end">
      <div
        className="fixed inset-0 bg-slate-900/40 backdrop-blur-[2px]"
        onClick={onClose}
      />
      <aside className="relative z-50 w-full max-w-md bg-white border-l border-slate-200 shadow-2xl flex flex-col h-full">
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between gap-3 bg-slate-50">
          <div className="flex items-center gap-2.5 min-w-0">
            <ShieldCheck className="w-5 h-5 text-brand-600 shrink-0" />
            <div className="min-w-0">
              <h2 className="text-sm font-semibold text-slate-900">
                WS5 Governance Audit Log
              </h2>
              <p className="text-[11px] text-slate-500 font-mono truncate">
                GOVERNANCE.ANSWER_LOG
              </p>
            </div>
          </div>
          <div className="flex items-center gap-1.5">
            <button
              type="button"
              disabled={traces.length === 0}
              onClick={() =>
                exportRecordsToCsv(
                  `audit_log_${new Date().toISOString().slice(0, 10)}.csv`,
                  traces as Array<Record<string, unknown>>
                )
              }
              className="p-1.5 rounded-md border border-slate-200 bg-white text-slate-600 hover:bg-slate-100 disabled:opacity-40 transition-colors"
              title="Export CSV"
            >
              <Download className="w-4 h-4" />
            </button>
            <button
              type="button"
              onClick={onRefresh}
              className="p-1.5 rounded-md border border-slate-200 bg-white text-slate-600 hover:bg-slate-100 transition-colors"
              title="Refresh"
            >
              <RefreshCw className={`w-4 h-4 ${loading ? "animate-spin" : ""}`} />
            </button>
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded-md border border-slate-200 bg-white text-slate-600 hover:bg-slate-100 transition-colors"
              title="Close"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto clean-scroll p-4 space-y-2.5 bg-slate-50/50">
          {traces.length === 0 ? (
            <div className="text-center py-12 text-sm text-slate-400">
              No audit records found in Snowflake yet.
            </div>
          ) : (
            traces.map((t, idx) => {
              const isOk = t.ANSWER_STATUS === "ANSWERED";
              const sem = Array.isArray(t.SEMANTIC_VIEWS_USED)
                ? t.SEMANTIC_VIEWS_USED.join(", ")
                : t.SEMANTIC_VIEWS_USED;
              return (
                <button
                  key={`${t.TRACE_ID || idx}`}
                  type="button"
                  onClick={() => onSelect(t)}
                  className="w-full text-left rounded-xl bg-white border border-slate-200 hover:border-brand-500 hover:shadow-sm p-3.5 transition-all"
                >
                  <div className="text-[13px] font-medium text-slate-900 line-clamp-2 mb-2">
                    {t.QUESTION_TEXT || "(no question)"}
                  </div>
                  <div className="flex flex-wrap items-center gap-1.5 text-[10.5px]">
                    <span
                      className={`px-1.5 py-0.5 rounded font-semibold border ${
                        isOk
                          ? "bg-emerald-50 text-emerald-700 border-emerald-200"
                          : "bg-amber-50 text-amber-800 border-amber-200"
                      }`}
                    >
                      {t.ANSWER_STATUS}
                    </span>
                    <span className="px-1.5 py-0.5 rounded font-mono bg-brand-50 text-brand-700 border border-brand-100">
                      {(t.LLM_PROVIDER || "gemini").toUpperCase()} &middot;{" "}
                      {t.LLM_MODEL || "unknown"}
                    </span>
                    {t.FEEDBACK_CATEGORY === "HITL_FLAGGED" ? (
                      <span className="px-1.5 py-0.5 rounded bg-rose-600 text-white border border-rose-700 font-semibold uppercase tracking-wide">
                        FLAGGED
                      </span>
                    ) : t.FEEDBACK_IS_POSITIVE === true ? (
                      <span className="px-1.5 py-0.5 rounded bg-emerald-50 text-emerald-700 border border-emerald-200 font-semibold">
                        Helpful
                      </span>
                    ) : t.FEEDBACK_IS_POSITIVE === false ? (
                      <span className="px-1.5 py-0.5 rounded bg-rose-50 text-rose-700 border border-rose-200 font-semibold">
                        Issue
                      </span>
                    ) : null}
                  </div>
                  <div className="mt-2 text-[11px] text-slate-500 truncate">
                    {t.USER_NAME} ({t.USER_ROLE})
                    {sem ? ` · ${sem}` : ""} &middot;{" "}
                    {t.LATENCY_MS != null ? `${t.LATENCY_MS} ms` : "?"}
                  </div>
                </button>
              );
            })
          )}
        </div>
      </aside>
    </div>
  );
}
