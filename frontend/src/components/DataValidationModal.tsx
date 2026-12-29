import { useState } from "react";
import {
  AlertTriangle,
  CheckCircle2,
  ChevronDown,
  ChevronUp,
  Database,
  Download,
  Loader2,
  Play,
  X,
  XCircle,
} from "lucide-react";
import type { DataValidationResponse } from "../types";
import { exportRecordsToCsv } from "../utils/exportCsv";

interface DataValidationModalProps {
  open: boolean;
  data: DataValidationResponse | null;
  loading: boolean;
  running: boolean;
  error: string | null;
  onClose: () => void;
  onRunValidation: () => void;
}

function StatusBadge({ status }: { status?: string | null }) {
  const s = (status || "").toUpperCase();
  if (s === "PASS") {
    return (
      <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-semibold bg-emerald-50 text-emerald-700 border border-emerald-200">
        <CheckCircle2 className="w-3 h-3" /> PASS
      </span>
    );
  }
  if (s === "WARN") {
    return (
      <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-semibold bg-amber-50 text-amber-700 border border-amber-200">
        <AlertTriangle className="w-3 h-3" /> WARN
      </span>
    );
  }
  return (
    <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-semibold bg-rose-50 text-rose-700 border border-rose-200">
      <XCircle className="w-3 h-3" /> {s || "FAIL"}
    </span>
  );
}

export function DataValidationModal({
  open,
  data,
  loading,
  running,
  error,
  onClose,
  onRunValidation,
}: DataValidationModalProps) {
  const [showQuarantine, setShowQuarantine] = useState(true);
  const [showRejections, setShowRejections] = useState(true);

  if (!open) return null;

  const summary = data?.summary || {};
  const checks = data?.checks || [];
  const quarantine = data?.quarantine || [];
  const rejections = data?.document_rejections || [];
  const thresholdPct = data?.rejection_threshold_pct ?? 10;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <div
        className="fixed inset-0 bg-slate-900/50 backdrop-blur-[2px]"
        onClick={onClose}
      />
      <div className="relative z-50 w-full max-w-5xl max-h-[88vh] bg-white rounded-2xl border border-slate-200 shadow-2xl flex flex-col overflow-hidden">
        <div className="px-6 py-4 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-4">
          <div className="flex items-center gap-2.5">
            <Database className="w-5 h-5 text-brand-600" />
            <div>
              <div className="flex items-center gap-2">
                <h3 className="text-[15px] font-semibold text-slate-900">
                  Data Validation Suite
                </h3>
                {summary.overall_status && (
                  <StatusBadge status={summary.overall_status} />
                )}
              </div>
              <p className="text-[11px] text-slate-500">
                Latest Run:{" "}
                <strong className="text-slate-700">
                  {summary.run_label || "None"}
                </strong>
                {summary.executed_at_utc ? ` · ${summary.executed_at_utc}` : ""}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2">
            <button
              type="button"
              disabled={checks.length === 0}
              onClick={() =>
                exportRecordsToCsv(
                  `data_validation_${new Date().toISOString().slice(0, 10)}.csv`,
                  checks as unknown as Array<Record<string, unknown>>
                )
              }
              className="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 disabled:opacity-40 text-xs font-medium text-slate-700"
              title="Export validation checks as CSV"
            >
              <Download className="w-3.5 h-3.5" />
              CSV
            </button>
            <button
              type="button"
              disabled={running}
              onClick={onRunValidation}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-brand-600 hover:bg-brand-700 disabled:opacity-50 text-xs font-semibold text-white"
            >
              {running ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : (
                <Play className="w-3.5 h-3.5" />
              )}
              {running ? "Running Suite..." : "Run Validation"}
            </button>
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded-lg hover:bg-slate-200/70 text-slate-500"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto p-6 space-y-5">
          {error && (
            <div className="rounded-xl bg-rose-50 border border-rose-200 px-4 py-3 text-xs text-rose-800">
              {error}
            </div>
          )}

          {loading ? (
            <div className="flex items-center justify-center py-12 text-slate-500 text-sm gap-2">
              <Loader2 className="w-4 h-4 animate-spin" />
              Loading live Snowflake validation results...
            </div>
          ) : (
            <>
              {/* KPI Summary */}
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                <div className="rounded-xl border border-slate-200 bg-slate-50/70 px-4 py-3">
                  <div className="text-[11px] font-medium text-slate-500 uppercase tracking-wider">
                    Total Checks
                  </div>
                  <div className="text-2xl font-bold text-slate-900 mt-0.5 tabular-nums">
                    {summary.total_checks ?? checks.length}
                  </div>
                </div>
                <div className="rounded-xl border border-emerald-200 bg-emerald-50/60 px-4 py-3">
                  <div className="text-[11px] font-medium text-emerald-700 uppercase tracking-wider">
                    Passed
                  </div>
                  <div className="text-2xl font-bold text-emerald-700 mt-0.5 tabular-nums">
                    {summary.passed ?? 0}
                  </div>
                </div>
                <div className="rounded-xl border border-amber-200 bg-amber-50/60 px-4 py-3">
                  <div className="text-[11px] font-medium text-amber-700 uppercase tracking-wider">
                    Warned
                  </div>
                  <div className="text-2xl font-bold text-amber-700 mt-0.5 tabular-nums">
                    {summary.warned ?? 0}
                  </div>
                </div>
                <div className="rounded-xl border border-rose-200 bg-rose-50/60 px-4 py-3">
                  <div className="text-[11px] font-medium text-rose-700 uppercase tracking-wider">
                    Failed
                  </div>
                  <div className="text-2xl font-bold text-rose-700 mt-0.5 tabular-nums">
                    {summary.failed ?? 0}
                  </div>
                </div>
              </div>

              {/* Checks Table */}
              <div className="rounded-xl border border-slate-200 overflow-hidden">
                <div className="px-4 py-2.5 bg-slate-50 border-b border-slate-200 flex items-center justify-between">
                  <span className="text-xs font-semibold text-slate-800">
                    Upstream, Midstream &amp; Downstream Checks
                  </span>
                  {summary.run_id && (
                    <span className="text-[11px] font-mono text-slate-500">
                      {summary.run_id}
                    </span>
                  )}
                </div>
                <div className="overflow-x-auto">
                  <table className="w-full text-left border-collapse text-xs">
                    <thead>
                      <tr className="border-b border-slate-200 bg-slate-50/50 text-slate-500">
                        <th className="py-2 px-3 font-medium">Layer</th>
                        <th className="py-2 px-3 font-medium">Check</th>
                        <th className="py-2 px-3 font-medium">Status</th>
                        <th className="py-2 px-3 font-medium text-right">Issues</th>
                        <th className="py-2 px-3 font-medium">Details</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {checks.length === 0 ? (
                        <tr>
                          <td colSpan={5} className="py-6 text-center text-slate-400">
                            No validation runs found. Click &ldquo;Run Validation&rdquo; to execute.
                          </td>
                        </tr>
                      ) : (
                        checks.map((c) => (
                          <tr key={c.CHECK_NAME} className="hover:bg-slate-50/80">
                            <td className="py-2 px-3 font-mono text-[11px] font-semibold text-slate-600">
                              {c.LAYER}
                            </td>
                            <td className="py-2 px-3 font-mono text-[11px] text-slate-900">
                              {c.CHECK_NAME}
                            </td>
                            <td className="py-2 px-3">
                              <StatusBadge status={c.STATUS} />
                            </td>
                            <td className="py-2 px-3 text-right font-mono tabular-nums text-slate-700">
                              {c.FAILED_COUNT}
                            </td>
                            <td className="py-2 px-3 text-slate-600">{c.DETAILS}</td>
                          </tr>
                        ))
                      )}
                    </tbody>
                  </table>
                </div>
              </div>

              {/* Blocked Documents (>=10% Missing Data Gate) */}
              <div className="rounded-xl border border-rose-200 overflow-hidden">
                <button
                  type="button"
                  onClick={() => setShowRejections((p) => !p)}
                  className="w-full px-4 py-2.5 bg-rose-50/70 border-b border-rose-200 flex items-center justify-between text-left hover:bg-rose-50"
                >
                  <span className="text-xs font-semibold text-rose-900">
                    Blocked Documents (&ge; {thresholdPct}% Missing Data — Not Written to Database · {rejections.length})
                  </span>
                  {showRejections ? (
                    <ChevronUp className="w-4 h-4 text-rose-600" />
                  ) : (
                    <ChevronDown className="w-4 h-4 text-rose-600" />
                  )}
                </button>
                {showRejections && (
                  <div className="overflow-x-auto">
                    <table className="w-full text-left border-collapse text-xs">
                      <thead>
                        <tr className="border-b border-slate-200 bg-slate-50/60 text-slate-500">
                          <th className="py-2 px-3 font-medium">Document Name</th>
                          <th className="py-2 px-3 font-medium">Database Status</th>
                          <th className="py-2 px-3 font-medium text-right">Missing %</th>
                          <th className="py-2 px-3 font-medium">Missing Fields / Information</th>
                          <th className="py-2 px-3 font-medium">Blocked At (UTC)</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {rejections.length === 0 ? (
                          <tr>
                            <td colSpan={5} className="py-5 text-center text-slate-400">
                              No documents blocked by the &ge; {thresholdPct}% missing-data gate.
                            </td>
                          </tr>
                        ) : (
                          rejections.map((rej) => {
                            const fields =
                              rej.MISSING_FIELDS_LIST && rej.MISSING_FIELDS_LIST.length > 0
                                ? rej.MISSING_FIELDS_LIST
                                : [rej.MISSING_FIELDS];
                            return (
                              <tr key={rej.REJECTION_ID} className="hover:bg-rose-50/30">
                                <td className="py-2.5 px-3 font-mono text-[11px] font-semibold text-slate-900">
                                  {rej.FILE_NAME}
                                </td>
                                <td className="py-2.5 px-3">
                                  <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-semibold bg-rose-50 text-rose-700 border border-rose-200">
                                    <XCircle className="w-3 h-3" /> Not Written to DB
                                  </span>
                                </td>
                                <td className="py-2.5 px-3 text-right font-mono font-semibold text-rose-700 tabular-nums">
                                  {Number(rej.MISSING_PCT).toFixed(0)}%
                                  <span className="text-[10px] font-normal text-slate-400 ml-1">
                                    ({rej.MISSING_FIELD_COUNT}/{rej.TOTAL_EXPECTED_FIELDS})
                                  </span>
                                </td>
                                <td className="py-2.5 px-3">
                                  <div className="flex flex-wrap gap-1">
                                    {fields.map((f) => (
                                      <span
                                        key={f}
                                        className="px-1.5 py-0.5 rounded bg-slate-100 border border-slate-200 font-mono text-[10.5px] text-slate-700"
                                      >
                                        {f}
                                      </span>
                                    ))}
                                  </div>
                                </td>
                                <td className="py-2.5 px-3 font-mono text-[11px] text-slate-500">
                                  {rej.REJECTED_AT_UTC || "-"}
                                </td>
                              </tr>
                            );
                          })
                        )}
                      </tbody>
                    </table>
                  </div>
                )}
              </div>

              {/* Quarantined RAW Records */}
              <div className="rounded-xl border border-slate-200 overflow-hidden">
                <button
                  type="button"
                  onClick={() => setShowQuarantine((p) => !p)}
                  className="w-full px-4 py-2.5 bg-slate-50 border-b border-slate-200 flex items-center justify-between text-left hover:bg-slate-100/70"
                >
                  <span className="text-xs font-semibold text-slate-800">
                    Upstream RAW Quarantine (V_UPSTREAM_VALIDATION_ERRORS · {quarantine.length})
                  </span>
                  {showQuarantine ? (
                    <ChevronUp className="w-4 h-4 text-slate-500" />
                  ) : (
                    <ChevronDown className="w-4 h-4 text-slate-500" />
                  )}
                </button>
                {showQuarantine && (
                  <div className="overflow-x-auto">
                    <table className="w-full text-left border-collapse text-xs">
                      <thead>
                        <tr className="border-b border-slate-200 bg-slate-50/50 text-slate-500">
                          <th className="py-2 px-3 font-medium">Source Table</th>
                          <th className="py-2 px-3 font-medium">Record Key</th>
                          <th className="py-2 px-3 font-medium">Reason</th>
                          <th className="py-2 px-3 font-medium">Severity</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {quarantine.length === 0 ? (
                          <tr>
                            <td colSpan={4} className="py-5 text-center text-slate-400">
                              No quarantined RAW records.
                            </td>
                          </tr>
                        ) : (
                          quarantine.map((q, idx) => (
                            <tr key={`${q.SOURCE_TABLE}-${q.RECORD_KEY}-${idx}`} className="hover:bg-slate-50/80">
                              <td className="py-2 px-3 font-mono text-[11px] text-slate-700">
                                {q.SOURCE_TABLE}
                              </td>
                              <td className="py-2 px-3 font-mono text-[11px] font-semibold text-slate-900">
                                {q.RECORD_KEY}
                              </td>
                              <td className="py-2 px-3 font-mono text-[11px] text-slate-700">
                                {q.VALIDATION_ERROR_REASON}
                              </td>
                              <td className="py-2 px-3">
                                <StatusBadge status={q.SEVERITY} />
                              </td>
                            </tr>
                          ))
                        )}
                      </tbody>
                    </table>
                  </div>
                )}
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
