export interface RoleInfo {
  role: string;
  label: string;
  group: string;
  audit_access: boolean;
  data_scope?: string;
  description?: string;
  dedicated_configured: boolean;
  configured_user: string;
}

export interface Ws2QueryMappingItem {
  source_system: string;
  source_code: string;
  source_location: string;
  canonical_location: string;
  match_method?: string;
  confidence_score: number | null;
  approval_status: string;
  evaluation_complete?: boolean;
  usage_category?: "used_in_results" | "evaluated" | "related";
  evaluation?: Ws2ConfidenceEvaluation;
  downstream_views?: string[];
  semantic_checks?: {
    building_exists_active: "Passed" | "Failed" | "Not Evaluated";
    floor_exists_active: "Passed" | "Failed" | "Not Evaluated";
    building_floor_relationship: "Passed" | "Failed" | "Not Evaluated";
    semantic_view_consistency: "Passed" | "Failed" | "Not Evaluated";
  };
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
  ws2_mappings?: Ws2QueryMappingItem[];
  confidence_label?: string | null;
  confidence_reasons?: string[];
  retry_attempt?: number;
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
  /** Original user question that produced this assistant message (used for HITL retry). */
  sourceQuestion?: string;
  /** Current HITL attempt counter (1..3). */
  attempt?: number;
  /** Human-in-the-loop resolution state. */
  hitlState?: "pending" | "verified" | "flagged" | "retrying" | null;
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

export interface DataValidationSummary {
  run_id?: string | null;
  run_label?: string | null;
  executed_at_utc?: string | null;
  total_checks?: number;
  passed?: number;
  warned?: number;
  failed?: number;
  overall_status?: "PASS" | "WARN" | "FAIL" | string;
}

export interface DataValidationCheck {
  LAYER: string;
  CHECK_NAME: string;
  STATUS: string;
  FAILED_COUNT: number;
  DETAILS: string | null;
  WAREHOUSE_NAME: string | null;
  EXECUTED_BY_ROLE: string | null;
  EXECUTED_AT_UTC: string | null;
}

export interface QuarantineRow {
  SOURCE_TABLE: string;
  RECORD_KEY: string;
  VALIDATION_ERROR_REASON: string;
  SEVERITY: string;
  INGESTED_AT: string | null;
}

export interface DocumentRejectionRow {
  REJECTION_ID: string;
  FILE_NAME: string;
  SOURCE_STAGE_OR_PATH: string | null;
  MISSING_PCT: number;
  THRESHOLD_PCT: number;
  MISSING_FIELDS: string;
  MISSING_FIELDS_LIST?: string[];
  TOTAL_EXPECTED_FIELDS: number;
  MISSING_FIELD_COUNT: number;
  STATUS: string;
  REASON: string | null;
  REJECTED_AT_UTC: string | null;
}

export interface DataValidationResponse {
  summary: DataValidationSummary;
  checks: DataValidationCheck[];
  quarantine: QuarantineRow[];
  document_rejections?: DocumentRejectionRow[];
  rejection_threshold_pct?: number;
  role: string;
}

export interface LineageColumnItem {
  name: string;
  type?: string;
  expression?: string;
  is_derived?: boolean;
}

export interface LineageTableNode {
  id?: string;
  name?: string;
  resolved_name?: string;
  aliases?: string[];
  object_type?: string;
  snowflake_object_type?: string;
  usage?: string[];
  columns?: string[];
  column_items?: LineageColumnItem[];
  row_count?: number | null;
  target_lag?: string | null;
  base_tables?: string[];
  upstream_objects?: string[];
  relationships?: string[];
  join_conditions?: string[];
}

export interface LineageTransformNode {
  id?: string;
  kind?: string;
  items?: string[];
}

export interface LineageIntermediateNode {
  id?: string;
  name?: string;
  kind?: string;
  source_tables?: string[];
  operations?: string[];
  columns?: string[];
  column_items?: LineageColumnItem[];
}

export interface LineageEdge {
  from: string;
  to: string;
}

export interface LineageColumnEntry {
  output_col: string;
  expression?: string;
  is_derived?: boolean;
  data_type?: string;
  sources?: Array<{ table_id: string; table_name: string; column: string }>;
  intermediates?: Array<{ table_id: string; table_name?: string; column: string }>;
}

export interface LineageOutputNode {
  id?: string;
  kind?: string;
  label?: string;
  operation?: string;
  columns?: string[];
  column_items?: LineageColumnItem[];
}

export interface Ws2MappingProvenanceItem {
  source_system: string;
  source_code: string;
  building_id: string;
  building_name?: string;
  floor_id: string;
  floor_name?: string;
  confidence_score?: number | null;
  ws2_mappings?: Ws2QueryMappingItem[];
  match_method?: string;
  approval_status?: string;
  validation_version?: string;
  source_validation_score?: number | null;
  mapping_validation_score?: number | null;
  consistency_score?: number | null;
  semantic_validation_score?: number | null;
  validation_failed?: boolean;
  reviewed_by?: string | null;
  reviewed_at?: string | null;
  review_notes?: string | null;
  evaluation?: Ws2ConfidenceEvaluation;
}

export interface Ws2MappingLineage {
  available: boolean;
  used_in_query?: boolean;
  status: string;
  validation_version?: string;
  mappings: Ws2MappingProvenanceItem[];
}

export interface Ws2ConfidenceEvaluation {
  mapping_evidence: number | null;
  source_validity: number | null;
  cross_source_consistency: number | null;
  semantic_integrity: number | null;
  overall_confidence: number | null;
  evaluation_complete: boolean;
  hard_gate_failed: boolean;
  failed_checks: string[];
  recommended_status: string;
  scoring_version: string;
  evaluated_at: string;
  weights: Record<string, number>;
}

export interface Ws2DownstreamImpact {
  resolved_views: string[];
  semantic_views: string[];
}

export interface Ws2ApprovalItem {
  staging_id?: string;
  source_system: string;
  source_code: string;
  source_building_name?: string | null;
  source_floor_name?: string | null;
  proposed_building_id?: string | null;
  proposed_building_name?: string | null;
  proposed_floor_id?: string | null;
  proposed_floor_name?: string | null;
  match_method?: string;
  confidence_score?: number | null;
  ws2_mappings?: Ws2QueryMappingItem[];
  checkpoint_summary?: string | null;
  hard_gate_reason?: string | null;
  approval_status: string;
  reviewed_by?: string | null;
  reviewed_at?: string | null;
  notes?: string | null;
  evaluation?: Ws2ConfidenceEvaluation;
  downstream_impact?: Ws2DownstreamImpact;
}

export interface Ws2ApprovalQueueResponse {
  can_decide: boolean;
  role: string;
  summary?: {
    total: number;
    auto_approved: number;
    manually_approved?: number;
    pending_review: number;
    rejected_or_unresolved: number;
  };
  items: Ws2ApprovalItem[];
  buildings: Array<{ building_id: string; building_name: string }>;
  floors: Array<{ floor_id: string; building_id: string; floor_name: string }>;
}

export interface LineageResponse {
  sql?: string;
  statement_type?: string;
  snowflake_verified?: boolean;
  ws2_mapping_lineage?: Ws2MappingLineage;
  source_tables?: LineageTableNode[];
  intermediate_tables?: LineageIntermediateNode[];
  transformations?: LineageTransformNode[];
  edges?: LineageEdge[];
  column_lineage?: LineageColumnEntry[];
  output?: LineageOutputNode;
  ctes?: string[];
  joins?: Array<{ join_type?: string; table?: string; condition?: string } | string>;
  filters?: string[];
  snowflake_notes?: string[];
  [key: string]: unknown;
}
