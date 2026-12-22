import {
  AlertTriangle,
  Bot,
  CheckCircle2,
  Eye,
  ThumbsDown,
  ThumbsUp,
  User,
} from "lucide-react";
import type { ChatMessageItem, SqlExecutionRecord } from "../types";
import { MarkdownRenderer } from "./MarkdownRenderer";

interface ChatMessageProps {
  message: ChatMessageItem;
  onFeedback: (msg: ChatMessageItem, isPositive: boolean) => void;
  onInspectLineage: (sqlRecs: SqlExecutionRecord[], role: string) => void;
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
}: ChatMessageProps) {
  const isUser = message.sender === "user";
  const m = message.meta;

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
              {message.role}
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
            <span className="text-[10.5px] font-mono px-2 py-0.5 rounded bg-slate-100 text-slate-600 border border-slate-200">
              {message.role}
            </span>
          </div>
        </div>

        {/* Body */}
        <MarkdownRenderer content={message.text} />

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
