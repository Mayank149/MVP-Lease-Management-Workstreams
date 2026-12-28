-- ============================================================================
-- WS2 (Semantics and Reference)
-- File: 09_onboard_bulk_lease_locations.sql
-- Purpose: Idempotently onboard the 12 global buildings, their floors, and
--          LEASE_PDF_PARSED crosswalk mappings from the WS3 bulk lease PDF
--          ingestion (LEASE-6001..LEASE-6100) into WORKPLACE_DEV.REFERENCE.
--          Leaves REFERENCE.SPACE_MASTER untouched (no fabricated desk counts
--          for PDF-only leases).
-- Required Role: ROLE_WS2_SEMANTICS
-- ============================================================================

USE ROLE ROLE_WS2_SEMANTICS;
USE WAREHOUSE WH_WORKPLACE_APP_XS;
USE DATABASE WORKPLACE_DEV;
USE SCHEMA REFERENCE;

-- 1. Canonical Buildings (12 global sites from WS3 bulk lease PDFs)
MERGE INTO WORKPLACE_DEV.REFERENCE.BUILDINGS AS tgt
USING (
    SELECT * FROM VALUES
        ('BLD-TYO-MFP', 'Marunouchi Financial Plaza',   'TYO-MFP', 'APAC', 'JP', 'Asia/Tokyo'),
        ('BLD-LON-BET', 'Bishopsgate Exchange Tower',   'LON-BET', 'EMEA', 'GB', 'Europe/London'),
        ('BLD-ZRH-BHH', 'Bahnhofstrasse Heritage Haus', 'ZRH-BHH', 'EMEA', 'CH', 'Europe/Zurich'),
        ('BLD-NYC-HNS', 'Hudson Yards North Spire',     'NYC-HNS', 'AMER', 'US', 'America/New_York'),
        ('BLD-TOR-BCP', 'Bay Street Commerce Place',    'TOR-BCP', 'AMER', 'CA', 'America/Toronto'),
        ('BLD-FRA-MLA', 'Mainzer Landstrasse Atrium',   'FRA-MLA', 'EMEA', 'DE', 'Europe/Berlin'),
        ('BLD-SIN-ORL', 'One Raffles Link Annex',       'SIN-ORL', 'APAC', 'SG', 'Asia/Singapore'),
        ('BLD-HKG-TIQ', 'Two International Quay',       'HKG-TIQ', 'APAC', 'HK', 'Asia/Hong_Kong'),
        ('BLD-SYD-QQC', 'Quay Quarter Commercial',      'SYD-QQC', 'APAC', 'AU', 'Australia/Sydney'),
        ('BLD-MEL-SRT', 'Southbank Riverwalk Tower',    'MEL-SRT', 'APAC', 'AU', 'Australia/Melbourne'),
        ('BLD-AKL-VHP', 'Viaduct Harbour Precinct',     'AKL-VHP', 'APAC', 'NZ', 'Pacific/Auckland'),
        ('BLD-DXB-DGV', 'DIFC Gate Village Block 4',    'DXB-DGV', 'EMEA', 'AE', 'Asia/Dubai')
    AS v(BUILDING_ID, BUILDING_NAME, BUILDING_CODE, REGION, COUNTRY, TIMEZONE)
) AS src
ON tgt.BUILDING_ID = src.BUILDING_ID
WHEN MATCHED THEN UPDATE SET
    tgt.BUILDING_NAME = src.BUILDING_NAME,
    tgt.BUILDING_CODE = src.BUILDING_CODE,
    tgt.REGION        = src.REGION,
    tgt.COUNTRY       = src.COUNTRY,
    tgt.TIMEZONE      = src.TIMEZONE,
    tgt.IS_ACTIVE     = TRUE,
    tgt.UPDATED_AT    = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    BUILDING_ID, BUILDING_NAME, BUILDING_CODE, REGION, COUNTRY, TIMEZONE, IS_ACTIVE
) VALUES (
    src.BUILDING_ID, src.BUILDING_NAME, src.BUILDING_CODE, src.REGION, src.COUNTRY, src.TIMEZONE, TRUE
);

-- 2. Canonical Floors (derived dynamically from unmapped LEASE_PDF_PARSED rows)
MERGE INTO WORKPLACE_DEV.REFERENCE.FLOORS AS tgt
USING (
    SELECT DISTINCT
        'FLR-' || b.BUILDING_CODE || '-' ||
        CASE
            WHEN REGEXP_LIKE(TRIM(s.SOURCE_FLOOR_NAME), '^Levels?\\s+([0-9]+)-([0-9]+)$', 'i')
                THEN LPAD(REGEXP_SUBSTR(TRIM(s.SOURCE_FLOOR_NAME), '[0-9]+', 1, 1), 2, '0') || '-' ||
                     LPAD(REGEXP_SUBSTR(TRIM(s.SOURCE_FLOOR_NAME), '[0-9]+', 1, 2), 2, '0')
            WHEN REGEXP_SUBSTR(TRIM(s.SOURCE_FLOOR_NAME), '[0-9]+') IS NOT NULL
                THEN LPAD(REGEXP_SUBSTR(TRIM(s.SOURCE_FLOOR_NAME), '[0-9]+'), 2, '0')
            ELSE UPPER(REGEXP_REPLACE(TRIM(s.SOURCE_FLOOR_NAME), '[^A-Za-z0-9]+', '-'))
        END AS FLOOR_ID,
        b.BUILDING_ID,
        TRIM(s.SOURCE_FLOOR_NAME) AS FLOOR_NAME,
        TRY_TO_NUMBER(REGEXP_SUBSTR(TRIM(s.SOURCE_FLOOR_NAME), '[0-9]+')) AS FLOOR_NUMBER
    FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS AS s
    INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
        ON UPPER(TRIM(s.SOURCE_BUILDING_NAME)) = UPPER(TRIM(b.BUILDING_NAME))
    WHERE UPPER(TRIM(s.SOURCE_SYSTEM)) = 'LEASE_PDF_PARSED'
      AND s.SOURCE_FLOOR_NAME IS NOT NULL
      AND TRIM(s.SOURCE_FLOOR_NAME) <> ''
      AND b.BUILDING_ID IN (
          'BLD-TYO-MFP','BLD-LON-BET','BLD-ZRH-BHH','BLD-NYC-HNS',
          'BLD-TOR-BCP','BLD-FRA-MLA','BLD-SIN-ORL','BLD-HKG-TIQ',
          'BLD-SYD-QQC','BLD-MEL-SRT','BLD-AKL-VHP','BLD-DXB-DGV'
      )
) AS src
ON tgt.FLOOR_ID = src.FLOOR_ID
WHEN MATCHED THEN UPDATE SET
    tgt.BUILDING_ID  = src.BUILDING_ID,
    tgt.FLOOR_NAME   = src.FLOOR_NAME,
    tgt.FLOOR_NUMBER = src.FLOOR_NUMBER,
    tgt.IS_ACTIVE    = TRUE,
    tgt.UPDATED_AT   = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    FLOOR_ID, BUILDING_ID, FLOOR_NAME, FLOOR_NUMBER, IS_ACTIVE
) VALUES (
    src.FLOOR_ID, src.BUILDING_ID, src.FLOOR_NAME, src.FLOOR_NUMBER, TRUE
);

-- 3. Source-to-Canonical Crosswalk mappings for LEASE_PDF_PARSED bulk leases
MERGE INTO WORKPLACE_DEV.REFERENCE.LOCATION_CROSSWALK AS tgt
USING (
    SELECT DISTINCT
        UPPER(TRIM(s.SOURCE_SYSTEM))     AS SOURCE_SYSTEM,
        UPPER(TRIM(s.SOURCE_FLOOR_CODE)) AS SOURCE_CODE,
        f.FLOOR_ID,
        b.BUILDING_ID,
        'WS3 bulk lease PDF onboarding -> ' || b.BUILDING_NAME || ' ' || f.FLOOR_NAME AS RESOLUTION_RULE
    FROM WORKPLACE_DEV.CURATED.V_SOURCE_LOCATION_IDENTIFIERS AS s
    INNER JOIN WORKPLACE_DEV.REFERENCE.BUILDINGS AS b
        ON UPPER(TRIM(s.SOURCE_BUILDING_NAME)) = UPPER(TRIM(b.BUILDING_NAME))
    INNER JOIN WORKPLACE_DEV.REFERENCE.FLOORS AS f
        ON f.BUILDING_ID = b.BUILDING_ID
       AND UPPER(TRIM(f.FLOOR_NAME)) = UPPER(TRIM(s.SOURCE_FLOOR_NAME))
    WHERE UPPER(TRIM(s.SOURCE_SYSTEM)) = 'LEASE_PDF_PARSED'
      AND b.BUILDING_ID IN (
          'BLD-TYO-MFP','BLD-LON-BET','BLD-ZRH-BHH','BLD-NYC-HNS',
          'BLD-TOR-BCP','BLD-FRA-MLA','BLD-SIN-ORL','BLD-HKG-TIQ',
          'BLD-SYD-QQC','BLD-MEL-SRT','BLD-AKL-VHP','BLD-DXB-DGV'
      )
) AS src
ON UPPER(TRIM(tgt.SOURCE_SYSTEM)) = src.SOURCE_SYSTEM
AND UPPER(TRIM(tgt.SOURCE_CODE)) = src.SOURCE_CODE
WHEN MATCHED THEN UPDATE SET
    tgt.FLOOR_ID        = src.FLOOR_ID,
    tgt.BUILDING_ID     = src.BUILDING_ID,
    tgt.RESOLUTION_RULE = src.RESOLUTION_RULE,
    tgt.IS_ACTIVE       = TRUE,
    tgt.UPDATED_AT      = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN INSERT (
    SOURCE_SYSTEM, SOURCE_CODE, FLOOR_ID, BUILDING_ID, RESOLUTION_RULE, IS_ACTIVE
) VALUES (
    src.SOURCE_SYSTEM, src.SOURCE_CODE, src.FLOOR_ID, src.BUILDING_ID, src.RESOLUTION_RULE, TRUE
);

-- 4. Verify zero unmapped source codes remain
SELECT COUNT(*) AS UNMAPPED_COUNT
FROM WORKPLACE_DEV.REFERENCE.V_UNMAPPED_SOURCE_CODES;
