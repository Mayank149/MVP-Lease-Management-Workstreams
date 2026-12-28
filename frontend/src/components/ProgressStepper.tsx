import { Loader2 } from "lucide-react";
import type { ProgressEvent } from "../types";
import { getRoleLabel } from "../roleLabels";

interface ProgressStepperProps {
  role: string;
  events: ProgressEvent[];
}

export function ProgressStepper({ role, events }: ProgressStepperProps) {
  const latest = events[events.length - 1];
  return (
    <div className="w-full max-w-4xl rounded-xl bg-white border border-slate-200 shadow-sm px-4 py-3.5">
      <div className="flex items-center justify-between gap-3 mb-2">
        <div className="flex items-center gap-2 text-xs font-semibold text-brand-700">
          <Loader2 className="w-3.5 h-3.5 animate-spin" />
          Querying Snowflake under {getRoleLabel(role)}
        </div>
        {latest && (
          <span className="text-[11px] font-mono text-slate-400">
            {(latest.elapsed_ms / 1000).toFixed(1)}s
          </span>
        )}
      </div>
      {events.length > 0 && (
        <div className="space-y-1">
          {events.slice(-3).map((ev, idx) => (
            <div
              key={`${ev.stage}-${idx}`}
              className={`text-[12px] flex items-center gap-2 ${
                idx === events.slice(-3).length - 1
                  ? "text-slate-700 font-medium"
                  : "text-slate-400"
              }`}
            >
              <span
                className={`w-1.5 h-1.5 rounded-full shrink-0 ${
                  idx === events.slice(-3).length - 1
                    ? "bg-brand-500"
                    : "bg-slate-300"
                }`}
              />
              <span>{ev.message}</span>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
