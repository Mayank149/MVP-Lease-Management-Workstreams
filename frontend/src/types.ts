export interface RoleInfo {
  role: string;
  label: string;
  group: string;
  audit_access: boolean;
  dedicated_configured: boolean;
  configured_user: string;
}

export interface HealthResponse {
  status: string;
  model: string;
  groq_model: string;
  default_role: string;
  snowflake_configured: boolean;
  gemini_configured: boolean;
  groq_configured: boolean;
  roles: RoleInfo[];
  audit_allowed_roles: string[];
}

export interface ProgressEvent {
  type: "progress";
  stage: string;
  message: string;
  elapsed_ms: number;
}

export interface SqlExecutionRecord {
  sql: string;
  query_id?: string | null;
  row_count?: number | null;
  columns?: string[];
  error?: string | null;
}

export interface TokenUsage {
  prompt_tokens?: number;
  completion_tokens?: number;
  total_tokens?: number;
}

export interface AskResponse {
  trace_id?: string | null;
  thread_id?: string | null;
  answer_status: string;
  llm_provider?: string;
  llm_model?: string;
  fallback_used?: boolean;
  fallback_reason?: string | null;
  tools_invoked?: string[];
  semantic_views_used?: string[];
  citations?: Array<Record<string, unknown>>;
  freshness_status?: string | null;
  confidence_score?: number | null;
  confidence_label?: string | null;
  confidence_reasons?: string[];
  sql_query_ids?: string[];
  sql_queries?: SqlExecutionRecord[];
  latency_ms?: number | null;
  estimated_tokens?: number | null;
  token_usage?: TokenUsage | null;
  answer: string;
  role?: string;
}

export interface ChatMessageItem {
  id: string;
  sender: "user" | "assistant";
  text: string;
  role: string;
  timestamp: string;
  meta?: AskResponse;
  feedbackGiven?: "up" | "down" | null;
}

export interface AuditRecord {
  TRACE_ID?: string | null;
  THREAD_ID?: string | null;
  FEEDBACK_LOG_ID?: string | null;
  SOURCE_FEEDBACK_ID?: string | null;
  USER_NAME?: string | null;
  USER_ROLE?: string | null;
  AGENT_NAME?: string | null;
  QUESTION_TEXT?: string | null;
  ANSWER_TEXT?: string | null;
  ANSWER_STATUS?: string | null;
  TOOLS_INVOKED?: string[] | string | null;
  SQL_QUERY_IDS?: string[] | string | null;
  PRIMARY_QUERY_ID?: string | null;
  SEMANTIC_VIEWS_USED?: string[] | string | null;
  SEMANTIC_VERSION?: string | null;
  FRESHNESS_STATUS?: string | null;
  LATENCY_MS?: number | null;
  CREATED_AT_UTC?: string | null;
  FEEDBACK_AT_UTC?: string | null;
  FEEDBACK_IS_POSITIVE?: boolean | null;
  FEEDBACK_CATEGORY?: string | null;
  FEEDBACK_COMMENT?: string | null;
  FEEDBACK_REVIEW_STATUS?: string | null;
  LLM_PROVIDER?: string | null;
  LLM_MODEL?: string | null;
}

export interface EvalCategory {
  CASE_CATEGORY: string;
  TOTAL_CASES: number;
  PASSED_CASES: number;
  FAILED_CASES: number;
  SKIPPED_CASES: number;
}

export interface EvalCaseRow {
  CASE_ID: string;
  CASE_CATEGORY: string;
  TARGET_PERSONA_ROLE: string;
  QUESTION_TEXT: string | null;
  OBSERVED_OUTCOME: string;
  ACTUAL_SUMMARY: string | null;
}

export interface ScorecardData {
  RUN_ID?: string | null;
  RUN_LABEL?: string | null;
  EVAL_STATUS?: string | null;
  EVAL_TOTAL_CASES?: number | null;
  EVAL_PASSED_CASES?: number | null;
  EVAL_FAILED_CASES?: number | null;
  EVAL_PASS_RATE_PCT?: number | null;
  EVAL_COMPLETED_AT_UTC?: string | null;
  LIVE_TOTAL_QUERIES?: number | null;
  LIVE_GROUNDED_RATE_PCT?: number | null;
  AVG_LATENCY_MS?: number | null;
  GEMINI_QUERY_COUNT?: number | null;
  GROQ_QUERY_COUNT?: number | null;
  TOTAL_FEEDBACK_COUNT?: number | null;
  POSITIVE_FEEDBACK_COUNT?: number | null;
  NEGATIVE_FEEDBACK_COUNT?: number | null;
  CSAT_PCT?: number | null;
}

export interface MetricsResponse {
  scorecard: ScorecardData;
  categories: EvalCategory[];
  cases: EvalCaseRow[];
  role: string;
}

export interface LineageResponse {
  sql?: string;
  statement_type?: string;
  tables?: Array<Record<string, unknown>>;
  columns?: Array<Record<string, unknown>>;
  semantic_views?: Array<Record<string, unknown>>;
  joins?: Array<Record<string, unknown>>;
  filters?: string[];
  snowflake_notes?: string[];
  [key: string]: unknown;
}
