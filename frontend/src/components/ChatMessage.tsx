import {
  AlertTriangle,
  Bot,
  CheckCircle2,
  Eye,
  Flag,
  RefreshCw,
  ThumbsDown,
  ThumbsUp,
  User,
} from "lucide-react";
import type { ChatMessageItem, SqlExecutionRecord } from "../types";
import { getRoleLabel } from "../roleLabels";
import { MarkdownRenderer } from "./MarkdownRenderer";

interface ChatMessageProps {
  message: ChatMessageItem;
  onFeedback: (msg: ChatMessageItem, isPositive: boolean) => void;
  onInspectLineage: (sqlRecs: SqlExecutionRecord[], role: string) => void;
  onOpenWs2Mapping?: (mappingKey: string) => void;
  onHitlVerify?: (msg: ChatMessageItem) => void;
  onHitlRetry?: (msg: ChatMessageItem) => void;
  onHitlFlag?: (msg: ChatMessageItem) => void;
  isBusy?: boolean;
}

function statusClasses(status: string): string {
  if (status === "ANSWERED") {
    return "bg-emerald-50 text-emerald-700 border-emerald-200";
  }
  if (status === "ERROR") {
    return "bg-rose-50 text-rose-700 border-rose-200";
  }
  return "bg-amber-50 text-amber-800 border-amber-200";
}

function freshnessClasses(freshness: string): string {
  const up = freshness.toUpperCase();
  if (up.includes("STALE") || up.includes("EMPTY")) {
    return "bg-rose-50 text-rose-700 border-rose-200";
  }
  if (up.includes("AGING") || up.includes("MIXED")) {
    return "bg-amber-50 text-amber-800 border-amber-200";
  }
  if (up.includes("FRESH")) {
    return "bg-emerald-50 text-emerald-700 border-emerald-200";
  }
  return "bg-slate-100 text-slate-600 border-slate-200";
}

export function ChatMessage({
  message,
  onFeedback,
  onInspectLineage,
  onOpenWs2Mapping,
  onHitlVerify,
  onHitlRetry,
  onHitlFlag,
  isBusy = false,
}: ChatMessageProps) {
  const isUser = message.sender === "user";
  const m = message.meta;
  const attempt = message.attempt ?? m?.retry_attempt ?? 1;
  const isLowConfidence =
    Boolean(m) &&
    m?.answer_status !== "ERROR" &&
    (m?.confidence_label === "LOW" ||
      (m?.confidence_score != null && m.confidence_score < 75));
  const showHitlBanner =
    isLowConfidence ||
    message.hitlState === "verified" ||
    message.hitlState === "flagged";

  if (isUser) {
    return (
      <div className="w-full max-w-4xl flex justify-end">
        <div className="max-w-2xl rounded-2xl rounded-tr-sm bg-navy-900 text-white px-4 py-3 shadow-sm">
          <div className="flex items-center justify-between gap-3 mb-1">
            <span className="inline-flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-wide text-sky-300">
              <User className="w-3 h-3" />
              You
            </span>
            <span className="text-[10.5px] font-mono text-slate-400">
              {getRoleLabel(message.role)}
            </span>
          </div>
          <div className="text-sm leading-relaxed whitespace-pre-wrap break-words">
            {message.text}
          </div>
        </div>
      </div>
    );
  }

  return (
    <div className="w-full max-w-4xl flex justify-start">
      <div className="w-full rounded-2xl rounded-tl-sm bg-white/95 backdrop-blur-sm border border-slate-200/90 shadow-sm px-5 py-4">
        {/* Header */}
        <div className="flex items-center justify-between gap-3 mb-2.5 pb-2 border-b border-slate-100">
          <div className="flex items-center gap-2">
            <div className="w-6 h-6 rounded-md bg-brand-50 border border-brand-100 flex items-center justify-center">
              <Bot className="w-3.5 h-3.5 text-brand-700" />
            </div>
            <span className="text-xs font-semibold text-slate-800">
              Lease Management Assistant
            </span>
          </div>
          <div className="flex items-center gap-2">
            {m?.sql_queries && m.sql_queries.length > 0 && (
              <button
                type="button"
                onClick={() => onInspectLineage(m.sql_queries!, message.role)}
                title="View Data Lineage & SQL Trace"
                aria-label="View Data Lineage"
                className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full text-[11px] font-semibold bg-brand-50 text-brand-700 border border-brand-200 hover:bg-brand-100 transition-colors"
              >
                <Eye className="w-3.5 h-3.5" />
                Lineage ({m.sql_queries.length})
              </button>
            )}
            {m?.confidence_score != null && (
              <span
                title={(m.confidence_reasons || []).join("\n")}
                className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-medium bg-slate-100 text-slate-700 border border-slate-200"
              >
                {m.confidence_score >= 75 ? (
                  <CheckCircle2 className="w-3 h-3 text-emerald-600" />
                ) : (
                  <AlertTriangle className="w-3 h-3 text-amber-600" />
                )}
                Confidence: {m.confidence_score}%
                {m.confidence_label ? ` (${m.confidence_label})` : ""}
              </span>
            )}
            <span className="text-[10.5px] font-medium px-2 py-0.5 rounded bg-slate-100 text-slate-700 border border-slate-200">
              {getRoleLabel(message.role)}
            </span>
          </div>
        </div>

        {/* Body */}
        <MarkdownRenderer content={message.text} citations={m?.citations || []} />

        {/* Data Mapping Reliability (WS2 query-specific provenance, grouped by canonical location) */}
        {m?.ws2_mappings && m.ws2_mappings.length > 0 && (() => {
          const mappings = m.ws2_mappings;
          const usedCount = mappings.filter((x) => (x.usage_category || "used_in_results") === "used_in_results").length;
          const evalCount = mappings.length;
          const pendingCount = mappings.filter((x) => x.approval_status === "PENDING").length;

          const byLocation = new Map<string, typeof mappings>();
          for (const item of mappings) {
            const loc = item.canonical_location || "Unmapped";
            const arr = byLocation.get(loc) || [];
            arr.push(item);
            byLocation.set(loc, arr);
          }
          const locationGroups = Array.from(byLocation.entries());

          const statusFor = (st: string) =>
            st === "AUTO_APPROVED" || st === "APPROVED"
              ? "Approved"
              : st === "PENDING"
              ? "Pending Review"
              : st === "REJECTED"
              ? "Rejected"
              : "Unresolved";

          const badgeFor = (label: string) =>
            label === "Approved"
              ? "bg-emerald-50 text-emerald-700 border-emerald-200"
              : label === "Pending Review"
              ? "bg-amber-50 text-amber-800 border-amber-300"
              : "bg-rose-50 text-rose-700 border-rose-200";

          return (
          <details className="mt-3 rounded-lg border border-slate-200 bg-slate-50/70 px-3 py-2 text-xs">
            <summary className="cursor-pointer select-none flex flex-wrap items-center justify-between gap-2 text-slate-700 font-medium">
              <span>
                Data Mapping Reliability · {locationGroups.length} canonical {locationGroups.length === 1 ? "location" : "locations"} resolved | {evalCount} source {evalCount === 1 ? "record" : "records"} evaluated | {usedCount} used in results
                {pendingCount > 0 ? ` | ${pendingCount} awaiting review` : ""}
              </span>
              <span className="text-[11px] text-slate-500">
                {pendingCount > 0 ? "Steward review required" : usedCount === 0 ? "No matching records" : "All resolved"}
              </span>
            </summary>
            <div className="mt-2 space-y-2">
              {locationGroups.map(([locName, items]) => {
                const systems = Array.from(new Set(items.map((i) => i.source_system))).join(", ");
                const scores = items.map((i) => i.confidence_score).filter((s): s is number => s != null);
                const avgScore = scores.length > 0 ? scores.reduce((a, b) => a + b, 0) / scores.length : null;
                const locStatus = items.some((i) => i.approval_status === "PENDING")
                  ? "Pending Review"
                  : items.some((i) => i.approval_status === "REJECTED")
                  ? "Rejected"
                  : "Approved";

                return (
                  <details key={locName} className="rounded-md bg-white border border-slate-200 px-2.5 py-2">
                    <summary className="cursor-pointer select-none flex flex-wrap items-center justify-between gap-2">
                      <div className="min-w-0">
                        <span className="font-semibold text-slate-900">{locName}</span>
                        <span className="text-slate-500 ml-2">
                          {items.length} {items.length === 1 ? "source record" : "source records"} ({systems})
                        </span>
                      </div>
                      <div className="flex items-center gap-2">
                        <span className="text-slate-600 font-medium">
                          {avgScore != null ? `${avgScore.toFixed(1)}%` : "Not evaluated"}
                        </span>
                        <span className={`px-2 py-0.5 rounded-full text-[10.5px] font-medium border ${badgeFor(locStatus)}`}>
                          {locStatus}
                        </span>
                      </div>
                    </summary>

                    <div className="mt-2 pt-2 border-t border-slate-100 space-y-2">
                      {items.map((wm) => {
                        const statusLabel = statusFor(wm.approval_status || "PENDING");
                        const ev = wm.evaluation;
                        const fmt = (v: number | null | undefined, w: number) =>
                          v != null ? `${v.toFixed(1)}% (weighted ${(v * w).toFixed(1)})` : "Not evaluated";
                        return (
                          <div
                            key={`${wm.source_system}::${wm.source_code}`}
                            className="rounded border border-slate-200 bg-slate-50/60 px-2.5 py-1.5 space-y-1"
                          >
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <div className="min-w-0">
                                <span className="font-mono text-[11px] font-semibold text-slate-800">{wm.source_system}</span>
                                <span className="text-slate-500 mx-1">·</span>
                                <span className="text-slate-700">{wm.source_location}</span>
                                <span className="text-slate-400 mx-1">&rarr;</span>
                                <span className="font-medium text-slate-900">{wm.canonical_location}</span>
                                <span className="text-slate-500 ml-1.5">
                                  ({wm.match_method || "N/A"} · {wm.confidence_score != null ? `${wm.confidence_score.toFixed(1)}%` : "Not evaluated"})
                                </span>
                              </div>
                              <div className="flex items-center gap-2">
                                <span className="text-[10.5px] text-slate-500">
                                  {wm.usage_category === "evaluated"
                                    ? "Evaluated"
                                    : wm.usage_category === "related"
                                    ? "Related"
                                    : "Used in results"}
                                </span>
                                <span className={`px-2 py-0.5 rounded-full text-[10.5px] font-medium border ${badgeFor(statusLabel)}`}>
                                  {statusLabel}
                                </span>
                                {onOpenWs2Mapping && (
                                  <button
                                    type="button"
                                    onClick={() => onOpenWs2Mapping(`${wm.source_system}::${wm.source_code}`)}
                                    className="text-[11px] font-medium text-brand-700 hover:underline"
                                  >
                                    Inspect
                                  </button>
                                )}
                              </div>
                            </div>

                            <details className="text-[11px] text-slate-600 pt-1 border-t border-slate-200/70">
                              <summary className="cursor-pointer font-medium text-slate-700 hover:text-slate-900">
                                How was this confidence calculated?
                              </summary>
                              <div className="mt-1.5 space-y-1.5 pl-2">
                                <div className="grid grid-cols-1 sm:grid-cols-2 gap-1">
                                  <div>Mapping Evidence (40%): <strong>{fmt(ev?.mapping_evidence, 0.4)}</strong></div>
                                  <div>Source Validity (20%): <strong>{fmt(ev?.source_validity, 0.2)}</strong></div>
                                  <div>Cross-Source Consistency (25%): <strong>{fmt(ev?.cross_source_consistency, 0.25)}</strong></div>
                                  <div>Semantic Integrity (15%): <strong>{fmt(ev?.semantic_integrity, 0.15)}</strong></div>
                                </div>
                                <div className="text-slate-500">
                                  Method: <strong>{wm.match_method || "N/A"}</strong> · Overall:{" "}
                                  <strong>{wm.confidence_score != null ? `${wm.confidence_score.toFixed(2)}%` : "Not evaluated"}</strong>
                                </div>
                                {wm.semantic_checks && (
                                  <div className="pt-1 border-t border-slate-200/70">
                                    <div className="font-medium text-slate-700 mb-0.5">How did the semantic layer contribute?</div>
                                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-1 text-[10.5px]">
                                      <div>Canonical building: <strong>{wm.semantic_checks.building_exists_active}</strong></div>
                                      <div>Canonical floor: <strong>{wm.semantic_checks.floor_exists_active}</strong></div>
                                      <div>Building-floor link: <strong>{wm.semantic_checks.building_floor_relationship}</strong></div>
                                      <div>Semantic views ({(wm.downstream_views || []).map((v) => v.replace("SEMANTIC.", "")).join(", ") || "SV_WORKPLACE"}): <strong>{wm.semantic_checks.semantic_view_consistency}</strong></div>
                                    </div>
                                  </div>
                                )}
                              </div>
                            </details>
                          </div>
                        );
                      })}
                    </div>
                  </details>
                );
              })}
            </div>
          </details>
          );
        })()}

        {/* Human-in-the-Loop Low-Confidence Review */}
        {showHitlBanner && (
          <div className="mt-3.5">
            {message.hitlState === "verified" ? (
              <div className="rounded-xl bg-emerald-50 border border-emerald-200 px-3.5 py-2.5 flex items-center gap-2 text-xs text-emerald-800">
                <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0" />
                <span>
                  <strong>Verified by you.</strong> Recorded in governance feedback.
                </span>
              </div>
            ) : message.hitlState === "flagged" ? (
              <div className="rounded-xl bg-rose-50 border border-rose-200 px-3.5 py-2.5 flex items-start gap-2.5 text-xs text-rose-800">
                <Flag className="w-4 h-4 text-rose-600 mt-0.5 shrink-0" />
                <div className="space-y-0.5">
                  <div className="font-semibold flex items-center gap-1.5">
                    <span>Flagged for Review</span>
                    <span className="text-[10px] font-mono uppercase px-1.5 py-0.5 rounded bg-rose-100 text-rose-700 border border-rose-200">
                      FLAGGED
                    </span>
                  </div>
                  <p className="text-rose-700">
                    Sorry, it seems there may be a mistake in this response. We have
                    flagged it for review and our team will look into it.
                  </p>
                </div>
              </div>
            ) : (
              <div className="rounded-xl bg-amber-50/90 border border-amber-200 px-3.5 py-3 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                <div className="flex items-start gap-2 text-xs text-amber-900 min-w-0">
                  <AlertTriangle className="w-4 h-4 text-amber-600 mt-0.5 shrink-0" />
                  <div>
                    <div className="font-semibold">
                      Low confidence detected &middot; Attempt {attempt} of 3
                    </div>
                    <div className="text-[11.5px] text-amber-800 mt-0.5">
                      {attempt >= 3
                        ? "This was the final automatic retry. Confirm if accurate or flag it for team review."
                        : "Does this answer look right? You can retry with a different approach or flag it for review."}
                    </div>
                  </div>
                </div>
                <div className="flex items-center gap-1.5 shrink-0 flex-wrap">
                  <button
                    type="button"
                    disabled={isBusy}
                    onClick={() => onHitlVerify?.(message)}
                    className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-white border border-emerald-200 text-emerald-700 hover:bg-emerald-50 disabled:opacity-50 text-[11.5px] font-semibold transition-colors"
                  >
                    <CheckCircle2 className="w-3.5 h-3.5" />
                    Looks Right
                  </button>
                  {attempt < 3 && (
                    <button
                      type="button"
                      disabled={isBusy}
                      onClick={() => onHitlRetry?.(message)}
                      className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg bg-brand-600 hover:bg-brand-700 disabled:opacity-50 text-white text-[11.5px] font-semibold transition-colors"
                    >
                      <RefreshCw className="w-3.5 h-3.5" />
                      Try Again ({attempt + 1}/3)
                    </button>
                  )}
                  <button
                    type="button"
                    disabled={isBusy}
                    onClick={() => onHitlFlag?.(message)}
                    className={`inline-flex items-center gap-1 px-2.5 py-1.5 rounded-lg border text-[11.5px] font-semibold disabled:opacity-50 transition-colors ${
                      attempt >= 3
                        ? "bg-rose-600 border-rose-600 hover:bg-rose-700 text-white"
                        : "bg-white border-rose-200 text-rose-700 hover:bg-rose-50"
                    }`}
                  >
                    <Flag className="w-3.5 h-3.5" />
                    Flag Issue
                  </button>
                </div>
              </div>
            )}
          </div>
        )}

        {/* Metadata Footer */}
        {m && (
          <div className="mt-3.5 pt-3 border-t border-slate-100 flex flex-wrap items-center justify-between gap-2.5">
            <div className="flex flex-wrap items-center gap-1.5 text-[11px]">
              <span
                className={`px-2 py-0.5 rounded-md border font-semibold ${statusClasses(
                  m.answer_status
                )}`}
              >
                {m.answer_status}
              </span>

              {m.semantic_views_used && m.semantic_views_used.length > 0 && (
                <span className="px-2 py-0.5 rounded-md border border-brand-100 bg-brand-50 text-brand-700 font-medium">
                  Semantics: {m.semantic_views_used.join(", ")}
                </span>
              )}

              {m.freshness_status && (
                <span
                  className={`px-2 py-0.5 rounded-md border font-medium ${freshnessClasses(
                    m.freshness_status
                  )}`}
                >
                  Freshness: {m.freshness_status}
                </span>
              )}

              {m.tools_invoked && m.tools_invoked.length > 0 && (
                <span className="px-2 py-0.5 rounded-md border border-slate-200 bg-slate-50 text-slate-600">
                  Tools: {m.tools_invoked.join(", ")}
                </span>
              )}

              {m.sql_queries && m.sql_queries.length > 0 ? (
                <button
                  type="button"
                  onClick={() => onInspectLineage(m.sql_queries!, message.role)}
                  className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md border border-brand-200 bg-brand-50 hover:bg-brand-100 text-brand-700 font-medium transition-colors"
                  title="Inspect SQL lineage & catalog metadata"
                >
                  <Eye className="w-3.5 h-3.5" />
                  Data Lineage ({m.sql_queries.length})
                </button>
              ) : m.sql_query_ids && m.sql_query_ids.length > 0 ? (
                <span
                  title={m.sql_query_ids.join("\n")}
                  className="px-2 py-0.5 rounded-md border border-slate-200 bg-slate-50 text-slate-600"
                >
                  SQL Queries: {m.sql_query_ids.length}
                </span>
              ) : null}

              {m.llm_provider && (
                <span
                  title={
                    m.fallback_reason
                      ? `Fallback reason: ${m.fallback_reason}`
                      : undefined
                  }
                  className={`px-2 py-0.5 rounded-md border font-mono ${
                    m.fallback_used
                      ? "bg-amber-50 text-amber-800 border-amber-200"
                      : "bg-slate-50 text-slate-600 border-slate-200"
                  }`}
                >
                  {m.fallback_used ? "Fallback: " : ""}
                  {m.llm_provider}/{m.llm_model}
                </span>
              )}

              {m.estimated_tokens != null && m.estimated_tokens > 0 && (
                <span className="px-2 py-0.5 rounded-md border border-slate-200 bg-slate-50 text-slate-600 font-mono">
                  {m.estimated_tokens.toLocaleString()} tok
                </span>
              )}

              {m.latency_ms != null && (
                <span className="px-2 py-0.5 rounded-md border border-slate-200 bg-slate-50 text-slate-600 font-mono">
                  {(m.latency_ms / 1000).toFixed(1)}s
                </span>
              )}
            </div>

            {m.trace_id && (
              <div className="flex items-center gap-1.5 shrink-0">
                <button
                  type="button"
                  disabled={Boolean(message.feedbackGiven)}
                  onClick={() => onFeedback(message, true)}
                  className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md border text-[11.5px] font-medium transition-colors ${
                    message.feedbackGiven === "up"
                      ? "bg-emerald-50 border-emerald-200 text-emerald-700"
                      : "bg-white border-slate-200 text-slate-600 hover:border-emerald-300 hover:text-emerald-700 disabled:opacity-50"
                  }`}
                >
                  <ThumbsUp className="w-3 h-3" />
                  {message.feedbackGiven === "up" ? "Saved" : "Helpful"}
                </button>
                <button
                  type="button"
                  disabled={Boolean(message.feedbackGiven)}
                  onClick={() => onFeedback(message, false)}
                  className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md border text-[11.5px] font-medium transition-colors ${
                    message.feedbackGiven === "down"
                      ? "bg-rose-50 border-rose-200 text-rose-700"
                      : "bg-white border-slate-200 text-slate-600 hover:border-rose-300 hover:text-rose-700 disabled:opacity-50"
                  }`}
                >
                  <ThumbsDown className="w-3 h-3" />
                  {message.feedbackGiven === "down" ? "Saved" : "Issue"}
                </button>
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
