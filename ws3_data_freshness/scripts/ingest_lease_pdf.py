"""Upload a local lease PDF into @RAW.STG_WS3_LEASE_DOCS, extract text, and refresh CURATED tables."""

from __future__ import annotations

import argparse
from datetime import date
import hashlib
import json
import os
from pathlib import Path
import re
import sys

from document_validator import log_document_rejection, validate_lease_document
from dotenv import load_dotenv
from pypdf import PdfReader
import snowflake.connector

_REPO_ROOT = Path(__file__).resolve().parents[2]
load_dotenv(_REPO_ROOT / "ws4_agents_search" / ".env", override=True)
load_dotenv(override=True)


def extract_pdf_layout_text(pdf_path: Path) -> tuple[str, int]:
    """Extract clean multi-page text with double-newline clause boundaries for DT_LEASE_CHUNKS."""
    reader = PdfReader(str(pdf_path))
    page_texts: list[str] = []

    for page in reader.pages:
        raw = page.extract_text() or ""
        lines: list[str] = []
        for ln in raw.splitlines():
            s = ln.strip()
            # Strip repeating page header/footer lines so chunks stay focused on lease clauses
            if s == "NORTHSTAR FINANCIAL GROUP - SYNTHETIC COMMERCIAL LEASE (DEMO DATA)":
                continue
            if re.match(r"^NORTHSTAR COMMERCIAL LEASE PORTFOLIO\s*-", s):
                continue
            if re.match(r"^Lease Reference:\s*LEASE-\d+\s*\|", s):
                continue
            if re.match(r"^Page\s+\d+\s+of\s+\d+$", s):
                continue
            lines.append(s)

        # Insert paragraph breaks before headings, numbered clauses, and key labels
        out_lines: list[str] = []
        for s in lines:
            if not s:
                continue
            is_boundary = bool(
                re.match(r"^(SAMPLE COMMERCIAL LEASE AGREEMENT|COMMERCIAL OFFICE LEASE AGREEMENT|\d+\.\s+[A-Z]|\d+\.\d+\s+|SCHEDULE\s+\d+|ANNEXURE\s+[A-E]\b|[A-E]\.\d+\s+|S\d+\.\d+\s+|SC-\d+\.|EXECUTION\b|Rent review:|Premises description:|Lease reference:|Premises:|Monthly rent:|Commencement date:|Expiry date:)", s)
            )
            if is_boundary and out_lines and out_lines[-1] != "":
                out_lines.append("")
            out_lines.append(s)
        page_texts.append("\n".join(out_lines).strip())

    combined = "\n\n".join(pt for pt in page_texts if pt)
    return combined, len(reader.pages)


def connect_ws3() -> snowflake.connector.SnowflakeConnection:
    """Connect to Snowflake using ROLE_WS3_DATA credentials from .env."""
    account = os.environ["SNOWFLAKE_ACCOUNT"]
    user = os.getenv("SNOWFLAKE_USER_WS3") or os.environ["SNOWFLAKE_USER"]
    password = os.getenv("SNOWFLAKE_PASSWORD_WS3") or os.environ["SNOWFLAKE_PASSWORD"]
    return snowflake.connector.connect(
        account=account,
        user=user,
        password=password,
        role="ROLE_WS3_DATA",
        warehouse="WH_WORKPLACE_ETL_XS",
        database="WORKPLACE_DEV",
        schema="RAW",
    )


def ingest_pdf(
    pdf_path: Path,
    lease_number: str,
    document_version: str,
    uploaded_at: str,
    source_folder: str = "/incoming/leases/",
    threshold_pct: float = 10.0,
) -> bool:
    if not pdf_path.exists():
        raise FileNotFoundError(f"PDF not found: {pdf_path}")

    content_text, page_count = extract_pdf_layout_text(pdf_path)
    file_name = pdf_path.name
    validation = validate_lease_document(content_text, threshold_pct=threshold_pct)
    if not validation["accepted"]:
        conn = connect_ws3()
        try:
            with conn.cursor() as cur:
                rej_id = log_document_rejection(cur, file_name, str(pdf_path), validation)
            conn.commit()
        finally:
            conn.close()
        print(
            f"REJECTED_NOT_WRITTEN_TO_DB file={file_name} rejection_id={rej_id} "
            f"missing_pct={validation['missing_pct']}% missing_fields={validation['missing_fields']}"
        )
        return False
    file_bytes = pdf_path.read_bytes()
    file_size = len(file_bytes)
    file_md5 = hashlib.md5(file_bytes).hexdigest()
    parsed_json = json.dumps({"content": content_text, "metadata": {"pageCount": page_count}})

    conn = connect_ws3()
    try:
        with conn.cursor() as cur:
            # 1. Upload local PDF to internal Snowflake stage @RAW.STG_WS3_LEASE_DOCS
            put_uri = pdf_path.resolve().as_uri()
            cur.execute(f"PUT '{put_uri}' @WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS AUTO_COMPRESS=FALSE OVERWRITE=TRUE")
            cur.execute("ALTER STAGE WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS REFRESH")

            # Fetch stage metadata (SIZE / LAST_MODIFIED / MD5) if available
            cur.execute(
                "SELECT RELATIVE_PATH, SIZE, LAST_MODIFIED, MD5 "
                "FROM DIRECTORY(@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS) "
                "WHERE SPLIT_PART(RELATIVE_PATH, '/', -1) = %s LIMIT 1",
                (file_name,),
            )
            dir_row = cur.fetchone()
            rel_path = dir_row[0] if dir_row else file_name
            stage_size = int(dir_row[1]) if dir_row and dir_row[1] is not None else file_size
            stage_md5 = dir_row[3] if dir_row and dir_row[3] else file_md5

            # 2. Register/update manifest row in RAW.LEASE_DOCUMENT_MANIFEST
            cur.execute(
                """
                MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENT_MANIFEST AS tgt
                USING (
                    SELECT
                        %s AS FILE_NAME,
                        %s AS LEASE_NUMBER,
                        %s AS DOCUMENT_VERSION,
                        %s AS UPLOADED_AT,
                        %s AS SOURCE_FOLDER
                ) AS src
                ON LOWER(TRIM(tgt.FILE_NAME)) = LOWER(TRIM(src.FILE_NAME))
                WHEN MATCHED THEN UPDATE SET
                    tgt.LEASE_NUMBER     = src.LEASE_NUMBER,
                    tgt.DOCUMENT_VERSION = src.DOCUMENT_VERSION,
                    tgt.UPLOADED_AT      = src.UPLOADED_AT,
                    tgt.SOURCE_FOLDER    = src.SOURCE_FOLDER,
                    tgt._INGESTED_AT     = CURRENT_TIMESTAMP(),
                    tgt._SOURCE_FILE     = 'ingest_lease_pdf.py'
                WHEN NOT MATCHED THEN INSERT (
                    FILE_NAME, LEASE_NUMBER, DOCUMENT_VERSION, UPLOADED_AT, SOURCE_FOLDER,
                    _INGESTED_AT, _SOURCE_FILE, _FILE_ROW_NUMBER
                ) VALUES (
                    src.FILE_NAME, src.LEASE_NUMBER, src.DOCUMENT_VERSION, src.UPLOADED_AT, src.SOURCE_FOLDER,
                    CURRENT_TIMESTAMP(), 'ingest_lease_pdf.py', 1
                )
                """,
                (file_name, lease_number.upper(), str(document_version), uploaded_at, source_folder),
            )

            # 3. Try native AI_PARSE_DOCUMENT first; fall back cleanly to local pypdf layout extraction on trial
            parse_mode = "LAYOUT_PYPDF_EXTRACTED"
            try:
                cur.execute(
                    "SELECT AI_PARSE_DOCUMENT(TO_FILE('@WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS', %s), {'mode': 'LAYOUT'})",
                    (rel_path,),
                )
                ai_row = cur.fetchone()
                if ai_row and ai_row[0]:
                    raw_obj = json.loads(ai_row[0]) if isinstance(ai_row[0], str) else ai_row[0]
                    if raw_obj and raw_obj.get("content"):
                        parsed_json = json.dumps(raw_obj)
                        content_text = raw_obj["content"]
                        page_count = int((raw_obj.get("metadata") or {}).get("pageCount") or page_count)
                        parse_mode = "LAYOUT"
            except Exception:
                parse_mode = "LAYOUT_PYPDF_EXTRACTED"

            cur.execute(
                """
                MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED AS tgt
                USING (
                    SELECT
                        %s AS FILE_NAME,
                        %s AS RELATIVE_PATH,
                        %s::NUMBER(18,0) AS FILE_SIZE,
                        CURRENT_TIMESTAMP() AS LAST_MODIFIED,
                        %s AS FILE_MD5,
                        %s AS AI_PARSE_MODE,
                        PARSE_JSON(%s) AS PARSED_RAW,
                        %s AS CONTENT_TEXT,
                        %s::NUMBER(10,0) AS PAGE_COUNT
                ) AS src
                ON LOWER(TRIM(tgt.FILE_NAME)) = LOWER(TRIM(src.FILE_NAME))
                WHEN MATCHED THEN UPDATE SET
                    tgt.RELATIVE_PATH = src.RELATIVE_PATH,
                    tgt.FILE_SIZE     = src.FILE_SIZE,
                    tgt.LAST_MODIFIED = src.LAST_MODIFIED,
                    tgt.FILE_MD5      = src.FILE_MD5,
                    tgt.AI_PARSE_MODE = src.AI_PARSE_MODE,
                    tgt.PARSED_RAW    = src.PARSED_RAW,
                    tgt.CONTENT_TEXT  = src.CONTENT_TEXT,
                    tgt.PAGE_COUNT    = src.PAGE_COUNT,
                    tgt.PARSED_AT     = CURRENT_TIMESTAMP()
                WHEN NOT MATCHED THEN INSERT (
                    FILE_NAME, RELATIVE_PATH, FILE_SIZE, LAST_MODIFIED, FILE_MD5,
                    AI_PARSE_MODE, PARSED_RAW, CONTENT_TEXT, PAGE_COUNT, PARSED_AT
                ) VALUES (
                    src.FILE_NAME, src.RELATIVE_PATH, src.FILE_SIZE, src.LAST_MODIFIED, src.FILE_MD5,
                    src.AI_PARSE_MODE, src.PARSED_RAW, src.CONTENT_TEXT, src.PAGE_COUNT, CURRENT_TIMESTAMP()
                )
                """,
                (file_name, rel_path, stage_size, stage_md5, parse_mode, parsed_json, content_text, page_count),
            )

            # 4. Trigger immediate refresh of downstream CURATED Dynamic Tables
            cur.execute("ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED REFRESH")
            cur.execute("ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS REFRESH")

            # 5. Verify row counts & latest chunks
            cur.execute(
                """
                SELECT FILE_NAME, LEASE_NUMBER, DOCUMENT_VERSION, IS_LATEST_VERSION, PAGE_COUNT
                FROM WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED
                WHERE FILE_NAME = %s
                """,
                (file_name,),
            )
            doc_info = cur.fetchone()

            cur.execute(
                """
                SELECT COUNT(*), MIN(CHUNK_INDEX), MAX(CHUNK_INDEX)
                FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS
                WHERE FILE_NAME = %s
                """,
                (file_name,),
            )
            chunk_stats = cur.fetchone()

            print(f"INGEST_OK file={file_name} mode={parse_mode} pages={page_count} chars={len(content_text)}")
            print(f"STRUCTURED_ROW: {doc_info}")
            print(f"CHUNKS_CREATED: count={chunk_stats[0]} (index {chunk_stats[1]}..{chunk_stats[2]})")
    finally:
        conn.close()
    return True


def main() -> None:
    parser = argparse.ArgumentParser(description="Ingest a local lease PDF into Snowflake WORKPLACE_DEV.")
    parser.add_argument("--pdf", required=True, help="Path to local PDF file")
    parser.add_argument("--lease", required=True, help="Lease number (e.g. LEASE-5001)")
    parser.add_argument("--version", default="3", help="Document version (e.g. 3)")
    parser.add_argument("--uploaded-at", default=date.today().isoformat(), help="Upload date YYYY-MM-DD")
    args = parser.parse_args()
    ingest_pdf(Path(args.pdf), args.lease, args.version, args.uploaded_at)


if __name__ == "__main__":
    main()
