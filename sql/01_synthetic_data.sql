-- =====================================================================
-- AERO_DEMO  Phase 1 - Diverse, multi-domain SYNTHETIC data
-- All names fictional (DEMO_ / AURORA-n). No CUI, ITAR or real programs.
-- JSON domains are UNLOADED to @RAW.LANDING as files so Phase 2 can
-- demonstrate ingestion from files, not inserts.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- ---------- SPACE_OPS: telemetry JSON (~200K) -> files on stage ----------
-- Nested object (bus, thermal, attitude quaternion) + ARRAY of subsystem readings
-- Attitude: 4 Gaussian draws divided by their norm = uniformly random unit
-- quaternion (valid rotation). Scalar-first (q0), sign fixed so q0 >= 0.
CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_TELEMETRY AS
WITH g AS (
    SELECT SEQ4() AS seq,
           NORMAL(0, 1, RANDOM()) AS g0, NORMAL(0, 1, RANDOM()) AS g1,
           NORMAL(0, 1, RANDOM()) AS g2, NORMAL(0, 1, RANDOM()) AS g3
    FROM TABLE(GENERATOR(ROWCOUNT => 200000))
), q AS (
    SELECT seq,
           IFF(g0 < 0, -1, 1) / SQRT(g0*g0 + g1*g1 + g2*g2 + g3*g3) AS k,
           g0, g1, g2, g3
    FROM g
)
SELECT OBJECT_CONSTRUCT(
    'satellite_id', 'AURORA-' || UNIFORM(1, 12, RANDOM()),
    'program_code', ARRAY_CONSTRUCT('DEMO_ALPHA','DEMO_BRAVO','DEMO_CHARLIE')[UNIFORM(0,2,RANDOM())]::STRING,
    'ts', DATEADD(second, -seq*15, '2026-11-01 00:00:00'::TIMESTAMP_NTZ),
    'bus', OBJECT_CONSTRUCT('voltage', ROUND(28 + NORMAL(0, 0.6, RANDOM()), 3),
                            'current', ROUND(4 + NORMAL(0, 0.3, RANDOM()), 3)),
    'thermal', OBJECT_CONSTRUCT('panel_c', ROUND(20 + NORMAL(0, 8, RANDOM()), 2),
                                'battery_c', ROUND(15 + NORMAL(0, 3, RANDOM()), 2)),
    'attitude', OBJECT_CONSTRUCT('q0', ROUND(g0 * k, 6),
                                 'q1', ROUND(g1 * k, 6),
                                 'q2', ROUND(g2 * k, 6),
                                 'q3', ROUND(g3 * k, 6)),
    'subsystems', ARRAY_CONSTRUCT(
        OBJECT_CONSTRUCT('name','EPS',  'status', IFF(UNIFORM(1,100,RANDOM())<=97,'NOMINAL','ANOMALY'), 'reading', ROUND(UNIFORM(0::FLOAT,100::FLOAT,RANDOM()),2)),
        OBJECT_CONSTRUCT('name','ADCS', 'status', IFF(UNIFORM(1,100,RANDOM())<=98,'NOMINAL','ANOMALY'), 'reading', ROUND(UNIFORM(0::FLOAT,100::FLOAT,RANDOM()),2)),
        OBJECT_CONSTRUCT('name','COMMS','status', IFF(UNIFORM(1,100,RANDOM())<=99,'NOMINAL','ANOMALY'), 'reading', ROUND(UNIFORM(0::FLOAT,100::FLOAT,RANDOM()),2)),
        OBJECT_CONSTRUCT('name','TCS',  'status', IFF(UNIFORM(1,100,RANDOM())<=96,'NOMINAL','ANOMALY'), 'reading', ROUND(UNIFORM(0::FLOAT,100::FLOAT,RANDOM()),2)))
) AS v
FROM q;

COPY INTO @AERO_DEMO.RAW.LANDING/telemetry/batch_
  FROM (SELECT v FROM AERO_DEMO.RAW.TMP_TELEMETRY)
  FILE_FORMAT = (TYPE = JSON COMPRESSION = GZIP) MAX_FILE_SIZE = 16777216 OVERWRITE = TRUE;

-- ---------- FACILITIES: building IoT JSON (~100K) -> files on stage ----------
CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_IOT AS
SELECT OBJECT_CONSTRUCT(
    'building', ARRAY_CONSTRUCT('DEMO_BLDG_A1','DEMO_BLDG_B2','DEMO_BLDG_C3','DEMO_BLDG_D4')[UNIFORM(0,3,RANDOM())]::STRING,
    'sensor_id', 'SNS-' || LPAD(UNIFORM(1,400,RANDOM())::STRING, 4, '0'),
    'ts', DATEADD(minute, -SEQ4(), '2026-11-01 00:00:00'::TIMESTAMP_NTZ),
    'hvac', OBJECT_CONSTRUCT('supply_temp_f', ROUND(55 + NORMAL(0,2,RANDOM()),1),
                             'return_temp_f', ROUND(72 + NORMAL(0,2,RANDOM()),1),
                             'fan_pct', UNIFORM(20,100,RANDOM())),
    'power', OBJECT_CONSTRUCT('kw', ROUND(UNIFORM(5::FLOAT,250::FLOAT,RANDOM()),2),
                              'pf', ROUND(UNIFORM(0.85::FLOAT,0.99::FLOAT,RANDOM()),3))
) AS v
FROM TABLE(GENERATOR(ROWCOUNT => 100000));

COPY INTO @AERO_DEMO.RAW.LANDING/iot/batch_
  FROM (SELECT v FROM AERO_DEMO.RAW.TMP_IOT)
  FILE_FORMAT = (TYPE = JSON COMPRESSION = GZIP) MAX_FILE_SIZE = 16777216 OVERWRITE = TRUE;

-- ---------- SPACE_OPS: ground station contact passes (~5K) ----------
CREATE OR REPLACE TABLE AERO_DEMO.SPACE_OPS.GROUND_CONTACTS AS
SELECT 'PASS-' || LPAD(SEQ4()::STRING, 6, '0')                    AS pass_id,
       'AURORA-' || UNIFORM(1,12,RANDOM())                         AS satellite_id,
       ARRAY_CONSTRUCT('DEMO_GS_NORTH','DEMO_GS_SOUTH','DEMO_GS_EAST','DEMO_GS_WEST')[UNIFORM(0,3,RANDOM())]::STRING AS ground_station,
       DATEADD(minute, -SEQ4()*90, '2026-11-01 00:00:00'::TIMESTAMP_NTZ) AS aos_ts,
       UNIFORM(4, 14, RANDOM())                                     AS duration_min,
       ROUND(UNIFORM(0.5::FLOAT, 12::FLOAT, RANDOM()), 2)           AS downlink_gb,
       IFF(UNIFORM(1,100,RANDOM()) <= 95, 'COMPLETE', 'DROPPED')    AS pass_status
FROM TABLE(GENERATOR(ROWCOUNT => 5000));

-- ---------- ENGINEERING: part master + test-lab results (~20K) ----------
-- Shared part numbers let SUPPLY_CHAIN and ENGINEERING join in Phase 3
CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.TEST_RESULTS AS
SELECT 'TST-' || LPAD(SEQ4()::STRING, 6, '0')                               AS test_id,
       'DEMO-PN-' || LPAD(UNIFORM(1,500,RANDOM())::STRING, 4, '0')           AS part_number,
       'DEMO_CAMPAIGN_' || UNIFORM(1,25,RANDOM())                           AS campaign_id,
       ARRAY_CONSTRUCT('THERMAL_VACUUM','VIBRATION','SHOCK','EMI')[UNIFORM(0,3,RANDOM())]::STRING AS test_type,
       DATEADD(hour, -SEQ4()*2, '2026-11-01'::TIMESTAMP_NTZ)                AS test_ts,
       ROUND(NORMAL(0, 1, RANDOM()), 3)                                     AS deviation_sigma,
       IFF(ABS(NORMAL(0,1,RANDOM())) < 2.2, 'PASS', 'FAIL')                 AS result,
       ARRAY_CONSTRUCT(
         'Fixture torque verified before run; readings stable through dwell.',
         'Minor thermocouple dropout at cycle 3, resolved after reseating connector.',
         'Resonance observed near 180 Hz on Y axis; within margin but flag for review.',
         'Chamber pressure excursion during ramp; test paused and resumed per procedure.',
         'All channels nominal. No anomalies noted.')[UNIFORM(0,4,RANDOM())]::STRING AS engineer_notes
FROM TABLE(GENERATOR(ROWCOUNT => 20000));

-- ---------- ENGINEERING: anomaly reports, unstructured narrative (~2K) ----------
CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS AS
SELECT 'AR-' || LPAD(SEQ4()::STRING, 5, '0') AS report_id,
       'AURORA-' || UNIFORM(1,12,RANDOM())    AS satellite_id,
       DATEADD(day, -UNIFORM(1,365,RANDOM()), '2026-11-01'::DATE) AS reported_date,
       ARRAY_CONSTRUCT(
         'During pass over DEMO_GS_NORTH the battery temperature rose 6C above prediction. Charge current was reduced and the trend stabilized within two orbits. Suspect heater controller hysteresis; recommend firmware review.',
         'Star tracker lost lock for 40 seconds during eclipse exit. Attitude held on gyros with error under 0.2 degrees. Likely stray light from the solar array; consider an exclusion-angle update.',
         'Downlink bit error rate spiked to 1e-4 on the X-band link for three consecutive passes. Ground station equipment checked nominal. Transponder temperature correlates; monitor closely.',
         'Reaction wheel 2 showed increased current draw and audible-equivalent vibration signature in telemetry. Speed reduced to 3000 rpm. Bearing wear suspected; plan momentum management change.',
         'Thermal control loop on the propulsion tank oscillated with a 12 minute period. Gains were retuned via command load and oscillation damped. Root cause traced to a sensor placement change.')[UNIFORM(0,4,RANDOM())]::STRING AS narrative
FROM TABLE(GENERATOR(ROWCOUNT => 2000));

-- ---------- SUPPLY_CHAIN: suppliers, parts, POs (~50K; non-aerospace business data) ----------
CREATE OR REPLACE TABLE AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS AS
SELECT 'PO-' || LPAD(SEQ4()::STRING, 7, '0')                         AS po_id,
       'DEMO_SUPPLIER_' || LPAD(UNIFORM(1,80,RANDOM())::STRING,3,'0') AS supplier_id,
       'DEMO-PN-' || LPAD(UNIFORM(1,500,RANDOM())::STRING, 4, '0')     AS part_number,
       DATEADD(day, -UNIFORM(1,730,RANDOM()), '2026-11-01'::DATE)     AS order_date,
       UNIFORM(10, 180, RANDOM())                                     AS quoted_lead_days,
       UNIFORM(10, 240, RANDOM())                                     AS actual_lead_days,
       UNIFORM(1, 500, RANDOM())                                      AS quantity,
       ROUND(UNIFORM(5::FLOAT, 25000::FLOAT, RANDOM()), 2)            AS unit_cost_usd
FROM TABLE(GENERATOR(ROWCOUNT => 50000));

-- ---------- WORKFORCE: employee directory with synthetic PII (~5K) ----------
CREATE OR REPLACE TABLE AERO_DEMO.WORKFORCE.EMPLOYEES AS
SELECT 'EMP-' || LPAD(SEQ4()::STRING, 5, '0') AS employee_id,
       ARRAY_CONSTRUCT('Avery','Jordan','Riley','Casey','Morgan','Quinn','Taylor','Skyler')[UNIFORM(0,7,RANDOM())]::STRING AS first_name,
       ARRAY_CONSTRUCT('Demo','Sample','Testman','Fictus','Placeholder','Synth')[UNIFORM(0,5,RANDOM())]::STRING AS last_name,
       'user' || SEQ4() || '@demo-aero.example'                       AS email,
       '555-01' || LPAD(UNIFORM(0,99,RANDOM())::STRING,2,'0') || '-' || LPAD(UNIFORM(0,9999,RANDOM())::STRING,4,'0') AS phone,
       ARRAY_CONSTRUCT('DEMO_LEVEL_1','DEMO_LEVEL_2','DEMO_LEVEL_3')[UNIFORM(0,2,RANDOM())]::STRING AS clearance_level,
       ARRAY_CONSTRUCT('SPACE_OPS','ENGINEERING','SUPPLY_CHAIN','FACILITIES','HR')[UNIFORM(0,4,RANDOM())]::STRING AS department
FROM TABLE(GENERATOR(ROWCOUNT => 5000));

-- Hand ownership of the domain tables to their domain roles
GRANT OWNERSHIP ON TABLE AERO_DEMO.SPACE_OPS.GROUND_CONTACTS      TO ROLE SPACE_OPS_ENG        COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.ENGINEERING.TEST_RESULTS       TO ROLE ENGINEERING_ANALYST  COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS    TO ROLE ENGINEERING_ANALYST  COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS   TO ROLE SUPPLY_CHAIN_ANALYST COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.WORKFORCE.EMPLOYEES            TO ROLE HR_ANALYST           COPY CURRENT GRANTS;

-- ---------- Verification: row counts and staged files ----------
SELECT 'GROUND_CONTACTS' t, COUNT(*) n FROM AERO_DEMO.SPACE_OPS.GROUND_CONTACTS
UNION ALL SELECT 'TEST_RESULTS',    COUNT(*) FROM AERO_DEMO.ENGINEERING.TEST_RESULTS
UNION ALL SELECT 'ANOMALY_REPORTS', COUNT(*) FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS
UNION ALL SELECT 'PURCHASE_ORDERS', COUNT(*) FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS
UNION ALL SELECT 'EMPLOYEES',       COUNT(*) FROM AERO_DEMO.WORKFORCE.EMPLOYEES;

LIST @AERO_DEMO.RAW.LANDING;
