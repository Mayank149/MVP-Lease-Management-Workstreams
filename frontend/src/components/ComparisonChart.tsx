import { useState } from "react";
import { BarChart3 } from "lucide-react";

export interface ParsedChartTable {
  title?: string;
  labels: string[];
  series: Array<{
    name: string;
    values: number[];
    displayValues: string[];
  }>;
}

const BAR_COLORS = [
  "bg-brand-600",
  "bg-sky-500",
  "bg-indigo-500",
  "bg-emerald-500",
  "bg-amber-500",
];

function parseNumericCell(raw: string): number | null {
  const cleaned = raw
    .replace(/\*\*/g, "")
    .replace(/`/g, "")
    .replace(/\[[^\]]+\]/g, "")
    .replace(/AUD|USD|EUR|GBP|SQM|SQFT/gi, "")
    .replace(/[$,%\s]/g, "")
    .replace(/,/g, "")
    .trim();
  if (!cleaned || !/^-?\d+(\.\d+)?$/.test(cleaned)) return null;
  const num = Number(cleaned);
  return Number.isFinite(num) ? num : null;
}

function cleanLabel(raw: string): string {
  return raw
    .replace(/\*\*/g, "")
    .replace(/`/g, "")
    .replace(/\[[^\]]+\]/g, "")
    .trim();
}

/**
 * Extract the first Markdown table with >= 2 rows and >= 1 numeric column
 * so portfolio/building comparisons get an executive bar chart alongside the table.
 */
export function extractChartFromMarkdown(markdown: string): ParsedChartTable | null {
  const lines = markdown.split(/\r?\n/);
  for (let i = 0; i < lines.length - 2; i++) {
    const headerLine = lines[i].trim();
    const sepLine = lines[i + 1].trim();
    if (
      !headerLine.includes("|") ||
      !/^\|?[\s:|-]+\|[\s:|-]+\|?$/.test(sepLine)
    ) {
      continue;
    }

    const splitRow = (line: string) =>
      line
        .replace(/^\|/, "")
        .replace(/\|$/, "")
        .split("|")
        .map((c) => c.trim());

    const headers = splitRow(headerLine);
    if (headers.length < 2) continue;

    const dataRows: string[][] = [];
    let j = i + 2;
    while (j < lines.length && lines[j].trim().includes("|")) {
      const row = splitRow(lines[j].trim());
      if (row.length === headers.length) dataRows.push(row);
      j++;
    }
    if (dataRows.length < 2) continue;

    const labels = dataRows.map((r) => cleanLabel(r[0]));
    const series: ParsedChartTable["series"] = [];

    for (let col = 1; col < headers.length; col++) {
      const parsed = dataRows.map((r) => parseNumericCell(r[col]));
      if (parsed.every((v) => v !== null)) {
        series.push({
          name: cleanLabel(headers[col]),
          values: parsed as number[],
          displayValues: dataRows.map((r) => cleanLabel(r[col])),
        });
      }
    }

    if (series.length > 0) {
      return { labels, series };
    }
  }
  return null;
}

interface ComparisonChartProps {
  table: ParsedChartTable;
}

export function ComparisonChart({ table }: ComparisonChartProps) {
  const [seriesIdx, setSeriesIdx] = useState(0);
  const activeSeries = table.series[seriesIdx] || table.series[0];
  const maxVal = Math.max(...activeSeries.values.map((v) => Math.abs(v)), 1);

  return (
    <div className="mt-3 rounded-xl border border-slate-200/90 bg-slate-50/75 p-3.5">
      <div className="flex items-center justify-between gap-2 flex-wrap mb-3">
        <div className="inline-flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-wider text-slate-600">
          <BarChart3 className="w-3.5 h-3.5 text-brand-600" />
          Visual Comparison
        </div>
        {table.series.length > 1 && (
          <div className="flex items-center gap-1 flex-wrap">
            {table.series.map((s, idx) => (
              <button
                key={s.name}
                type="button"
                onClick={() => setSeriesIdx(idx)}
                className={`px-2 py-0.5 rounded-md text-[10.5px] font-medium border transition-colors ${
                  idx === seriesIdx
                    ? "bg-brand-600 text-white border-brand-600"
                    : "bg-white text-slate-600 border-slate-200 hover:bg-slate-100"
                }`}
              >
                {s.name}
              </button>
            ))}
          </div>
        )}
      </div>

      <div className="space-y-2">
        {table.labels.map((label, idx) => {
          const val = activeSeries.values[idx];
          const pct = Math.max(4, Math.round((Math.abs(val) / maxVal) * 100));
          const barColor = BAR_COLORS[idx % BAR_COLORS.length];
          return (
            <div
              key={`${label}-${idx}`}
              className="grid grid-cols-[minmax(90px,160px)_1fr_auto] items-center gap-3 text-xs"
            >
              <span className="truncate font-medium text-slate-700" title={label}>
                {label}
              </span>
              <div className="h-2.5 rounded-full bg-slate-200/80 overflow-hidden">
                <div
                  className={`h-full rounded-full ${barColor} transition-all duration-300`}
                  style={{ width: `${pct}%` }}
                />
              </div>
              <span className="font-mono text-[11.5px] text-slate-800 font-semibold tabular-nums">
                {activeSeries.displayValues[idx]}
              </span>
            </div>
          );
        })}
      </div>
    </div>
  );
}
