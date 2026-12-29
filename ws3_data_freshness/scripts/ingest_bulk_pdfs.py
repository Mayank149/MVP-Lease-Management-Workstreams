"""Batch-upload and ingest all lease PDFs from a folder into Snowflake RAW and CURATED tables."""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
from pathlib import Path

from document_validator import log_document_rejection, validate_lease_document
from ingest_lease_pdf import connect_ws3, extract_pdf_layout_text


def _extract_one(row: dict[str, str], folder: Path, stage_subdir: str) -> tuple[dict[str, str], tuple[str, str, int, str, str, str, str, int]]:
    pdf_path = folder / row["file_name"]
    content_text, page_count = extract_pdf_layout_text(pdf_path)
    raw_bytes = pdf_path.read_bytes()
    file_size = len(raw_bytes)
    file_md5 = hashlib.md5(raw_bytes).hexdigest()
    parsed_json_str = json.dumps({"content": content_text, "metadata": {"pageCount": page_count}})
    rel_path = f"{stage_subdir}/{pdf_path.name}"
    return (
        row,
        (
            pdf_path.name,
            rel_path,
            file_size,
            file_md5,
            "LAYOUT_PYPDF_EXTRACTED",
            parsed_json_str,
            content_text,
            page_count,
        ),
    )


def ingest_folder(folder: Path, manifest_name: str = "bulk_manifest.csv", threshold_pct: float = 10.0) -> None:
    manifest_path = folder / manifest_name
    if not manifest_path.exists():
        raise FileNotFoundError(f"Manifest not found: {manifest_path}")

    with manifest_path.open("r", encoding="utf-8") as fh:
        rows = list(csv.DictReader(fh))
    if not rows:
        raise ValueError("Manifest contains 0 rows.")

    stage_subdir = folder.name
    print(f"Extracting text locally from {len(rows)} PDFs in {folder}...")
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda r: _extract_one(r, folder, stage_subdir), rows))

    accepted_results = []
    rejected_results = []
    for r, p in results:
        val = validate_lease_document(p[6], threshold_pct=threshold_pct)
        if val["accepted"]:
            accepted_results.append((r, p))
        else:
            rejected_results.append((r, p, val))

    if rejected_results:
        print(f"Blocked {len(rejected_results)} document(s) with >= {threshold_pct}% missing fields (will NOT be written to DB).")

    manifest_tuples = [
        (
            r["file_name"],
            r["lease_number"].upper(),
            str(r["document_version"]),
            r["uploaded_at"],
            r.get("source_folder", f"/incoming/{stage_subdir}/"),
        )
        for r, _ in accepted_results
    ]
    parsed_tuples = [p for _, p in accepted_results]
    total_pages = sum(p[7] for p in parsed_tuples)
    print(f"Local extraction finished: {len(parsed_tuples)} accepted PDFs ({total_pages} pages), {len(rejected_results)} blocked.")

    conn = connect_ws3()
    try:
        with conn.cursor() as cur:
            for r, p, val in rejected_results:
                log_document_rejection(cur, p[0], str(folder / r["file_name"]), val)

            if not parsed_tuples:
                print("No accepted documents to ingest into RAW/CURATED.")
                return

            # 1. Upload only accepted PDFs to @STG_WS3_LEASE_DOCS/<stage_subdir>/
            for _, p in accepted_results:
                pdf_uri = (folder / p[0]).resolve().as_uri()
                cur.execute(
                    f"PUT '{pdf_uri}' @WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS/{stage_subdir}/ "
                    "AUTO_COMPRESS=FALSE OVERWRITE=TRUE"
                )
            cur.execute("ALTER STAGE WORKPLACE_DEV.RAW.STG_WS3_LEASE_DOCS REFRESH")

            # 2. Batch upsert manifest rows via session temp table
            cur.execute(
                """
                CREATE OR REPLACE TEMPORARY TABLE WORKPLACE_DEV.RAW.TMP_BULK_MANIFEST (
                    FILE_NAME STRING,
                    LEASE_NUMBER STRING,
                    DOCUMENT_VERSION STRING,
                    UPLOADED_AT STRING,
                    SOURCE_FOLDER STRING
                )
                """
            )
            cur.executemany(
                "INSERT INTO WORKPLACE_DEV.RAW.TMP_BULK_MANIFEST VALUES (%s, %s, %s, %s, %s)",
                manifest_tuples,
            )
            cur.execute(
                """
                MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENT_MANIFEST AS tgt
                USING WORKPLACE_DEV.RAW.TMP_BULK_MANIFEST AS src
                ON LOWER(TRIM(tgt.FILE_NAME)) = LOWER(TRIM(src.FILE_NAME))
                WHEN MATCHED THEN UPDATE SET
                    tgt.LEASE_NUMBER     = src.LEASE_NUMBER,
                    tgt.DOCUMENT_VERSION = src.DOCUMENT_VERSION,
                    tgt.UPLOADED_AT      = src.UPLOADED_AT,
                    tgt.SOURCE_FOLDER    = src.SOURCE_FOLDER,
                    tgt._INGESTED_AT     = CURRENT_TIMESTAMP(),
                    tgt._SOURCE_FILE     = 'ingest_bulk_pdfs.py'
                WHEN NOT MATCHED THEN INSERT (
                    FILE_NAME, LEASE_NUMBER, DOCUMENT_VERSION, UPLOADED_AT, SOURCE_FOLDER,
                    _INGESTED_AT, _SOURCE_FILE, _FILE_ROW_NUMBER
                ) VALUES (
                    src.FILE_NAME, src.LEASE_NUMBER, src.DOCUMENT_VERSION, src.UPLOADED_AT, src.SOURCE_FOLDER,
                    CURRENT_TIMESTAMP(), 'ingest_bulk_pdfs.py', 1
                )
                """
            )

            # 3. Batch upsert parsed PDF content via session temp table
            cur.execute(
                """
                CREATE OR REPLACE TEMPORARY TABLE WORKPLACE_DEV.RAW.TMP_BULK_PARSED (
                    FILE_NAME STRING,
                    RELATIVE_PATH STRING,
                    FILE_SIZE NUMBER(18,0),
                    FILE_MD5 STRING,
                    AI_PARSE_MODE STRING,
                    PARSED_JSON_STR STRING,
                    CONTENT_TEXT STRING,
                    PAGE_COUNT NUMBER(10,0)
                )
                """
            )
            cur.executemany(
                "INSERT INTO WORKPLACE_DEV.RAW.TMP_BULK_PARSED VALUES (%s, %s, %s, %s, %s, %s, %s, %s)",
                parsed_tuples,
            )
            cur.execute(
                """
                MERGE INTO WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED AS tgt
                USING WORKPLACE_DEV.RAW.TMP_BULK_PARSED AS src
                ON LOWER(TRIM(tgt.FILE_NAME)) = LOWER(TRIM(src.FILE_NAME))
                WHEN MATCHED THEN UPDATE SET
                    tgt.RELATIVE_PATH = src.RELATIVE_PATH,
                    tgt.FILE_SIZE     = src.FILE_SIZE,
                    tgt.LAST_MODIFIED = CURRENT_TIMESTAMP(),
                    tgt.FILE_MD5      = src.FILE_MD5,
                    tgt.AI_PARSE_MODE = src.AI_PARSE_MODE,
                    tgt.PARSED_RAW    = PARSE_JSON(src.PARSED_JSON_STR),
                    tgt.CONTENT_TEXT  = src.CONTENT_TEXT,
                    tgt.PAGE_COUNT    = src.PAGE_COUNT,
                    tgt.PARSED_AT     = CURRENT_TIMESTAMP()
                WHEN NOT MATCHED THEN INSERT (
                    FILE_NAME, RELATIVE_PATH, FILE_SIZE, LAST_MODIFIED, FILE_MD5,
                    AI_PARSE_MODE, PARSED_RAW, CONTENT_TEXT, PAGE_COUNT, PARSED_AT
                ) VALUES (
                    src.FILE_NAME, src.RELATIVE_PATH, src.FILE_SIZE, CURRENT_TIMESTAMP(), src.FILE_MD5,
                    src.AI_PARSE_MODE, PARSE_JSON(src.PARSED_JSON_STR), src.CONTENT_TEXT, src.PAGE_COUNT, CURRENT_TIMESTAMP()
                )
                """
            )

            # 4. Refresh CURATED Dynamic Tables
            cur.execute("ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED REFRESH")
            cur.execute("ALTER DYNAMIC TABLE WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS REFRESH")

            # 5. Verify live counts in Snowflake
            cur.execute("SELECT COUNT(*), SUM(PAGE_COUNT) FROM WORKPLACE_DEV.RAW.LEASE_DOCUMENTS_PARSED")
            raw_cnt, raw_pgs = cur.fetchone()
            cur.execute("SELECT COUNT(*), COUNT(DISTINCT LEASE_NUMBER) FROM WORKPLACE_DEV.CURATED.DT_LEASE_DOCUMENTS_STRUCTURED")
            st_cnt, st_leases = cur.fetchone()
            cur.execute("SELECT COUNT(*), COUNT(DISTINCT FILE_NAME) FROM WORKPLACE_DEV.CURATED.DT_LEASE_CHUNKS")
            ch_cnt, ch_files = cur.fetchone()

            print(f"SNOWFLAKE_BULK_INGEST_OK raw_docs={raw_cnt} total_pages={raw_pgs} structured_docs={st_cnt} distinct_leases={st_leases} total_chunks={ch_cnt} chunked_files={ch_files}")
    finally:
        conn.close()


def main() -> None:
    parser = argparse.ArgumentParser(description="Batch ingest folder of PDFs + manifest into Snowflake.")
    parser.add_argument("--dir", default=r"sample_data\bulk_leases", help="Folder containing PDFs and bulk_manifest.csv")
    parser.add_argument("--manifest", default="bulk_manifest.csv", help="Manifest CSV filename inside folder")
    args = parser.parse_args()
    ingest_folder(Path(args.dir), args.manifest)


if __name__ == "__main__":
    main()
