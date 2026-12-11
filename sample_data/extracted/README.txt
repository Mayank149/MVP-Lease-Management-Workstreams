WS3 SYNTHETIC RAW DATA SAMPLE

Purpose:
These files simulate source-system exports for the Snowflake Context Layer WS3 workstream.
They are intentionally not cleaned or standardised.

Files:
- sensor_reading.csv: raw desk sensor events
- desk_logon.csv: raw badge/login/logout events (contains synthetic person_ref values)
- desk_inventory.csv: source desk/floor inventory
- space_master.csv: source capacity/space records
- lease_records.csv: raw lease-system records and updates
- lease_document_manifest.csv: source metadata linking PDF files to lease numbers
- *.pdf: synthetic lease documents for AI_PARSE_DOCUMENT practice

Important:
1. Preserve these source files as-is in the raw layer.
2. Do not treat different floor codes as already reconciled.
3. Duplicate rows, missing values, inconsistent casing, and different timestamp formats are intentional examples.
4. person_ref is synthetic. It may exist in raw access data, but must not flow into curated output.
5. Do not assume the example values, identifiers, timestamps, or freshness targets are approved business rules.
6. The data is fictional and for learning/demo purposes only.
