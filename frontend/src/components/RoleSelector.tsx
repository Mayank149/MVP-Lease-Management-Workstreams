import { useEffect, useRef, useState } from "react";
import {
  Briefcase,
  Check,
  ChevronDown,
  DollarSign,
  Scale,
  Shield,
} from "lucide-react";
import type { RoleInfo } from "../types";

interface RoleSelectorProps {
  roles: RoleInfo[];
  activeRole: string;
  onChange: (role: string) => void;
}

type RoleTier = "admin" | "leadership" | "legal" | "finance";

const ROLE_META: Record<
  string,
  { title: string; scope: string; badge: string; tier: RoleTier }
> = {
  ROLE_WS1_PLATFORM_ADMIN: {
    title: "Admin",
    scope: "Full data access · Audit logs, evaluation & approvals",
    badge: "ADMIN",
    tier: "admin",
  },
  ROLE_PERSONA_LEADERSHIP_APAC: {
    title: "Leadership",
    scope: "Full portfolio, occupancy, rent & lease data",
    badge: "FULL",
    tier: "leadership",
  },
  ROLE_PERSONA_LEGAL: {
    title: "Legal",
    scope: "Assigned leases, clauses & landlord terms (rent masked)",
    badge: "LEGAL",
    tier: "legal",
  },
  ROLE_PERSONA_FINANCE: {
    title: "Finance",
    scope: "Rent, financial history & occupancy (clauses restricted)",
    badge: "FIN",
    tier: "finance",
  },
};

function getRoleMeta(r?: RoleInfo, fallbackRole?: string) {
  const key = r?.role || fallbackRole || "";
  if (ROLE_META[key]) {
    return {
      ...ROLE_META[key],
      scope: r?.description || ROLE_META[key].scope,
    };
  }
  return {
    title: r?.label || key || "Select Role",
    scope: r?.description || key,
    badge: r?.audit_access ? "ADMIN" : "ROLE",
    tier: (r?.audit_access ? "admin" : "leadership") as RoleTier,
  };
}

function TierIcon({ tier }: { tier: RoleTier }) {
  if (tier === "admin") {
    return (
      <span className="w-7 h-7 rounded-lg bg-emerald-500/15 border border-emerald-400/35 text-emerald-300 flex items-center justify-center shrink-0">
        <Shield className="w-3.5 h-3.5" />
      </span>
    );
  }
  if (tier === "leadership") {
    return (
      <span className="w-7 h-7 rounded-lg bg-sky-500/15 border border-sky-400/35 text-sky-300 flex items-center justify-center shrink-0">
        <Briefcase className="w-3.5 h-3.5" />
      </span>
    );
  }
  if (tier === "legal") {
    return (
      <span className="w-7 h-7 rounded-lg bg-violet-500/15 border border-violet-400/35 text-violet-300 flex items-center justify-center shrink-0">
        <Scale className="w-3.5 h-3.5" />
      </span>
    );
  }
  return (
    <span className="w-7 h-7 rounded-lg bg-amber-500/15 border border-amber-400/35 text-amber-300 flex items-center justify-center shrink-0">
      <DollarSign className="w-3.5 h-3.5" />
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
            {activeMeta.badge} · {activeObj?.audit_access ? "Audit & Data" : "Read Only"}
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
          className="absolute left-0 right-0 mt-1.5 z-50 rounded-xl bg-[#0D172A]/95 backdrop-blur-xl border border-slate-600/80 shadow-2xl p-1.5 max-h-[340px] overflow-y-auto sidebar-scroll"
        >
          <div className="py-1">
            <div className="px-2.5 py-1 text-[9.5px] font-semibold uppercase tracking-[0.14em] text-slate-400">
              Access Roles
            </div>
            {roles.map((r) => {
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
                      <span className="text-[9px] font-mono px-1.5 py-0.5 rounded bg-slate-800 border border-slate-700 text-slate-300 shrink-0">
                        {meta.badge}
                      </span>
                    </div>
                    <div className="text-[10.5px] text-slate-400 leading-snug mt-0.5">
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
        </div>
      )}
    </div>
  );
}
