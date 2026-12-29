import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import {
  ChevronDown,
  ChevronRight,
  Code2,
  Database,
  Eye,
  Info,
  Loader2,
  Minus,
  Plus,
  RotateCcw,
  ShieldCheck,
  X,
} from "lucide-react";
import type {
  LineageColumnEntry,
  LineageColumnItem,
  LineageEdge,
  LineageResponse,
  SqlExecutionRecord,
} from "../types";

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

interface NodeDetailInfo {
  title: string;
  type: string;
  rows: Array<[string, string]>;
}

interface DrawnEdge {
  d: string;
  kind: "table" | "col";
  active: boolean;
  dim: boolean;
}

function normalizeColItems(
  columnItems?: LineageColumnItem[],
  columns?: string[]
): LineageColumnItem[] {
  if (Array.isArray(columnItems) && columnItems.length > 0) return columnItems;
  if (Array.isArray(columns) && columns.length > 0) {
    return columns.map((c) => ({ name: c, type: "", is_derived: false }));
  }
  return [];
}

function shortTableName(raw: string): string {
  const parts = String(raw || "").split(".");
  return parts.length > 2 ? parts.slice(-2).join(".") : raw;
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
  const [zoom, setZoom] = useState(1);
  const [selectedColId, setSelectedColId] = useState<string | null>(null);
  const [selectedNodeId, setSelectedNodeId] = useState<string | null>(null);
  const [hoverColId, setHoverColId] = useState<string | null>(null);
  const [hoverNodeId, setHoverNodeId] = useState<string | null>(null);
  const [drawnEdges, setDrawnEdges] = useState<DrawnEdge[]>([]);
  const [svgSize, setSvgSize] = useState<{ w: number; h: number }>({ w: 1, h: 1 });
  const [showRawJson, setShowRawJson] = useState(false);

  const canvasRef = useRef<HTMLDivElement | null>(null);

  const activeRec = sqlRecords[activeIndex] || sqlRecords[0] || null;
  const sources = useMemo(
    () => (Array.isArray(lineage?.source_tables) ? lineage.source_tables : []),
    [lineage]
  );
  const transforms = useMemo(
    () => (Array.isArray(lineage?.transformations) ? lineage.transformations : []),
    [lineage]
  );
  const intermediates = useMemo(
    () =>
      Array.isArray(lineage?.intermediate_tables)
        ? lineage.intermediate_tables
        : [],
    [lineage]
  );
  const colLineage = useMemo(
    () => (Array.isArray(lineage?.column_lineage) ? lineage.column_lineage : []),
    [lineage]
  );
  const edgePairs: LineageEdge[] = useMemo(
    () => (Array.isArray(lineage?.edges) ? lineage.edges : []),
    [lineage]
  );
  const output = lineage?.output || {
    id: "out-0",
    kind: "QUERY_OUTPUT",
    label: "Query Output",
    operation: "SELECT",
    columns: activeRec?.columns || [],
    column_items: [],
  };
  const hasInter = intermediates.length > 0;
  const txNodes = useMemo(
    () =>
      transforms.length > 0
        ? transforms
        : [
            {
              id: "proc-0",
              kind: "PROJECTION",
              items: [`${lineage?.statement_type || "SELECT"} direct read`],
            },
          ],
    [transforms, lineage?.statement_type]
  );

  const outColItems = useMemo(
    () =>
      normalizeColItems(
        output.column_items,
        output.columns && output.columns.length > 0
          ? output.columns
          : activeRec?.columns
      ),
    [output.column_items, output.columns, activeRec?.columns]
  );

  // Pick sensible default focus when lineage changes
  useEffect(() => {
    setZoom(1);
    setHoverColId(null);
    setHoverNodeId(null);
    if (!lineage) {
      setSelectedColId(null);
      setSelectedNodeId(null);
      return;
    }
    const defaultCol =
      colLineage.find((c) => c.is_derived) || colLineage[0] || null;
    if (defaultCol) {
      setSelectedColId(`out-0::${String(defaultCol.output_col).toUpperCase()}`);
      setSelectedNodeId(null);
    } else if (sources.length > 0) {
      setSelectedColId(null);
      setSelectedNodeId(sources[0].id || "src-0");
    } else {
      setSelectedColId(null);
      setSelectedNodeId("out-0");
    }
  }, [lineage, colLineage, sources]);

  // Build metadata dictionary for clicking any card/node
  const nodeDetails = useMemo(() => {
    const map: Record<string, NodeDetailInfo> = {};
    sources.forEach((t, idx) => {
      const nid = t.id || `src-${idx}`;
      const displayName = t.resolved_name || t.name || "";
      const aliases =
        Array.isArray(t.aliases) && t.aliases.length > 0
          ? ` (${t.aliases.join(", ")})`
          : "";
      const colItems = normalizeColItems(t.column_items, t.columns);
      const badge = t.snowflake_object_type
        ? String(t.snowflake_object_type).replace(/_/g, " ")
        : t.object_type === "SEMANTIC_VIEW"
        ? "SEMANTIC VIEW"
        : "TABLE";
      const rows: Array<[string, string]> = [
        ["SQL Usage", (t.usage || []).join(", ") || "FROM"],
      ];
      if (t.row_count != null) rows.push(["Live Snowflake Rows", String(t.row_count)]);
      if (t.target_lag) rows.push(["Dynamic Table Lag", t.target_lag]);
      if (t.base_tables?.length)
        rows.push(["Snowflake Base Tables", t.base_tables.join(", ")]);
      if (t.upstream_objects?.length)
        rows.push(["Upstream Objects", t.upstream_objects.join(", ")]);
      if (t.relationships?.length)
        rows.push(["Semantic Relationships", t.relationships.join(" | ")]);
      if (t.join_conditions?.length)
        rows.push(["Join Condition", t.join_conditions.join(" | ")]);
      rows.push([
        "Columns",
        colItems
          .map((c) => (c.type ? `${c.name} (${c.type})` : c.name))
          .join(", ") || "*",
      ]);
      map[nid] = { title: `${displayName}${aliases}`, type: badge, rows };
    });

    txNodes.forEach((tx, idx) => {
      const nid = tx.id || `proc-${idx}`;
      map[nid] = {
        title: `Query Processing · ${tx.kind || "STEP"}`,
        type: "Transformation",
        rows: [["Operations", (tx.items || []).join("\n") || "-"]],
      };
    });

    intermediates.forEach((it, idx) => {
      const nid = it.id || `int-${idx}`;
      const colItems = normalizeColItems(it.column_items, it.columns);
      map[nid] = {
        title: it.name || nid,
        type: `Intermediate (${it.kind || "CTE"})`,
        rows: [
          ["Built From", (it.source_tables || []).join(", ") || "-"],
          ["Operations", (it.operations || []).join("\n") || "Projection"],
          ["Columns", colItems.map((c) => c.name).join(", ") || "*"],
        ],
      };
    });

    const outRows: Array<[string, string]> = [
      ["Operation", output.operation || "SELECT"],
      ["Output Columns", outColItems.map((c) => c.name).join(", ") || "*"],
    ];
    if (activeRec?.row_count != null)
      outRows.push(["Rows Returned", String(activeRec.row_count)]);
    if (activeRec?.query_id)
      outRows.push(["Snowflake Query ID", activeRec.query_id]);
    map["out-0"] = {
      title: output.kind === "TARGET_TABLE" ? output.label || "Target Table" : "Query Output",
      type: output.kind === "TARGET_TABLE" ? "Final Target Table" : "Final Query Output",
      rows: outRows,
    };
    return map;
  }, [sources, txNodes, intermediates, output, outColItems, activeRec]);

  // Compute active column lineage trace for hover or selection
  const buildColFocus = useCallback(
    (colId: string | null) => {
      const activeCols = new Set<string>();
      const colEdges: LineageEdge[] = [];
      const matchedEntries: LineageColumnEntry[] = [];
      if (!colId || !colLineage.length) {
        return { activeCols, colEdges, matchedEntries };
      }
      for (const entry of colLineage) {
        const outKey = `out-0::${String(entry.output_col).toUpperCase()}`;
        const hitOut = outKey === colId;
        const hitSrc = (entry.sources || []).some(
          (s) => `${s.table_id}::${String(s.column).toUpperCase()}` === colId
        );
        const hitInt = (entry.intermediates || []).some(
          (it) => `${it.table_id}::${String(it.column).toUpperCase()}` === colId
        );
        if (hitOut || hitSrc || hitInt) matchedEntries.push(entry);
      }
      const seen = new Set<string>();
      const pushEdge = (from: string, to: string) => {
        const k = `${from}=>${to}`;
        if (!seen.has(k)) {
          seen.add(k);
          colEdges.push({ from, to });
        }
      };
      for (const entry of matchedEntries) {
        const outKey = `out-0::${String(entry.output_col).toUpperCase()}`;
        activeCols.add(outKey);
        const srcs = (entry.sources || []).map(
          (s) => `${s.table_id}::${String(s.column).toUpperCase()}`
        );
        const ints = (entry.intermediates || []).map(
          (it) => `${it.table_id}::${String(it.column).toUpperCase()}`
        );
        srcs.forEach((s) => activeCols.add(s));
        ints.forEach((i) => activeCols.add(i));
        if (ints.length) {
          for (const s of srcs) for (const i of ints) pushEdge(s, i);
          for (const i of ints) pushEdge(i, outKey);
        } else {
          for (const s of srcs) pushEdge(s, outKey);
        }
      }
      return { activeCols, colEdges, matchedEntries };
    },
    [colLineage]
  );

  // Visual highlight uses hover if present, otherwise selection (zero layout jump)
  const visualColId = hoverColId ?? (hoverNodeId ? null : selectedColId);
  const visualNodeId = hoverNodeId ?? (hoverColId ? null : selectedNodeId);
  const visualFocus = useMemo(
    () => buildColFocus(visualColId),
    [buildColFocus, visualColId]
  );

  // Inspector & formula banner update ONLY on click/selection (no hover bounce)
  const selectedFocus = useMemo(
    () => buildColFocus(selectedColId),
    [buildColFocus, selectedColId]
  );

  const recomputeEdges = useCallback(() => {
    const canvas = canvasRef.current;
    if (!canvas || !open || loading || !lineage) {
      setDrawnEdges([]);
      return;
    }
    const cRect = canvas.getBoundingClientRect();
    const w = Math.max(1, canvas.scrollWidth);
    const h = Math.max(1, canvas.scrollHeight);
    setSvgSize({ w, h });

    const nodeMap = new Map<string, HTMLElement>();
    canvas.querySelectorAll<HTMLElement>("[data-node-id]").forEach((el) => {
      const id = el.dataset.nodeId;
      if (id) nodeMap.set(id, el);
    });
    const colMap = new Map<string, HTMLElement>();
    canvas.querySelectorAll<HTMLElement>("[data-col-id]").forEach((el) => {
      const id = el.dataset.colId;
      if (id) colMap.set(id, el);
    });

    const next: DrawnEdge[] = [];
    const hasColEdges = visualFocus.colEdges.length > 0;

    for (const pair of edgePairs) {
      const fromEl = nodeMap.get(pair.from);
      const toEl = nodeMap.get(pair.to);
      if (!fromEl || !toEl) continue;
      const r1 = fromEl.getBoundingClientRect();
      const r2 = toEl.getBoundingClientRect();
      const x1 = (r1.right - cRect.left) / zoom;
      const y1 = (r1.top + r1.height / 2 - cRect.top) / zoom;
      const x2 = (r2.left - cRect.left) / zoom;
      const y2 = (r2.top + r2.height / 2 - cRect.top) / zoom;
      const dx = Math.max(32, (x2 - x1) * 0.48);
      const isAct =
        visualNodeId != null &&
        (pair.from === visualNodeId || pair.to === visualNodeId);
      next.push({
        d: `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`,
        kind: "table",
        active: isAct,
        dim: visualNodeId != null ? !isAct : hasColEdges,
      });
    }

    for (const cp of visualFocus.colEdges) {
      const fromEl = colMap.get(cp.from);
      const toEl = colMap.get(cp.to);
      if (!fromEl || !toEl) continue;
      const r1 = fromEl.getBoundingClientRect();
      const r2 = toEl.getBoundingClientRect();
      const x1 = (r1.right - cRect.left) / zoom;
      const y1 = (r1.top + r1.height / 2 - cRect.top) / zoom;
      const x2 = (r2.left - cRect.left) / zoom;
      const y2 = (r2.top + r2.height / 2 - cRect.top) / zoom;
      const dx = Math.max(40, (x2 - x1) * 0.45);
      next.push({
        d: `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`,
        kind: "col",
        active: true,
        dim: false,
      });
    }
    setDrawnEdges(next);
  }, [open, loading, lineage, edgePairs, visualFocus.colEdges, visualNodeId, zoom]);

  useLayoutEffect(() => {
    const id = requestAnimationFrame(recomputeEdges);
    return () => cancelAnimationFrame(id);
  }, [recomputeEdges]);

  useEffect(() => {
    if (!open) return;
    window.addEventListener("resize", recomputeEdges);
    return () => window.removeEventListener("resize", recomputeEdges);
  }, [open, recomputeEdges]);

  const ws2Mappings = useMemo(
    () =>
      lineage?.ws2_mapping_lineage?.available &&
      Array.isArray(lineage.ws2_mapping_lineage.mappings)
        ? lineage.ws2_mapping_lineage.mappings
        : [],
    [lineage]
  );

  const ws2Summary = useMemo(() => {
    if (!ws2Mappings.length) return null;
    const blocked = ws2Mappings.find(
      (m) => m.evaluation?.hard_gate_failed || m.approval_status === "REJECTED"
    );
    if (blocked) {
      return {
        label: "Blocked",
        cls: "bg-rose-100 text-rose-800 border-rose-300",
        sample: blocked,
      };
    }
    const review = ws2Mappings.find(
      (m) =>
        m.approval_status === "PENDING" ||
        (m.evaluation?.overall_confidence != null &&
          m.evaluation.overall_confidence < 90)
    );
    if (review) {
      const sc = review.evaluation?.overall_confidence;
      return {
        label: sc != null ? `Review ${sc.toFixed(0)}%` : "Review",
        cls: "bg-amber-100 text-amber-800 border-amber-300",
        sample: review,
      };
    }
    const first = ws2Mappings[0];
    const sc = first.evaluation?.overall_confidence ?? first.confidence_score;
    return {
      label: sc != null ? `${sc.toFixed(0)}%` : "Approved",
      cls: "bg-emerald-100 text-emerald-800 border-emerald-300",
      sample: first,
    };
  }, [ws2Mappings]);

  if (!open) return null;

  const primaryEntry = selectedFocus.matchedEntries[0] || null;
  const selectedNodeInfo = selectedNodeId ? nodeDetails[selectedNodeId] : null;
  const stageHeader = hasInter
    ? "Source Tables → Query Processing → Intermediate Tables → Final Output"
    : "Source Tables → Query Processing → Final Output";

  const WS2_MAPPED_COLUMNS = new Set([
    "BUILDING_ID",
    "BUILDING_NAME",
    "FLOOR_ID",
    "FLOOR_NAME",
    "PROPERTY_CODE",
    "ENRICHED_FLOOR_REF",
    "SOURCE_CODE",
    "SOURCE_FLOOR_CODE",
  ]);
  const isWs2MappedColumn = (colName: string) =>
    WS2_MAPPED_COLUMNS.has(String(colName || "").trim().toUpperCase());

  const selectedColName = selectedColId ? selectedColId.split("::")[1] || "" : "";
  const showWs2ColDetails = Boolean(selectedColId && isWs2MappedColumn(selectedColName) && ws2Summary);

  const renderColRows = (
    tableId: string,
    items: LineageColumnItem[],
    showFx = false
  ) => {
    if (!items.length) {
      return (
        <div className="px-3 py-1.5 text-[11.5px] font-mono text-slate-400">
          *
        </div>
      );
    }
    return items.map((item) => {
      const cid = `${tableId}::${String(item.name).toUpperCase()}`;
      const isActive = visualFocus.activeCols.has(cid);
      return (
        <button
          key={cid}
          type="button"
          data-col-id={cid}
          onClick={(e) => {
            e.stopPropagation();
            setSelectedColId(cid);
            setSelectedNodeId(null);
          }}
          onMouseEnter={() => setHoverColId(cid)}
          onMouseLeave={() => setHoverColId(null)}
          title={item.type ? `${item.name} · ${item.type}` : item.name}
          className={`w-full text-left px-3 py-1.5 flex items-center justify-between gap-2 text-[11.5px] font-mono border-b last:border-b-0 border-slate-100 transition-colors ${
            isActive
              ? "bg-emerald-50 text-emerald-900 font-semibold ring-1 ring-inset ring-emerald-300"
              : "text-slate-700 hover:bg-slate-50"
          }`}
        >
          <span className="truncate">{item.name}</span>
          <span className="flex items-center gap-1 shrink-0">
            {item.type && (
              <span
                className={`text-[9.5px] px-1.5 py-0.5 rounded font-sans uppercase tracking-wide ${
                  isActive
                    ? "bg-emerald-100 text-emerald-800"
                    : "bg-slate-100 text-slate-500"
                }`}
              >
                {item.type}
              </span>
            )}
            {ws2Summary && isWs2MappedColumn(item.name) && (
              <span
                title="WS2 Canonical Mapping Confidence"
                className={`text-[9.5px] px-1.5 py-0.5 rounded border font-sans font-semibold ${ws2Summary.cls}`}
              >
                {ws2Summary.label}
              </span>
            )}
            {showFx && item.is_derived && (
              <span className="text-[9.5px] px-1 py-0.5 rounded bg-indigo-50 text-indigo-700 border border-indigo-200 font-semibold">
                fx
              </span>
            )}
          </span>
        </button>
      );
    });
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <div
        className="fixed inset-0 bg-slate-900/50 backdrop-blur-[2px]"
        onClick={onClose}
      />
      <div className="relative z-50 w-full max-w-6xl max-h-[92vh] bg-white rounded-2xl border border-slate-200 shadow-2xl flex flex-col overflow-hidden">
        {/* Header */}
        <div className="px-6 py-4 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-4">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-9 h-9 rounded-lg bg-brand-50 border border-brand-200 flex items-center justify-center shrink-0">
              <Eye className="w-4.5 h-4.5 text-brand-700" />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <h3 className="text-[15px] font-semibold text-slate-900">
                  SQL Query Lineage
                </h3>
                {lineage?.snowflake_verified && (
                  <span className="inline-flex items-center gap-1 text-[10.5px] font-semibold px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-700 border border-emerald-200">
                    <ShieldCheck className="w-3 h-3" />
                    Snowflake Verified
                  </span>
                )}
              </div>
              <p className="text-[11.5px] text-slate-500 truncate">
                {lineage?.statement_type || "SELECT"} · {stageHeader}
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

        {/* Toolbar: Query tabs + Zoom controls */}
        <div className="px-6 py-2.5 bg-white border-b border-slate-200 flex items-center justify-between gap-3 flex-wrap">
          <div className="flex items-center gap-2 overflow-x-auto clean-scroll">
            {sqlRecords.map((rec, idx) => {
              const isActive = idx === activeIndex;
              const isZero = rec.row_count === 0;
              return (
                <button
                  key={`${rec.query_id || "q"}-${idx}`}
                  type="button"
                  onClick={() => onSelectIndex(idx)}
                  title={
                    isZero
                      ? "Executed cleanly in Snowflake and returned 0 matching rows (not an error)"
                      : undefined
                  }
                  className={`px-3 py-1.5 rounded-lg text-xs font-medium whitespace-nowrap border transition-colors inline-flex items-center gap-1.5 ${
                    isActive
                      ? "bg-brand-600 text-white border-brand-600 shadow-sm"
                      : isZero
                      ? "bg-amber-50/70 text-amber-800 border-amber-200 hover:bg-amber-100/70"
                      : "bg-slate-50 text-slate-600 border-slate-200 hover:bg-slate-100"
                  }`}
                >
                  <span>Query {idx + 1}</span>
                  {rec.row_count != null && (
                    <span
                      className={`text-[10.5px] ${
                        isActive
                          ? "text-white/85"
                          : isZero
                          ? "text-amber-700"
                          : "text-slate-400"
                      }`}
                    >
                      ({rec.row_count} {rec.row_count === 1 ? "row" : "rows"})
                    </span>
                  )}
                </button>
              );
            })}
          </div>

          <div className="flex items-center gap-1 border border-slate-200 rounded-lg bg-slate-50 p-0.5 shrink-0">
            <button
              type="button"
              onClick={() => setZoom((z) => Math.max(0.6, Math.round((z - 0.15) * 100) / 100))}
              className="p-1 rounded hover:bg-white text-slate-600"
              title="Zoom out"
            >
              <Minus className="w-3.5 h-3.5" />
            </button>
            <span className="text-[11px] font-mono text-slate-600 w-10 text-center">
              {Math.round(zoom * 100)}%
            </span>
            <button
              type="button"
              onClick={() => setZoom((z) => Math.min(1.4, Math.round((z + 0.15) * 100) / 100))}
              className="p-1 rounded hover:bg-white text-slate-600"
              title="Zoom in"
            >
              <Plus className="w-3.5 h-3.5" />
            </button>
            <button
              type="button"
              onClick={() => setZoom(1)}
              className="p-1 rounded hover:bg-white text-slate-600 border-l border-slate-200 ml-0.5"
              title="Reset zoom"
            >
              <RotateCcw className="w-3 h-3" />
            </button>
          </div>
        </div>

        {/* Body */}
        <div className="p-6 overflow-y-auto clean-scroll space-y-4 bg-slate-50/40">
          {activeRec?.row_count === 0 && !loading && !error && (
            <div className="rounded-lg bg-amber-50 border border-amber-200 text-amber-900 px-3.5 py-2 text-xs flex items-center gap-2">
              <Info className="w-4 h-4 text-amber-600 shrink-0" />
              <span>
                This query succeeded in Snowflake with <strong>0 matching rows</strong>{" "}
                (an exploratory or filtered probe — not an error). Check the other query
                tabs for the rows used in the final answer.
              </span>
            </div>
          )}

          {loading ? (
            <div className="py-16 flex items-center justify-center gap-2 text-sm text-slate-500">
              <Loader2 className="w-4 h-4 animate-spin text-brand-600" />
              Fetching live Snowflake metadata &amp; building column-level lineage...
            </div>
          ) : error ? (
            <div className="rounded-lg bg-rose-50 border border-rose-200 text-rose-700 px-4 py-3 text-sm">
              {error}
            </div>
          ) : lineage ? (
            <>
              {/* Interactive DAG Viewport */}
              <div className="rounded-xl border border-slate-200 bg-white overflow-auto clean-scroll shadow-sm">
                <div
                  ref={canvasRef}
                  style={{
                    transform: `scale(${zoom})`,
                    transformOrigin: "top left",
                    backgroundImage:
                      "radial-gradient(#e2e8f0 1px, transparent 1px)",
                    backgroundSize: "18px 18px",
                  }}
                  className="relative min-w-[780px] p-6 transition-transform duration-150"
                >
                  {/* SVG Bezier Edge Overlay */}
                  <svg
                    width={svgSize.w}
                    height={svgSize.h}
                    className="absolute inset-0 pointer-events-none overflow-visible"
                  >
                    <defs>
                      <marker
                        id="lnArrowNorm"
                        viewBox="0 0 10 10"
                        refX="8"
                        refY="5"
                        markerWidth="6"
                        markerHeight="6"
                        orient="auto-start-reverse"
                      >
                        <path d="M 0 1 L 10 5 L 0 9 z" fill="#94a3b8" />
                      </marker>
                      <marker
                        id="lnArrowActive"
                        viewBox="0 0 10 10"
                        refX="8"
                        refY="5"
                        markerWidth="6"
                        markerHeight="6"
                        orient="auto-start-reverse"
                      >
                        <path d="M 0 1 L 10 5 L 0 9 z" fill="#2563eb" />
                      </marker>
                      <marker
                        id="lnArrowCol"
                        viewBox="0 0 10 10"
                        refX="8"
                        refY="5"
                        markerWidth="6"
                        markerHeight="6"
                        orient="auto-start-reverse"
                      >
                        <path d="M 0 1 L 10 5 L 0 9 z" fill="#059669" />
                      </marker>
                    </defs>
                    {drawnEdges.map((e, i) => {
                      if (e.kind === "col") {
                        return (
                          <path
                            key={`c-${i}`}
                            d={e.d}
                            fill="none"
                            stroke="#059669"
                            strokeWidth="2.2"
                            strokeLinecap="round"
                            markerEnd="url(#lnArrowCol)"
                          />
                        );
                      }
                      return (
                        <path
                          key={`t-${i}`}
                          d={e.d}
                          fill="none"
                          stroke={e.active ? "#2563eb" : "#94a3b8"}
                          strokeWidth={e.active ? "2.2" : "1.5"}
                          strokeOpacity={e.dim ? 0.25 : e.active ? 0.95 : 0.75}
                          strokeDasharray={e.active ? undefined : "4 3"}
                          markerEnd={
                            e.active
                              ? "url(#lnArrowActive)"
                              : "url(#lnArrowNorm)"
                          }
                        />
                      );
                    })}
                  </svg>

                  {/* Column Grid */}
                  <div
                    className={`relative z-10 grid gap-12 items-start ${
                      hasInter ? "grid-cols-4" : "grid-cols-3"
                    }`}
                  >
                    {/* Column 1: Source Tables */}
                    <div className="space-y-3">
                      <div className="text-[10.5px] font-semibold uppercase tracking-wider text-slate-500">
                        Source Tables
                      </div>
                      {sources.length > 0 ? (
                        sources.map((t, idx) => {
                          const nid = t.id || `src-${idx}`;
                          const displayName = t.resolved_name || t.name || "";
                          const colItems = normalizeColItems(
                            t.column_items,
                            t.columns
                          );
                          const badge = t.snowflake_object_type
                            ? String(t.snowflake_object_type).replace(/_/g, " ")
                            : t.object_type === "SEMANTIC_VIEW"
                            ? "SEMANTIC VIEW"
                            : "TABLE";
                          const isSelected = selectedNodeId === nid;
                          return (
                            <div
                              key={nid}
                              data-node-id={nid}
                              onClick={() => {
                                setSelectedNodeId(nid);
                                setSelectedColId(null);
                              }}
                              className={`rounded-xl bg-white border shadow-sm overflow-hidden cursor-pointer transition-all ${
                                isSelected
                                  ? "border-brand-500 ring-2 ring-brand-200"
                                  : "border-slate-200 hover:border-brand-300"
                              }`}
                            >
                              <div className="px-3 py-2 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-2">
                                <div className="flex items-center gap-1.5 min-w-0">
                                  <Database className="w-3.5 h-3.5 text-brand-600 shrink-0" />
                                  <span
                                    className="text-[12px] font-semibold text-slate-900 truncate"
                                    title={displayName}
                                  >
                                    {shortTableName(displayName)}
                                  </span>
                                </div>
                                <span className="text-[9px] font-semibold px-1.5 py-0.5 rounded bg-brand-50 text-brand-700 border border-brand-200 shrink-0 uppercase">
                                  {badge}
                                </span>
                              </div>
                              <div className="px-3 py-1 bg-slate-50/50 border-b border-slate-100 flex items-center justify-between text-[10px] uppercase tracking-wider text-slate-400">
                                <span>column</span>
                                <span>
                                  {t.row_count != null
                                    ? `${colItems.length || "*"} cols · ${t.row_count} rows`
                                    : `${colItems.length || "*"} cols`}
                                </span>
                              </div>
                              <div className="max-h-60 overflow-y-auto clean-scroll">
                                {renderColRows(
                                  nid,
                                  colItems,
                                  t.object_type === "SEMANTIC_VIEW"
                                )}
                              </div>
                              <div className="px-3 py-1.5 bg-slate-50 border-t border-slate-100 flex flex-wrap gap-1">
                                {(t.usage || ["FROM"]).map((u, i) => (
                                  <span
                                    key={i}
                                    className="text-[9.5px] font-mono px-1.5 py-0.5 rounded bg-white border border-slate-200 text-slate-600"
                                  >
                                    {u}
                                  </span>
                                ))}
                                {t.base_tables && t.base_tables.length > 0 && (
                                  <span className="text-[9.5px] font-mono px-1.5 py-0.5 rounded bg-indigo-50 border border-indigo-200 text-indigo-700">
                                    {t.base_tables.length} base tbls
                                  </span>
                                )}
                              </div>
                            </div>
                          );
                        })
                      ) : (
                        <div className="rounded-lg border border-dashed border-slate-300 p-3 text-xs text-slate-400">
                          No physical source tables detected.
                        </div>
                      )}
                    </div>

                    {/* Column 2: Query Processing */}
                    <div className="space-y-3">
                      <div className="text-[10.5px] font-semibold uppercase tracking-wider text-slate-500">
                        Query Processing
                      </div>
                      {txNodes.map((tx, idx) => {
                        const nid = tx.id || `proc-${idx}`;
                        const items = tx.items || [];
                        const preview = items[0]
                          ? items[0].length > 56
                            ? `${items[0].slice(0, 53)}...`
                            : items[0]
                          : "-";
                        const isSelected = selectedNodeId === nid;
                        return (
                          <div
                            key={nid}
                            data-node-id={nid}
                            onClick={() => {
                              setSelectedNodeId(nid);
                              setSelectedColId(null);
                            }}
                            onMouseEnter={() => setHoverNodeId(nid)}
                            onMouseLeave={() => setHoverNodeId(null)}
                            className={`rounded-xl bg-white border px-3.5 py-2.5 shadow-sm cursor-pointer transition-all ${
                              isSelected
                                ? "border-indigo-500 ring-2 ring-indigo-200"
                                : "border-indigo-200/80 hover:border-indigo-400"
                            }`}
                          >
                            <div className="text-[11px] font-bold uppercase tracking-wide text-indigo-700">
                              {tx.kind || "STEP"}
                            </div>
                            <div className="text-[11.5px] font-mono text-slate-600 mt-1 break-words">
                              {preview}
                              {items.length > 1 ? ` (+${items.length - 1})` : ""}
                            </div>
                          </div>
                        );
                      })}
                    </div>

                    {/* Optional Column 3: Intermediate CTE Tables */}
                    {hasInter && (
                      <div className="space-y-3">
                        <div className="text-[10.5px] font-semibold uppercase tracking-wider text-slate-500">
                          Intermediate Tables
                        </div>
                        {intermediates.map((it, idx) => {
                          const nid = it.id || `int-${idx}`;
                          const colItems = normalizeColItems(
                            it.column_items,
                            it.columns
                          );
                          const isSelected = selectedNodeId === nid;
                          return (
                            <div
                              key={nid}
                              data-node-id={nid}
                              onClick={() => {
                                setSelectedNodeId(nid);
                                setSelectedColId(null);
                              }}
                              className={`rounded-xl bg-white border shadow-sm overflow-hidden cursor-pointer transition-all ${
                                isSelected
                                  ? "border-amber-500 ring-2 ring-amber-200"
                                  : "border-amber-200 hover:border-amber-400"
                              }`}
                            >
                              <div className="px-3 py-2 bg-amber-50 border-b border-amber-200 flex items-center justify-between gap-2">
                                <span className="text-[12px] font-semibold text-amber-900 truncate">
                                  {it.name}
                                </span>
                                <span className="text-[9px] font-semibold px-1.5 py-0.5 rounded bg-white text-amber-700 border border-amber-200 uppercase">
                                  {it.kind || "CTE"}
                                </span>
                              </div>
                              <div className="max-h-56 overflow-y-auto clean-scroll">
                                {renderColRows(nid, colItems, true)}
                              </div>
                            </div>
                          );
                        })}
                      </div>
                    )}

                    {/* Final Column: Query Output */}
                    <div className="space-y-3">
                      <div className="text-[10.5px] font-semibold uppercase tracking-wider text-slate-500">
                        {output.kind === "TARGET_TABLE"
                          ? "Target Table"
                          : "Final Output"}
                      </div>
                      <div
                        data-node-id="out-0"
                        onClick={() => {
                          setSelectedNodeId("out-0");
                          setSelectedColId(null);
                        }}
                        className={`rounded-xl bg-white border shadow-sm overflow-hidden cursor-pointer transition-all ${
                          selectedNodeId === "out-0"
                            ? "border-emerald-500 ring-2 ring-emerald-200"
                            : "border-emerald-200 hover:border-emerald-400"
                        }`}
                      >
                        <div className="px-3 py-2 bg-emerald-50 border-b border-emerald-200 flex items-center justify-between gap-2">
                          <span className="text-[12px] font-semibold text-emerald-950 truncate">
                            {output.kind === "TARGET_TABLE"
                              ? output.label || "Target Table"
                              : "Query Output"}
                          </span>
                          <span className="text-[9px] font-semibold px-1.5 py-0.5 rounded bg-white text-emerald-700 border border-emerald-200 uppercase shrink-0">
                            {output.operation || "RESULT"}
                          </span>
                        </div>
                        <div className="px-3 py-1 bg-emerald-50/40 border-b border-emerald-100 flex items-center justify-between text-[10px] uppercase tracking-wider text-emerald-700/70">
                          <span>column</span>
                          <span>
                            {outColItems.length || "*"} cols
                            {activeRec?.row_count != null
                              ? ` · ${activeRec.row_count} rows`
                              : ""}
                          </span>
                        </div>
                        <div className="max-h-60 overflow-y-auto clean-scroll">
                          {renderColRows("out-0", outColItems, true)}
                        </div>
                      </div>
                    </div>
                  </div>
                </div>
              </div>

              {/* Formula Banner */}
              {primaryEntry && (
                <div className="rounded-xl bg-slate-900 text-slate-100 px-4 py-3 flex items-center justify-between gap-4 flex-wrap">
                  <div className="min-w-0">
                    <div className="text-[10.5px] uppercase tracking-wider text-slate-400">
                      {primaryEntry.is_derived
                        ? "Transformation / Metric Formula"
                        : "Column Mapping"}
                      {primaryEntry.data_type
                        ? ` · ${primaryEntry.data_type}`
                        : ""}{" "}
                      · Output:{" "}
                      <span className="text-white font-semibold">
                        {primaryEntry.output_col}
                      </span>
                    </div>
                    <div className="text-[12.5px] font-mono text-sky-300 mt-0.5 break-all">
                      {primaryEntry.expression || primaryEntry.output_col}
                    </div>
                  </div>
                  <div className="text-[11px] text-slate-400 shrink-0">
                    Source:{" "}
                    <span className="text-emerald-400 font-mono">
                      {(primaryEntry.sources || [])
                        .map((s) => `${s.table_name.split(".").pop()}.${s.column}`)
                        .join(", ") || "Query expression"}
                    </span>
                  </div>
                </div>
              )}

              {/* Metadata Inspector */}
              <div className="rounded-xl border border-slate-200 bg-white px-4 py-3.5 text-xs space-y-1.5">
                {selectedNodeInfo ? (
                  <>
                    <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700">
                      {selectedNodeInfo.type} · {selectedNodeInfo.title}
                    </div>
                    {selectedNodeInfo.rows.map(([k, v], i) => (
                      <div key={i} className="leading-relaxed">
                        <span className="font-semibold text-slate-800">{k}: </span>
                        <span className="text-slate-600 font-mono whitespace-pre-wrap break-all">
                          {v}
                        </span>
                      </div>
                    ))}
                  </>
                ) : showWs2ColDetails && ws2Summary ? (
                  <>
                    <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700">
                      WS2 Mapping Confidence · {selectedColName}
                    </div>
                    {(() => {
                      const m = ws2Summary.sample;
                      const ev = m.evaluation;
                      const fmt = (v: number | null | undefined) =>
                        v != null ? `${v.toFixed(1)}%` : "Not evaluated";
                      return (
                        <div className="space-y-2 pt-0.5">
                          <div className="flex flex-wrap gap-x-5 gap-y-1 text-[11px]">
                            <span>
                              <strong className="text-slate-700">Mapping:</strong>{" "}
                              <span className="font-mono">
                                {m.source_system}/{m.source_code} &rarr; {m.building_name || m.building_id} / {m.floor_name || m.floor_id || "?"}
                              </span>
                            </span>
                            <span>
                              <strong className="text-slate-700">Method:</strong> {m.match_method || "—"}
                            </span>
                            <span>
                              <strong className="text-slate-700">Status:</strong> {m.approval_status || "—"}
                            </span>
                            <span>
                              <strong className="text-slate-700">Overall Confidence:</strong>{" "}
                              {ev?.overall_confidence != null ? `${ev.overall_confidence.toFixed(2)}%` : "Not evaluated"}
                            </span>
                          </div>
                          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-[11px]">
                            <div className="rounded bg-slate-50 border border-slate-200 px-2 py-1">
                              <span className="text-slate-500">Mapping Evidence (40%):</span>{" "}
                              <strong className="text-slate-800">{fmt(ev?.mapping_evidence)}</strong>
                            </div>
                            <div className="rounded bg-slate-50 border border-slate-200 px-2 py-1">
                              <span className="text-slate-500">Source Validity (20%):</span>{" "}
                              <strong className="text-slate-800">{fmt(ev?.source_validity)}</strong>
                            </div>
                            <div className="rounded bg-slate-50 border border-slate-200 px-2 py-1">
                              <span className="text-slate-500">Cross-Source (25%):</span>{" "}
                              <strong className="text-slate-800">{fmt(ev?.cross_source_consistency)}</strong>
                            </div>
                            <div className="rounded bg-slate-50 border border-slate-200 px-2 py-1">
                              <span className="text-slate-500">Semantic Integrity (15%):</span>{" "}
                              <strong className="text-slate-800">{fmt(ev?.semantic_integrity)}</strong>
                            </div>
                          </div>
                          {ev?.failed_checks && ev.failed_checks.length > 0 && (
                            <div className="text-[11px] text-rose-700 font-medium">
                              Validation failures: {ev.failed_checks.join(" · ")}
                            </div>
                          )}
                        </div>
                      );
                    })()}
                  </>
                ) : (
                  <>
                    <div className="text-[10.5px] font-semibold uppercase tracking-wider text-brand-700">
                      {lineage.snowflake_verified
                        ? "Snowflake Live Lineage & Query Summary"
                        : "Interactive Lineage Inspector"}
                    </div>
                    <p className="text-slate-500">
                      Hover or click any column row to trace exact green column-level
                      flow arrows, or click any table / processing card to inspect
                      Snowflake catalog metadata.
                    </p>
                    <div className="flex flex-wrap gap-x-5 gap-y-1 pt-1 font-mono text-[11px] text-slate-700">
                      {activeRec?.query_id && (
                        <span>
                          <strong className="font-sans text-slate-500">
                            Query ID:
                          </strong>{" "}
                          {activeRec.query_id}
                        </span>
                      )}
                      {activeRec?.row_count != null && (
                        <span>
                          <strong className="font-sans text-slate-500">
                            Rows Returned:
                          </strong>{" "}
                          {activeRec.row_count}
                        </span>
                      )}
                      {lineage.filters && lineage.filters.length > 0 && (
                        <span>
                          <strong className="font-sans text-slate-500">
                            Filters:
                          </strong>{" "}
                          {lineage.filters.join(" | ")}
                        </span>
                      )}
                    </div>
                  </>
                )}
              </div>

              {/* Actual SQL Query (collapsible) */}
              {/* Visual Semantic View Lineage Flow */}
              <div className="rounded-xl border border-slate-200 bg-gradient-to-r from-slate-50 via-white to-emerald-50/40 px-4 py-3">
                <div className="flex items-center justify-between gap-2 mb-2 flex-wrap">
                  <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-600">
                    Semantic View Data Lineage Flow
                  </div>
                  <div className="text-[10.5px] text-slate-500 font-mono">
                    {lineage?.source_tables?.length ?? 0} source(s) · {lineage?.ctes?.length ?? 0} CTE(s) · {lineage?.joins?.length ?? 0} join(s) · {lineage?.output?.columns?.length ?? 0} output col(s)
                  </div>
                </div>
                <div className="flex flex-wrap items-center gap-2 text-xs">
                  <span className="px-2.5 py-1 rounded-lg bg-slate-100 border border-slate-200 font-medium text-slate-700">
                    1. Raw &amp; Curated Sources
                  </span>
                  <span className="text-slate-400 font-bold">&rarr;</span>
                  <span className="px-2.5 py-1 rounded-lg bg-blue-50 border border-blue-200 font-medium text-blue-800">
                    2. WS2 Canonical Reference (Crosswalk)
                  </span>
                  <span className="text-slate-400 font-bold">&rarr;</span>
                  <span className="px-2.5 py-1 rounded-lg bg-emerald-50 border border-emerald-200 font-medium text-emerald-800">
                    3. Semantic View (SV_*)
                  </span>
                  <span className="text-slate-400 font-bold">&rarr;</span>
                  <span className="px-2.5 py-1 rounded-lg bg-brand-50 border border-brand-200 font-medium text-brand-800">
                    4. Query Output ({activeRec?.row_count ?? 0} rows)
                  </span>
                </div>
                {ws2Mappings.length > 0 ? (
                  <div className="mt-2.5 pt-2 border-t border-slate-200/80 flex flex-wrap items-center gap-1.5 text-[11px]">
                    <span className="font-semibold text-slate-500 mr-1">
                      Query-Scoped Canonical Mappings ({ws2Mappings.length}):
                    </span>
                    {ws2Mappings.slice(0, 6).map((m) => {
                      const score = m.evaluation?.overall_confidence ?? m.confidence_score;
                      return (
                        <span
                          key={`${m.source_system}::${m.source_code}`}
                          className="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-white border border-slate-200 text-slate-700"
                        >
                          <span className="font-medium">{m.source_system}/{m.source_code}</span>
                          <span className="text-emerald-600 font-bold">&rarr;</span>
                          <span className="font-semibold text-slate-900">
                            {m.building_name || m.building_id} / {m.floor_name || m.floor_id || "?"}
                          </span>
                          <span className="text-emerald-700 font-semibold">
                            ({score != null ? `${score.toFixed(1)}%` : "Unavailable"})
                          </span>
                        </span>
                      );
                    })}
                  </div>
                ) : (
                  <div className="mt-2.5 pt-2 border-t border-slate-200/80 text-[11px] text-slate-500">
                    <strong>WS2 Approvals / Crosswalk Mappings:</strong>{" "}
                    {lineage?.ws2_mapping_lineage?.status || "Not used in this query."}
                  </div>
                )}
              </div>

              {activeRec?.sql && (
                <details className="rounded-xl border border-slate-200 bg-white overflow-hidden">
                  <summary className="px-4 py-2.5 bg-slate-50 hover:bg-slate-100 cursor-pointer text-[11px] font-semibold uppercase tracking-wider text-brand-700 flex items-center gap-1.5 select-none">
                    <Code2 className="w-3.5 h-3.5" />
                    Actual SQL Query
                  </summary>
                  <pre className="p-4 bg-slate-900 text-slate-100 text-[12px] font-mono overflow-x-auto m-0">
                    {activeRec.sql}
                  </pre>
                </details>
              )}

              {/* Raw JSON (collapsible) */}
              <div className="rounded-xl border border-slate-200 bg-white overflow-hidden">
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
            </>
          ) : null}
        </div>
      </div>
    </div>
  );
}
