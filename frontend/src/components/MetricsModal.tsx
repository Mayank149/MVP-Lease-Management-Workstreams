import { useRef, useState } from "react";
import { BarChart3, ChevronDown, ChevronUp, Download, Loader2, Play, X } from "lucide-react";
import type { MetricsResponse } from "../types";
import { exportRecordsToCsv } from "../utils/exportCsv";

interface MetricsModalProps {
  open: boolean;
  data: MetricsResponse | null;
  loading: boolean;
  running: boolean;
  error: string | null;
  onClose: () => void;
  onRunEval: () => void;
}

export function MetricsModal({
  open,
  data,
  loading,
  running,
  error,
  onClose,
  onRunEval,
}: MetricsModalProps) {
  const [showCases, setShowCases] = useState(false);
  const casesRef = useRef<HTMLDivElement | null>(null);

  if (!open) return null;

  const sc = data?.scorecard || {};
  const cats = data?.categories || [];
  const cases = data?.cases || [];

  const handleToggleCases = () => {
    setShowCases((prev) => {
      const next = !prev;
      if (next) {
        setTimeout(() => {
          casesRef.current?.scrollIntoView({ behavior: "smooth", block: "start" });
        }, 60);
      }
      return next;
    });
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <div
        className="fixed inset-0 bg-slate-900/50 backdrop-blur-[2px]"
        onClick={onClose}
      />
      <div className="relative z-50 w-full max-w-4xl max-h-[88vh] bg-white rounded-2xl border border-slate-200 shadow-2xl flex flex-col overflow-hidden">
        <div className="px-6 py-4 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-4">
          <div className="flex items-center gap-2.5">
            <BarChart3 className="w-5 h-5 text-brand-600" />
            <div>
              <h3 className="text-[15px] font-semibold text-slate-900">
                Model Accuracy &amp; Governance Scorecard
              </h3>
              <p className="text-[11px] text-slate-500">
                Latest Run: <strong className="text-slate-700">{sc.RUN_LABEL || "None"}</strong>{" "}
                ({sc.EVAL_STATUS || "PENDING"})
              </p>
            </div>
          </div>
          <div className="flex items-center gap-2">
            <button
              type="button"
              disabled={cases.length === 0}
              onClick={() =>
                exportRecordsToCsv(
                  `evaluation_cases_${new Date().toISOString().slice(0, 10)}.csv`,
                  cases as unknown as Array<Record<string, unknown>>
                )
              }
              className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 disabled:opacity-40 text-xs font-medium text-slate-700"
              title="Export evaluation cases as CSV"
            >
              <Download className="w-3.5 h-3.5" />
              CSV
            </button>
            <button
              type="button"
              onClick={handleToggleCases}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-xs font-medium text-slate-700"
            >
              {showCases ? <ChevronUp className="w-3.5 h-3.5" /> : <ChevronDown className="w-3.5 h-3.5" />}
              {showCases ? "Hide" : "Show"} Cases ({cases.length})
            </button>
            <button
              type="button"
              disabled={running}
              onClick={onRunEval}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-brand-600 hover:bg-brand-700 disabled:opacity-50 text-xs font-semibold text-white"
            >
              {running ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : (
                <Play className="w-3.5 h-3.5" />
              )}
              {running ? "Running..." : "Run All Eval Cases"}
            </button>
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded-md border border-slate-200 bg-white text-slate-600 hover:bg-slate-100"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        <div className="p-6 overflow-y-auto clean-scroll space-y-5">
          {loading ? (
            <div className="py-16 flex items-center justify-center gap-2 text-sm text-slate-500">
              <Loader2 className="w-4 h-4 animate-spin text-brand-600" />
              Loading live Snowflake metrics...
            </div>
          ) : error ? (
            <div className="rounded-lg bg-rose-50 border border-rose-200 text-rose-700 px-4 py-3 text-sm">
              {error}
            </div>
          ) : (
            <>
              {/* 4 KPI Cards */}
              <div className="grid grid-cols-2 lg:grid-cols-4 gap-3.5">
                <div className="rounded-xl bg-slate-50 border border-slate-200 p-4">
                  <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                    Eval Accuracy
                  </div>
                  <div className="text-2xl font-bold text-emerald-700 mt-1">
                    {sc.EVAL_PASS_RATE_PCT != null ? `${sc.EVAL_PASS_RATE_PCT}%` : "0%"}
                  </div>
                  <div className="text-[11.5px] text-slate-500 mt-0.5">
                    {sc.EVAL_PASSED_CASES ?? 0} / {sc.EVAL_TOTAL_CASES ?? 0} cases passed
                  </div>
                </div>
                <div className="rounded-xl bg-slate-50 border border-slate-200 p-4">
                  <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                    Grounded Tool Rate
                  </div>
                  <div className="text-2xl font-bold text-slate-900 mt-1">
                    {sc.LIVE_GROUNDED_RATE_PCT != null
                      ? `${sc.LIVE_GROUNDED_RATE_PCT}%`
                      : "0%"}
                  </div>
                  <div className="text-[11.5px] text-slate-500 mt-0.5">
                    {sc.LIVE_TOTAL_QUERIES ?? 0} live queries logged
                  </div>
                </div>
                <div className="rounded-xl bg-slate-50 border border-slate-200 p-4">
                  <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                    User Satisfaction
                  </div>
                  <div className="text-2xl font-bold text-slate-900 mt-1">
                    {sc.CSAT_PCT != null ? `${sc.CSAT_PCT}%` : "N/A"}
                  </div>
                  <div className="text-[11.5px] text-slate-500 mt-0.5">
                    {sc.POSITIVE_FEEDBACK_COUNT ?? 0} helpful /{" "}
                    {sc.TOTAL_FEEDBACK_COUNT ?? 0} rated
                  </div>
                </div>
                <div className="rounded-xl bg-slate-50 border border-slate-200 p-4">
                  <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                    Avg Latency &amp; LLMs
                  </div>
                  <div className="text-2xl font-bold text-slate-900 mt-1">
                    {sc.AVG_LATENCY_MS != null
                      ? `${(sc.AVG_LATENCY_MS / 1000).toFixed(1)}s`
                      : "0s"}
                  </div>
                  <div className="text-[11.5px] text-slate-500 mt-0.5">
                    Gemini: {sc.GEMINI_QUERY_COUNT ?? 0} &middot; Groq:{" "}
                    {sc.GROQ_QUERY_COUNT ?? 0}
                  </div>
                </div>
              </div>

              {/* Category Accuracy Bars */}
              <div className="rounded-xl border border-slate-200 p-4 space-y-3">
                <div className="text-[11px] font-semibold uppercase tracking-wider text-brand-700">
                  Evaluation Accuracy by Category
                </div>
                {cats.length === 0 ? (
                  <div className="text-sm text-slate-400">
                    No evaluation run recorded yet. Click &ldquo;Run All Eval Cases&rdquo;.
                  </div>
                ) : (
                  <div className="space-y-3">
                    {cats.map((c) => {
                      const pct = c.TOTAL_CASES
                        ? Math.round((100 * c.PASSED_CASES) / c.TOTAL_CASES)
                        : 0;
                      return (
                        <div key={c.CASE_CATEGORY} className="space-y-1">
                          <div className="flex justify-between text-xs font-medium text-slate-700">
                            <span>{c.CASE_CATEGORY}</span>
                            <span>
                              {c.PASSED_CASES} / {c.TOTAL_CASES} ({pct}%)
                            </span>
                          </div>
                          <div className="h-2 rounded-full bg-slate-100 overflow-hidden">
                            <div
                              className={`h-full rounded-full transition-all ${
                                pct < 100 ? "bg-amber-500" : "bg-emerald-500"
                              }`}
                              style={{ width: `${pct}%` }}
                            />
                          </div>
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>

              {/* Expandable Evaluation Cases Table */}
              {showCases && (
                <div
                  ref={casesRef}
                  className="rounded-xl border border-slate-200 overflow-hidden"
                >
                  <div className="px-4 py-2.5 bg-slate-50 border-b border-slate-200 text-[11px] font-semibold uppercase tracking-wider text-brand-700">
                    Evaluation Cases Executed ({cases.length})
                  </div>
                  <div className="overflow-x-auto">
                    <table className="w-full text-left border-collapse text-[12.5px]">
                      <thead className="bg-slate-50 text-slate-600">
                        <tr>
                          <th className="px-3 py-2 border-b border-slate-200 font-semibold whitespace-nowrap">
                            ID
                          </th>
                          <th className="px-3 py-2 border-b border-slate-200 font-semibold whitespace-nowrap">
                            Category
                          </th>
                          <th className="px-3 py-2 border-b border-slate-200 font-semibold">
                            Case &amp; Evidence
                          </th>
                          <th className="px-3 py-2 border-b border-slate-200 font-semibold whitespace-nowrap">
                            Result
                          </th>
                        </tr>
                      </thead>
                      <tbody>
                        {cases.map((cs) => (
                          <tr
                            key={cs.CASE_ID}
                            className="border-b border-slate-100 last:border-b-0 hover:bg-slate-50/70"
                          >
                            <td className="px-3 py-2.5 font-mono font-semibold text-slate-800 whitespace-nowrap align-top">
                              {cs.CASE_ID}
                            </td>
                            <td className="px-3 py-2.5 text-slate-500 whitespace-nowrap align-top">
                              {cs.CASE_CATEGORY}
                            </td>
                            <td className="px-3 py-2.5 text-slate-800 align-top">
                              <div>{cs.QUESTION_TEXT || ""}</div>
                              {cs.ACTUAL_SUMMARY && (
                                <div className="text-[11px] text-slate-500 mt-0.5">
                                  {cs.ACTUAL_SUMMARY}
                                </div>
                              )}
                            </td>
                            <td className="px-3 py-2.5 whitespace-nowrap align-top">
                              <span
                                className={`px-2 py-0.5 rounded-md border text-[11px] font-semibold ${
                                  cs.OBSERVED_OUTCOME === "PASS"
                                    ? "bg-emerald-50 text-emerald-700 border-emerald-200"
                                    : cs.OBSERVED_OUTCOME === "FAIL"
                                    ? "bg-rose-50 text-rose-700 border-rose-200"
                                    : "bg-amber-50 text-amber-800 border-amber-200"
                                }`}
                              >
                                {cs.OBSERVED_OUTCOME}
                              </span>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  );
}
