import { useEffect, useState } from "react";
import { CheckCircle2, ShieldAlert, X, XCircle } from "lucide-react";
import { fetchWs2ApprovalQueue, submitWs2MappingDecision } from "../api";
import type { Ws2ApprovalQueueResponse } from "../types";
import { getRoleLabel } from "../roleLabels";

interface Ws2ApprovalsDrawerProps {
  open: boolean;
  activeRole: string;
  onClose: () => void;
}

export function Ws2ApprovalsDrawer({ open, activeRole, onClose }: Ws2ApprovalsDrawerProps) {
  const [data, setData] = useState<Ws2ApprovalQueueResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [bldgMap, setBldgMap] = useState<Record<string, string>>({});
  const [flrMap, setFlrMap] = useState<Record<string, string>>({});
  const [notesMap, setNotesMap] = useState<Record<string, string>>({});
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [tab, setTab] = useState<"pending" | "all">("pending");

  const loadQueue = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await fetchWs2ApprovalQueue(activeRole);
      setData(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (open) {
      void loadQueue();
    }
  }, [open, activeRole]);

  if (!open) return null;

  const handleDecision = async (sourceSystem: string, sourceCode: string, decision: "APPROVE" | "REJECT") => {
    const key = `${sourceSystem}::${sourceCode}`;
    const notes = (notesMap[key] || "").trim();
    if (!notes) {
      setError("A steward reason/comment is required before submitting.");
      return;
    }
    setBusyKey(key);
    setError(null);
    try {
      await submitWs2MappingDecision(sourceSystem, sourceCode, {
        decision,
        building_id: bldgMap[key] || null,
        floor_id: flrMap[key] || null,
        notes,
        role: activeRole,
      });
      await loadQueue();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setBusyKey(null);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex justify-end bg-slate-900/35 backdrop-blur-[1px]">
      <aside className="w-full max-w-xl bg-white h-full shadow-2xl border-l border-slate-200 flex flex-col">
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between">
          <div>
            <h2 className="text-sm font-semibold text-slate-900">WS2 Mapping &amp; Approval Workflow</h2>
            <p className="text-xs text-slate-500 mt-0.5">
              {data?.can_decide
                ? `Steward Mode (${getRoleLabel(data.role)}) · Approve, Correct, or Reject`
                : `Read-Only (${getRoleLabel(activeRole)}) · Admin role required to decide`}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-lg text-slate-500 hover:text-slate-800 hover:bg-slate-100"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto p-5 space-y-4">
          {error && (
            <div className="rounded-lg border border-rose-200 bg-rose-50 px-3 py-2 text-xs text-rose-700 flex items-center gap-2">
              <ShieldAlert className="w-4 h-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}

          {loading && <div className="text-xs text-slate-500">Loading WS2 approval queue from Snowflake...</div>}

          {!loading && data && (
            <div className="flex items-center gap-2 border-b border-slate-200 pb-2.5">
              <button
                type="button"
                onClick={() => setTab("pending")}
                className={`px-3 py-1 rounded-full text-xs font-medium transition-colors ${
                  tab === "pending"
                    ? "bg-amber-100 text-amber-900 border border-amber-300"
                    : "text-slate-600 hover:bg-slate-100"
                }`}
              >
                Needs Review ({data.items.filter((i) => i.approval_status === "PENDING").length})
              </button>
              <button
                type="button"
                onClick={() => setTab("all")}
                className={`px-3 py-1 rounded-full text-xs font-medium transition-colors ${
                  tab === "all"
                    ? "bg-slate-900 text-white"
                    : "text-slate-600 hover:bg-slate-100"
                }`}
              >
                All Mappings ({data.items.length})
              </button>
            </div>
          )}

          {!loading && data && (tab === "pending" ? data.items.filter((i) => i.approval_status === "PENDING") : data.items).length === 0 && (
            <div className="text-xs text-slate-500 py-4 text-center">
              {tab === "pending" ? "All mappings are resolved — nothing pending steward review." : "No staged candidates found."}
            </div>
          )}

          {!loading &&
            (tab === "pending" ? data?.items.filter((i) => i.approval_status === "PENDING") : data?.items)?.map((it) => {
              const key = `${it.source_system}::${it.source_code}`;
              const st = it.approval_status || "PENDING";
              const badgeCls =
                st === "AUTO_APPROVED" || st === "APPROVED"
                  ? "bg-emerald-50 text-emerald-700 border-emerald-200"
                  : st === "REJECTED"
                  ? "bg-rose-50 text-rose-700 border-rose-200"
                  : "bg-amber-50 text-amber-700 border-amber-200";
              return (
                <div key={key} className="rounded-lg border border-slate-200 p-3.5 space-y-2 bg-white">
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-xs font-semibold text-slate-900 font-mono">
                      {it.source_system} / {it.source_code}
                    </span>
                    <span className={`px-2 py-0.5 rounded-full text-[11px] font-medium border ${badgeCls}`}>
                      {st}
                    </span>
                  </div>
                  <div className="text-xs text-slate-700">
                    Target:{" "}
                    <code className="px-1 py-0.5 rounded bg-slate-100 text-slate-800">
                      {it.proposed_building_id || "?"} / {it.proposed_floor_id || "?"}
                    </code>{" "}
                    · Score:{" "}
                    <strong>{it.confidence_score != null ? `${it.confidence_score.toFixed(2)} / 100` : "N/A"}</strong> ·{" "}
                    {it.match_method}
                  </div>
                  {it.checkpoint_summary && (
                    <div className="text-[11px] text-slate-500">{it.checkpoint_summary}</div>
                  )}
                  {it.hard_gate_reason && (
                    <div className="text-[11px] text-rose-600">Hard gate: {it.hard_gate_reason}</div>
                  )}
                  {it.reviewed_by && (
                    <div className="text-[11px] text-brand-700">
                      Reviewed by {it.reviewed_by} ({it.reviewed_at || ""}): {it.notes || ""}
                    </div>
                  )}

                  {data?.can_decide && st === "PENDING" && (
                    <div className="pt-2 border-t border-slate-100 space-y-2">
                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                        <select
                          value={bldgMap[key] || ""}
                          onChange={(e) => setBldgMap((p) => ({ ...p, [key]: e.target.value }))}
                          className="text-xs border border-slate-200 rounded-md px-2 py-1.5 bg-white text-slate-700"
                        >
                          <option value="">Keep proposed ({it.proposed_building_id || "none"})</option>
                          {data.buildings.map((b) => (
                            <option key={b.building_id} value={b.building_id}>
                              {b.building_id} ({b.building_name})
                            </option>
                          ))}
                        </select>
                        <select
                          value={flrMap[key] || ""}
                          onChange={(e) => setFlrMap((p) => ({ ...p, [key]: e.target.value }))}
                          className="text-xs border border-slate-200 rounded-md px-2 py-1.5 bg-white text-slate-700"
                        >
                          <option value="">Keep proposed ({it.proposed_floor_id || "none"})</option>
                          {data.floors.map((f) => (
                            <option key={f.floor_id} value={f.floor_id}>
                              {f.floor_id} ({f.building_id} · {f.floor_name})
                            </option>
                          ))}
                        </select>
                      </div>
                      <input
                        type="text"
                        value={notesMap[key] || ""}
                        onChange={(e) => setNotesMap((p) => ({ ...p, [key]: e.target.value }))}
                        placeholder="Required steward reason/comment..."
                        className="w-full text-xs border border-slate-200 rounded-md px-2.5 py-1.5 text-slate-800"
                      />
                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          disabled={busyKey === key}
                          onClick={() => void handleDecision(it.source_system, it.source_code, "APPROVE")}
                          className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-medium bg-emerald-50 text-emerald-700 border border-emerald-200 hover:bg-emerald-100 disabled:opacity-50"
                        >
                          <CheckCircle2 className="w-3.5 h-3.5" />
                          Approve / Correct
                        </button>
                        <button
                          type="button"
                          disabled={busyKey === key}
                          onClick={() => void handleDecision(it.source_system, it.source_code, "REJECT")}
                          className="inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-xs font-medium bg-rose-50 text-rose-700 border border-rose-200 hover:bg-rose-100 disabled:opacity-50"
                        >
                          <XCircle className="w-3.5 h-3.5" />
                          Reject
                        </button>
                      </div>
                    </div>
                  )}
                </div>
              );
            })}
        </div>
      </aside>
    </div>
  );
}
