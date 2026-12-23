import { Download, RefreshCw, ThumbsUp, X } from "lucide-react";
import type { AuditRecord } from "../types";
import { exportRecordsToCsv } from "../utils/exportCsv";

interface FeedbackDrawerProps {
  open: boolean;
  feedbacks: AuditRecord[];
  loading: boolean;
  onRefresh: () => void;
  onClose: () => void;
  onSelect: (rec: AuditRecord) => void;
}

export function FeedbackDrawer({
  open,
  feedbacks,
  loading,
  onRefresh,
  onClose,
  onSelect,
}: FeedbackDrawerProps) {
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
            <ThumbsUp className="w-5 h-5 text-emerald-600 shrink-0" />
            <div className="min-w-0">
              <h2 className="text-sm font-semibold text-slate-900">
                WS5 Answer Feedback Log
              </h2>
              <p className="text-[11px] text-slate-500 font-mono truncate">
                GOVERNANCE.FEEDBACK_LOG
              </p>
            </div>
          </div>
          <div className="flex items-center gap-1.5">
            <button
              type="button"
              disabled={feedbacks.length === 0}
              onClick={() =>
                exportRecordsToCsv(
                  `feedback_log_${new Date().toISOString().slice(0, 10)}.csv`,
                  feedbacks as Array<Record<string, unknown>>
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
          {feedbacks.length === 0 ? (
            <div className="text-center py-12 text-sm text-slate-400">
              No feedback recorded yet in Snowflake.
            </div>
          ) : (
            feedbacks.map((f, idx) => (
              <button
                key={`${f.FEEDBACK_LOG_ID || f.TRACE_ID || idx}`}
                type="button"
                onClick={() => onSelect(f)}
                className="w-full text-left rounded-xl bg-white border border-slate-200 hover:border-brand-500 hover:shadow-sm p-3.5 transition-all"
              >
                <div className="text-[13px] font-medium text-slate-900 line-clamp-2 mb-2">
                  {f.QUESTION_TEXT || f.FEEDBACK_COMMENT || "(feedback record)"}
                </div>
                <div className="flex flex-wrap items-center gap-1.5 text-[10.5px]">
                  <span
                    className={`px-1.5 py-0.5 rounded font-semibold border ${
                      f.FEEDBACK_CATEGORY === "HITL_FLAGGED"
                        ? "bg-rose-600 text-white border-rose-700 uppercase tracking-wide"
                        : f.FEEDBACK_IS_POSITIVE
                        ? "bg-emerald-50 text-emerald-700 border-emerald-200"
                        : "bg-rose-50 text-rose-700 border-rose-200"
                    }`}
                  >
                    {f.FEEDBACK_CATEGORY === "HITL_FLAGGED"
                      ? "FLAGGED"
                      : f.FEEDBACK_IS_POSITIVE
                      ? "Helpful"
                      : "Issue"}
                  </span>
                  <span className="px-1.5 py-0.5 rounded font-mono bg-brand-50 text-brand-700 border border-brand-100">
                    {(f.LLM_PROVIDER || "gemini").toUpperCase()} &middot;{" "}
                    {f.LLM_MODEL || "unknown"}
                  </span>
                  <span className="px-1.5 py-0.5 rounded bg-slate-100 text-slate-600 border border-slate-200">
                    {f.FEEDBACK_REVIEW_STATUS || "PENDING_REVIEW"}
                  </span>
                </div>
                <div className="mt-2 text-[11px] text-slate-500 truncate">
                  {f.USER_NAME} ({f.USER_ROLE}) &middot;{" "}
                  {f.FEEDBACK_CATEGORY || "USER_UI"}
                </div>
              </button>
            ))
          )}
        </div>
      </aside>
    </div>
  );
}
