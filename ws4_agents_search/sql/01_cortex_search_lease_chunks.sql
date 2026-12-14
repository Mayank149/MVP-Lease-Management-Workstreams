-- ============================================================================
-- WS4 (Surya · Agents and Search)
-- File: 01_cortex_search_lease_chunks.sql
-- Purpose: Deploy lease document search over WS3's CURATED.DT_LEASE_CHUNKS
--          inside WORKPLACE_DEV.AI:
--            1. Trial-native in-Snowflake BM25 + stemming + lease-domain
--               synonym scorer (AI.FN_SCORE_LEASE_CHUNK) + live zero-lag view
--               (AI.V_LEASE_CHUNKS_SEARCHABLE) that runs on any non-billable
--               Snowflake trial account with zero external APIs.
--            2. Guarded creation of Cortex Search Service AI.LEASE_CHUNKS_SEARCH
--               (creates automatically on paid/billable accounts; skips cleanly
--               on trial accounts where EMBED_TEXT_768 is restricted).
--
-- Security architecture note (Section 6 · Security Demonstration):
--   AI.V_LEASE_CHUNKS_SEARCHABLE and AI.SP_SEARCH_LEASE_CLAUSES execute under
--   the caller's identity so WS5 Row Access Policies on CURATED.DT_LEASE_CHUNKS
--   filter authorized leases before and after retrieval.
--
-- Required Role: ROLE_WS4_AGENTS
-- ============================================================================

USE ROLE ROLE_WS4_AGENTS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA AI;

-- 1. Live caller-governed searchable view over WS3's CURATED.DT_LEASE_CHUNKS
CREATE OR REPLACE VIEW WORKPLACE_DEV.AI.V_LEASE_CHUNKS_SEARCHABLE
  COMMENT = 'WS4 Trial Search Corpus: Live zero-lag searchable view over CURATED.DT_LEASE_CHUNKS enforcing caller Row Access Policies.'
AS
SELECT
    CHUNK_ID,
    LEASE_NUMBER,
    DOCUMENT_VERSION,
    IS_LATEST_VERSION,
    FILE_NAME,
    BUILDING_EXTRACTED,
    FLOOR_EXTRACTED,
    PREMISES_EXTRACTED,
    CHUNK_INDEX,
    CHUNK_SECTION,
    CHUNK_TEXT,
    PARSED_AT
FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
WHERE NULLIF(TRIM(CHUNK_TEXT), '') IS NOT NULL;

-- 2. In-Snowflake Python BM25 + Stemming + Lease-Synonym Scoring UDF
--    Runs 100% inside WH_WORKPLACE_APP_XS using Python stdlib (trial-safe).
CREATE OR REPLACE FUNCTION WORKPLACE_DEV.AI.FN_SCORE_LEASE_CHUNK(
    QUERY_TEXT    STRING,
    CHUNK_TEXT    STRING,
    CHUNK_SECTION STRING,
    LEASE_NUMBER  STRING,
    BUILDING_NAME STRING,
    FLOOR_NAME    STRING
)
RETURNS VARIANT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
COMMENT = 'WS4 Trial Search Scorer: BM25 TF saturation, suffix stemming, section boost, and commercial-lease synonym expansion.'
HANDLER = 'score_chunk'
AS
$$
import math
import re

_STOPWORDS = {
    "a", "an", "the", "and", "or", "of", "to", "in", "on", "at", "by", "for",
    "with", "from", "as", "is", "are", "was", "were", "be", "been", "being",
    "that", "this", "these", "those", "what", "which", "who", "when", "where",
    "why", "how", "our", "your", "their", "its", "it", "any", "all", "can",
    "may", "must", "shall", "will", "would", "should", "do", "does", "did",
    "have", "has", "had", "about", "into", "show", "give", "find", "tell",
}

_SYNONYM_GROUPS = [
    {"review", "escalation", "escalate", "increase", "cpi", "indexation", "index", "adjustment", "market"},
    {"break", "termination", "terminate", "exit", "early", "expiry", "expire", "expiration", "notice", "surrender", "cancel", "cancellation"},
    {"premises", "demised", "floor", "level", "suite", "space", "area", "sqm", "nla", "building"},
    {"make", "good", "reinstatement", "reinstate", "restoration", "restore", "handover", "condition", "dilapidation"},
    {"outgoings", "opex", "operating", "expenses", "expense", "service", "charge", "utilities", "maintenance"},
    {"incentive", "rentfree", "abatement", "fitout", "contribution", "concession"},
    {"renewal", "renew", "extend", "extension", "further", "option", "holdover", "holding"},
    {"security", "deposit", "guarantee", "bond", "indemnity", "insurance", "liability"},
    {"repair", "repairs", "upkeep", "structural", "maintenance"},
    {"sublease", "sublet", "assign", "assignment", "transfer"},
    {"rent", "rental", "base", "payable", "payment", "monthly", "annual"},
]

_PHRASE_CONCEPTS = {
    "rent review": {"escalation", "cpi", "indexation", "market", "increase", "adjustment", "rent_review"},
    "early exit": {"break", "termination", "terminate", "notice", "surrender"},
    "break clause": {"termination", "terminate", "notice", "early", "exit", "expiry"},
    "make good": {"reinstatement", "reinstate", "restoration", "restore", "handover", "surrender"},
    "operating expenses": {"outgoings", "opex", "service", "charge", "utilities"},
    "rent free": {"incentive", "abatement", "fitout", "concession"},
    "bank guarantee": {"security", "deposit", "bond", "guarantee"},
    "further term": {"renewal", "option", "extend", "extension"},
}


def _stem(tok: str) -> str:
    if len(tok) <= 3:
        return tok
    for suffix, repl in (
        ("ations", "ate"),
        ("ation", "ate"),
        ("ments", "ment"),
        ("ities", "ity"),
        ("ingly", ""),
        ("edly", ""),
        ("ies", "y"),
        ("ing", ""),
        ("ed", ""),
        ("es", ""),
        ("s", ""),
    ):
        if tok.endswith(suffix) and len(tok) - len(suffix) >= 3:
            return tok[: -len(suffix)] + repl
    return tok


def _tokenize(text: str) -> list[str]:
    if not text:
        return []
    raw = re.findall(r"[a-z0-9_]+", text.lower())
    return [t for t in raw if len(t) >= 2 and t not in _STOPWORDS]


_SYN_MAP: dict[str, set[str]] = {}
for _grp in _SYNONYM_GROUPS:
    _stemmed_grp = {_stem(w) for w in _grp} | _grp
    for _w in _grp:
        _st = _stem(_w)
        _SYN_MAP.setdefault(_st, set()).update(_stemmed_grp - {_st})


def score_chunk(
    query_text,
    chunk_text,
    chunk_section,
    lease_number,
    building_name,
    floor_name,
):
    q_raw = (query_text or "").strip().lower()
    body_raw = (chunk_text or "").strip()
    if not q_raw or not body_raw:
        return {
            "score": 0.0,
            "matched_terms": [],
            "matched_synonyms": [],
            "exact_phrase": False,
        }

    sec_raw = (chunk_section or "").strip()
    meta_raw = " ".join(
        x for x in (sec_raw, lease_number or "", building_name or "", floor_name or "") if x
    )

    body_tokens = _tokenize(body_raw)
    meta_tokens = _tokenize(meta_raw)
    if not body_tokens and not meta_tokens:
        return {
            "score": 0.0,
            "matched_terms": [],
            "matched_synonyms": [],
            "exact_phrase": False,
        }

    body_stems = [_stem(t) for t in body_tokens]
    meta_stems = {_stem(t) for t in meta_tokens} | set(meta_tokens)

    tf_map: dict[str, int] = {}
    for t, st in zip(body_tokens, body_stems):
        tf_map[st] = tf_map.get(st, 0) + 1
        tf_map[t] = max(tf_map.get(t, 0), 1)

    doc_len = max(len(body_tokens), 1)
    avg_dl = 60.0
    k1 = 1.2
    b = 0.75
    norm_denom = k1 * (1.0 - b + b * (doc_len / avg_dl))

    q_tokens = _tokenize(q_raw)
    if not q_tokens:
        q_tokens = re.findall(r"[a-z0-9]+", q_raw)

    q_stems = []
    seen_q = set()
    for t in q_tokens:
        st = _stem(t)
        if st not in seen_q:
            seen_q.add(st)
            q_stems.append((t, st))

    score = 0.0
    matched_terms = []
    matched_synonyms = []

    norm_haystack = re.sub(r"\s+", " ", f"{sec_raw} {body_raw}".lower())
    norm_query = re.sub(r"\s+", " ", re.sub(r"[^a-z0-9]+", " ", q_raw)).strip()
    exact_phrase = len(norm_query) >= 4 and norm_query in norm_haystack
    if exact_phrase:
        score += 12.0

    # Score direct query terms with BM25 TF saturation + metadata/section boost
    for raw_tok, st in q_stems:
        tf = max(tf_map.get(st, 0), tf_map.get(raw_tok, 0))
        in_meta = (st in meta_stems) or (raw_tok in meta_stems)
        if tf > 0 or in_meta:
            eff_tf = tf if tf > 0 else 1
            bm25_tf = (eff_tf * (k1 + 1.0)) / (eff_tf + norm_denom)
            term_score = 4.0 * bm25_tf + (3.0 if in_meta else 0.0)
            score += term_score
            matched_terms.append(raw_tok)

    # Expand synonyms & commercial-lease phrase concepts for semantic recall
    syn_candidates: set[str] = set()
    for raw_tok, st in q_stems:
        syn_candidates.update(_SYN_MAP.get(st, set()))
    for phrase, concepts in _PHRASE_CONCEPTS.items():
        if phrase in norm_query:
            syn_candidates.update(concepts)
            syn_candidates.update(_stem(c) for c in concepts)

    direct_set = {st for _, st in q_stems} | {t for t, _ in q_stems}
    syn_candidates -= direct_set

    for syn in sorted(syn_candidates):
        tf = tf_map.get(syn, 0)
        in_meta = syn in meta_stems
        if tf > 0 or in_meta:
            eff_tf = tf if tf > 0 else 1
            bm25_tf = (eff_tf * (k1 + 1.0)) / (eff_tf + norm_denom)
            score += 2.0 * bm25_tf + (1.5 if in_meta else 0.0)
            matched_synonyms.append(syn)

    # Require at least one lexical or synonym match
    if not matched_terms and not matched_synonyms and not exact_phrase:
        score = 0.0

    return {
        "score": round(score, 3),
        "matched_terms": matched_terms[:10],
        "matched_synonyms": matched_synonyms[:10],
        "exact_phrase": exact_phrase,
    }
$$;

-- Grant caller access so EXECUTE AS CALLER tools work for Personas & WS5
GRANT SELECT ON VIEW WORKPLACE_DEV.AI.V_LEASE_CHUNKS_SEARCHABLE TO ROLE ROLE_PERSONA_BASE;
GRANT SELECT ON VIEW WORKPLACE_DEV.AI.V_LEASE_CHUNKS_SEARCHABLE TO ROLE ROLE_WS5_GOVERNANCE;
GRANT USAGE ON FUNCTION WORKPLACE_DEV.AI.FN_SCORE_LEASE_CHUNK(STRING, STRING, STRING, STRING, STRING, STRING) TO ROLE ROLE_PERSONA_BASE;
GRANT USAGE ON FUNCTION WORKPLACE_DEV.AI.FN_SCORE_LEASE_CHUNK(STRING, STRING, STRING, STRING, STRING, STRING) TO ROLE ROLE_WS5_GOVERNANCE;

-- 3. Guarded Cortex Search Service creation (auto-skips gracefully on non-billable trials)
EXECUTE IMMEDIATE $$
BEGIN
    EXECUTE IMMEDIATE '
        CREATE OR REPLACE CORTEX SEARCH SERVICE WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH
          ON CHUNK_TEXT
          PRIMARY KEY (CHUNK_ID)
          ATTRIBUTES
            LEASE_NUMBER,
            DOCUMENT_VERSION,
            IS_LATEST_VERSION,
            FILE_NAME,
            BUILDING_EXTRACTED,
            FLOOR_EXTRACTED,
            PREMISES_EXTRACTED,
            CHUNK_INDEX,
            CHUNK_SECTION,
            PARSED_AT
          WAREHOUSE = WH_WORKPLACE_APP_XS
          TARGET_LAG = ''5 minutes''
          COMMENT = ''WS4: Semantic + keyword Cortex Search index over WS3 CURATED.DT_LEASE_CHUNKS.''
        AS
        SELECT
            CHUNK_ID,
            LEASE_NUMBER,
            DOCUMENT_VERSION,
            IS_LATEST_VERSION,
            FILE_NAME,
            BUILDING_EXTRACTED,
            FLOOR_EXTRACTED,
            PREMISES_EXTRACTED,
            CHUNK_INDEX,
            CHUNK_SECTION,
            CHUNK_TEXT,
            PARSED_AT
        FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
        WHERE NULLIF(TRIM(CHUNK_TEXT), '''') IS NOT NULL
    ';

    RETURN 'CREATED WORKPLACE_DEV.AI.LEASE_CHUNKS_SEARCH';
EXCEPTION
    WHEN OTHER THEN
        RETURN 'TRIAL_SEARCH_ACTIVE (Cortex Search skipped: ' || SQLERRM || ') — using AI.FN_SCORE_LEASE_CHUNK + AI.V_LEASE_CHUNKS_SEARCHABLE.';
END;
$$;

-- 4. Smoke-test trial-native semantic-synonym + BM25 search (e.g., "CPI escalation" -> RENT_REVIEW)
SELECT
    CHUNK_ID,
    LEASE_NUMBER,
    DOCUMENT_VERSION,
    CHUNK_SECTION,
    hit:score::FLOAT AS relevance_score,
    hit:matched_terms AS matched_terms,
    hit:matched_synonyms AS matched_synonyms,
    LEFT(CHUNK_TEXT, 180) AS snippet
FROM (
    SELECT
        CHUNK_ID,
        LEASE_NUMBER,
        DOCUMENT_VERSION,
        CHUNK_SECTION,
        CHUNK_TEXT,
        WORKPLACE_DEV.AI.FN_SCORE_LEASE_CHUNK(
            'CPI escalation',
            CHUNK_TEXT,
            CHUNK_SECTION,
            LEASE_NUMBER,
            BUILDING_EXTRACTED,
            FLOOR_EXTRACTED
        ) AS hit
    FROM WORKPLACE_DEV.AI.V_LEASE_CHUNKS_SEARCHABLE
    WHERE IS_LATEST_VERSION = TRUE
)
WHERE hit:score::FLOAT > 0
ORDER BY relevance_score DESC
LIMIT 5;
