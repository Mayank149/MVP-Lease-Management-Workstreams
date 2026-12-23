import { useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { ComparisonChart, extractChartFromMarkdown } from "./ComparisonChart";

export interface CitationItem {
  id?: number | string;
  type?: string;
  title?: string;
  description?: string;
  source_object?: string;
  source_truth?: string;
  [key: string]: unknown;
}

interface MarkdownRendererProps {
  content: string;
  citations?: CitationItem[];
}

/**
 * Transform inline `[1]` or `[1, 2]` markers into `#cite-1-2` links attached to
 * the immediately preceding word/phrase so the raw bracket numbers disappear and
 * render as dotted-underlined hover citations.
 */
function transformInlineCitations(markdown: string): string {
  const lines = markdown.split(/\r?\n/);
  let inCodeFence = false;

  return lines
    .map((line) => {
      if (/^\s*```/.test(line)) {
        inCodeFence = !inCodeFence;
        return line;
      }
      if (inCodeFence) return line;

      let next = line.replace(
        /(\*\*[^*]+\*\*|`[^`]+`|[A-Za-z0-9$%.,/()-]+)\s*\[(\d+(?:\s*,\s*\d+)*)\]/g,
        (_match, phrase: string, nums: string) => {
          const ids = nums
            .split(",")
            .map((n) => n.trim())
            .filter(Boolean)
            .join("-");
          const inner = phrase.replace(/^\*\*|\*\*$/g, "");
          const isBold = phrase.startsWith("**") && phrase.endsWith("**");
          const link = `[${inner}](#cite-${ids})`;
          return isBold ? `**${link}**` : link;
        }
      );

      // Remove any leftover orphan [1] / [1, 2] bracket citations.
      next = next.replace(/\s*\[(\d+(?:\s*,\s*\d+)*)\](?!\()/g, "");
      return next;
    })
    .join("\n");
}

function friendlySourceName(sourceObject?: string): string {
  const raw = String(sourceObject || "").toUpperCase();
  if (raw.includes("SV_WORKPLACE")) return "Workplace & Lease Portfolio View";
  if (raw.includes("SV_UTILISATION")) return "Occupancy & Utilisation View";
  if (raw.includes("SV_LEASING")) return "Commercial Lease Schedule View";
  if (raw.includes("DT_LEASE_CHUNKS")) return "Parsed Lease Contract Documents";
  if (raw.includes("V_DATA_FRESHNESS")) return "Live Data Freshness Monitor";
  if (raw.includes("METRIC_DEFINITIONS")) return "Approved Metric Definitions";
  if (!sourceObject) return "Governed Snowflake Data";
  return sourceObject.split(".").pop() || sourceObject;
}

function formatSimpleCitation(c: CitationItem): {
  heading: string;
  badge: string;
  summary: string;
  source: string;
  footnote?: string;
} {
  const cType = String(c.type || "").toUpperCase();
  const source = friendlySourceName(c.source_object);

  if (cType === "LEASE_CLAUSE") {
    const rawExcerpt = String(c.source_truth || "")
      .split(/\n\n+/)
      .slice(1)
      .join(" ")
      .replace(/\s+/g, " ")
      .trim();
    const shortExcerpt =
      rawExcerpt.length > 180 ? `${rawExcerpt.slice(0, 177)}…` : rawExcerpt;
    return {
      heading: c.title || "Lease Document Clause",
      badge: "Document",
      summary:
        shortExcerpt ||
        c.description ||
        "Quoted directly from the latest parsed lease agreement.",
      source,
    };
  }

  if (cType === "FRESHNESS") {
    const cleanDesc = String(c.description || "")
      .replace(/Overall status:\s*/i, "")
      .replace(/_/g, " ")
      .toLowerCase();
    return {
      heading: "Data Freshness Check",
      badge: "Freshness",
      summary: `Tracks when occupancy and lease records were last updated in Snowflake (status: ${
        cleanDesc || "checked"
      }).`,
      source,
    };
  }

  // SEMANTIC_SQL or default: keep it plain-English, Wikipedia-style (no raw SQL dumps!)
  const titleText = String(c.title || "Verified Calculation")
    .replace(/Governed SQL/i, "Calculated Result")
    .trim();
  const rowMatch = titleText.match(/\(([^)]+)\)/);
  const rowNote = rowMatch ? `Based on ${rowMatch[1]} returned` : "Verified directly";

  return {
    heading: titleText.replace(/\s*\([^)]+\)/, "").trim() || "Verified Figure",
    badge: "Data",
    summary: `${rowNote} from the ${source.toLowerCase()} under your current role permissions.`,
    source,
    footnote: "Open Data Lineage for the exact SQL & table flow.",
  };
}

function CitationHover({
  ids,
  citations,
  children,
}: {
  ids: number[];
  citations: CitationItem[];
  children: React.ReactNode;
}) {
  const triggerRef = useRef<HTMLSpanElement | null>(null);
  const [coords, setCoords] = useState<{
    top: number;
    left: number;
    placeBelow: boolean;
  } | null>(null);

  const matched = ids
    .map((id) => citations.find((c) => Number(c.id) === id))
    .filter((c): c is CitationItem => Boolean(c));

  if (matched.length === 0) {
    return <span>{children}</span>;
  }

  const showTooltip = () => {
    const el = triggerRef.current;
    if (!el) return;
    const rect = el.getBoundingClientRect();
    const tooltipW = 296;
    const half = tooltipW / 2;
    const center = rect.left + rect.width / 2;
    const clampedLeft = Math.max(
      12 + half,
      Math.min(window.innerWidth - 12 - half, center)
    );
    const placeBelow = rect.top < 170;
    setCoords({
      top: placeBelow ? rect.bottom + 8 : rect.top - 8,
      left: clampedLeft,
      placeBelow,
    });
  };

  const hideTooltip = () => setCoords(null);

  return (
    <>
      <span
        ref={triggerRef}
        tabIndex={0}
        onMouseEnter={showTooltip}
        onMouseLeave={hideTooltip}
        onFocus={showTooltip}
        onBlur={hideTooltip}
        className="underline decoration-dotted decoration-brand-500/75 underline-offset-[3px] hover:decoration-brand-600 hover:bg-sky-50/90 rounded-[3px] px-[1px] transition-colors cursor-help"
      >
        {children}
      </span>

      {coords &&
        createPortal(
          <div
            role="tooltip"
            style={{
              position: "fixed",
              top: coords.top,
              left: coords.left,
              width: 296,
              transform: coords.placeBelow
                ? "translate(-50%, 0)"
                : "translate(-50%, -100%)",
              zIndex: 9999,
            }}
            className="pointer-events-none rounded-xl bg-white text-slate-800 border border-slate-200 shadow-xl p-3 text-left text-xs"
          >
            {matched.map((c, idx) => {
              const info = formatSimpleCitation(c);
              return (
                <div
                  key={String(c.id ?? idx)}
                  className={idx > 0 ? "mt-2.5 pt-2.5 border-t border-slate-100" : ""}
                >
                  <div className="flex items-center justify-between gap-2 mb-1">
                    <span className="font-semibold text-slate-900 text-[12px] truncate">
                      {info.heading}
                    </span>
                    <span className="text-[9.5px] font-semibold uppercase tracking-wide px-1.5 py-0.5 rounded bg-brand-50 text-brand-700 border border-brand-100 shrink-0">
                      {info.badge}
                    </span>
                  </div>
                  <p className="text-[11.5px] text-slate-600 leading-relaxed m-0">
                    {info.summary}
                  </p>
                  <div className="mt-1.5 text-[10.5px] text-slate-500">
                    Source: <span className="font-medium text-slate-700">{info.source}</span>
                  </div>
                  {info.footnote && (
                    <div className="mt-1 text-[10px] text-brand-600/90">
                      {info.footnote}
                    </div>
                  )}
                </div>
              );
            })}
          </div>,
          document.body
        )}
    </>
  );
}

export function MarkdownRenderer({ content, citations = [] }: MarkdownRendererProps) {
  const transformed = useMemo(() => transformInlineCitations(content), [content]);
  const chartData = useMemo(() => extractChartFromMarkdown(content), [content]);

  return (
    <div className="prose-exec">
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        components={{
          a: ({ href, children, ...props }) => {
            if (href && href.startsWith("#cite-")) {
              const ids = href
                .slice("#cite-".length)
                .split("-")
                .map((s) => Number(s))
                .filter((n) => Number.isFinite(n) && n > 0);
              return (
                <CitationHover ids={ids} citations={citations}>
                  {children}
                </CitationHover>
              );
            }
            return (
              <a href={href} target="_blank" rel="noreferrer" {...props}>
                {children}
              </a>
            );
          },
        }}
      >
        {transformed}
      </ReactMarkdown>
      {chartData && <ComparisonChart table={chartData} />}
    </div>
  );
}
