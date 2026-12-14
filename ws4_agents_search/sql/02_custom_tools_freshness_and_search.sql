-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 02_custom_tools_freshness_and_search.sql
-- Purpose: Create EXECUTE AS CALLER custom tools in WORKPLACE_DEV.AI for:
--   1. SP_GET_DATA_FRESHNESS       : Exposes actual data & ingestion timestamps
--                                    from WS3 CURATED.V_DATA_FRESHNESS_SUMMARY
--   2. SP_SEARCH_LEASE_CLAUSES     : Caller-governed search wrapper that
--                                    uses Cortex Search (LEASE_CHUNKS_SEARCH)
--                                    when available, or falls back cleanly to
--                                    ranked SQL keyword/phrase search over
--                                    CURATED.DT_LEASE_CHUNKS on trial accounts,
--                                    always enforcing WS5 Row Access Policies.
--   3. SP_LIST_SUPPORTED_CAPABILITIES : Inspects live semantic views & tools so
--                                    the agent refuses unsupported asks honestly
--
-- Design guarantees:
--   - All tools run EXECUTE AS CALLER so WS5 Row Access / Masking policies
--     evaluate against CURRENT_USER() & CURRENT_ROLE() (never owner bypass).
--   - All tools return a single VARIANT JSON value (required by Snowflake
--     Cortex Agent generic tools; tabular returns are rejected at runtime).
--   - Token discipline (Section 8.1): limits chunks & returns concise clauses.
--
-- Required Role: ROLE_WS4_AGENTS
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA AI;

-- ----------------------------------------------------------------------------
-- 1. SP_GET_DATA_FRESHNESS
--    Exposes actual latest business timestamps & ingestion ages from WS3.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.AI.SP_GET_DATA_FRESHNESS(
    DATASET_FILTER STRING DEFAULT 'ALL'
)
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'WS4 Custom Tool: Returns real-time dataset freshness & timestamps from WS3 V_DATA_FRESHNESS_SUMMARY.'
EXECUTE AS CALLER
AS
$$
DECLARE
    norm_filter STRING DEFAULT UPPER(TRIM(COALESCE(:DATASET_FILTER, 'ALL')));
    payload VARIANT;
BEGIN
    SELECT OBJECT_CONSTRUCT(
        'checked_at_utc', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
        'evaluated_as_user', UPPER(TRIM(CURRENT_USER())),
        'evaluated_as_role', CURRENT_ROLE(),
        'filter_applied', :norm_filter,
        'overall_ingestion_status',
            CASE
                WHEN COUNT(*) = 0 THEN 'NO_MATCHING_DATASETS'
                WHEN COUNT_IF(INGESTION_FRESHNESS_STATUS = 'EMPTY') = COUNT(*) THEN 'EMPTY'
                WHEN COUNT_IF(INGESTION_FRESHNESS_STATUS = 'STALE_INGESTION') > 0 THEN 'STALE_INGESTION_DETECTED'
                WHEN COUNT_IF(INGESTION_FRESHNESS_STATUS = 'AGING_INGESTION') > 0 THEN 'AGING_INGESTION_DETECTED'
                ELSE 'FRESH'
            END,
        'stale_dataset_count', COUNT_IF(INGESTION_FRESHNESS_STATUS IN ('STALE_INGESTION', 'EMPTY')),
        'latest_occupancy_event_utc',
            MAX(IFF(DATASET_NAME IN ('CURATED.DT_OCCUPANCY_EVENTS', 'CURATED.DT_OCCUPANCY_HOURLY'), LATEST_BUSINESS_TIMESTAMP_UTC, NULL)),
        'latest_lease_update_utc',
            MAX(IFF(DATASET_NAME = 'CURATED.DT_LEASES_CURRENT', LATEST_BUSINESS_TIMESTAMP_UTC, NULL)),
        'latest_document_parsed_utc',
            MAX(IFF(DATASET_NAME = 'CURATED.DT_LEASE_CHUNKS', LATEST_BUSINESS_TIMESTAMP_UTC, NULL)),
        'datasets',
            COALESCE(
                ARRAY_AGG(
                    OBJECT_CONSTRUCT(
                        'layer', LAYER,
                        'dataset_name', DATASET_NAME,
                        'row_count', ROW_COUNT,
                        'latest_business_timestamp_utc', LATEST_BUSINESS_TIMESTAMP_UTC,
                        'last_ingested_at', LAST_INGESTED_AT,
                        'business_data_age_minutes', BUSINESS_DATA_AGE_MINUTES,
                        'ingestion_age_minutes', INGESTION_AGE_MINUTES,
                        'ingestion_freshness_status', INGESTION_FRESHNESS_STATUS
                    )
                ) WITHIN GROUP (ORDER BY LAYER DESC, DATASET_NAME ASC),
                ARRAY_CONSTRUCT()
            )
    )
    INTO :payload
    FROM WORKPLACE_DEV.CURATED.V_DATA_FRESHNESS_SUMMARY
    WHERE :norm_filter IN ('ALL', '')
       OR (:norm_filter = 'OCCUPANCY' AND DATASET_NAME ILIKE '%OCCUPANCY%')
       OR (:norm_filter = 'LEASES'    AND DATASET_NAME ILIKE '%LEASE%' AND DATASET_NAME NOT ILIKE '%CHUNK%' AND DATASET_NAME NOT ILIKE '%DOC%')
       OR (:norm_filter = 'DOCUMENTS' AND (DATASET_NAME ILIKE '%CHUNK%' OR DATASET_NAME ILIKE '%DOC%'))
       OR UPPER(DATASET_NAME) LIKE '%' || :norm_filter || '%';

    RETURN :payload;
END;
$$;

-- ----------------------------------------------------------------------------
-- 2. SP_SEARCH_LEASE_CLAUSES
--    Caller-governed Cortex Search tool over WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH.
--    Security rule:
--      1. Pre-queries CURATED.DT_LEASE_CHUNKS under EXECUTE AS CALLER to
--         determine which LEASE_NUMBERs the signed-in caller may access.
--      2. Constrains SEARCH_PREVIEW via @or/@eq filter to authorized leases only.
--      3. Post-joins CHUNK_ID back to CURATED.DT_LEASE_CHUNKS under caller
--         rights so zero restricted clauses can leak even if RAPs tighten.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.AI.SP_SEARCH_LEASE_CLAUSES(
    SEARCH_QUERY        STRING,
    LEASE_NUMBER_FILTER STRING  DEFAULT NULL,
    BUILDING_FILTER     STRING  DEFAULT NULL,
    LATEST_ONLY         BOOLEAN DEFAULT TRUE,
    RESULT_LIMIT        NUMBER  DEFAULT 5
)
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'WS4 Custom Tool: Caller-governed lease clause search (Cortex Search with trial-safe SQL keyword fallback) enforcing Row Access Policies.'
EXECUTE AS CALLER
AS
$$
DECLARE
    clean_query        STRING  DEFAULT TRIM(COALESCE(:SEARCH_QUERY, ''));
    clean_lease        STRING  DEFAULT NULLIF(UPPER(TRIM(COALESCE(:LEASE_NUMBER_FILTER, ''))), '');
    clean_building     STRING  DEFAULT NULLIF(TRIM(COALESCE(:BUILDING_FILTER, '')), '');
    use_latest_only    BOOLEAN DEFAULT COALESCE(:LATEST_ONLY, TRUE);
    capped_limit       NUMBER  DEFAULT LEAST(GREATEST(COALESCE(:RESULT_LIMIT, 5), 1), 8);
    auth_lease_count   NUMBER  DEFAULT 0;
    lease_or_filters   VARIANT;
    exact_bldg_match   STRING  DEFAULT NULL;
    has_cortex_search  BOOLEAN DEFAULT FALSE;
    search_mode        STRING  DEFAULT 'SQL_KEYWORD_FALLBACK';
    search_filter      VARIANT;
    search_payload     STRING;
    raw_preview        VARIANT;
    final_results      VARIANT;
BEGIN
    IF (clean_query = '') THEN
        RETURN OBJECT_CONSTRUCT(
            'status', 'INVALID_INPUT',
            'message', 'Please provide a non-empty search query for lease clauses.',
            'results', ARRAY_CONSTRUCT()
        );
    END IF;

    -- Step 1: Resolve caller-authorized LEASE_NUMBERs under EXECUTE AS CALLER
    SELECT
        COUNT(DISTINCT LEASE_NUMBER),
        ARRAY_AGG(DISTINCT OBJECT_CONSTRUCT('@eq', OBJECT_CONSTRUCT('LEASE_NUMBER', LEASE_NUMBER)))
    INTO :auth_lease_count, :lease_or_filters
    FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
    WHERE (:clean_lease IS NULL OR UPPER(TRIM(LEASE_NUMBER)) = :clean_lease)
      AND (:use_latest_only = FALSE OR IS_LATEST_VERSION = TRUE);

    IF (:auth_lease_count = 0 OR :lease_or_filters IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            'status', 'NO_ACCESS_OR_NOT_FOUND',
            'evaluated_as_user', UPPER(TRIM(CURRENT_USER())),
            'evaluated_as_role', CURRENT_ROLE(),
            'authorized_lease_count', 0,
            'requested_lease_filter', :clean_lease,
            'results', ARRAY_CONSTRUCT(),
            'message', 'No accessible lease document clauses match this request under your current role permissions.'
        );
    END IF;

    -- Check whether Cortex Search service LEASE_CHUNKS_SEARCH is deployed
    BEGIN
        SHOW CORTEX SEARCH SERVICES LIKE 'LEASE_CHUNKS_SEARCH' IN SCHEMA WORKPLACE_DEV.AI;
        SELECT COUNT(*) > 0
        INTO :has_cortex_search
        FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
    EXCEPTION
        WHEN OTHER THEN
            has_cortex_search := FALSE;
    END;

    IF (:has_cortex_search) THEN
        search_mode := 'CORTEX_SEARCH';

        -- Optional exact building attribute match only when it matches an extracted label
        IF (:clean_building IS NOT NULL) THEN
            SELECT MAX(BUILDING_EXTRACTED)
            INTO :exact_bldg_match
            FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
            WHERE BUILDING_EXTRACTED ILIKE '%' || :clean_building || '%';
        END IF;

        -- Step 2: Compose Cortex Search filter constrained strictly to authorized leases
        IF (:use_latest_only AND :exact_bldg_match IS NOT NULL) THEN
            search_filter := OBJECT_CONSTRUCT(
                '@and', ARRAY_CONSTRUCT(
                    OBJECT_CONSTRUCT('@or', :lease_or_filters),
                    OBJECT_CONSTRUCT('@eq', OBJECT_CONSTRUCT('IS_LATEST_VERSION', TRUE)),
                    OBJECT_CONSTRUCT('@eq', OBJECT_CONSTRUCT('BUILDING_EXTRACTED', :exact_bldg_match))
                )
            );
        ELSEIF (:use_latest_only) THEN
            search_filter := OBJECT_CONSTRUCT(
                '@and', ARRAY_CONSTRUCT(
                    OBJECT_CONSTRUCT('@or', :lease_or_filters),
                    OBJECT_CONSTRUCT('@eq', OBJECT_CONSTRUCT('IS_LATEST_VERSION', TRUE))
                )
            );
        ELSE
            search_filter := OBJECT_CONSTRUCT('@or', :lease_or_filters);
        END IF;

        search_payload := TO_JSON(
            OBJECT_CONSTRUCT(
                'query', :clean_query,
                'columns', ARRAY_CONSTRUCT(
                    'CHUNK_ID', 'LEASE_NUMBER', 'DOCUMENT_VERSION', 'IS_LATEST_VERSION',
                    'FILE_NAME', 'BUILDING_EXTRACTED', 'FLOOR_EXTRACTED',
                    'CHUNK_SECTION', 'CHUNK_TEXT', 'PARSED_AT'
                ),
                'filter', :search_filter,
                'limit', :capped_limit
            )
        );

        -- Step 3: Execute Cortex Search Preview
        raw_preview := PARSE_JSON(
            SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
                'WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH',
                :search_payload
            )
        );

        -- Step 4: Post-filter returned CHUNK_IDs against caller-governed CURATED.DT_LEASE_CHUNKS
        SELECT COALESCE(
            ARRAY_AGG(
                OBJECT_CONSTRUCT(
                    'chunk_id', c.CHUNK_ID,
                    'lease_number', c.LEASE_NUMBER,
                    'document_version', c.DOCUMENT_VERSION,
                    'is_latest_version', c.IS_LATEST_VERSION,
                    'file_name', c.FILE_NAME,
                    'building', c.BUILDING_EXTRACTED,
                    'floor', c.FLOOR_EXTRACTED,
                    'section', c.CHUNK_SECTION,
                    'clause_text', c.CHUNK_TEXT,
                    'parsed_at_utc', c.PARSED_AT
                )
            ) WITHIN GROUP (ORDER BY f.INDEX ASC),
            ARRAY_CONSTRUCT()
        )
        INTO :final_results
        FROM LATERAL FLATTEN(INPUT => :raw_preview:results) AS f
        INNER JOIN WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS AS c
            ON c.CHUNK_ID = f.VALUE:CHUNK_ID::STRING
        WHERE (:clean_lease IS NULL OR UPPER(TRIM(c.LEASE_NUMBER)) = :clean_lease)
          AND (:use_latest_only = FALSE OR c.IS_LATEST_VERSION = TRUE);
    ELSE
        -- Trial-native fallback: caller-governed BM25 + stemming + lease-synonym scoring
        -- using AI.FN_SCORE_LEASE_CHUNK over CURATED.DT_LEASE_CHUNKS (enforces WS5 RAPs).
        search_mode := 'TRIAL_BM25_SYNONYM';

        SELECT COALESCE(
            ARRAY_AGG(
                OBJECT_CONSTRUCT(
                    'chunk_id', s.CHUNK_ID,
                    'lease_number', s.LEASE_NUMBER,
                    'document_version', s.DOCUMENT_VERSION,
                    'is_latest_version', s.IS_LATEST_VERSION,
                    'file_name', s.FILE_NAME,
                    'building', s.BUILDING_EXTRACTED,
                    'floor', s.FLOOR_EXTRACTED,
                    'section', s.CHUNK_SECTION,
                    'clause_text', s.CHUNK_TEXT,
                    'parsed_at_utc', s.PARSED_AT,
                    'relevance_score', s.RELEVANCE_SCORE,
                    'matched_terms', s.MATCHED_TERMS,
                    'matched_synonyms', s.MATCHED_SYNONYMS,
                    'exact_phrase', s.EXACT_PHRASE
                )
            ) WITHIN GROUP (ORDER BY s.RELEVANCE_SCORE DESC, s.PARSED_AT DESC, s.CHUNK_INDEX ASC),
            ARRAY_CONSTRUCT()
        )
        INTO :final_results
        FROM (
            SELECT
                scored.CHUNK_ID,
                scored.LEASE_NUMBER,
                scored.DOCUMENT_VERSION,
                scored.IS_LATEST_VERSION,
                scored.FILE_NAME,
                scored.BUILDING_EXTRACTED,
                scored.FLOOR_EXTRACTED,
                scored.CHUNK_SECTION,
                scored.CHUNK_TEXT,
                scored.PARSED_AT,
                scored.CHUNK_INDEX,
                scored.SCORE_OBJ:score::FLOAT         AS RELEVANCE_SCORE,
                scored.SCORE_OBJ:matched_terms        AS MATCHED_TERMS,
                scored.SCORE_OBJ:matched_synonyms     AS MATCHED_SYNONYMS,
                scored.SCORE_OBJ:exact_phrase::BOOLEAN AS EXACT_PHRASE
            FROM (
                SELECT
                    c.CHUNK_ID,
                    c.LEASE_NUMBER,
                    c.DOCUMENT_VERSION,
                    c.IS_LATEST_VERSION,
                    c.FILE_NAME,
                    c.BUILDING_EXTRACTED,
                    c.FLOOR_EXTRACTED,
                    c.CHUNK_SECTION,
                    c.CHUNK_TEXT,
                    c.PARSED_AT,
                    c.CHUNK_INDEX,
                    WORKPLACE_DEV.AI.FN_SCORE_LEASE_CHUNK(
                        :clean_query,
                        c.CHUNK_TEXT,
                        c.CHUNK_SECTION,
                        c.LEASE_NUMBER,
                        c.BUILDING_EXTRACTED,
                        c.FLOOR_EXTRACTED
                    ) AS SCORE_OBJ
                FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS AS c
                WHERE (:clean_lease IS NULL OR UPPER(TRIM(c.LEASE_NUMBER)) = :clean_lease)
                  AND (:use_latest_only = FALSE OR c.IS_LATEST_VERSION = TRUE)
                  AND (:clean_building IS NULL OR c.BUILDING_EXTRACTED ILIKE '%' || :clean_building || '%' OR c.CHUNK_TEXT ILIKE '%' || :clean_building || '%')
                  AND NULLIF(TRIM(c.CHUNK_TEXT), '') IS NOT NULL
            ) AS scored
            WHERE scored.SCORE_OBJ:score::FLOAT > 0
            ORDER BY RELEVANCE_SCORE DESC, scored.PARSED_AT DESC, scored.CHUNK_INDEX ASC
            LIMIT :capped_limit
        ) AS s;
    END IF;

    RETURN OBJECT_CONSTRUCT(
        'status', IFF(ARRAY_SIZE(:final_results) > 0, 'OK', 'NO_MATCHING_CLAUSES'),
        'search_mode', :search_mode,
        'evaluated_as_user', UPPER(TRIM(CURRENT_USER())),
        'evaluated_as_role', CURRENT_ROLE(),
        'authorized_lease_count', :auth_lease_count,
        'returned_chunk_count', ARRAY_SIZE(:final_results),
        'latest_version_only', :use_latest_only,
        'results', :final_results
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. SP_LIST_SUPPORTED_CAPABILITIES
--    Lets the agent & verification scripts discover live WS2 semantic views
--    and WS4 tools dynamically so unsupported questions are refused honestly.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE WORKPLACE_DEV.AI.SP_LIST_SUPPORTED_CAPABILITIES()
RETURNS VARIANT
LANGUAGE SQL
COMMENT = 'WS4 Custom Tool: Reports live semantic views and tools available to the current caller.'
EXECUTE AS CALLER
AS
$$
DECLARE
    sv_names ARRAY DEFAULT ARRAY_CONSTRUCT();
    has_utilisation BOOLEAN DEFAULT FALSE;
    has_leasing BOOLEAN DEFAULT FALSE;
    has_workplace BOOLEAN DEFAULT FALSE;
BEGIN
    BEGIN
        SHOW SEMANTIC VIEWS IN SCHEMA WORKPLACE_DEV.SEMANTIC;
        SELECT COALESCE(ARRAY_AGG("name"), ARRAY_CONSTRUCT())
        INTO :sv_names
        FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
    EXCEPTION
        WHEN OTHER THEN
            sv_names := ARRAY_CONSTRUCT();
    END;

    has_utilisation := ARRAY_CONTAINS('SV_UTILISATION'::VARIANT, :sv_names);
    has_leasing     := ARRAY_CONTAINS('SV_LEASING'::VARIANT, :sv_names);
    has_workplace   := ARRAY_CONTAINS('SV_WORKPLACE'::VARIANT, :sv_names);

    RETURN OBJECT_CONSTRUCT(
        'evaluated_as_user', UPPER(TRIM(CURRENT_USER())),
        'evaluated_as_role', CURRENT_ROLE(),
        'supported_capabilities', OBJECT_CONSTRUCT(
            'utilisation_analytics_sv', :has_utilisation,
            'leasing_analytics_sv', :has_leasing,
            'workplace_cross_domain_sv', :has_workplace,
            'lease_document_search', TRUE,
            'data_freshness_monitoring', TRUE
        ),
        'deployed_semantic_views', :sv_names,
        'unsupported_domains', ARRAY_CONSTRUCT(
            'Employee personal details / badge person_ref (privacy-excluded)',
            'Live HR, ERP, or external financial systems',
            'Predictive occupancy forecasting or multi-year ML projections',
            'Unapproved buildings or leases outside the caller role permissions'
        ),
        'guidance', CASE
            WHEN NOT (:has_utilisation OR :has_leasing OR :has_workplace)
                THEN 'WS2 semantic views are not yet deployed; only lease document search and data freshness are active. Refuse structured utilisation/rent metric questions until WS2 publishes SV_UTILISATION/SV_LEASING and 05_attach_ws2_semantic_views.sql is run.'
            ELSE 'Use deployed semantic views for SQL metrics, SP_SEARCH_LEASE_CLAUSES for lease clauses, and SP_GET_DATA_FRESHNESS for data timestamps.'
        END
    );
END;
$$;

-- Verify procedure creation & grants (WS1 future grants cover ROLE_PERSONA_BASE & ROLE_WS5_GOVERNANCE)
SHOW PROCEDURES IN SCHEMA WORKPLACE_DEV.AI;
