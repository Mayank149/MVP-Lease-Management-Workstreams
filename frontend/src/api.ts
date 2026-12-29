import type {
  AskResponse,
  AuditRecord,
  DataValidationResponse,
  HealthResponse,
  LineageResponse,
  Ws2ApprovalQueueResponse,
  MetricsResponse,
  ProgressEvent,
} from "./types";

async function jsonOrThrow<T>(res: Response): Promise<T> {
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error((data as { detail?: string }).detail || res.statusText || "Request failed");
  }
  return data as T;
}

export async function fetchHealth(): Promise<HealthResponse> {
  return jsonOrThrow<HealthResponse>(await fetch("/health"));
}

export interface AskJobStatusResponse {
  request_id: string;
  role: string;
  question: string;
  status: "running" | "done" | "error";
  progress_events: ProgressEvent[];
  result: AskResponse | null;
  error: string | null;
}

export async function fetchAskJobStatus(
  requestId: string,
  signal?: AbortSignal
): Promise<AskJobStatusResponse | null> {
  const res = await fetch(`/api/ask/status/${encodeURIComponent(requestId)}`, {
    signal,
  });
  if (res.status === 404) return null;
  return jsonOrThrow<AskJobStatusResponse>(res);
}

export async function askStream(
  params: {
    question: string;
    thread_id: string | null;
    role: string;
    retry_attempt?: number;
    previous_answer?: string | null;
    request_id?: string;
  },
  onProgress: (ev: ProgressEvent) => void,
  signal?: AbortSignal
): Promise<AskResponse> {
  const res = await fetch("/api/ask/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(params),
    signal,
  });
  if (!res.ok || !res.body) {
    const err = await res.json().catch(() => ({}));
    throw new Error((err as { detail?: string }).detail || res.statusText || "Stream failed");
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let finalResult: AskResponse | null = null;

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    const lines = buffer.split("\n");
    buffer = lines.pop() ?? "";
    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      const evt = JSON.parse(trimmed) as {
        type: "progress" | "result" | "error";
        stage?: string;
        message?: string;
        elapsed_ms?: number;
        data?: AskResponse;
        detail?: string;
      };
      if (evt.type === "progress") {
        onProgress({
          type: "progress",
          stage: evt.stage || "working",
          message: evt.message || "Working...",
          elapsed_ms: evt.elapsed_ms || 0,
        });
      } else if (evt.type === "result" && evt.data) {
        finalResult = evt.data;
      } else if (evt.type === "error") {
        throw new Error(evt.detail || "Assistant request failed");
      }
    }
  }

  if (!finalResult) {
    throw new Error("Stream ended without a final response.");
  }
  return finalResult;
}

export async function submitFeedback(payload: {
  trace_id: string;
  thread_id?: string | null;
  is_positive: boolean;
  category: string;
  comment: string;
  role: string;
}): Promise<unknown> {
  return jsonOrThrow(
    await fetch("/api/feedback", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    })
  );
}

export async function fetchTraces(role: string, limit = 25): Promise<AuditRecord[]> {
  const data = await jsonOrThrow<{ traces: AuditRecord[] }>(
    await fetch(`/api/traces?limit=${limit}&role=${encodeURIComponent(role)}`)
  );
  return data.traces || [];
}

export async function fetchFeedbacks(role: string, limit = 25): Promise<AuditRecord[]> {
  const data = await jsonOrThrow<{ feedbacks: AuditRecord[] }>(
    await fetch(`/api/feedbacks?limit=${limit}&role=${encodeURIComponent(role)}`)
  );
  return data.feedbacks || [];
}

export async function fetchMetrics(role: string): Promise<MetricsResponse> {
  return jsonOrThrow<MetricsResponse>(
    await fetch(`/api/metrics?role=${encodeURIComponent(role)}`)
  );
}

export async function runEvalBenchmark(role: string): Promise<MetricsResponse> {
  return jsonOrThrow<MetricsResponse>(
    await fetch(`/api/metrics/run-eval?role=${encodeURIComponent(role)}`, {
      method: "POST",
    })
  );
}

export async function fetchDataValidation(role: string): Promise<DataValidationResponse> {
  return jsonOrThrow<DataValidationResponse>(
    await fetch(`/api/data-validation?role=${encodeURIComponent(role)}`)
  );
}

export async function runDataValidationSuite(
  role: string,
  slaMinutes = 1440
): Promise<DataValidationResponse> {
  return jsonOrThrow<DataValidationResponse>(
    await fetch(
      `/api/data-validation/run?role=${encodeURIComponent(role)}&sla_minutes=${slaMinutes}`,
      { method: "POST" }
    )
  );
}

export async function fetchLineage(payload: {
  sql: string;
  role: string;
  columns?: string[];
  row_count?: number | null;
  query_id?: string | null;
}): Promise<LineageResponse> {
  return jsonOrThrow<LineageResponse>(
    await fetch("/api/lineage", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    })
  );
}

export async function fetchWs2ApprovalQueue(role: string): Promise<Ws2ApprovalQueueResponse> {
  return jsonOrThrow<Ws2ApprovalQueueResponse>(
    await fetch(`/api/ws2/mappings/approval-queue?role=${encodeURIComponent(role)}`)
  );
}

export async function submitWs2MappingDecision(
  sourceSystem: string,
  sourceCode: string,
  payload: {
    decision: "APPROVE" | "REJECT";
    building_id?: string | null;
    floor_id?: string | null;
    notes: string;
    role: string;
  }
): Promise<{ status: string; message: string }> {
  return jsonOrThrow<{ status: string; message: string }>(
    await fetch(
      `/api/ws2/mappings/${encodeURIComponent(sourceSystem)}/${encodeURIComponent(sourceCode)}/decision`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      }
    )
  );
}
