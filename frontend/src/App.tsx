import { useCallback, useEffect, useRef, useState } from "react";
import { Building2, Database, ShieldCheck, Sparkles } from "lucide-react";
import {
  askStream,
  fetchDataValidation,
  fetchFeedbacks,
  fetchHealth,
  fetchLineage,
  fetchMetrics,
  fetchTraces,
  runDataValidationSuite,
  runEvalBenchmark,
  submitFeedback,
} from "./api";
import { AuditDrawer } from "./components/AuditDrawer";
import { ArchitecturalBackdrop } from "./components/ArchitecturalBackdrop";
import { ChatMessage } from "./components/ChatMessage";
import { Composer } from "./components/Composer";
import { DataValidationModal } from "./components/DataValidationModal";
import { DetailModal } from "./components/DetailModal";
import { FeedbackDrawer } from "./components/FeedbackDrawer";
import { Ws2ApprovalsDrawer } from "./components/Ws2ApprovalsDrawer";
import { LineageModal } from "./components/LineageModal";
import { MetricsModal } from "./components/MetricsModal";
import { ProgressStepper } from "./components/ProgressStepper";
import { DEMO_PROMPTS, Sidebar } from "./components/Sidebar";
import { TopBar } from "./components/TopBar";
import { getRoleLabel } from "./roleLabels";
import type {
  AuditRecord,
  DataValidationResponse,
  ChatMessageItem,
  HealthResponse,
  LineageResponse,
  MetricsResponse,
  ProgressEvent,
  SqlExecutionRecord,
} from "./types";

const DEFAULT_AUDIT_ROLES = new Set(["ROLE_WS1_PLATFORM_ADMIN"]);

export default function App() {
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [healthError, setHealthError] = useState(false);
  const [activeRole, setActiveRole] = useState("ROLE_WS1_PLATFORM_ADMIN");
  const [threadId, setThreadId] = useState<string | null>(null);
  const [messages, setMessages] = useState<ChatMessageItem[]>([]);
  const [isSending, setIsSending] = useState(false);
  const [progressEvents, setProgressEvents] = useState<ProgressEvent[]>([]);

  // Governance drawers & modals (Admin only)
  const [auditOpen, setAuditOpen] = useState(false);
  const [feedbackOpen, setFeedbackOpen] = useState(false);
  const [ws2ApprovalsOpen, setWs2ApprovalsOpen] = useState(false);
  const [traces, setTraces] = useState<AuditRecord[]>([]);
  const [feedbacks, setFeedbacks] = useState<AuditRecord[]>([]);
  const [loadingTraces, setLoadingTraces] = useState(false);
  const [loadingFeedbacks, setLoadingFeedbacks] = useState(false);
  const [selectedRecord, setSelectedRecord] = useState<AuditRecord | null>(null);

  // Metrics scorecard modal
  const [metricsOpen, setMetricsOpen] = useState(false);
  const [metricsData, setMetricsData] = useState<MetricsResponse | null>(null);
  const [metricsLoading, setMetricsLoading] = useState(false);
  const [metricsRunning, setMetricsRunning] = useState(false);
  const [metricsError, setMetricsError] = useState<string | null>(null);

  // Data validation modal
  const [validationOpen, setValidationOpen] = useState(false);
  const [validationData, setValidationData] = useState<DataValidationResponse | null>(null);
  const [validationLoading, setValidationLoading] = useState(false);
  const [validationRunning, setValidationRunning] = useState(false);
  const [validationError, setValidationError] = useState<string | null>(null);

  // SQL Lineage modal
  const [lineageOpen, setLineageOpen] = useState(false);
  const [lineageSqlRecs, setLineageSqlRecs] = useState<SqlExecutionRecord[]>([]);
  const [lineageActiveIndex, setLineageActiveIndex] = useState(0);
  const [lineageRole, setLineageRole] = useState<string>("ROLE_WS1_PLATFORM_ADMIN");
  const [lineageData, setLineageData] = useState<LineageResponse | null>(null);
  const [lineageLoading, setLineageLoading] = useState(false);
  const [lineageError, setLineageError] = useState<string | null>(null);

  const endRef = useRef<HTMLDivElement | null>(null);
  const abortControllerRef = useRef<AbortController | null>(null);

  const auditAllowedSet = health?.audit_allowed_roles
    ? new Set(health.audit_allowed_roles)
    : DEFAULT_AUDIT_ROLES;
  const canViewGovernance = auditAllowedSet.has(activeRole);

  useEffect(() => {
    fetchHealth()
      .then((h) => {
        setHealth(h);
        const validRoles = new Set((h.roles || []).map((r) => r.role));
        if (h.default_role && validRoles.has(h.default_role)) {
          setActiveRole(h.default_role);
        } else if (h.roles && h.roles.length > 0) {
          setActiveRole(h.roles[0].role);
        }
      })
      .catch(() => setHealthError(true));
  }, []);

  const refreshGovernance = useCallback(async (role: string) => {
    if (!auditAllowedSet.has(role)) return;
    setLoadingTraces(true);
    setLoadingFeedbacks(true);
    try {
      const [tr, fb] = await Promise.allSettled([
        fetchTraces(role),
        fetchFeedbacks(role),
      ]);
      if (tr.status === "fulfilled") setTraces(tr.value);
      if (fb.status === "fulfilled") setFeedbacks(fb.value);
    } finally {
      setLoadingTraces(false);
      setLoadingFeedbacks(false);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [health?.audit_allowed_roles]);

  useEffect(() => {
    if (!canViewGovernance) {
      setAuditOpen(false);
      setFeedbackOpen(false);
      setMetricsOpen(false);
      setValidationOpen(false);
      setTraces([]);
      setFeedbacks([]);
    } else {
      refreshGovernance(activeRole);
    }
  }, [activeRole, canViewGovernance, refreshGovernance]);

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, progressEvents, isSending]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setSelectedRecord(null);
        setMetricsOpen(false);
        setLineageOpen(false);
        setAuditOpen(false);
        setFeedbackOpen(false);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const handleSend = async (question: string) => {
    const trimmed = question.trim();
    if (!trimmed || isSending) return;

    const userMsg: ChatMessageItem = {
      id: `u-${Date.now()}`,
      sender: "user",
      text: trimmed,
      role: activeRole,
      timestamp: new Date().toISOString(),
    };
    setMessages((prev) => [...prev, userMsg]);
    setIsSending(true);
    setProgressEvents([
      {
        type: "progress",
        stage: "start",
        message: "Preparing governed Snowflake request...",
        elapsed_ms: 0,
      },
    ]);

    const controller = new AbortController();
    abortControllerRef.current = controller;

    try {
      const data = await askStream(
        { question: trimmed, thread_id: threadId, role: activeRole },
        (ev) => setProgressEvents((prev) => [...prev, ev]),
        controller.signal
      );
      if (data.thread_id) setThreadId(data.thread_id);
      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}`,
          sender: "assistant",
          text: data.answer || "(empty response)",
          role: data.role || activeRole,
          timestamp: new Date().toISOString(),
          meta: data,
          sourceQuestion: trimmed,
          attempt: data.retry_attempt ?? 1,
        },
      ]);
      if (canViewGovernance) refreshGovernance(activeRole);
    } catch (err) {
      const isAborted =
        (err instanceof DOMException && err.name === "AbortError") ||
        controller.signal.aborted;
      const detail = err instanceof Error ? err.message : String(err);
      setMessages((prev) => [
        ...prev,
        {
          id: `e-${Date.now()}`,
          sender: "assistant",
          text: isAborted
            ? "**Stopped:** Query cancelled by user."
            : `**Error:** ${detail}`,
          role: activeRole,
          timestamp: new Date().toISOString(),
          meta: {
            answer_status: isAborted ? "CANCELLED" : "ERROR",
            answer: isAborted ? "Query cancelled by user." : detail,
          },
        },
      ]);
    } finally {
      abortControllerRef.current = null;
      setIsSending(false);
      setProgressEvents([]);
    }
  };

  const handleStop = () => {
    abortControllerRef.current?.abort();
  };

  const handleFeedback = async (msg: ChatMessageItem, isPositive: boolean) => {
    if (!msg.meta?.trace_id) return;
    setMessages((prev) =>
      prev.map((m) =>
        m.id === msg.id
          ? { ...m, feedbackGiven: isPositive ? "up" : "down" }
          : m
      )
    );
    try {
      await submitFeedback({
        trace_id: msg.meta.trace_id,
        thread_id: msg.meta.thread_id,
        is_positive: isPositive,
        category: isPositive ? "ACCURACY" : "ISSUE",
        comment: isPositive ? "UI helpful" : "UI issue reported",
        role: activeRole,
      });
      if (canViewGovernance) refreshGovernance(activeRole);
    } catch {
      setMessages((prev) =>
        prev.map((m) => (m.id === msg.id ? { ...m, feedbackGiven: null } : m))
      );
    }
  };

  const handleHitlVerify = async (msg: ChatMessageItem) => {
    setMessages((prev) =>
      prev.map((m) =>
        m.id === msg.id
          ? { ...m, hitlState: "verified", feedbackGiven: "up" }
          : m
      )
    );
    if (!msg.meta?.trace_id) return;
    try {
      await submitFeedback({
        trace_id: msg.meta.trace_id,
        thread_id: msg.meta.thread_id,
        is_positive: true,
        category: "HITL_VERIFIED",
        comment: `Verified by user on attempt ${msg.attempt ?? 1}/3`,
        role: activeRole,
      });
      if (canViewGovernance) refreshGovernance(activeRole);
    } catch {
      // Keep UI state responsive even if optional feedback sync fails
    }
  };

  const handleHitlFlag = async (msg: ChatMessageItem) => {
    const attemptNum = msg.attempt ?? 1;
    setMessages((prev) =>
      prev.map((m) =>
        m.id === msg.id
          ? { ...m, hitlState: "flagged", feedbackGiven: "down" }
          : m
      )
    );
    if (!msg.meta?.trace_id) return;
    try {
      await submitFeedback({
        trace_id: msg.meta.trace_id,
        thread_id: msg.meta.thread_id,
        is_positive: false,
        category: "HITL_FLAGGED",
        comment: `Flagged for review via HITL on attempt ${attemptNum}/3`,
        role: activeRole,
      });
      if (canViewGovernance) refreshGovernance(activeRole);
    } catch {
      // Keep UI state responsive even if optional feedback sync fails
    }
  };

  const handleHitlRetry = async (msg: ChatMessageItem) => {
    if (isSending) return;
    const origQuestion = msg.sourceQuestion?.trim();
    if (!origQuestion) return;
    const nextAttempt = Math.min(3, (msg.attempt ?? 1) + 1);

    setIsSending(true);
    setProgressEvents([
      {
        type: "progress",
        stage: "hitl_retry",
        message: `Reprocessing with an alternative approach (attempt ${nextAttempt}/3)...`,
        elapsed_ms: 0,
      },
    ]);

    const controller = new AbortController();
    abortControllerRef.current = controller;

    try {
      const data = await askStream(
        {
          question: origQuestion,
          thread_id: threadId,
          role: msg.role || activeRole,
          retry_attempt: nextAttempt,
          previous_answer: msg.text,
        },
        (ev) => setProgressEvents((prev) => [...prev, ev]),
        controller.signal
      );
      if (data.thread_id) setThreadId(data.thread_id);
      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}`,
          sender: "assistant",
          text: data.answer || "(empty response)",
          role: data.role || msg.role || activeRole,
          timestamp: new Date().toISOString(),
          meta: data,
          sourceQuestion: origQuestion,
          attempt: nextAttempt,
        },
      ]);
      if (canViewGovernance) refreshGovernance(activeRole);
    } catch (err) {
      const isAborted =
        (err instanceof DOMException && err.name === "AbortError") ||
        controller.signal.aborted;
      const detail = err instanceof Error ? err.message : String(err);
      setMessages((prev) => [
        ...prev,
        {
          id: `e-${Date.now()}`,
          sender: "assistant",
          text: isAborted
            ? "**Stopped:** Query cancelled by user."
            : `**Error:** ${detail}`,
          role: msg.role || activeRole,
          timestamp: new Date().toISOString(),
          meta: {
            answer_status: isAborted ? "CANCELLED" : "ERROR",
            answer: isAborted ? "Query cancelled by user." : detail,
          },
          sourceQuestion: origQuestion,
          attempt: nextAttempt,
        },
      ]);
    } finally {
      abortControllerRef.current = null;
      setIsSending(false);
      setProgressEvents([]);
    }
  };

  const handleOpenMetrics = async () => {
    if (!canViewGovernance) return;
    setMetricsOpen(true);
    setMetricsLoading(true);
    setMetricsError(null);
    try {
      setMetricsData(await fetchMetrics(activeRole));
    } catch (err) {
      setMetricsError(err instanceof Error ? err.message : String(err));
    } finally {
      setMetricsLoading(false);
    }
  };

  const handleRunEval = async () => {
    if (!canViewGovernance) return;
    setMetricsRunning(true);
    setMetricsError(null);
    try {
      setMetricsData(await runEvalBenchmark(activeRole));
    } catch (err) {
      setMetricsError(err instanceof Error ? err.message : String(err));
    } finally {
      setMetricsRunning(false);
    }
  };

  const handleOpenValidation = async () => {
    if (!canViewGovernance) return;
    setValidationOpen(true);
    setValidationLoading(true);
    setValidationError(null);
    try {
      setValidationData(await fetchDataValidation(activeRole));
    } catch (err) {
      setValidationError(err instanceof Error ? err.message : String(err));
    } finally {
      setValidationLoading(false);
    }
  };

  const handleRunValidation = async () => {
    if (!canViewGovernance) return;
    setValidationRunning(true);
    setValidationError(null);
    try {
      setValidationData(await runDataValidationSuite(activeRole));
    } catch (err) {
      setValidationError(err instanceof Error ? err.message : String(err));
    } finally {
      setValidationRunning(false);
    }
  };

  const loadLineageForRecord = async (
    sqlRec: SqlExecutionRecord,
    role: string
  ) => {
    setLineageData(null);
    setLineageError(null);
    setLineageLoading(true);
    try {
      const res = await fetchLineage({
        sql: sqlRec.sql,
        role,
        columns: sqlRec.columns,
        row_count: sqlRec.row_count,
        query_id: sqlRec.query_id,
      });
      setLineageData(res);
    } catch (err) {
      setLineageError(err instanceof Error ? err.message : String(err));
    } finally {
      setLineageLoading(false);
    }
  };

  const handleInspectLineage = async (
    sqlRecs: SqlExecutionRecord[],
    role: string
  ) => {
    if (!sqlRecs.length) return;
    setLineageSqlRecs(sqlRecs);
    setLineageActiveIndex(0);
    setLineageRole(role);
    setLineageOpen(true);
    await loadLineageForRecord(sqlRecs[0], role);
  };

  const handleSelectLineageIndex = async (index: number) => {
    setLineageActiveIndex(index);
    const rec = lineageSqlRecs[index];
    if (rec) {
      await loadLineageForRecord(rec, lineageRole);
    }
  };

  const handleNewChat = () => {
    setThreadId(null);
    setMessages([]);
    setProgressEvents([]);
  };

  return (
    <div className="h-screen w-screen flex bg-slate-50 text-slate-900 overflow-hidden">
      <Sidebar
        roles={health?.roles || []}
        activeRole={activeRole}
        onRoleChange={setActiveRole}
        onNewChat={handleNewChat}
        onSelectPrompt={handleSend}
        canViewGovernance={canViewGovernance}
        auditCount={traces.length}
        feedbackCount={feedbacks.length}
        onOpenAudit={() => {
          setFeedbackOpen(false);
          setAuditOpen(true);
          refreshGovernance(activeRole);
        }}
        onOpenFeedback={() => {
          setAuditOpen(false);
          setFeedbackOpen(true);
          refreshGovernance(activeRole);
        }}
        onOpenMetrics={handleOpenMetrics}
        onOpenValidation={handleOpenValidation}
        disabled={isSending}
      />

      <div className="flex-1 flex flex-col min-w-0 h-full relative overflow-hidden bg-gradient-to-b from-slate-50 via-[#F8FAFC] to-sky-50/45">
        <ArchitecturalBackdrop />

        <TopBar
          threadId={threadId}
          activeRole={activeRole}
          health={health}
          healthError={healthError}
          onOpenWs2Approvals={() => setWs2ApprovalsOpen(true)}
        />

        {/* Chat Stream */}
        <main className="relative z-10 flex-1 overflow-y-auto clean-scroll px-5 py-6">
          <div className="max-w-4xl mx-auto flex flex-col items-center gap-4">
            {messages.length === 0 && !isSending ? (
              <div className="w-full py-10 space-y-6">
                <div className="text-center max-w-2xl mx-auto space-y-3">
                  <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-white/85 backdrop-blur-sm border border-slate-200/90 shadow-sm text-[11px] font-semibold text-slate-600 uppercase tracking-wider">
                    <Building2 className="w-3.5 h-3.5 text-brand-600" />
                    Workplace &amp; Lease Context Layer
                  </div>
                  <div className="w-12 h-12 rounded-2xl bg-gradient-to-br from-brand-50 to-white border border-brand-100 shadow-sm mx-auto flex items-center justify-center">
                    <Sparkles className="w-6 h-6 text-brand-600" />
                  </div>
                  <h2 className="text-2xl font-bold text-slate-900 tracking-tight">
                    Lease Management Intelligence
                  </h2>
                  <p className="text-sm text-slate-600 leading-relaxed">
                    Ask natural-language questions across occupancy utilisation,
                    commercial leases, rent schedules, and clause documents.
                    Every query executes inside Snowflake under{" "}
                    <span className="font-medium text-slate-800 bg-white/80 px-1.5 py-0.5 rounded border border-slate-200/80">
                      {getRoleLabel(activeRole)}
                    </span>
                    .
                  </p>
                </div>

                {/* 3 Feature Pillars */}
                <div className="grid grid-cols-1 md:grid-cols-3 gap-3.5">
                  <div className="rounded-xl bg-white/75 backdrop-blur-md border border-slate-200/80 p-4 shadow-sm hover:bg-white/90 hover:shadow-md hover:border-brand-200 transition-all">
                    <div className="w-8 h-8 rounded-lg bg-brand-50 border border-brand-100 flex items-center justify-center mb-2.5">
                      <Database className="w-4 h-4 text-brand-600" />
                    </div>
                    <div className="text-[13px] font-semibold text-slate-900">
                      Semantic SQL Layer
                    </div>
                    <div className="text-xs text-slate-500 mt-1 leading-relaxed">
                      Standardized metrics from SV_UTILISATION, SV_LEASING, and
                      SV_WORKPLACE with live freshness.
                    </div>
                  </div>
                  <div className="rounded-xl bg-white/75 backdrop-blur-md border border-slate-200/80 p-4 shadow-sm hover:bg-white/90 hover:shadow-md hover:border-brand-200 transition-all">
                    <div className="w-8 h-8 rounded-lg bg-brand-50 border border-brand-100 flex items-center justify-center mb-2.5">
                      <Building2 className="w-4 h-4 text-brand-600" />
                    </div>
                    <div className="text-[13px] font-semibold text-slate-900">
                      Governed Lease Search
                    </div>
                    <div className="text-xs text-slate-500 mt-1 leading-relaxed">
                      Clause retrieval respects Row Access Policies and
                      the regions assigned to each user.
                    </div>
                  </div>
                  <div className="rounded-xl bg-white/75 backdrop-blur-md border border-slate-200/80 p-4 shadow-sm hover:bg-white/90 hover:shadow-md hover:border-brand-200 transition-all">
                    <div className="w-8 h-8 rounded-lg bg-brand-50 border border-brand-100 flex items-center justify-center mb-2.5">
                      <ShieldCheck className="w-4 h-4 text-brand-600" />
                    </div>
                    <div className="text-[13px] font-semibold text-slate-900">
                      Auditable &amp; Measured
                    </div>
                    <div className="text-xs text-slate-500 mt-1 leading-relaxed">
                      Every answer logs SQL query IDs, provider/model, feedback,
                      and 30-case evaluation accuracy.
                    </div>
                  </div>
                </div>

                {/* Starter Prompts */}
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                  {DEMO_PROMPTS.filter((p) => p.tag === "Analytics").slice(0, 4).map((p) => (
                    <button
                      key={p.label}
                      type="button"
                      onClick={() => handleSend(p.prompt)}
                      className="text-left rounded-xl bg-white/75 backdrop-blur-md border border-slate-200/80 hover:bg-white/95 hover:border-brand-500 hover:shadow-md hover:-translate-y-0.5 px-4 py-3 transition-all"
                    >
                      <div className="flex items-center justify-between gap-2 mb-1">
                        <span className="text-[13px] font-semibold text-slate-900">
                          {p.label}
                        </span>
                        <span
                          className={`text-[10px] font-semibold px-1.5 py-0.5 rounded uppercase ${
                            p.tag === "Security"
                              ? "bg-amber-50 text-amber-800 border border-amber-200"
                              : "bg-brand-50 text-brand-700 border border-brand-100"
                          }`}
                        >
                          {p.tag}
                        </span>
                      </div>
                      <div className="text-xs text-slate-500 line-clamp-1">
                        {p.prompt}
                      </div>
                    </button>
                  ))}
                </div>
              </div>
            ) : (
              messages.map((m) => (
                <ChatMessage
                  key={m.id}
                  message={m}
                  onFeedback={handleFeedback}
                  onInspectLineage={handleInspectLineage}
                  onHitlVerify={handleHitlVerify}
                  onHitlRetry={handleHitlRetry}
                  onHitlFlag={handleHitlFlag}
                  isBusy={isSending}
                />
              ))
            )}

            {isSending && (
              <ProgressStepper role={activeRole} events={progressEvents} />
            )}
            <div ref={endRef} />
          </div>
        </main>

        <Composer
          onSend={handleSend}
          onStop={handleStop}
          isSending={isSending}
          disabled={isSending}
          activeRole={activeRole}
        />
      </div>

      {/* Drawers & Modals */}
      <AuditDrawer
        open={auditOpen}
        traces={traces}
        loading={loadingTraces}
        onRefresh={() => refreshGovernance(activeRole)}
        onClose={() => setAuditOpen(false)}
        onSelect={(rec) => setSelectedRecord(rec)}
      />
      <FeedbackDrawer
        open={feedbackOpen}
        feedbacks={feedbacks}
        loading={loadingFeedbacks}
        onRefresh={() => refreshGovernance(activeRole)}
        onClose={() => setFeedbackOpen(false)}
        onSelect={(rec) => setSelectedRecord(rec)}
      />
      <Ws2ApprovalsDrawer
        open={ws2ApprovalsOpen}
        activeRole={activeRole}
        onClose={() => setWs2ApprovalsOpen(false)}
      />
      <DetailModal
        record={selectedRecord}
        onClose={() => setSelectedRecord(null)}
      />
      <MetricsModal
        open={metricsOpen}
        data={metricsData}
        loading={metricsLoading}
        running={metricsRunning}
        error={metricsError}
        onClose={() => setMetricsOpen(false)}
        onRunEval={handleRunEval}
      />
      <DataValidationModal
        open={validationOpen}
        data={validationData}
        loading={validationLoading}
        running={validationRunning}
        error={validationError}
        onClose={() => setValidationOpen(false)}
        onRunValidation={handleRunValidation}
      />
      <LineageModal
        open={lineageOpen}
        sqlRecords={lineageSqlRecs}
        activeIndex={lineageActiveIndex}
        onSelectIndex={handleSelectLineageIndex}
        lineage={lineageData}
        loading={lineageLoading}
        error={lineageError}
        onClose={() => setLineageOpen(false)}
      />
    </div>
  );
}
