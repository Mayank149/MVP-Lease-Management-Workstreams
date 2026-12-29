import { useEffect, useMemo, useState } from "react";
import { CheckCircle2, Search, ShieldAlert, X, XCircle } from "lucide-react";
import { fetchWs2ApprovalQueue, submitWs2MappingDecision } from "../api";
import type { Ws2ApprovalItem, Ws2ApprovalQueueResponse } from "../types";

interface Ws2ApprovalsDrawerProps {
  open: boolean;
  activeRole: string;
  initialSelectedKey?: string | null;
  onClose: () => void;
}

export function Ws2ApprovalsDrawer({ open, activeRole, initialSelectedKey, onClose }: Ws2ApprovalsDrawerProps) {
  const [data, setData] = useState<Ws2ApprovalQueueResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [bldgMap, setBldgMap] = useState<Record<string, string>>({});
  const [flrMap, setFlrMap] = useState<Record<string, string>>({});
  const [notesMap, setNotesMap] = useState<Record<string, string>>({});
  const [busyKey, setBusyKey] = useState<string | null>(null);

  const [searchText, setSearchText] = useState("");
  const [statusFilter, setStatusFilter] = useState<string>("ALL");
  const [sourceFilter, setSourceFilter] = useState<string>("ALL");
  const [buildingFilter, setBuildingFilter] = useState<string>("ALL");
  const [methodFilter, setMethodFilter] = useState<string>("ALL");
  const [selectedKey, setSelectedKey] = useState<string | null>(null);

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
      setSelectedKey(null);
      setData(null);
      void loadQueue();
    }
  }, [open, activeRole]);

  const filteredItems = useMemo(() => {
    if (!data?.items) return [];
    const q = searchText.trim().toLowerCase();
    return data.items.filter((it) => {
      if (statusFilter !== "ALL" && it.approval_status !== statusFilter) return false;
      if (sourceFilter !== "ALL" && it.source_system !== sourceFilter) return false;
      if (buildingFilter !== "ALL" && (it.proposed_building_id || "UNMAPPED") !== buildingFilter) return false;
      if (methodFilter !== "ALL" && (it.match_method || "") !== methodFilter) return false;
      if (q) {
        const hay = [
          it.source_system,
          it.source_code,
          it.source_building_name,
          it.source_floor_name,
          it.proposed_building_name,
          it.proposed_floor_name,
          it.match_method,
        ]
          .filter(Boolean)
          .join(" ")
          .toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }, [data, searchText, statusFilter, sourceFilter, buildingFilter, methodFilter]);

  const selectedItem: Ws2ApprovalItem | null = useMemo(() => {
    if (!data?.items || !selectedKey) return null;
    return data.items.find((i) => `${i.source_system}::${i.source_code}` === selectedKey) || null;
  }, [data, selectedKey]);

  if (!open) return null;

  const handleDecision = async (sourceSystem: string, sourceCode: string, decision: "APPROVE" | "REJECT") => {
    const key = `${sourceSystem}::${sourceCode}`;
    const notes = (notesMap[key] || "").trim();
    if (decision === "REJECT" && !notes) {
      setError("A meaningful steward reason/comment is required when rejecting a mapping.");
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

  const items = data?.items || [];
  const autoApprovedCount =
    data?.summary?.auto_approved ?? items.filter((i) => i.approval_status === "AUTO_APPROVED").length;
  const manuallyApprovedCount =
    data?.summary?.manually_approved ?? items.filter((i) => i.approval_status === "APPROVED").length;
  const pendingCount =
    data?.summary?.pending_review ?? items.filter((i) => i.approval_status === "PENDING" || i.approval_status === "PENDING_REVIEW").length;
  const totalCount = data?.summary?.total ?? items.length;
  const otherCount =
    data?.summary?.rejected_or_unresolved ?? Math.max(0, totalCount - autoApprovedCount - manuallyApprovedCount - pendingCount);

  const sourceSystems = Array.from(new Set(items.map((i) => i.source_system))).sort();
  const methods = Array.from(new Set(items.map((i) => i.match_method).filter(Boolean) as string[])).sort();

  return (
    <div className="fixed inset-0 z-50 flex justify-end bg-slate-900/35 backdrop-blur-xs">
      <div className="w-full max-w-5xl bg-white h-full shadow-2xl border-l border-slate-200 flex flex-col">
        <div className="px-5 py-4 border-b border-slate-200 flex items-center justify-between">
          <div>
            <h2 className="text-base font-semibold text-slate-900">Mapping Explorer &amp; Steward Approvals</h2>
            <p className="text-xs text-slate-500 mt-0.5">
              {data?.can_decide
                ? `Steward Mode (${data.role}) · Approve or reject pending mappings`
                : `Read-Only (${data?.role || activeRole}) · Steward role required to decide`}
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

          {/* Summary Cards (mutually exclusive, sum === Total) */}
          <div className="grid grid-cols-2 sm:grid-cols-5 gap-2.5">
            <div className="rounded-lg border border-slate-200 bg-slate-50 p-3">
              <div className="text-[11px] text-slate-500">Total Candidates</div>
              <div className="text-lg font-semibold text-slate-900">{totalCount}</div>
            </div>
            <div className="rounded-lg border border-emerald-200 bg-emerald-50/60 p-3">
              <div className="text-[11px] text-emerald-700">Auto-Approved</div>
              <div className="text-lg font-semibold text-emerald-900">{autoApprovedCount}</div>
            </div>
            <div className="rounded-lg border border-blue-200 bg-blue-50/60 p-3">
              <div className="text-[11px] text-blue-700">Manually Approved</div>
              <div className="text-lg font-semibold text-blue-900">{manuallyApprovedCount}</div>
            </div>
            <div className="rounded-lg border border-amber-200 bg-amber-50/60 p-3">
              <div className="text-[11px] text-amber-700">Awaiting Review</div>
              <div className="text-lg font-semibold text-amber-900">{pendingCount}</div>
            </div>
            <div className="rounded-lg border border-rose-200 bg-rose-50/60 p-3">
              <div className="text-[11px] text-rose-700">Rejected / Other</div>
              <div className="text-lg font-semibold text-rose-900">{otherCount}</div>
            </div>
          </div>

          {/* Filters */}
          <div className="flex flex-wrap items-center gap-2">
            <div className="relative flex-1 min-w-[180px]">
              <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-2.5" />
              <input
                type="text"
                value={searchText}
                onChange={(e) => setSearchText(e.target.value)}
                placeholder="Search source, location, or method..."
                className="w-full pl-8 pr-3 py-1.5 rounded-lg border border-slate-300 text-xs"
              />
            </div>
            <select
              value={statusFilter}
              onChange={(e) => setStatusFilter(e.target.value)}
              className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
            >
              <option value="ALL">All Statuses</option>
              <option value="PENDING">Pending Review</option>
              <option value="AUTO_APPROVED">Auto-Approved</option>
              <option value="APPROVED">Manually Approved</option>
              <option value="REJECTED">Rejected</option>
            </select>
            <select
              value={sourceFilter}
              onChange={(e) => setSourceFilter(e.target.value)}
              className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
            >
              <option value="ALL">All Sources</option>
              {sourceSystems.map((s) => (
                <option key={s} value={s}>{s}</option>
              ))}
            </select>
            <select
              value={buildingFilter}
              onChange={(e) => setBuildingFilter(e.target.value)}
              className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
            >
              <option value="ALL">All Buildings</option>
              {(data?.buildings || []).map((b) => (
                <option key={b.building_id} value={b.building_id}>{b.building_name}</option>
              ))}
            </select>
            <select
              value={methodFilter}
              onChange={(e) => setMethodFilter(e.target.value)}
              className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
            >
              <option value="ALL">All Methods</option>
              {methods.map((m) => (
                <option key={m} value={m}>{m}</option>
              ))}
            </select>
          </div>

          {loading && <div className="text-xs text-slate-500">Loading mapping explorer from Snowflake...</div>}

          {/* Mapping Explorer Table */}
          {!loading && (
            <div className="rounded-xl border border-slate-200 overflow-hidden">
              <div className="max-h-72 overflow-y-auto">
                <table className="w-full text-left text-xs">
                  <thead className="bg-slate-50 border-b border-slate-200 text-[11px] uppercase text-slate-500 sticky top-0">
                    <tr>
                      <th className="px-3 py-2">Source</th>
                      <th className="px-3 py-2">Source Location</th>
                      <th className="px-3 py-2">Canonical Location</th>
                      <th className="px-3 py-2">Method</th>
                      <th className="px-3 py-2">Confidence</th>
                      <th className="px-3 py-2">Status</th>
                      <th className="px-3 py-2">Downstream</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {filteredItems.map((it) => {
                      const key = `${it.source_system}::${it.source_code}`;
                      const isSelected = selectedKey === key;
                      const evScore = it.evaluation?.overall_confidence ?? it.confidence_score;
                      const st = it.approval_status || "PENDING";
                      const badgeCls =
                        st === "AUTO_APPROVED"
                          ? "bg-emerald-50 text-emerald-700 border-emerald-200"
                          : st === "APPROVED"
                          ? "bg-blue-50 text-blue-700 border-blue-200"
                          : st === "REJECTED"
                          ? "bg-rose-50 text-rose-700 border-rose-200"
                          : "bg-amber-50 text-amber-800 border-amber-300";
                      return (
                        <tr
                          key={key}
                          onClick={() => setSelectedKey(key)}
                          className={`cursor-pointer transition-colors ${
                            isSelected ? "bg-brand-50/70" : "hover:bg-slate-50"
                          }`}
                        >
                          <td className="px-3 py-2 font-medium text-slate-800">
                            {it.source_system}
                            <div className="text-[10.5px] font-mono text-slate-500">{it.source_code}</div>
                          </td>
                          <td className="px-3 py-2 text-slate-700">
                            {[it.source_building_name, it.source_floor_name].filter(Boolean).join(" / ") || "—"}
                          </td>
                          <td className="px-3 py-2 text-slate-800 font-medium">
                            {[it.proposed_building_name || it.proposed_building_id, it.proposed_floor_name || it.proposed_floor_id]
                              .filter(Boolean)
                              .join(" / ") || "Unmapped"}
                          </td>
                          <td className="px-3 py-2 text-slate-600">{it.match_method || "—"}</td>
                          <td className="px-3 py-2 font-semibold text-slate-800">
                            {evScore != null ? `${evScore.toFixed(1)}%` : "Incomplete"}
                          </td>
                          <td className="px-3 py-2">
                            <span className={`px-2 py-0.5 rounded-full text-[10.5px] font-medium border ${badgeCls}`}>
                              {st}
                            </span>
                          </td>
                          <td className="px-3 py-2 text-[11px] text-slate-600">
                            {it.downstream_impact?.semantic_views.map((v) => v.replace("SEMANTIC.", "")).join(", ") || "SV_WORKPLACE"}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {/* Steward Approval Controls for Selected Pending Mapping */}
          {selectedItem && (
            <div className="rounded-xl border border-slate-200 bg-slate-50/60 p-4 space-y-2.5">
              <div className="flex items-center justify-between flex-wrap gap-2">
                <div className="text-xs font-semibold text-slate-900">
                  Selected: {selectedItem.source_system} / {selectedItem.source_code} ({selectedItem.approval_status})
                </div>
                {selectedItem.reviewed_by && (
                  <div className="text-[11px] text-brand-700">
                    Reviewed by <strong>{selectedItem.reviewed_by}</strong> ({selectedItem.reviewed_at || ""}): {selectedItem.notes || ""}
                  </div>
                )}
              </div>

              {data?.can_decide && selectedItem.approval_status === "PENDING" && (() => {
                const key = `${selectedItem.source_system}::${selectedItem.source_code}`;
                const bldgId = bldgMap[key] ?? (selectedItem.proposed_building_id || "");
                const flrId = flrMap[key] ?? (selectedItem.proposed_floor_id || "");
                const floorOptions = (data?.floors || []).filter((f) => !bldgId || f.building_id === bldgId);
                return (
                  <div className="pt-2 border-t border-slate-200 space-y-2">
                    <div className="grid grid-cols-2 gap-2">
                      <select
                        value={bldgMap[key] || ""}
                        onChange={(e) => setBldgMap((m) => ({ ...m, [key]: e.target.value }))}
                        className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
                      >
                        <option value="">Keep proposed ({selectedItem.proposed_building_id || "none"})</option>
                        {data.buildings.map((b) => (
                          <option key={b.building_id} value={b.building_id}>
                            {b.building_id} — {b.building_name}
                          </option>
                        ))}
                      </select>
                      <select
                        value={flrMap[key] || ""}
                        onChange={(e) => setFlrMap((m) => ({ ...m, [key]: e.target.value }))}
                        className="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
                      >
                        <option value="">Keep proposed ({flrId || "none"})</option>
                        {floorOptions.map((f) => (
                          <option key={f.floor_id} value={f.floor_id}>
                            {f.floor_id} — {f.floor_name}
                          </option>
                        ))}
                      </select>
                    </div>
                    <input
                      type="text"
                      value={notesMap[key] || ""}
                      onChange={(e) => setNotesMap((m) => ({ ...m, [key]: e.target.value }))}
                      placeholder="Required steward reason/comment..."
                      className="w-full rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs bg-white"
                    />
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        disabled={busyKey === key}
                        onClick={() => handleDecision(selectedItem.source_system, selectedItem.source_code, "APPROVE")}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-medium bg-emerald-50 text-emerald-700 border border-emerald-200 hover:bg-emerald-100 disabled:opacity-50"
                      >
                        <CheckCircle2 className="w-3.5 h-3.5" />
                        Approve / Correct
                      </button>
                      <button
                        type="button"
                        disabled={busyKey === key}
                        onClick={() => handleDecision(selectedItem.source_system, selectedItem.source_code, "REJECT")}
                        className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-medium bg-rose-50 text-rose-700 border border-rose-200 hover:bg-rose-100 disabled:opacity-50"
                      >
                        <XCircle className="w-3.5 h-3.5" />
                        Reject
                      </button>
                    </div>
                  </div>
                );
              })()}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
