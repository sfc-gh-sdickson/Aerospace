-- =====================================================================
-- AERO_DEMO  04 - JSON ingestion and the telemetry dynamic table
-- This is the scripted version of the two live CoCo commands:
--   Command 1: "Load the telemetry JSON files in @AERO_DEMO.RAW.LANDING
--               into a table and show me the structure."
--   Command 2: "Turn that into a clean, analytics-ready, continuously
--               updated table with one row per subsystem reading."
-- Runs as the owning domain roles (data mesh ownership).
-- =====================================================================

-- ---------------- Command 1: load raw JSON into VARIANT ----------------
USE ROLE SPACE_OPS_ENG;
USE WAREHOUSE AERO_DEMO_WH;

-- One VARIANT column: no schema needed up front. Snowflake stores the
-- JSON natively and exposes it as a queryable hierarchy.
CREATE OR REPLACE TABLE AERO_DEMO.RAW.TELEMETRY_RAW (
  src       VARIANT        COMMENT 'Raw telemetry JSON document',
  file_name STRING         COMMENT 'Source file on @RAW.LANDING',
  loaded_at TIMESTAMP_LTZ  COMMENT 'Load time'
) COMMENT = 'Raw satellite telemetry, one JSON document per row (synthetic)';

COPY INTO AERO_DEMO.RAW.TELEMETRY_RAW (src, file_name, loaded_at)
  FROM (SELECT $1, METADATA$FILENAME, CURRENT_TIMESTAMP() FROM @AERO_DEMO.RAW.LANDING/telemetry/)
  FILE_FORMAT = (FORMAT_NAME = 'AERO_DEMO.RAW.JSON_FF');

-- Profile the structure: every path, its type, and how often it appears
SELECT f.path, TYPEOF(f.value) AS json_type, COUNT(*) AS occurrences
FROM (SELECT src FROM AERO_DEMO.RAW.TELEMETRY_RAW LIMIT 1000) t,
     LATERAL FLATTEN(INPUT => t.src, RECURSIVE => TRUE) f
WHERE TYPEOF(f.value) NOT IN ('OBJECT')
GROUP BY 1, 2 ORDER BY 1;

-- ---------------- Command 2: analytics-ready dynamic table ----------------
-- Path notation + casts + LATERAL FLATTEN on the subsystems array:
-- one row per subsystem reading, refreshed automatically on new files.
CREATE OR REPLACE DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT
  TARGET_LAG = '1 minute'
  WAREHOUSE  = AERO_DEMO_WH
  COMMENT    = 'One row per subsystem reading, parsed from RAW.TELEMETRY_RAW (synthetic)'
AS
SELECT t.src:satellite_id::STRING          AS satellite_id,
       t.src:program_code::STRING          AS program_code,
       t.src:ts::TIMESTAMP_NTZ             AS reading_ts,
       t.src:bus.voltage::FLOAT            AS bus_voltage,
       t.src:bus.current::FLOAT            AS bus_current,
       t.src:thermal.panel_c::FLOAT        AS panel_temp_c,
       t.src:thermal.battery_c::FLOAT      AS battery_temp_c,
       t.src:attitude.q0::FLOAT            AS q0,
       t.src:attitude.q1::FLOAT            AS q1,
       t.src:attitude.q2::FLOAT            AS q2,
       t.src:attitude.q3::FLOAT            AS q3,
       s.value:name::STRING                AS subsystem,
       s.value:status::STRING              AS status,
       s.value:reading::FLOAT              AS reading,
       t.file_name
FROM AERO_DEMO.RAW.TELEMETRY_RAW t,
     LATERAL FLATTEN(INPUT => t.src:subsystems) s;

-- Governance continuity: everything above ran under this role, bound by RBAC
SELECT CURRENT_ROLE() AS running_as;

-- ---------------- Facilities IoT raw load (feeds ENERGY_USAGE_HOURLY) ----------------
USE ROLE FACILITIES_ANALYST;
CREATE OR REPLACE TABLE AERO_DEMO.RAW.IOT_RAW (
  src       VARIANT       COMMENT 'Raw building IoT JSON document',
  file_name STRING        COMMENT 'Source file on @RAW.LANDING',
  loaded_at TIMESTAMP_LTZ COMMENT 'Load time'
) COMMENT = 'Raw building IoT sensor readings (synthetic)';

COPY INTO AERO_DEMO.RAW.IOT_RAW (src, file_name, loaded_at)
  FROM (SELECT $1, METADATA$FILENAME, CURRENT_TIMESTAMP() FROM @AERO_DEMO.RAW.LANDING/iot/)
  FILE_FORMAT = (FORMAT_NAME = 'AERO_DEMO.RAW.JSON_FF');

-- ---------------- Verify ----------------
USE ROLE SPACE_OPS_ENG;
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT REFRESH;
SELECT 'TELEMETRY_RAW' t, COUNT(*) n FROM AERO_DEMO.RAW.TELEMETRY_RAW
UNION ALL SELECT 'TELEMETRY_SUBSYSTEM_DT', COUNT(*) FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT;
USE ROLE FACILITIES_ANALYST;
SELECT 'IOT_RAW' t, COUNT(*) n FROM AERO_DEMO.RAW.IOT_RAW;
