import { useEffect, useRef, useState } from "react";
import { Check, ChevronDown, Shield, UserCheck, Users } from "lucide-react";
import type { RoleInfo } from "../types";

interface RoleSelectorProps {
  roles: RoleInfo[];
  activeRole: string;
  onChange: (role: string) => void;
}

const ROLE_META: Record<
  string,
  { title: string; scope: string; badge: string; tier: "admin" | "ws" | "persona" }
> = {
  ROLE_WS1_PLATFORM_ADMIN: {
    title: "WS1 · Guna",
    scope: "Platform Admin · Full Audit",
    badge: "ADMIN",
    tier: "admin",
  },
  ROLE_WS5_GOVERNANCE: {
    title: "WS5 · Mayank",
    scope: "Governance · Policies & Eval",
    badge: "GOV",
    tier: "admin",
  },
  ROLE_WS4_AGENTS: {
    title: "WS4 · Surya",
    scope: "Agents & Search",
    badge: "WS4",
    tier: "ws",
  },
  ROLE_WS3_DATA: {
    title: "WS3 · Pawani",
    scope: "Data & Freshness",
    badge: "WS3",
    tier: "ws",
  },
  ROLE_WS2_SEMANTICS: {
    title: "WS2 · Ishita",
    scope: "Semantics & Reference",
    badge: "WS2",
    tier: "ws",
  },
  ROLE_PERSONA_LEADERSHIP_APAC: {
    title: "Leadership APAC",
    scope: "Regional APAC access scope",
    badge: "APAC",
    tier: "persona",
  },
  ROLE_PERSONA_LEGAL: {
    title: "Legal Counsel",
    scope: "Assigned leases only",
    badge: "LEGAL",
    tier: "persona",
  },
  ROLE_PERSONA_FINANCE: {
    title: "Finance Analyst",
    scope: "Rent & utilisation scope",
    badge: "FIN",
    tier: "persona",
  },
};

function getRoleMeta(r?: RoleInfo, fallbackRole?: string) {
  const key = r?.role || fallbackRole || "";
  if (ROLE_META[key]) return ROLE_META[key];
  return {
    title: r?.label || key || "Select Role",
    scope: key,
    badge: r?.group === "Personas" ? "USER" : "ROLE",
    tier: (r?.audit_access
      ? "admin"
      : r?.group === "Personas"
      ? "persona"
      : "ws") as "admin" | "ws" | "persona",
  };
}

function TierIcon({ tier }: { tier: "admin" | "ws" | "persona" }) {
  if (tier === "admin") {
    return (
      <span className="w-7 h-7 rounded-lg bg-emerald-500/15 border border-emerald-400/35 text-emerald-300 flex items-center justify-center shrink-0">
        <Shield className="w-3.5 h-3.5" />
      </span>
    );
  }
  if (tier === "persona") {
    return (
      <span className="w-7 h-7 rounded-lg bg-amber-500/15 border border-amber-400/35 text-amber-300 flex items-center justify-center shrink-0">
        <UserCheck className="w-3.5 h-3.5" />
      </span>
    );
  }
  return (
    <span className="w-7 h-7 rounded-lg bg-sky-500/15 border border-sky-400/35 text-sky-300 flex items-center justify-center shrink-0">
      <Users className="w-3.5 h-3.5" />
    </span>
  );
}

export function RoleSelector({ roles, activeRole, onChange }: RoleSelectorProps) {
  const [open, setOpen] = useState(false);
  const rootRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const onOutside = (e: MouseEvent) => {
      if (rootRef.current && !rootRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const onEsc = (e: KeyboardEvent) => {
      if (e.key === "Escape") setOpen(false);
    };
    if (open) {
      document.addEventListener("mousedown", onOutside);
      document.addEventListener("keydown", onEsc);
    }
    return () => {
      document.removeEventListener("mousedown", onOutside);
      document.removeEventListener("keydown", onEsc);
    };
  }, [open]);

  const activeObj = roles.find((r) => r.role === activeRole);
  const activeMeta = getRoleMeta(activeObj, activeRole);
  const workstreams = roles.filter((r) => r.group === "Workstreams");
  const personas = roles.filter((r) => r.group === "Personas");

  const renderGroup = (title: string, items: RoleInfo[]) => {
    if (!items.length) return null;
    return (
      <div className="py-1">
        <div className="px-2.5 py-1 text-[9.5px] font-semibold uppercase tracking-[0.14em] text-slate-400">
          {title}
        </div>
        {items.map((r) => {
          const meta = getRoleMeta(r);
          const isSelected = r.role === activeRole;
          return (
            <button
              key={r.role}
              type="button"
              onClick={() => {
                onChange(r.role);
                setOpen(false);
              }}
              className={`w-full text-left px-2 py-2 rounded-lg flex items-center gap-2.5 transition-colors ${
                isSelected
                  ? "bg-slate-800/90 text-white"
                  : "text-slate-200 hover:bg-slate-800/60"
              }`}
            >
              <TierIcon tier={meta.tier} />
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-1.5">
                  <span className="text-[12px] font-semibold truncate">
                    {meta.title}
                  </span>
                  {r.configured_user && (
                    <span className="text-[9.5px] font-mono text-slate-400 truncate">
                      {r.configured_user}
                    </span>
                  )}
                </div>
                <div className="text-[10.5px] text-slate-400 truncate">
                  {meta.scope}
                </div>
              </div>
              {isSelected ? (
                <Check className="w-3.5 h-3.5 text-sky-400 shrink-0" />
              ) : (
                <span
                  title={
                    r.dedicated_configured
                      ? "Dedicated credentials configured"
                      : "Uses default Snowflake credentials"
                  }
                  className={`w-1.5 h-1.5 rounded-full shrink-0 ${
                    r.dedicated_configured ? "bg-emerald-400/80" : "bg-slate-600"
                  }`}
                />
              )}
            </button>
          );
        })}
      </div>
    );
  };

  return (
    <div ref={rootRef} className="relative">
      <button
        id="sidebar-role-select"
        type="button"
        aria-haspopup="listbox"
        aria-expanded={open}
        onClick={() => setOpen((v) => !v)}
        className={`w-full rounded-xl bg-slate-900/85 border px-2.5 py-2 flex items-center gap-2.5 text-left transition-all ${
          open
            ? "border-sky-400/70 ring-2 ring-sky-400/20 shadow-lg"
            : "border-slate-600/70 hover:border-sky-400/50"
        }`}
      >
        <TierIcon tier={activeMeta.tier} />
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-1.5">
            <span className="text-[12.5px] font-semibold text-white truncate">
              {activeMeta.title}
            </span>
          </div>
          <div className="text-[10px] font-mono text-slate-400 truncate">
            {activeObj?.configured_user
              ? `${activeObj.configured_user} · ${activeMeta.badge}`
              : activeMeta.scope}
          </div>
        </div>
        <ChevronDown
          className={`w-4 h-4 text-slate-400 shrink-0 transition-transform ${
            open ? "rotate-180 text-sky-400" : ""
          }`}
        />
      </button>

      {open && (
        <div
          role="listbox"
          className="absolute left-0 right-0 mt-1.5 z-50 rounded-xl bg-[#0D172A]/95 backdrop-blur-xl border border-slate-600/80 shadow-2xl p-1.5 max-h-[340px] overflow-y-auto sidebar-scroll divide-y divide-slate-800/80"
        >
          {renderGroup("Workstreams", workstreams)}
          {renderGroup("Demo Personas", personas)}
        </div>
      )}
    </div>
  );
}
