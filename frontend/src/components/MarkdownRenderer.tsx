import { useMemo } from "react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { ComparisonChart, extractChartFromMarkdown } from "./ComparisonChart";

interface MarkdownRendererProps {
  content: string;
}

export function MarkdownRenderer({ content }: MarkdownRendererProps) {
  const chartData = useMemo(() => extractChartFromMarkdown(content), [content]);

  return (
    <div className="prose-exec">
      <ReactMarkdown remarkPlugins={[remarkGfm]}>{content}</ReactMarkdown>
      {chartData && <ComparisonChart table={chartData} />}
    </div>
  );
}
