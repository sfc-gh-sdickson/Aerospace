-- =====================================================================
-- AERO_DEMO  RESET - return the live demo to its starting state
-- Safe to run any time before a demo. Does not regenerate data.
--   * Removes the schema-drift file, its raw rows, and the extra DT column
-- =====================================================================
USE ROLE SPACE_OPS_ENG;
USE WAREHOUSE AERO_DEMO_WH;

-- Schema drift (sql/ingest/04b_schema_drift_demo.sql)
REMOVE @AERO_DEMO.RAW.LANDING/telemetry/drift_batch_;
DELETE FROM AERO_DEMO.RAW.TELEMETRY_RAW WHERE file_name LIKE '%drift_batch%';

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

-- Verify the start state
SELECT 'TELEMETRY_RAW' t, COUNT(*) n FROM AERO_DEMO.RAW.TELEMETRY_RAW
UNION ALL SELECT 'TELEMETRY_SUBSYSTEM_DT', COUNT(*) FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT;
