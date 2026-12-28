import { Database, Layers } from "lucide-react";
import type { HealthResponse } from "../types";
import { getRoleLabel } from "../roleLabels";

interface TopBarProps {
  threadId: string | null;
  activeRole: string;
  health: HealthResponse | null;
  healthError: boolean;
  onOpenWs2Approvals: () => void;
}

export function TopBar({ threadId, activeRole, health, healthError, onOpenWs2Approvals }: TopBarProps) {
  return (
    <header className="relative z-10 h-14 shrink-0 bg-white/85 backdrop-blur-md border-b border-slate-200/90 px-5 flex items-center justify-between gap-4">
      <div className="flex items-center gap-3 min-w-0">
        <h1 className="text-[15px] font-semibold text-slate-900 truncate">
          Lease Management Assistant
        </h1>
        <span className="hidden md:inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full bg-brand-50 border border-brand-100 text-brand-700 text-[11px] font-medium shrink-0">
          <Layers className="w-3 h-3" />
          SV_UTILISATION &middot; SV_LEASING &middot; SV_WORKPLACE
        </span>
        {threadId && (
          <span
            title={`Chat Thread: ${threadId}`}
            className="hidden lg:inline-flex items-center px-2 py-0.5 rounded bg-slate-100 border border-slate-200 text-slate-600 font-mono text-[11px] shrink-0"
          >
            Thread: {threadId.slice(0, 8)}...
          </span>
        )}
      </div>

      <div className="flex items-center gap-2.5 shrink-0">
        <button
          type="button"
          onClick={onOpenWs2Approvals}
          className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md bg-brand-50 border border-brand-200 text-brand-700 hover:bg-brand-100 text-[11.5px] font-medium transition-colors"
        >
          WS2 Approvals
        </button>
        <span className="hidden sm:inline-flex items-center gap-1.5 px-2.5 py-1 rounded-md bg-slate-100 border border-slate-200 text-slate-700 text-[11.5px] font-medium">
          <Database className="w-3.5 h-3.5 text-brand-600" />
          {getRoleLabel(activeRole)}
        </span>
        <div
          className="flex items-center gap-1.5 px-2.5 py-1 rounded-full border border-slate-200 bg-white text-[11px] font-medium text-slate-600"
          title={
            health
              ? `Gemini: ${health.gemini_configured ? "ready" : "off"} | Groq: ${health.groq_configured ? "ready" : "off"}`
              : "Checking service health"
          }
        >
          <span
            className={`w-2 h-2 rounded-full ${
              healthError
                ? "bg-rose-500"
                : health?.snowflake_configured
                ? "bg-emerald-500"
                : "bg-amber-400"
            }`}
          />
          {healthError ? "Offline" : health?.snowflake_configured ? "Connected" : "Checking"}
        </div>
      </div>
    </header>
  );
}
