"""Deterministic SQL query lineage parser for WS4 Snowflake queries.

Extracts actual lineage directly from SQL text without inventing relationships:
  SOURCE TABLES -> QUERY / TRANSFORMATIONS -> QUERY OUTPUT (or TARGET TABLE)

Supports standard SQL (SELECT, WITH CTEs, JOIN ... ON/USING, WHERE, GROUP BY,
HAVING, ORDER BY, LIMIT), Snowflake SEMANTIC_VIEW(...), and write statements
(INSERT, MERGE, CREATE ... AS, UPDATE, DELETE).
"""

from __future__ import annotations

import re
from typing import Any

_SQL_KEYWORDS = {
    "SELECT", "FROM", "WHERE", "JOIN", "INNER", "LEFT", "RIGHT", "FULL", "OUTER",
    "CROSS", "NATURAL", "LATERAL", "ON", "USING", "GROUP", "BY", "HAVING",
    "ORDER", "LIMIT", "OFFSET", "QUALIFY", "UNION", "ALL", "INTERSECT", "EXCEPT",
    "AS", "AND", "OR", "NOT", "IN", "IS", "NULL", "TRUE", "FALSE", "CASE", "WHEN",
    "THEN", "ELSE", "END", "DISTINCT", "WITH", "OVER", "PARTITION", "ASC", "DESC",
    "NULLS", "FIRST", "LAST", "INTO", "VALUES", "SET", "MERGE", "MATCHED",
    "INSERT", "UPDATE", "DELETE", "CREATE", "REPLACE", "TABLE", "VIEW", "DYNAMIC",
    "SEMANTIC", "DIMENSIONS", "METRICS", "FACTS", "COMMENTS", "BETWEEN", "LIKE",
    "ILIKE", "RLIKE", "EXISTS", "ANY", "SOME", "CAST", "TRY_CAST",
}

_AGG_FUNCS = re.compile(
    r"\b(SUM|AVG|COUNT|COUNT_IF|MIN|MAX|ROUND|MEDIAN|STDDEV|LISTAGG|ARRAY_AGG|COALESCE|IFF|NULLIF|DATE_TRUNC|DATEDIFF)\s*\(",
    re.IGNORECASE,
)

_TOP_CLAUSES = (
    "SELECT", "FROM", "WHERE", "GROUP BY", "HAVING", "QUALIFY", "ORDER BY", "LIMIT", "OFFSET"
)


def _strip_comments(sql: str) -> str:
    """Remove -- line comments and /* */ block comments while preserving quoted strings."""
    out: list[str] = []
    i = 0
    n = len(sql)
    while i < n:
        ch = sql[i]
        if ch in ("'", '"'):
            quote = ch
            out.append(ch)
            i += 1
            while i < n:
                c = sql[i]
                out.append(c)
                if c == quote:
                    if i + 1 < n and sql[i + 1] == quote:
                        out.append(sql[i + 1])
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
        elif ch == "-" and i + 1 < n and sql[i + 1] == "-":
            while i < n and sql[i] != "\n":
                i += 1
        elif ch == "/" and i + 1 < n and sql[i + 1] == "*":
            i += 2
            while i + 1 < n and not (sql[i] == "*" and sql[i + 1] == "/"):
                i += 1
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def _split_top_level_commas(text: str) -> list[str]:
    """Split a SQL expression list by commas only at parenthesis depth 0 and outside quotes."""
    parts: list[str] = []
    buf: list[str] = []
    depth = 0
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch in ("'", '"'):
            quote = ch
            buf.append(ch)
            i += 1
            while i < n:
                c = text[i]
                buf.append(c)
                if c == quote:
                    if i + 1 < n and text[i + 1] == quote:
                        buf.append(text[i + 1])
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")" and depth > 0:
            depth -= 1
        elif ch == "," and depth == 0:
            item = "".join(buf).strip()
            if item:
                parts.append(item)
            buf = []
            i += 1
            continue
        buf.append(ch)
        i += 1
    tail = "".join(buf).strip()
    if tail:
        parts.append(tail)
    return parts


def _scan_masked(sql: str) -> str:
    """Return a same-length string where quoted literals and parenthesized content are masked with spaces."""
    chars = list(sql)
    i = 0
    n = len(chars)
    depth = 0
    while i < n:
        ch = chars[i]
        if ch in ("'", '"'):
            quote = ch
            chars[i] = " "
            i += 1
            while i < n:
                c = chars[i]
                chars[i] = " "
                if c == quote:
                    if i + 1 < n and chars[i + 1] == quote:
                        chars[i + 1] = " "
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth += 1
            chars[i] = " "
        elif ch == ")":
            if depth > 0:
                depth -= 1
            chars[i] = " "
        elif depth > 0:
            chars[i] = " "
        i += 1
    return "".join(chars)


def _extract_ctes(sql: str) -> tuple[dict[str, str], str]:
    """If sql begins with WITH, return ({cte_name_upper: cte_sql}, main_query_sql)."""
    stripped = sql.strip()
    if not re.match(r"^WITH\b", stripped, re.IGNORECASE):
        return {}, stripped

    ctes: dict[str, str] = {}
    i = len("WITH")
    n = len(stripped)
    while i < n:
        while i < n and stripped[i].isspace():
            i += 1
        if stripped[i:i + 9].upper() == "RECURSIVE" and (i + 9 == n or stripped[i + 9].isspace()):
            i += 9
            while i < n and stripped[i].isspace():
                i += 1

        m_name = re.match(r"([A-Za-z_][A-Za-z0-9_$]*)\s*(?:\([^)]*\))?\s+AS\s*\(", stripped[i:], re.IGNORECASE)
        if not m_name:
            break
        cte_name = m_name.group(1).upper()
        paren_start = i + m_name.end() - 1
        depth = 0
        j = paren_start
        while j < n:
            c = stripped[j]
            if c in ("'", '"'):
                q = c
                j += 1
                while j < n:
                    if stripped[j] == q:
                        if j + 1 < n and stripped[j + 1] == q:
                            j += 2
                            continue
                        j += 1
                        break
                    j += 1
                continue
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
                if depth == 0:
                    ctes[cte_name] = stripped[paren_start + 1:j].strip()
                    j += 1
                    break
            j += 1
        i = j
        while i < n and stripped[i].isspace():
            i += 1
        if i < n and stripped[i] == ",":
            i += 1
            continue
        break

    return ctes, stripped[i:].strip()


def _extract_top_clauses(query_sql: str) -> dict[str, str]:
    """Slice a single SELECT statement into top-level clause texts."""
    masked = _scan_masked(query_sql)
    pattern = re.compile(
        r"\b(SELECT|FROM|WHERE|GROUP\s+BY|HAVING|QUALIFY|ORDER\s+BY|LIMIT|OFFSET)\b",
        re.IGNORECASE,
    )
    hits: list[tuple[str, int, int]] = []
    for m in pattern.finditer(masked):
        kw = re.sub(r"\s+", " ", m.group(1).upper())
        hits.append((kw, m.start(), m.end()))

    clauses: dict[str, str] = {}
    for idx, (kw, _, end_pos) in enumerate(hits):
        next_start = hits[idx + 1][1] if idx + 1 < len(hits) else len(query_sql)
        body = query_sql[end_pos:next_start].strip()
        if kw in clauses:
            clauses[kw] = f"{clauses[kw]} | {body}"
        else:
            clauses[kw] = body
    return clauses


def _parse_semantic_view_call(from_text: str) -> dict[str, Any] | None:
    """Parse Snowflake SEMANTIC_VIEW(view_name DIMENSIONS ... METRICS ... FACTS ...)."""
    m = re.match(r"^SEMANTIC_VIEW\s*\((.*)\)\s*(?:(?:AS\s+)?([A-Za-z_][A-Za-z0-9_$]*))?$", from_text.strip(), re.IGNORECASE | re.DOTALL)
    if not m:
        return None
    inner = m.group(1).strip()
    alias = m.group(2)

    kw_re = re.compile(r"\b(DIMENSIONS|METRICS|FACTS|WHERE|COMMENTS)\b", re.IGNORECASE)
    hits = [(h.group(1).upper(), h.start(), h.end()) for h in kw_re.finditer(_scan_masked(inner))]
    if not hits:
        view_name = inner.strip()
        return {"view_name": view_name, "alias": alias, "dimensions": [], "metrics": [], "facts": []}

    view_name = inner[:hits[0][1]].strip()
    sections: dict[str, list[str]] = {"DIMENSIONS": [], "METRICS": [], "FACTS": []}
    for idx, (kw, _, end_pos) in enumerate(hits):
        next_pos = hits[idx + 1][1] if idx + 1 < len(hits) else len(inner)
        if kw in sections:
            sections[kw].extend(_split_top_level_commas(inner[end_pos:next_pos]))

    return {
        "view_name": view_name,
        "alias": alias,
        "dimensions": sections["DIMENSIONS"],
        "metrics": sections["METRICS"],
        "facts": sections["FACTS"],
    }


def _find_subqueries(sql_chunk: str) -> list[str]:
    """Extract parenthesized subqueries beginning with SELECT or WITH."""
    subs: list[str] = []
    i = 0
    n = len(sql_chunk)
    while i < n:
        ch = sql_chunk[i]
        if ch in ("'", '"'):
            q = ch
            i += 1
            while i < n:
                if sql_chunk[i] == q:
                    if i + 1 < n and sql_chunk[i + 1] == q:
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue
        if ch == "(":
            depth = 1
            j = i + 1
            while j < n and depth > 0:
                c = sql_chunk[j]
                if c in ("'", '"'):
                    q = c
                    j += 1
                    while j < n:
                        if sql_chunk[j] == q:
                            if j + 1 < n and sql_chunk[j + 1] == q:
                                j += 2
                                continue
                            j += 1
                            break
                        j += 1
                    continue
                if c == "(":
                    depth += 1
                elif c == ")":
                    depth -= 1
                j += 1
            inner = sql_chunk[i + 1:j - 1].strip()
            if re.match(r"^(SELECT|WITH)\b", inner, re.IGNORECASE):
                subs.append(inner)
            i = j
            continue
        i += 1
    return subs


def _clean_ident(ident: str) -> str:
    return ident.strip().strip('"')


def _parse_from_and_joins(from_text: str, cte_names: set[str]) -> tuple[list[dict[str, Any]], list[dict[str, str]]]:
    """Extract tables, aliases, and join clauses from a FROM clause."""
    tables: list[dict[str, Any]] = []
    joins: list[dict[str, str]] = []

    sv = _parse_semantic_view_call(from_text)
    if sv is not None:
        tables.append(
            {
                "name": sv["view_name"],
                "alias": sv["alias"],
                "object_type": "SEMANTIC_VIEW",
                "is_cte": False,
                "join_type": None,
                "join_condition": None,
                "semantic_dimensions": sv["dimensions"],
                "semantic_metrics": sv["metrics"],
                "semantic_facts": sv["facts"],
            }
        )
        return tables, joins

    masked = _scan_masked(from_text)
    join_re = re.compile(
        r"\b((?:INNER|LEFT(?:\s+OUTER)?|RIGHT(?:\s+OUTER)?|FULL(?:\s+OUTER)?|CROSS|NATURAL)?\s*JOIN)\b",
        re.IGNORECASE,
    )
    join_hits = [(re.sub(r"\s+", " ", m.group(1).upper()).strip(), m.start(), m.end()) for m in join_re.finditer(masked)]

    segments: list[tuple[str | None, str]] = []
    if not join_hits:
        for part in _split_top_level_commas(from_text):
            segments.append((None, part))
    else:
        first_seg = from_text[:join_hits[0][1]].strip()
        for part in _split_top_level_commas(first_seg):
            segments.append((None, part))
        for idx, (jtype, _, end_pos) in enumerate(join_hits):
            next_pos = join_hits[idx + 1][1] if idx + 1 < len(join_hits) else len(from_text)
            segments.append((jtype, from_text[end_pos:next_pos].strip()))

    ident_re = re.compile(
        r'^([A-Za-z_"][A-Za-z0-9_$".]*)(?:\s+(?:AS\s+)?([A-Za-z_][A-Za-z0-9_$]*))?',
        re.IGNORECASE,
    )
    for jtype, seg in segments:
        seg_stripped = seg.strip()
        if not seg_stripped:
            continue
        cond: str | None = None
        table_part = seg_stripped
        if jtype is not None:
            on_match = re.search(r"\b(ON|USING)\b", _scan_masked(seg_stripped), re.IGNORECASE)
            if on_match:
                table_part = seg_stripped[:on_match.start()].strip()
                cond = seg_stripped[on_match.start():].strip()

        if table_part.startswith("("):
            continue

        m = ident_re.match(table_part)
        if not m:
            continue
        tname = _clean_ident(m.group(1))
        alias = m.group(2)
        if alias and alias.upper() in _SQL_KEYWORDS:
            alias = None
        is_cte = tname.upper() in cte_names and "." not in tname
        tables.append(
            {
                "name": tname,
                "alias": alias,
                "object_type": "CTE" if is_cte else "TABLE_OR_VIEW",
                "is_cte": is_cte,
                "join_type": jtype,
                "join_condition": cond,
                "semantic_dimensions": [],
                "semantic_metrics": [],
                "semantic_facts": [],
            }
        )
        if jtype and cond:
            joins.append({"join_type": jtype, "table": tname, "alias": alias or "", "condition": cond})

    return tables, joins


def _extract_output_columns(select_text: str, sv_tables: list[dict[str, Any]]) -> list[str]:
    if not select_text:
        return []
    cols = _split_top_level_commas(select_text)
    if cols == ["*"] and sv_tables:
        out: list[str] = []
        for sv in sv_tables:
            out.extend(sv.get("semantic_dimensions") or [])
            out.extend(sv.get("semantic_metrics") or [])
            out.extend(sv.get("semantic_facts") or [])
        return out or ["*"]
    return cols


def _collect_columns_for_table(
    table_name: str,
    alias: str | None,
    sql_without_strings: str,
    single_source: bool,
    select_cols: list[str],
    sv_dims: list[str],
    sv_metrics: list[str],
) -> list[str]:
    cols: list[str] = []
    seen: set[str] = set()

    def add_col(c: str) -> None:
        clean = c.strip()
        if clean and clean.upper() not in seen and clean.upper() not in _SQL_KEYWORDS:
            seen.add(clean.upper())
            cols.append(clean)

    for c in sv_dims + sv_metrics:
        add_col(c)

    prefixes = [p for p in [alias, table_name.split(".")[-1]] if p]
    for pref in prefixes:
        for m in re.finditer(rf"\b{re.escape(pref)}\.([A-Za-z_][A-Za-z0-9_$]*|\*)", sql_without_strings, re.IGNORECASE):
            add_col(m.group(1))

    if single_source and not cols:
        for expr in select_cols:
            if expr.strip() == "*":
                add_col("*")
                continue
            _, raw_expr_only, _ = _parse_projection_alias(expr)
            expr_clean = re.sub(r"'[^']*'", " ", raw_expr_only)
            for tok in re.findall(r"\b([A-Za-z_][A-Za-z0-9_$]*)\b", expr_clean):
                if tok.upper() not in _SQL_KEYWORDS and not re.search(rf"\b{re.escape(tok)}\s*\(", expr_clean, re.IGNORECASE):
                    add_col(tok)
    return cols


def _detect_write_target(sql: str) -> tuple[str, str | None, str]:
    """Return (statement_type, target_table_or_none, remaining_select_sql)."""
    s = sql.strip().rstrip(";").strip()
    m_ins = re.match(r"^INSERT\s+(?:OVERWRITE\s+)?INTO\s+([A-Za-z0-9_.\"$]+)(?:\s*\([^)]*\))?\s*(.*)$", s, re.IGNORECASE | re.DOTALL)
    if m_ins:
        return "INSERT", _clean_ident(m_ins.group(1)), m_ins.group(2).strip()

    m_merge = re.match(r"^MERGE\s+INTO\s+([A-Za-z0-9_.\"$]+)(?:\s+(?:AS\s+)?[A-Za-z0-9_$]+)?\s+USING\s+(.*)$", s, re.IGNORECASE | re.DOTALL)
    if m_merge:
        return "MERGE", _clean_ident(m_merge.group(1)), m_merge.group(2).strip()

    m_ctas = re.match(
        r"^CREATE\s+(?:OR\s+REPLACE\s+)?(?:(?:TRANSIENT|TEMPORARY|DYNAMIC|SECURE)\s+)*(TABLE|VIEW)\s+(?:IF\s+NOT\s+EXISTS\s+)?([A-Za-z0-9_.\"$]+).*?\bAS\b\s*(.*)$",
        s,
        re.IGNORECASE | re.DOTALL,
    )
    if m_ctas:
        obj = m_ctas.group(1).upper()
        return f"CREATE_{obj}_AS", _clean_ident(m_ctas.group(2)), m_ctas.group(3).strip()

    m_upd = re.match(r"^UPDATE\s+([A-Za-z0-9_.\"$]+)\s+SET\s+(.*)$", s, re.IGNORECASE | re.DOTALL)
    if m_upd:
        return "UPDATE", _clean_ident(m_upd.group(1)), s

    m_del = re.match(r"^DELETE\s+FROM\s+([A-Za-z0-9_.\"$]+)\s*(.*)$", s, re.IGNORECASE | re.DOTALL)
    if m_del:
        return "DELETE", _clean_ident(m_del.group(1)), s

    if re.match(r"^WITH\b", s, re.IGNORECASE):
        return "WITH_SELECT", None, s
    return "SELECT", None, s


def _parse_projection_alias(expr: str) -> tuple[str, str, bool]:
    """Return (output_name, raw_expression, is_derived) for a SELECT expression."""
    s = expr.strip()
    m_as = re.match(r"^(.*?)\s+AS\s+([A-Za-z_\"][A-Za-z0-9_$\"]*)$", s, re.IGNORECASE | re.DOTALL)
    if m_as:
        raw_expr = m_as.group(1).strip()
        out_name = _clean_ident(m_as.group(2))
        is_derived = bool(re.search(r"[()+\-*/]", raw_expr))
        return out_name, raw_expr, is_derived
    # Plain qualified or unqualified column (e.g. b.BUILDING_NAME or buildings.building_name)
    m_plain = re.match(r"^(?:[A-Za-z_][A-Za-z0-9_$]*\.)?([A-Za-z_][A-Za-z0-9_$]*|\*)$", s)
    if m_plain:
        return m_plain.group(1), s, False
    is_derived = bool(re.search(r"[()+\-*/]", s))
    return s, s, is_derived


def _build_column_lineage(
    output_columns: list[str],
    source_list: list[dict[str, Any]],
    intermediate_tables: list[dict[str, Any]],
    cte_details: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    """Map each output column back to its actual source/intermediate columns & formula."""
    alias_to_source: dict[str, dict[str, Any]] = {}
    for src in source_list:
        for al in src.get("aliases") or []:
            alias_to_source[al.upper()] = src
        short = src["name"].split(".")[-1].upper()
        alias_to_source.setdefault(short, src)

    cte_by_name: dict[str, dict[str, Any]] = {}
    for it in intermediate_tables:
        cte_by_name[it["name"].upper()] = it
        for al in it.get("aliases") or []:
            cte_by_name[al.upper()] = it
    single_src = source_list[0] if len(source_list) == 1 else None

    col_lineage: list[dict[str, Any]] = []
    for raw_expr in output_columns:
        out_name, expr_only, is_derived = _parse_projection_alias(raw_expr)
        expr_no_str = re.sub(r"'[^']*'", " ", expr_only)
        matched_sources: list[dict[str, str]] = []
        matched_inters: list[dict[str, str]] = []
        seen_src: set[tuple[str, str]] = set()
        seen_int: set[tuple[str, str]] = set()

        # Check qualified references (alias.col or table.col or cte.col)
        for m in re.finditer(r"\b([A-Za-z_][A-Za-z0-9_$]*)\.([A-Za-z_][A-Za-z0-9_$]*|\*)\b", expr_no_str):
            pref, cname = m.group(1).upper(), m.group(2)
            if pref in alias_to_source:
                src = alias_to_source[pref]
                key = (src["id"], cname.upper())
                if key not in seen_src:
                    seen_src.add(key)
                    matched_sources.append({"table_id": src["id"], "table_name": src["name"], "column": cname})
                if cname != "*" and cname.upper() not in {c.upper() for c in src["columns"]}:
                    src["columns"].append(cname)
            elif pref in cte_by_name:
                it = cte_by_name[pref]
                ikey = (it["id"], cname.upper())
                if ikey not in seen_int:
                    seen_int.add(ikey)
                    matched_inters.append({"table_id": it["id"], "table_name": it["name"], "column": cname})
                # Trace CTE column back to physical source table(s) inside that CTE
                cd = cte_details.get(it["name"].upper(), {})
                cte_srcs = [s for s in source_list if s["name"].upper() in {st.upper() for st in (cd.get("source_tables") or [])}]
                matched_cte_srcs = [s for s in cte_srcs if cname.upper() in {c.upper() for c in s["columns"]}]
                for src in (matched_cte_srcs or (cte_srcs if len(cte_srcs) == 1 else [])):
                    skey = (src["id"], cname.upper())
                    if skey not in seen_src:
                        seen_src.add(skey)
                        matched_sources.append({"table_id": src["id"], "table_name": src["name"], "column": cname})
                    if cname != "*" and cname.upper() not in {c.upper() for c in src["columns"]}:
                        src["columns"].append(cname)

        # Handle unqualified CTE references (e.g. WITH base AS (...) SELECT col FROM base)
        if not matched_sources and not matched_inters and intermediate_tables:
            tokens = re.findall(r"\b([A-Za-z_][A-Za-z0-9_$]*)\b", expr_no_str)
            for tok in tokens:
                if tok.upper() in _SQL_KEYWORDS or re.search(rf"\b{re.escape(tok)}\s*\(", expr_no_str, re.IGNORECASE):
                    continue
                for it in intermediate_tables:
                    it_cols = {_parse_projection_alias(c)[0].upper(): _parse_projection_alias(c)[0] for c in (it.get("columns") or [])}
                    if tok.upper() in it_cols or len(intermediate_tables) == 1:
                        col_lbl = it_cols.get(tok.upper(), tok)
                        ikey = (it["id"], col_lbl.upper())
                        if ikey not in seen_int:
                            seen_int.add(ikey)
                            matched_inters.append({"table_id": it["id"], "table_name": it["name"], "column": col_lbl})
                        if col_lbl.upper() not in it_cols and len(intermediate_tables) == 1:
                            it["columns"].append(col_lbl)
                        cd = cte_details.get(it["name"].upper(), {})
                        cte_srcs = [s for s in source_list if s["name"].upper() in {st.upper() for st in (cd.get("source_tables") or [])}]
                        matched_cte_srcs = [s for s in cte_srcs if tok.upper() in {c.upper() for c in s["columns"]}]
                        for src in (matched_cte_srcs or (cte_srcs if len(cte_srcs) == 1 else [])):
                            skey = (src["id"], tok.upper())
                            if skey not in seen_src:
                                seen_src.add(skey)
                                matched_sources.append({"table_id": src["id"], "table_name": src["name"], "column": tok})
                            if tok.upper() not in {c.upper() for c in src["columns"]}:
                                src["columns"].append(tok)

        # Handle SEMANTIC_VIEW(view DIMENSIONS a.b METRICS c.d) or single-source unqualified columns
        if not matched_sources and single_src is not None:
            if single_src["object_type"] == "SEMANTIC_VIEW":
                col_token = expr_only.strip()
                if col_token:
                    matched_sources.append({"table_id": single_src["id"], "table_name": single_src["name"], "column": col_token})
            else:
                tokens = re.findall(r"\b([A-Za-z_][A-Za-z0-9_$]*)\b", expr_no_str)
                for tok in tokens:
                    if tok.upper() in _SQL_KEYWORDS or re.search(rf"\b{re.escape(tok)}\s*\(", expr_no_str, re.IGNORECASE):
                        continue
                    key = (single_src["id"], tok.upper())
                    if key not in seen_src:
                        seen_src.add(key)
                        matched_sources.append({"table_id": single_src["id"], "table_name": single_src["name"], "column": tok})
                    if tok.upper() not in {c.upper() for c in single_src["columns"]}:
                        single_src["columns"].append(tok)
                if not matched_sources and expr_only.strip() == "*":
                    matched_sources.append({"table_id": single_src["id"], "table_name": single_src["name"], "column": "*"})

        col_lineage.append(
            {
                "output_col": out_name,
                "expression": expr_only,
                "is_derived": is_derived,
                "sources": matched_sources,
                "intermediates": matched_inters,
            }
        )
    return col_lineage


def parse_sql_lineage(sql: str) -> dict[str, Any]:
    """Parse a SQL statement into structured, non-invented lineage metadata."""
    cleaned = _strip_comments(sql or "").strip().rstrip(";").strip()
    if not cleaned:
        raise ValueError("SQL query is empty.")

    stmt_type, target_table, body_sql = _detect_write_target(cleaned)
    ctes, main_sql = _extract_ctes(body_sql)
    cte_names = set(ctes.keys())

    # Collect clauses across main query + CTEs + subqueries
    select_blocks: list[tuple[str, str]] = [("MAIN", main_sql)]
    for cname, csql in ctes.items():
        select_blocks.append((f"CTE:{cname}", csql))
    for sub in _find_subqueries(main_sql):
        select_blocks.append(("SUBQUERY", sub))

    raw_tables: list[dict[str, Any]] = []
    joins: list[dict[str, str]] = []
    filters: list[str] = []
    group_bys: list[str] = []
    order_bys: list[str] = []
    limits: list[str] = []
    output_columns: list[str] = []
    main_clauses: dict[str, str] = {}
    cte_details: dict[str, dict[str, Any]] = {}

    for scope, block_sql in select_blocks:
        # Handle UNION ALL / UNION splits cleanly
        branches = re.split(r"\bUNION(?:\s+ALL)?\b", block_sql, flags=re.IGNORECASE)
        for b_idx, branch in enumerate(branches):
            clauses = _extract_top_clauses(branch.strip())
            if scope == "MAIN" and b_idx == 0:
                main_clauses = clauses
            from_txt = clauses.get("FROM", "")
            branch_tables: list[dict[str, Any]] = []
            if from_txt:
                tbls, jns = _parse_from_and_joins(from_txt, cte_names)
                branch_single = len([x for x in tbls if not x.get("is_cte")]) == 1
                for t in tbls:
                    t["scope"] = scope
                    scope_usage: list[str] = []
                    if not t.get("is_cte"):
                        t_tokens = [p for p in [t.get("alias"), t["name"].split(".")[-1], t["name"]] if p]
                        for c_kw, c_body in clauses.items():
                            if c_kw == "FROM":
                                continue
                            if t["object_type"] == "SEMANTIC_VIEW" and c_kw == "SELECT":
                                scope_usage.append("SELECT")
                                continue
                            if branch_single or any(re.search(rf"\b{re.escape(tok)}\.", c_body, re.IGNORECASE) for tok in t_tokens):
                                scope_usage.append(c_kw)
                    t["scope_usage"] = scope_usage
                    branch_tables.append(t)
                raw_tables.extend(branch_tables)
                joins.extend(jns)

            if scope.startswith("CTE:"):
                cname = scope.split(":", 1)[1]
                entry = cte_details.setdefault(
                    cname,
                    {"name": cname, "source_tables": [], "operations": [], "columns": []},
                )
                for t in branch_tables:
                    if not t.get("is_cte") and t["name"] not in entry["source_tables"]:
                        entry["source_tables"].append(t["name"])
                    if t.get("join_type") and t.get("join_condition"):
                        op = f"{t['join_type']} {t['name']} {t['join_condition']}"
                        if op not in entry["operations"]:
                            entry["operations"].append(op)
                for flt_kw in ("WHERE", "HAVING", "QUALIFY"):
                    if clauses.get(flt_kw):
                        entry["operations"].append(f"{flt_kw}: {clauses[flt_kw]}")
                if clauses.get("GROUP BY"):
                    entry["operations"].append(f"GROUP BY {clauses['GROUP BY']}")
                if clauses.get("SELECT") and not entry["columns"]:
                    entry["columns"] = _extract_output_columns(clauses["SELECT"], [])

            if scope == "MAIN" and clauses.get("SELECT") and not output_columns:
                sv_list = [t for t in raw_tables if t.get("object_type") == "SEMANTIC_VIEW"]
                output_columns = _extract_output_columns(clauses["SELECT"], sv_list)
            for flt_kw in ("WHERE", "HAVING", "QUALIFY"):
                if clauses.get(flt_kw):
                    filters.append(f"{flt_kw}: {clauses[flt_kw]}")
            if clauses.get("GROUP BY"):
                group_bys.extend(_split_top_level_commas(clauses["GROUP BY"]))
            if clauses.get("ORDER BY"):
                order_bys.extend(_split_top_level_commas(clauses["ORDER BY"]))
            if clauses.get("LIMIT"):
                limits.append(clauses["LIMIT"])

    # Collect CTE aliases (e.g. FROM base o -> alias 'o' belongs to CTE 'BASE')
    cte_aliases: dict[str, list[str]] = {}
    for t in raw_tables:
        if t.get("is_cte") and t.get("alias"):
            ckey = t["name"].upper()
            al = t["alias"]
            cte_aliases.setdefault(ckey, [])
            if al not in cte_aliases[ckey]:
                cte_aliases[ckey].append(al)

    # Deduplicate physical source tables (exclude CTE internal references)
    physical_by_key: dict[str, dict[str, Any]] = {}
    sql_no_strings = re.sub(r"'[^']*'", " ", cleaned)
    for t in raw_tables:
        if t.get("is_cte"):
            continue
        key = t["name"].upper()
        if key not in physical_by_key:
            physical_by_key[key] = {
                "name": t["name"],
                "aliases": [],
                "object_type": t["object_type"],
                "usage": [],
                "columns": [],
                "join_conditions": [],
                "scopes": [],
                "semantic_dimensions": list(t.get("semantic_dimensions") or []),
                "semantic_metrics": list(t.get("semantic_metrics") or []),
            }
        entry = physical_by_key[key]
        if t.get("scope") and t["scope"] not in entry["scopes"]:
            entry["scopes"].append(t["scope"])
        if t.get("alias") and t["alias"] not in entry["aliases"]:
            entry["aliases"].append(t["alias"])
        if t.get("join_type"):
            if t["join_type"] not in entry["usage"]:
                entry["usage"].append(t["join_type"])
        elif "FROM" not in entry["usage"]:
            entry["usage"].append("FROM")
        for su in t.get("scope_usage") or []:
            if su not in entry["usage"]:
                entry["usage"].append(su)
        if t.get("join_condition") and t["join_condition"] not in entry["join_conditions"]:
            entry["join_conditions"].append(t["join_condition"])

    single_source = len(physical_by_key) == 1
    source_list = list(physical_by_key.values())
    for idx, entry in enumerate(source_list):
        entry["id"] = f"src-{idx}"
        alias = entry["aliases"][0] if entry["aliases"] else None
        entry["columns"] = _collect_columns_for_table(
            entry["name"],
            alias,
            sql_no_strings,
            single_source,
            output_columns,
            entry["semantic_dimensions"],
            entry["semantic_metrics"],
        )

    # Detect actual transformations / aggregations present in SQL
    agg_funcs_found: list[str] = []
    for m in _AGG_FUNCS.finditer(sql_no_strings):
        fn = m.group(1).upper()
        if fn not in agg_funcs_found:
            agg_funcs_found.append(fn)

    transformations: list[dict[str, Any]] = []
    if joins:
        transformations.append(
            {
                "id": f"proc-{len(transformations)}",
                "kind": "JOINS",
                "items": [f"{j['join_type']} {j['table']} {j['condition']}".strip() for j in joins],
            }
        )
    if filters:
        transformations.append({"id": f"proc-{len(transformations)}", "kind": "FILTERS", "items": filters})
    if group_bys or agg_funcs_found:
        agg_items: list[str] = []
        if agg_funcs_found:
            agg_items.append(f"Functions: {', '.join(agg_funcs_found)}")
        if group_bys:
            agg_items.append(f"GROUP BY {', '.join(group_bys)}")
        transformations.append({"id": f"proc-{len(transformations)}", "kind": "AGGREGATION", "items": agg_items})
    if order_bys or limits:
        ord_items: list[str] = []
        if order_bys:
            ord_items.append(f"ORDER BY {', '.join(order_bys)}")
        if limits:
            ord_items.append(f"LIMIT {', '.join(limits)}")
        transformations.append({"id": f"proc-{len(transformations)}", "kind": "SORT_LIMIT", "items": ord_items})
    if not transformations:
        transformations.append(
            {
                "id": "proc-0",
                "kind": "PROJECTION",
                "items": [f"{stmt_type}: {', '.join(output_columns[:4]) or '*'}"],
            }
        )

    intermediate_tables: list[dict[str, Any]] = []
    for idx, cname in enumerate(ctes.keys()):
        cd = cte_details.get(cname, {"name": cname, "source_tables": [], "operations": [], "columns": []})
        inter_col_items = [
            {"name": _parse_projection_alias(c)[0], "expression": _parse_projection_alias(c)[1], "is_derived": _parse_projection_alias(c)[2]}
            for c in (cd["columns"] or [])
        ]
        intermediate_tables.append(
            {
                "id": f"int-{idx}",
                "name": cd["name"],
                "kind": "CTE",
                "aliases": cte_aliases.get(cname.upper(), []),
                "source_tables": cd["source_tables"],
                "operations": cd["operations"],
                "columns": cd["columns"],
                "column_items": inter_col_items,
            }
        )

    # Build deterministic directed edges across stages:
    # Source Tables -> Query Processing -> Intermediate Tables (if any) -> Final Output
    edges: list[dict[str, str]] = []
    seen_edges: set[tuple[str, str]] = set()

    def add_edge(src_id: str, dst_id: str) -> None:
        if (src_id, dst_id) not in seen_edges:
            seen_edges.add((src_id, dst_id))
            edges.append({"from": src_id, "to": dst_id})

    for src in source_list:
        matched_proc = False
        for tx in transformations:
            kind = tx["kind"]
            if kind == "JOINS":
                # Connect source tables involved in joins or FROM of joined block
                if any("JOIN" in u for u in src["usage"]) or "FROM" in src["usage"]:
                    add_edge(src["id"], tx["id"])
                    matched_proc = True
            elif kind == "FILTERS":
                if any(u in ("WHERE", "HAVING", "QUALIFY") for u in src["usage"]) or single_source:
                    add_edge(src["id"], tx["id"])
                    matched_proc = True
            elif kind == "AGGREGATION":
                if any(u in ("SELECT", "GROUP BY") for u in src["usage"]) or single_source:
                    add_edge(src["id"], tx["id"])
                    matched_proc = True
            elif kind in ("SORT_LIMIT", "PROJECTION"):
                if not matched_proc or len(transformations) == 1:
                    add_edge(src["id"], tx["id"])
                    matched_proc = True
        if not matched_proc and transformations:
            add_edge(src["id"], transformations[0]["id"])

    if intermediate_tables:
        for tx in transformations:
            for inter in intermediate_tables:
                add_edge(tx["id"], inter["id"])
        for inter in intermediate_tables:
            add_edge(inter["id"], "out-0")
    else:
        for tx in transformations:
            add_edge(tx["id"], "out-0")

    column_lineage = _build_column_lineage(output_columns, source_list, intermediate_tables, cte_details)
    output_column_items = [
        {
            "name": c["output_col"],
            "expression": c["expression"],
            "is_derived": c["is_derived"],
        }
        for c in column_lineage
    ]

    if target_table:
        output_info: dict[str, Any] = {
            "id": "out-0",
            "kind": "TARGET_TABLE",
            "label": target_table,
            "operation": stmt_type,
            "columns": output_columns,
            "column_items": output_column_items,
        }
    else:
        output_info = {
            "id": "out-0",
            "kind": "QUERY_OUTPUT",
            "label": "Query Result Set",
            "operation": stmt_type,
            "columns": output_columns or ["*"],
            "column_items": output_column_items or [{"name": "*", "expression": "*", "is_derived": False}],
        }

    return {
        "statement_type": stmt_type,
        "sql": cleaned,
        "source_tables": source_list,
        "ctes": list(ctes.keys()),
        "intermediate_tables": intermediate_tables,
        "joins": joins,
        "filters": filters,
        "aggregations": {"functions": agg_funcs_found, "group_by": group_bys},
        "transformations": transformations,
        "edges": edges,
        "output": output_info,
        "column_lineage": column_lineage,
    }


_SAFE_SF_IDENT = re.compile(r'^[A-Za-z0-9_.$"]+$')


def _short_sf_type(raw_type: str | None) -> str:
    if not raw_type:
        return ""
    s = str(raw_type).strip()
    s = re.sub(r"VARCHAR\(\d+\)", "VARCHAR", s, flags=re.IGNORECASE)
    s = re.sub(r"TIMESTAMP_NTZ\(\d+\)", "TIMESTAMP_NTZ", s, flags=re.IGNORECASE)
    s = re.sub(r"TIMESTAMP_LTZ\(\d+\)", "TIMESTAMP_LTZ", s, flags=re.IGNORECASE)
    s = re.sub(r"TIMESTAMP_TZ\(\d+\)", "TIMESTAMP_TZ", s, flags=re.IGNORECASE)
    return s


def _resolve_candidate_names(raw_name: str) -> list[str]:
    clean = raw_name.strip().strip("`")
    parts = [p for p in clean.split(".") if p]
    candidates: list[str] = []
    if len(parts) >= 3:
        candidates.append(clean)
    elif len(parts) == 2:
        if parts[0].upper() == "INFORMATION_SCHEMA":
            candidates.append(f"WORKPLACE_DEV.{clean}")
        else:
            candidates.append(f"WORKPLACE_DEV.{clean}")
            candidates.append(clean)
    elif len(parts) == 1:
        for schema in ("SEMANTIC", "REFERENCE", "CURATED", "RAW", "AI", "GOVERNANCE"):
            candidates.append(f"WORKPLACE_DEV.{schema}.{clean}")
        candidates.append(clean)
    return [c for c in candidates if _SAFE_SF_IDENT.match(c)]


def enrich_lineage_with_snowflake(
    lineage: dict[str, Any],
    conn: Any,
    query_columns: list[str] | None = None,
    row_count: int | None = None,
    query_id: str | None = None,
) -> dict[str, Any]:
    """Enrich parsed SQL lineage with real live Snowflake catalog, columns, types, and Semantic View metadata."""
    enriched = dict(lineage)
    enriched["snowflake_verified"] = False
    sf_errors: list[str] = []

    table_catalog: dict[str, dict[str, Any]] = {}
    dt_catalog: dict[str, dict[str, Any]] = {}

    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT TABLE_CATALOG, TABLE_SCHEMA, TABLE_NAME, TABLE_TYPE, ROW_COUNT, COMMENT
                FROM WORKPLACE_DEV.INFORMATION_SCHEMA.TABLES
                WHERE TABLE_SCHEMA IN ('RAW', 'CURATED', 'REFERENCE', 'SEMANTIC', 'AI', 'GOVERNANCE')
                """
            )
            for db, sch, tbl, ttype, rcnt, cmt in cur.fetchall():
                fqn = f"{db}.{sch}.{tbl}".upper()
                table_catalog[fqn] = {
                    "fqn": f"{db}.{sch}.{tbl}",
                    "table_type": str(ttype or "TABLE"),
                    "row_count": int(rcnt) if rcnt is not None else None,
                    "comment": str(cmt or ""),
                }

            try:
                cur.execute("SHOW DYNAMIC TABLES IN DATABASE WORKPLACE_DEV")
                scols = [d[0].lower() for d in cur.description]
                for row in cur.fetchall():
                    rm = dict(zip(scols, row))
                    fqn = f"{rm.get('database_name')}.{rm.get('schema_name')}.{rm.get('name')}".upper()
                    dt_catalog[fqn] = {
                        "fqn": f"{rm.get('database_name')}.{rm.get('schema_name')}.{rm.get('name')}",
                        "table_type": "DYNAMIC_TABLE",
                        "row_count": int(rm["rows"]) if rm.get("rows") is not None else None,
                        "target_lag": str(rm.get("target_lag") or ""),
                        "refresh_mode": str(rm.get("refresh_mode") or ""),
                        "comment": str(rm.get("comment") or ""),
                    }
            except Exception:
                pass

            def _describe_relation(raw_name: str) -> tuple[str | None, list[dict[str, str]]]:
                for cand in _resolve_candidate_names(raw_name):
                    try:
                        cur.execute(f"DESCRIBE TABLE {cand}")
                        dcols = [(str(r[0]), _short_sf_type(str(r[1]))) for r in cur.fetchall() if r and r[0]]
                        if dcols:
                            return cand, [{"name": n, "type": t} for n, t in dcols]
                    except Exception:
                        continue
                return None, []

            def _describe_semantic_view(raw_name: str) -> tuple[str | None, dict[str, Any]]:
                for cand in _resolve_candidate_names(raw_name):
                    try:
                        cur.execute(f"DESCRIBE SEMANTIC VIEW {cand}")
                        scols = [d[0] for d in cur.description]
                        rows = [dict(zip(scols, r)) for r in cur.fetchall()]
                        if not rows:
                            continue
                        entities: dict[str, dict[str, Any]] = {}
                        rels: list[dict[str, Any]] = []
                        fields: dict[str, dict[str, str]] = {}
                        sv_comment = ""
                        for r in rows:
                            okind = str(r.get("object_kind") or "").upper()
                            oname = str(r.get("object_name") or "")
                            parent = str(r.get("parent_entity") or "")
                            prop = str(r.get("property") or "").upper()
                            val = str(r.get("property_value") or "")
                            if not okind and prop == "COMMENT":
                                sv_comment = val
                            elif okind == "TABLE":
                                ent = entities.setdefault(oname.upper(), {"logical_name": oname})
                                ent[prop] = val
                            elif okind == "RELATIONSHIP":
                                rel_obj = next((x for x in rels if x["name"] == oname), None)
                                if rel_obj is None:
                                    rel_obj = {"name": oname}
                                    rels.append(rel_obj)
                                rel_obj[prop] = val
                            elif okind in ("DIMENSION", "METRIC", "FACT"):
                                key = f"{parent}.{oname}".lower() if parent else oname.lower()
                                fobj = fields.setdefault(key, {"kind": okind, "entity": parent, "name": oname})
                                fobj[prop] = val
                        base_tables: list[str] = []
                        for ent in entities.values():
                            db_n = ent.get("BASE_TABLE_DATABASE_NAME")
                            sc_n = ent.get("BASE_TABLE_SCHEMA_NAME")
                            tb_n = ent.get("BASE_TABLE_NAME")
                            if db_n and sc_n and tb_n:
                                base_tables.append(f"{db_n}.{sc_n}.{tb_n}")
                        return cand, {
                            "comment": sv_comment,
                            "base_tables": base_tables,
                            "relationships": rels,
                            "fields": fields,
                        }
                    except Exception:
                        continue
                return None, {}

            sv_field_lookup: dict[str, dict[str, Any]] = {}
            all_real_cols_by_src: dict[str, dict[str, str]] = {}

            for src in enriched.get("source_tables") or []:
                raw_name = str(src.get("name") or "")
                fqn_upper = raw_name.upper()
                cat_info = dt_catalog.get(fqn_upper) or table_catalog.get(fqn_upper)
                if not cat_info:
                    for cand in _resolve_candidate_names(raw_name):
                        cu = cand.upper()
                        if cu in dt_catalog or cu in table_catalog:
                            cat_info = dt_catalog.get(cu) or table_catalog.get(cu)
                            src["resolved_name"] = cat_info["fqn"]
                            break
                if cat_info:
                    src["snowflake_object_type"] = cat_info["table_type"]
                    src["row_count"] = cat_info.get("row_count")
                    src["comment"] = cat_info.get("comment") or ""
                    if cat_info.get("target_lag"):
                        src["target_lag"] = cat_info["target_lag"]

                if src.get("object_type") == "SEMANTIC_VIEW" or (
                    len(raw_name.split(".")) >= 2 and raw_name.split(".")[-1].upper().startswith("SV_")
                ):
                    resolved_sv, sv_meta = _describe_semantic_view(raw_name)
                    if resolved_sv:
                        enriched["snowflake_verified"] = True
                        src["resolved_name"] = resolved_sv
                        src["snowflake_object_type"] = "SEMANTIC VIEW"
                        src["comment"] = sv_meta.get("comment") or src.get("comment") or ""
                        src["base_tables"] = sv_meta.get("base_tables") or []
                        src["relationships"] = [
                            f"{r.get('TABLE', '')} -> {r.get('REF_TABLE', '')} ({r.get('FOREIGN_KEY', '')} = {r.get('REF_KEY', '')})"
                            for r in (sv_meta.get("relationships") or [])
                        ]
                        sv_fields = sv_meta.get("fields") or {}
                        sv_field_lookup[src["id"]] = sv_fields
                        # Enrich queried columns on Semantic View with real Snowflake types & metric formulas
                        col_items: list[dict[str, Any]] = []
                        for c in src.get("columns") or []:
                            finfo = sv_fields.get(c.lower()) or sv_fields.get(c.split(".")[-1].lower())
                            if finfo:
                                col_items.append(
                                    {
                                        "name": c,
                                        "type": _short_sf_type(finfo.get("DATA_TYPE")),
                                        "kind": finfo.get("kind", ""),
                                        "expression": finfo.get("EXPRESSION", ""),
                                        "is_derived": finfo.get("kind") == "METRIC",
                                    }
                                )
                            else:
                                col_items.append({"name": c, "type": "", "is_derived": False})
                        src["column_items"] = col_items
                else:
                    resolved_rel, sf_cols = _describe_relation(raw_name)
                    if resolved_rel and sf_cols:
                        enriched["snowflake_verified"] = True
                        src["resolved_name"] = resolved_rel
                        if not src.get("snowflake_object_type"):
                            src["snowflake_object_type"] = (
                                "SYSTEM VIEW" if "INFORMATION_SCHEMA" in resolved_rel.upper() else "TABLE / VIEW"
                            )
                        real_map = {c["name"].upper(): c["type"] for c in sf_cols}
                        real_canon = {c["name"].upper(): c["name"] for c in sf_cols}
                        all_real_cols_by_src[src["id"]] = real_map
                        src["snowflake_all_columns_count"] = len(sf_cols)

                        # Keep only genuinely existing columns from Snowflake; expand '*' to actual columns (capped cleanly)
                        existing_cols = [c for c in (src.get("columns") or []) if c != "*" and c.upper() in real_map]
                        if not existing_cols:
                            if query_columns and len(enriched.get("source_tables") or []) == 1:
                                existing_cols = [
                                    real_canon.get(qc.upper(), qc) for qc in query_columns if qc.upper() in real_map
                                ]
                            if not existing_cols:
                                existing_cols = [c["name"] for c in sf_cols[:14]]
                        else:
                            existing_cols = [real_canon.get(c.upper(), c) for c in existing_cols]

                        src["columns"] = existing_cols
                        src["column_items"] = [
                            {"name": c, "type": real_map.get(c.upper(), ""), "is_derived": False}
                            for c in existing_cols
                        ]

                        # For Snowflake Views, also fetch verified upstream objects via GET_OBJECT_REFERENCES
                        if src.get("snowflake_object_type") == "VIEW":
                            parts = resolved_rel.split(".")
                            if len(parts) == 3 and all(_SAFE_SF_IDENT.match(p) for p in parts):
                                try:
                                    cur.execute(
                                        f"SELECT REFERENCED_DATABASE_NAME, REFERENCED_SCHEMA_NAME, REFERENCED_OBJECT_NAME, REFERENCED_OBJECT_TYPE "
                                        f"FROM TABLE(GET_OBJECT_REFERENCES(DATABASE_NAME=>'{parts[0]}', SCHEMA_NAME=>'{parts[1]}', OBJECT_NAME=>'{parts[2]}'))"
                                    )
                                    src["upstream_objects"] = [
                                        f"{r[0]}.{r[1]}.{r[2]} ({r[3]})" for r in cur.fetchall()
                                    ]
                                except Exception:
                                    pass

            # Enrich column_lineage expressions & types from Semantic View / DESCRIBE TABLE
            col_lineage = enriched.get("column_lineage") or []
            out = dict(enriched.get("output") or {})
            if query_columns and out.get("columns") == ["*"]:
                # Real columns returned by Snowflake for SELECT *
                new_cl: list[dict[str, Any]] = []
                new_out_items: list[dict[str, Any]] = []
                single_src = (enriched.get("source_tables") or [None])[0] if len(enriched.get("source_tables") or []) == 1 else None
                for qc in query_columns:
                    matched_srcs = []
                    dtype = ""
                    if single_src and qc.upper() in all_real_cols_by_src.get(single_src["id"], {}):
                        matched_srcs.append({"table_id": single_src["id"], "table_name": single_src["name"], "column": qc})
                        dtype = all_real_cols_by_src[single_src["id"]][qc.upper()]
                    new_cl.append(
                        {
                            "output_col": qc,
                            "expression": qc,
                            "is_derived": False,
                            "data_type": dtype,
                            "sources": matched_srcs,
                            "intermediates": [],
                        }
                    )
                    new_out_items.append({"name": qc, "expression": qc, "is_derived": False, "type": dtype})
                enriched["column_lineage"] = new_cl
                out["columns"] = list(query_columns)
                out["column_items"] = new_out_items
            else:
                out_items = out.get("column_items") or []
                for idx, entry in enumerate(col_lineage):
                    # Apply real Snowflake metric formula & data_type if from a Semantic View
                    for sref in entry.get("sources") or []:
                        sv_fields = sv_field_lookup.get(sref["table_id"])
                        if sv_fields:
                            finfo = sv_fields.get(sref["column"].lower()) or sv_fields.get(
                                sref["column"].split(".")[-1].lower()
                            )
                            if finfo:
                                entry["data_type"] = _short_sf_type(finfo.get("DATA_TYPE"))
                                if finfo.get("EXPRESSION"):
                                    entry["expression"] = finfo["EXPRESSION"]
                                if finfo.get("kind") == "METRIC":
                                    entry["is_derived"] = True
                                if idx < len(out_items):
                                    out_items[idx]["type"] = entry.get("data_type", "")
                                    out_items[idx]["is_derived"] = entry["is_derived"]
                                    out_items[idx]["expression"] = entry["expression"]
                        elif sref["table_id"] in all_real_cols_by_src:
                            dt = all_real_cols_by_src[sref["table_id"]].get(sref["column"].upper(), "")
                            if dt and not entry.get("data_type"):
                                entry["data_type"] = dt
                                if idx < len(out_items) and not entry.get("is_derived"):
                                    out_items[idx]["type"] = dt

                # Filter out any bogus source column references that don't actually exist in Snowflake
                for entry in col_lineage:
                    valid_srcs = []
                    for sref in entry.get("sources") or []:
                        rm = all_real_cols_by_src.get(sref["table_id"])
                        if rm is None or sref["column"].upper() in rm:
                            valid_srcs.append(sref)
                    entry["sources"] = valid_srcs

            if row_count is not None:
                out["row_count"] = row_count
            if query_id:
                out["query_id"] = query_id
            enriched["output"] = out

            # Additive WS2 mapping provenance enrichment (only when query touches SEMANTIC or REFERENCE)
            touches_ws2 = any(
                ".SEMANTIC." in str(s.get("resolved_name") or s.get("name") or "").upper()
                or ".REFERENCE." in str(s.get("resolved_name") or s.get("name") or "").upper()
                for s in (enriched.get("source_tables") or [])
            )
            if touches_ws2:
                try:
                    try:
                        cur.execute(
                            """
                            SELECT *
                            FROM WORKPLACE_DEV.REFERENCE.V_LOCATION_CROSSWALK_LINEAGE
                            ORDER BY SOURCE_SYSTEM, SOURCE_CODE
                            LIMIT 50
                            """
                        )
                    except Exception:
                        cur.execute(
                            """
                            SELECT
                                SOURCE_SYSTEM,
                                SOURCE_CODE,
                                PROPOSED_BUILDING_ID   AS BUILDING_ID,
                                PROPOSED_BUILDING_NAME AS BUILDING_NAME,
                                PROPOSED_FLOOR_ID      AS FLOOR_ID,
                                PROPOSED_FLOOR_NAME    AS FLOOR_NAME,
                                CONFIDENCE_SCORE,
                                MATCH_METHOD,
                                APPROVAL_STATUS,
                                REVIEWED_BY,
                                REVIEWED_AT,
                                NOTES                  AS REVIEW_NOTES
                            FROM WORKPLACE_DEV.REFERENCE.V_CROSSWALK_APPROVAL_QUEUE
                            ORDER BY SOURCE_SYSTEM, SOURCE_CODE
                            LIMIT 50
                            """
                        )
                    lcols = [d[0].lower() for d in cur.description]
                    lrows = [dict(zip(lcols, r)) for r in cur.fetchall()]
                    if lrows:
                        from ws2_confidence import evaluate_candidate
                        cur.execute("SELECT BUILDING_ID, IS_ACTIVE FROM WORKPLACE_DEV.REFERENCE.BUILDINGS")
                        bldg_meta = {r[0]: bool(r[1]) for r in cur.fetchall()}
                        cur.execute("SELECT FLOOR_ID, BUILDING_ID, IS_ACTIVE FROM WORKPLACE_DEV.REFERENCE.FLOORS")
                        flr_meta = {r[0]: (r[1], bool(r[2])) for r in cur.fetchall()}
                        pair_counts: dict[tuple[str, str], int] = {}
                        for lr in lrows:
                            bid = lr.get("building_id")
                            fid = lr.get("floor_id")
                            if bid and fid:
                                pair_counts[(bid, fid)] = pair_counts.get((bid, fid), 0) + 1

                        for lr in lrows:
                            if lr.get("confidence_score") is not None:
                                lr["confidence_score"] = float(lr["confidence_score"])
                            for k in ("source_validation_score", "mapping_validation_score", "consistency_score", "semantic_validation_score"):
                                if lr.get(k) is not None:
                                    lr[k] = float(lr[k])
                            if lr.get("reviewed_at") is not None:
                                lr["reviewed_at"] = str(lr["reviewed_at"])
                            if isinstance(lr.get("validation_details"), str):
                                try:
                                    import json as _json
                                    lr["validation_details"] = _json.loads(lr["validation_details"])
                                except Exception:
                                    pass
                            bid = lr.get("building_id")
                            fid = lr.get("floor_id")
                            f_info = flr_meta.get(fid) if fid else None
                            ev = evaluate_candidate(
                                source_system=lr.get("source_system"),
                                source_code=lr.get("source_code"),
                                source_building_name=lr.get("building_name"),
                                source_floor_name=lr.get("floor_name"),
                                proposed_building_id=bid,
                                proposed_floor_id=fid,
                                match_method=lr.get("match_method"),
                                building_exists=bool(bid and bid in bldg_meta),
                                building_active=bool(bid and bldg_meta.get(bid)),
                                floor_exists=f_info is not None,
                                floor_active=bool(f_info and f_info[1]),
                                floor_belongs_to_building=bool(f_info and bid and f_info[0] == bid),
                                cross_source_support_count=pair_counts.get((bid, fid), 0) if (bid and fid) else 0,
                            )
                            lr["evaluation"] = ev.to_dict()

                        # Scope mappings to the views and building/floor filters actually used in this query
                        tbl_names_upper = " ".join(
                            str(s.get("resolved_name") or s.get("name") or "").upper()
                            for s in (enriched.get("source_tables") or [])
                        )
                        is_util_only = ("SV_UTILISATION" in tbl_names_upper or "OCCUPANCY" in tbl_names_upper) and (
                            "SV_LEASING" not in tbl_names_upper and "SV_WORKPLACE" not in tbl_names_upper and "LEASE" not in tbl_names_upper
                        )
                        is_lease_only = ("SV_LEASING" in tbl_names_upper or "LEASE" in tbl_names_upper) and (
                            "SV_UTILISATION" not in tbl_names_upper and "SV_WORKPLACE" not in tbl_names_upper and "OCCUPANCY" not in tbl_names_upper
                        )
                        if is_util_only:
                            lrows = [r for r in lrows if (r.get("source_system") or "").upper() in {"DESK_INVENTORY", "SENSOR_READING", "SPACE_MASTER"}]
                        elif is_lease_only:
                            lrows = [r for r in lrows if (r.get("source_system") or "").upper() in {"LEASE_RECORDS", "LEASE_PDF_PARSED"}]

                        sql_upper = str(enriched.get("sql") or "").upper()
                        b_matches = [
                            r for r in lrows
                            if (r.get("building_name") and r["building_name"].upper() in sql_upper)
                            or (r.get("building_id") and r["building_id"].upper() in sql_upper)
                        ]
                        if b_matches:
                            lrows = b_matches
                        f_matches = [
                            r for r in lrows
                            if (r.get("floor_name") and r["floor_name"].upper() in sql_upper)
                            or (r.get("floor_id") and r["floor_id"].upper() in sql_upper)
                        ]
                        if f_matches:
                            lrows = f_matches

                        enriched["ws2_mapping_lineage"] = {
                            "available": bool(lrows),
                            "used_in_query": bool(lrows),
                            "status": "OK" if lrows else "No WS2 crosswalk mappings matched this query's scope.",
                            "validation_version": (lrows[0].get("validation_version") if lrows else None) or "ws2_confidence_v2",
                            "mappings": lrows,
                        }
                    else:
                        enriched["ws2_mapping_lineage"] = {
                            "available": False,
                            "used_in_query": False,
                            "status": "No WS2 crosswalk mappings found.",
                            "mappings": [],
                        }
                except Exception as ws2_exc:
                    enriched["ws2_mapping_lineage"] = {
                        "available": False,
                        "used_in_query": False,
                        "status": f"mapping provenance unavailable: {ws2_exc}",
                        "mappings": [],
                    }
            else:
                enriched["ws2_mapping_lineage"] = {
                    "available": False,
                    "used_in_query": False,
                    "status": "WS2 crosswalk mappings / approvals are not used in this query.",
                    "mappings": [],
                }

    except Exception as exc:
        sf_errors.append(str(exc))
    if sf_errors:
        enriched["snowflake_notes"] = sf_errors
    return enriched
