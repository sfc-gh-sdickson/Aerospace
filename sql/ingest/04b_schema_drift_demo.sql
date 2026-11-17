-- =====================================================================
-- AERO_DEMO  04b - Live demo: schema drift
-- A new telemetry file arrives with a field nobody planned for
-- (propulsion.tank_pressure_kpa). Shows:
--   1. COPY into the VARIANT table needs no change
--   2. The dynamic table keeps working (it ignores the new field)
--   3. Exposing the field is a one-line change to the DT
-- Undo with sql/ops/RESET.sql.
-- =====================================================================
USE ROLE SPACE_OPS_ENG;
USE WAREHOUSE AERO_DEMO_WH;

-- A new batch from AURORA-4 that carries an extra propulsion object
CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_DRIFT AS
SELECT OBJECT_CONSTRUCT(
    'satellite_id', 'AURORA-4', 'program_code', 'DEMO_ALPHA',
    'ts', DATEADD(minute, SEQ4() * 15, '2026-11-17 00:00:00'::TIMESTAMP_NTZ),
    'bus', OBJECT_CONSTRUCT('voltage', ROUND(26.9 + NORMAL(0, 0.2, RANDOM()), 3), 'current', ROUND(4.3 + NORMAL(0, 0.2, RANDOM()), 3)),
    'thermal', OBJECT_CONSTRUCT('panel_c', ROUND(20 + NORMAL(0, 5, RANDOM()), 2), 'battery_c', ROUND(21.5 + NORMAL(0, 1, RANDOM()), 2)),
    'attitude', OBJECT_CONSTRUCT('q0', 0.5, 'q1', 0.5, 'q2', 0.5, 'q3', 0.5),
    'propulsion', OBJECT_CONSTRUCT('tank_pressure_kpa', ROUND(1850 - SEQ4() * 0.8 + NORMAL(0, 3, RANDOM()), 1)),
    'subsystems', ARRAY_CONSTRUCT(
        OBJECT_CONSTRUCT('name','EPS','status','ANOMALY','reading', 61.2),
        OBJECT_CONSTRUCT('name','ADCS','status','NOMINAL','reading', 48.0),
        OBJECT_CONSTRUCT('name','COMMS','status','NOMINAL','reading', 50.4),
        OBJECT_CONSTRUCT('name','TCS','status','NOMINAL','reading', 52.9))) AS v
FROM TABLE(GENERATOR(ROWCOUNT => 96));

COPY INTO @AERO_DEMO.RAW.LANDING/telemetry/drift_batch_
  FROM (SELECT v FROM AERO_DEMO.RAW.TMP_DRIFT)
  FILE_FORMAT = (TYPE = JSON COMPRESSION = GZIP) SINGLE = FALSE OVERWRITE = TRUE;

-- 1. Same COPY as Command 1. Only the new file loads (COPY tracks load history).
COPY INTO AERO_DEMO.RAW.TELEMETRY_RAW (src, file_name, loaded_at)
  FROM (SELECT $1, METADATA$FILENAME, CURRENT_TIMESTAMP() FROM @AERO_DEMO.RAW.LANDING/telemetry/)
  FILE_FORMAT = (FORMAT_NAME = 'AERO_DEMO.RAW.JSON_FF');

-- The new key is visible in the raw data straight away
SELECT DISTINCT f.key AS top_level_key
FROM AERO_DEMO.RAW.TELEMETRY_RAW t, LATERAL FLATTEN(INPUT => t.src) f
WHERE t.file_name LIKE '%drift_batch%' ORDER BY 1;

-- 2. The dynamic table keeps refreshing; the new field is simply not selected
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT REFRESH;
SELECT COUNT(*) AS drift_rows_in_dt
FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT WHERE file_name LIKE '%drift_batch%';

-- 3. Expose the new field: one added line in the DT definition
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
       t.src:propulsion.tank_pressure_kpa::FLOAT AS tank_pressure_kpa,   -- new
       s.value:name::STRING                AS subsystem,
       s.value:status::STRING              AS status,
       s.value:reading::FLOAT              AS reading,
       t.file_name
FROM AERO_DEMO.RAW.TELEMETRY_RAW t,
     LATERAL FLATTEN(INPUT => t.src:subsystems) s;

-- New column is populated only where the source had it
SELECT IFF(file_name LIKE '%drift_batch%', 'drift file', 'original files') AS source,
       COUNT(*) AS row_count, COUNT(tank_pressure_kpa) AS rows_with_tank_pressure
FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT GROUP BY 1 ORDER BY 1;
