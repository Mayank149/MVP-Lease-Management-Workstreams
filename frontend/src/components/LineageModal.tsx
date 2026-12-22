import { useState } from "react";
import {
  ArrowRight,
  ChevronDown,
  ChevronRight,
  Code2,
  Database,
  Eye,
  Filter,
  GitMerge,
  Layers,
  Loader2,
  Table2,
  X,
} from "lucide-react";
import type { LineageResponse, SqlExecutionRecord } from "../types";

interface LineageModalProps {
  open: boolean;
  sqlRecords: SqlExecutionRecord[];
  activeIndex: number;
  onSelectIndex: (index: number) => void;
  lineage: LineageResponse | null;
  loading: boolean;
  error: string | null;
  onClose: () => void;
}

function asStringList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.map((item) => {
    if (typeof item === "string") return item;
    if (item && typeof item === "object") {
      const obj = item as Record<string, unknown>;
      return String(
        obj.name ?? obj.full_name ?? obj.table ?? obj.label ?? JSON.stringify(obj)
      );
    }
    return String(item);
  });
}

function formatTableNode(item: unknown): { name: string; kind?: string; schema?: string } {
  if (typeof item === "string") return { name: item };
  if (item && typeof item === "object") {
    const o = item as Record<string, unknown>;
    const name = String(o.name ?? o.full_name ?? o.table ?? o.view_name ?? "table");
    const kind = o.kind ?? o.type ?? o.object_type;
    const schema = o.schema ?? o.database;
    return {
      name,
      kind: kind ? String(kind) : undefined,
      schema: schema ? String(schema) : undefined,
    };
  }
  return { name: String(item) };
}

function formatJoin(item: unknown): string {
  if (typeof item === "string") return item;
  if (item && typeof item === "object") {
    const o = item as Record<string, unknown>;
    const jType = o.type ?? o.join_type ?? "JOIN";
    const right = o.right ?? o.table ?? o.target ?? "";
    const on = o.on ?? o.condition ?? "";
    return `${jType} ${right}${on ? ` ON ${on}` : ""}`.trim();
  }
  return String(item);
}

export function LineageModal({
  open,
  sqlRecords,
  activeIndex,
  onSelectIndex,
  lineage,
  loading,
  error,
  onClose,
}: LineageModalProps) {
  const [showRawJson, setShowRawJson] = useState(false);

  if (!open) return null;

  const activeRec = sqlRecords[activeIndex] || sqlRecords[0] || null;
  const sourceTables = Array.isArray(lineage?.source_tables)
    ? lineage.source_tables.map(formatTableNode)
    : Array.isArray(lineage?.tables)
    ? lineage.tables.map(formatTableNode)
    : [];
  const joins = Array.isArray(lineage?.joins) ? lineage.joins.map(formatJoin) : [];
  const filters = asStringList(lineage?.filters);
  const ctes = asStringList(lineage?.ctes);
  const aggsObj =
    lineage && typeof lineage.aggregations === "object" && lineage.aggregations !== null
      ? (lineage.aggregations as Record<string, unknown>)
      : null;
  const aggFunctions = asStringList(aggsObj?.functions);
  const groupBy = asStringList(aggsObj?.group_by);
  const outputObj =
    lineage && typeof lineage.output === "object" && lineage.output !== null
      ? (lineage.output as Record<string, unknown>)
      : null;
  const outputCols =
    asStringList(outputObj?.columns).length > 0
      ? asStringList(outputObj?.columns)
      : activeRec?.columns || [];
  const notes = asStringList(lineage?.snowflake_notes);

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <div
        className="fixed inset-0 bg-slate-900/50 backdrop-blur-[2px]"
        onClick={onClose}
      />
      <div className="relative z-50 w-full max-w-4xl max-h-[90vh] bg-white rounded-2xl border border-slate-200 shadow-2xl flex flex-col overflow-hidden">
        {/* Header */}
        <div className="px-6 py-4 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-4">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-9 h-9 rounded-lg bg-brand-50 border border-brand-200 flex items-center justify-center shrink-0">
              <Eye className="w-4.5 h-4.5 text-brand-700" />
            </div>
            <div className="min-w-0">
              <h3 className="text-[15px] font-semibold text-slate-900">
                Data Lineage &amp; Governance Trace
              </h3>
              <p className="text-[11px] font-mono text-slate-500 truncate">
                {activeRec?.query_id
                  ? `Query ID: ${activeRec.query_id}`
                  : `${sqlRecords.length} governed SQL ${
                      sqlRecords.length === 1 ? "query" : "queries"
                    }`}
                {activeRec?.row_count != null
                  ? ` · ${activeRec.row_count} row${activeRec.row_count === 1 ? "" : "s"}`
                  : ""}
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-md border border-slate-200 bg-white text-slate-600 hover:bg-slate-100 shrink-0"
            aria-label="Close lineage modal"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Multi-query tabs */}
        {sqlRecords.length > 1 && (
          <div className="px-6 py-2.5 bg-white border-b border-slate-200 flex items-center gap-2 overflow-x-auto clean-scroll">
            {sqlRecords.map((rec, idx) => {
              const isActive = idx === activeIndex;
              return (
                <button
                  key={`${rec.query_id || "q"}-${idx}`}
                  type="button"
                  onClick={() => onSelectIndex(idx)}
                  className={`px-3 py-1.5 rounded-lg text-xs font-medium whitespace-nowrap border transition-colors ${
                    isActive
                      ? "bg-brand-600 text-white border-brand-600 shadow-sm"
                      : "bg-slate-50 text-slate-600 border-slate-200 hover:bg-slate-100"
                  }`}
                >
                  Query {idx + 1}
                  {rec.row_count != null ? ` (${rec.row_count} rows)` : ""}
                </button>
              );
            })}
          </div>
        )}

        {/* Body */}
        <div className="p-6 overflow-y-auto clean-scroll space-y-5">
          {loading ? (
            <div className="py-12 flex items-center justify-center gap-2 text-sm text-slate-500">
              <Loader2 className="w-4 h-4 animate-spin text-brand-600" />
              Parsing SQL lineage &amp; fetching Snowflake catalog metadata...
            </div>
          ) : error ? (
            <div className="rounded-lg bg-rose-50 border border-rose-200 text-rose-700 px-4 py-3 text-sm">
              {error}
            </div>
          ) : (
            <>
              {/* Visual Lineage Flow */}
              <div className="rounded-xl border border-slate-200 bg-slate-50/70 p-4">
                <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 mb-3 flex items-center gap-1.5">
                  <Layers className="w-3.5 h-3.5" />
                  Lineage Flow
                  {lineage?.statement_type ? (
                    <span className="ml-auto font-mono text-[10px] px-1.5 py-0.5 rounded bg-white border border-slate-200 text-slate-600">
                      {lineage.statement_type}
                    </span>
                  ) : null}
                </div>

                <div className="grid grid-cols-1 md:grid-cols-[1fr_auto_1fr_auto_1fr] items-stretch gap-3">
                  {/* Source Tables */}
                  <div className="rounded-lg bg-white border border-slate-200 p-3 space-y-2">
                    <div className="flex items-center gap-1.5 text-[11px] font-semibold text-slate-700">
                      <Database className="w-3.5 h-3.5 text-brand-600" />
                      Sources ({sourceTables.length})
                    </div>
                    {sourceTables.length > 0 ? (
                      <ul className="space-y-1.5">
                        {sourceTables.map((t, i) => (
                          <li
                            key={`${t.name}-${i}`}
                            className="text-[11.5px] font-mono bg-slate-50 border border-slate-200 rounded px-2 py-1 text-slate-800 break-all"
                          >
                            {t.name}
                            {t.kind && (
                              <span className="block text-[9.5px] font-sans uppercase tracking-wide text-slate-400 mt-0.5">
                                {t.kind}
                              </span>
                            )}
                          </li>
                        ))}
                      </ul>
                    ) : (
                      <p className="text-xs text-slate-400">No source tables detected.</p>
                    )}
                  </div>

                  <div className="hidden md:flex items-center justify-center text-slate-400">
                    <ArrowRight className="w-4 h-4" />
                  </div>

                  {/* Joins, CTEs & Filters */}
                  <div className="rounded-lg bg-white border border-slate-200 p-3 space-y-2.5">
                    <div className="flex items-center gap-1.5 text-[11px] font-semibold text-slate-700">
                      <GitMerge className="w-3.5 h-3.5 text-indigo-600" />
                      Transformations
                    </div>

                    {ctes.length > 0 && (
                      <div>
                        <div className="text-[10px] font-semibold uppercase text-slate-400 mb-1">
                          CTEs
                        </div>
                        <div className="flex flex-wrap gap-1">
                          {ctes.map((c, i) => (
                            <span
                              key={i}
                              className="text-[11px] font-mono px-1.5 py-0.5 rounded bg-indigo-50 text-indigo-700 border border-indigo-100"
                            >
                              {c}
                            </span>
                          ))}
                        </div>
                      </div>
                    )}

                    {joins.length > 0 && (
                      <div>
                        <div className="text-[10px] font-semibold uppercase text-slate-400 mb-1">
                          Joins
                        </div>
                        <ul className="space-y-1">
                          {joins.map((j, i) => (
                            <li
                              key={i}
                              className="text-[11px] font-mono text-slate-700 bg-slate-50 border border-slate-200 rounded px-2 py-1 break-all"
                            >
                              {j}
                            </li>
                          ))}
                        </ul>
                      </div>
                    )}

                    {filters.length > 0 && (
                      <div>
                        <div className="text-[10px] font-semibold uppercase text-slate-400 mb-1 flex items-center gap-1">
                          <Filter className="w-3 h-3" /> Filters
                        </div>
                        <ul className="space-y-1">
                          {filters.slice(0, 6).map((f, i) => (
                            <li
                              key={i}
                              className="text-[11px] font-mono text-slate-700 bg-amber-50/60 border border-amber-200/70 rounded px-2 py-1 break-all"
                            >
                              {f}
                            </li>
                          ))}
                        </ul>
                      </div>
                    )}

                    {(aggFunctions.length > 0 || groupBy.length > 0) && (
                      <div>
                        <div className="text-[10px] font-semibold uppercase text-slate-400 mb-1">
                          Aggregations
                        </div>
                        <div className="text-[11px] font-mono text-slate-700 space-y-0.5">
                          {aggFunctions.length > 0 && (
                            <div>Funcs: {aggFunctions.join(", ")}</div>
                          )}
                          {groupBy.length > 0 && <div>Group By: {groupBy.join(", ")}</div>}
                        </div>
                      </div>
                    )}

                    {ctes.length === 0 &&
                      joins.length === 0 &&
                      filters.length === 0 &&
                      aggFunctions.length === 0 &&
                      groupBy.length === 0 && (
                        <p className="text-xs text-slate-400">Direct read projection.</p>
                      )}
                  </div>

                  <div className="hidden md:flex items-center justify-center text-slate-400">
                    <ArrowRight className="w-4 h-4" />
                  </div>

                  {/* Output Columns */}
                  <div className="rounded-lg bg-white border border-slate-200 p-3 space-y-2">
                    <div className="flex items-center gap-1.5 text-[11px] font-semibold text-slate-700">
                      <Table2 className="w-3.5 h-3.5 text-emerald-600" />
                      Output Columns ({outputCols.length})
                    </div>
                    {outputCols.length > 0 ? (
                      <div className="flex flex-wrap gap-1.5">
                        {outputCols.map((col, i) => (
                          <span
                            key={`${col}-${i}`}
                            className="text-[11px] font-mono px-2 py-0.5 rounded bg-emerald-50 text-emerald-800 border border-emerald-200 break-all"
                          >
                            {col}
                          </span>
                        ))}
                      </div>
                    ) : (
                      <p className="text-xs text-slate-400">No columns recorded.</p>
                    )}
                  </div>
                </div>

                {notes.length > 0 && (
                  <div className="mt-3 text-[11px] text-slate-500 bg-white border border-slate-200 rounded-lg px-3 py-2">
                    <span className="font-semibold text-slate-700">Snowflake Notes: </span>
                    {notes.join(" · ")}
                  </div>
                )}
              </div>

              {/* Executed SQL */}
              {activeRec?.sql && (
                <div className="rounded-xl border border-slate-200 overflow-hidden">
                  <div className="px-4 py-2 bg-slate-50 border-b border-slate-200 text-[10.5px] font-semibold uppercase tracking-wider text-brand-700 flex items-center gap-1.5">
                    <Code2 className="w-3.5 h-3.5" />
                    Executed SQL
                  </div>
                  <pre className="p-4 bg-slate-900 text-slate-100 text-[12px] font-mono overflow-x-auto m-0">
                    {activeRec.sql}
                  </pre>
                </div>
              )}

              {/* Collapsible Raw JSON */}
              {lineage && (
                <div className="rounded-xl border border-slate-200 overflow-hidden">
                  <button
                    type="button"
                    onClick={() => setShowRawJson((v) => !v)}
                    className="w-full px-4 py-2.5 bg-slate-50 hover:bg-slate-100 flex items-center justify-between text-[11px] font-semibold uppercase tracking-wider text-slate-600 transition-colors"
                  >
                    <span>Raw Lineage JSON</span>
                    {showRawJson ? (
                      <ChevronDown className="w-4 h-4" />
                    ) : (
                      <ChevronRight className="w-4 h-4" />
                    )}
                  </button>
                  {showRawJson && (
                    <pre className="p-4 bg-white border-t border-slate-200 text-[11.5px] font-mono text-slate-800 whitespace-pre-wrap break-all m-0 max-h-72 overflow-y-auto clean-scroll">
                      {JSON.stringify(lineage, null, 2)}
                    </pre>
                  )}
                </div>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  );
}
