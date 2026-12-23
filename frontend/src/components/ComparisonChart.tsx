import { useState } from "react";
import { BarChart3 } from "lucide-react";

export interface ParsedChartTable {
  subtitle?: string;
  labels: string[];
  series: Array<{
    name: string;
    values: number[];
    displayValues: string[];
    isPercentage: boolean;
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
 * so portfolio/building/floor comparisons get an accurate bar chart.
 *
 * Label selection rules:
 * - Identify all non-numeric (dimension) columns before or among numeric columns.
 * - If a dimension column has the exact same value on every row (e.g. "Tower A"
 *   for both Level 7 and Level 8), move it to the chart subtitle instead of
 *   repeating identical bar labels.
 * - Join remaining distinct dimension columns with " · " (e.g. "Tower A · Level 7").
 * - For percentage series (values containing "%" or header mentioning pct/%),
 *   scale bars against 100% (or max if > 100%) so 32.5% and 41.2% render honestly.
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

    const labelColIndices: number[] = [];
    const series: ParsedChartTable["series"] = [];

    for (let col = 0; col < headers.length; col++) {
      const parsed = dataRows.map((r) => parseNumericCell(r[col]));
      if (col > 0 && parsed.every((v) => v !== null)) {
        const cleanHeader = cleanLabel(headers[col]);
        const displayValues = dataRows.map((r) => cleanLabel(r[col]));
        const isPercentage =
          /%|\bpct\b|\bpercent/i.test(cleanHeader) ||
          displayValues.every((d) => d.includes("%"));
        series.push({
          name: cleanHeader,
          values: parsed as number[],
          displayValues,
          isPercentage,
        });
      } else {
        labelColIndices.push(col);
      }
    }

    if (series.length === 0 || labelColIndices.length === 0) continue;

    // Separate constant dimension columns (move to subtitle) from varying ones (use as bar labels)
    const constantParts: string[] = [];
    const varyingCols: number[] = [];
    for (const colIdx of labelColIndices) {
      const vals = dataRows.map((r) => cleanLabel(r[colIdx]));
      const uniqueVals = new Set(vals.map((v) => v.toLowerCase()));
      if (uniqueVals.size <= 1) {
        if (vals[0]) constantParts.push(vals[0]);
      } else {
        varyingCols.push(colIdx);
      }
    }

    const activeLabelCols =
      varyingCols.length > 0 ? varyingCols : [labelColIndices[0]];
    const labels = dataRows.map((r) =>
      activeLabelCols
        .map((c) => cleanLabel(r[c]))
        .filter(Boolean)
        .join(" · ")
    );

    const subtitle =
      varyingCols.length > 0 && constantParts.length > 0
        ? constantParts.join(" · ")
        : undefined;

    return { subtitle, labels, series };
  }
  return null;
}

interface ComparisonChartProps {
  table: ParsedChartTable;
}

export function ComparisonChart({ table }: ComparisonChartProps) {
  const [seriesIdx, setSeriesIdx] = useState(0);
  const activeSeries = table.series[seriesIdx] || table.series[0];
  const rawMax = Math.max(...activeSeries.values.map((v) => Math.abs(v)), 1);
  const scaleMax =
    activeSeries.isPercentage && rawMax <= 100 ? 100 : rawMax;

  return (
    <div className="mt-3 rounded-xl border border-slate-200/90 bg-slate-50/75 p-3.5">
      <div className="flex items-center justify-between gap-2 flex-wrap mb-3">
        <div className="inline-flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-wider text-slate-600">
          <BarChart3 className="w-3.5 h-3.5 text-brand-600" />
          <span>Visual Comparison</span>
          {table.subtitle && (
            <span className="text-slate-400 font-medium normal-case tracking-normal">
              &middot; {table.subtitle}
            </span>
          )}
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
          const pct = Math.max(2, Math.round((Math.abs(val) / scaleMax) * 100));
          const barColor = BAR_COLORS[idx % BAR_COLORS.length];
          return (
            <div
              key={`${label}-${idx}`}
              className="grid grid-cols-[minmax(90px,190px)_1fr_auto] items-center gap-3 text-xs"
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
      {activeSeries.isPercentage && rawMax <= 100 && (
        <div className="mt-2 flex justify-end text-[10px] font-mono text-slate-400">
          <span>Scale: 0% – 100%</span>
        </div>
      )}
    </div>
  );
}
