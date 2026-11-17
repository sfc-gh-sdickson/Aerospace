-- =====================================================================
-- AERO_DEMO  RESET - Return the live demo to its starting state
-- Safe to run any time before a demo. Does not regenerate data.
-- Resets: schema drift, AI enrichment view state, suspends DTs.
-- After RESET, run the RUNBOOK from Phase 2 (the two CoCo commands).
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- 1. Schema drift: remove drift file and rows, recreate DT without the extra column
USE ROLE SPACE_OPS_ENG;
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

-- Re-apply row access policy to the recreated DT
USE ROLE AERO_DATA_STEWARD;
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT ADD ROW ACCESS POLICY AERO_DEMO.GOVERNANCE.RAP_PROGRAM ON (program_code);

-- 2. Resume all dynamic tables (they may have been suspended after the last demo)
USE ROLE SPACE_OPS_ENG;
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT RESUME;
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY RESUME;
USE ROLE ENGINEERING_ANALYST;
ALTER DYNAMIC TABLE AERO_DEMO.ENGINEERING.TEST_CAMPAIGN_SUMMARY RESUME;
USE ROLE SUPPLY_CHAIN_ANALYST;
ALTER DYNAMIC TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_RISK RESUME;
USE ROLE FACILITIES_ANALYST;
ALTER DYNAMIC TABLE AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY RESUME;

-- 3. Verify the start state
USE ROLE ACCOUNTADMIN;
SELECT 'TELEMETRY_RAW' t, COUNT(*) n FROM AERO_DEMO.RAW.TELEMETRY_RAW
UNION ALL SELECT 'TELEMETRY_SUBSYSTEM_DT', COUNT(*) FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT
UNION ALL SELECT 'SATELLITE_HEALTH_DAILY', COUNT(*) FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY
UNION ALL SELECT 'IOT_RAW', COUNT(*) FROM AERO_DEMO.RAW.IOT_RAW;

LIST @AERO_DEMO.RAW.LANDING;
SHOW CORTEX SEARCH SERVICES IN DATABASE AERO_DEMO;
SHOW AGENTS IN SCHEMA AERO_DEMO.PRODUCTS;
