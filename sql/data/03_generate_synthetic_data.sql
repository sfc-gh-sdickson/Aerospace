-- =====================================================================
-- AERO_DEMO  03 - Synthetic data v2 (with learnable signal)
-- All names fictional (DEMO_*, AURORA-n). No CUI, ITAR, or real programs.
-- Data window ends 2026-11-16. Re-runnable: CREATE OR REPLACE / OVERWRITE.
--
-- Signal injected on purpose so the ML models in step 09 have something
-- real to learn (random noise would score ~50%):
--   * Satellite health score h (0..1) per satellite-day. AURORA-4/7/11
--     degrade over the window; other satellites have short ramping
--     "episodes". Battery temp, bus voltage and anomaly rate follow h.
--   * 12 chronically late suppliers (incl. DEMO_SUPPLIER_017). Slip also
--     grows with quantity, unit cost and Q4 ordering.
--   * Parts sourced from late suppliers fail THERMAL_VACUUM more often.
--   * Building energy: daily/weekly occupancy cycles + temperature-driven
--     HVAC load; DEMO_BLDG_B2 (test lab) has a high baseload.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- ---------------- Reference: satellites ----------------
INSERT OVERWRITE INTO AERO_DEMO.SPACE_OPS.SATELLITES
SELECT 'AURORA-' || n,
       CASE WHEN n <= 4 THEN 'DEMO_ALPHA' WHEN n <= 8 THEN 'DEMO_BRAVO' ELSE 'DEMO_CHARLIE' END,
       ARRAY_CONSTRUCT('LEO','LEO','MEO','GEO')[MOD(n, 4)]::STRING,
       ARRAY_CONSTRUCT('DEMO_BUS_100','DEMO_BUS_200','DEMO_BUS_300')[MOD(n, 3)]::STRING,
       DATEADD(month, -6 * n, '2026-01-15'::DATE)
FROM (SELECT SEQ4() + 1 AS n FROM TABLE(GENERATOR(ROWCOUNT => 12)));

-- ---------------- Hidden health score per satellite-day (174 days) ----------------
CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_SAT_DAY AS
WITH s AS (
    SELECT satellite_id, program_code, TO_NUMBER(SPLIT_PART(satellite_id, '-', 2)) AS n
    FROM AERO_DEMO.SPACE_OPS.SATELLITES
), d AS (
    SELECT SEQ4() AS di FROM TABLE(GENERATOR(ROWCOUNT => 174))
), base AS (
    SELECT s.satellite_id, s.program_code, s.n, d.di,
           DATEADD(day, d.di, '2026-05-27'::DATE) AS day,
           MOD(d.di, 15) AS ep_pos,
           MOD(ABS(HASH(s.n, FLOOR(d.di / 15))), 5) = 0 AS ep_window
    FROM s CROSS JOIN d
)
SELECT satellite_id, program_code, n, di, day,
       GREATEST(0, LEAST(1,
         CASE
           WHEN n = 4  THEN 0.05 + 0.95 * di / 173                   -- steepest degradation
           WHEN n IN (7, 11) THEN 0.05 + 0.80 * di / 173
           WHEN ep_window AND ep_pos BETWEEN 2 AND 8 THEN LEAST(0.70, 0.14 * (ep_pos - 1))  -- ramping episode
           ELSE 0.03
         END + UNIFORM(-6, 6, RANDOM()) / 100)) AS h,
       CASE n WHEN 4 THEN 'EPS' WHEN 7 THEN 'ADCS' WHEN 11 THEN 'TCS'
              ELSE ARRAY_CONSTRUCT('EPS','ADCS','COMMS','TCS')[MOD(n, 4)]::STRING END AS focus_subsystem
FROM base;

-- ---------------- SPACE_OPS telemetry JSON (12 sats x 174 days x 96 = 200,448) -> stage ----------------
CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_TELEMETRY AS
WITH t AS (
    SELECT sd.*, sl.slot,
           NORMAL(0,1,RANDOM()) AS g0, NORMAL(0,1,RANDOM()) AS g1,
           NORMAL(0,1,RANDOM()) AS g2, NORMAL(0,1,RANDOM()) AS g3
    FROM AERO_DEMO.RAW.TMP_SAT_DAY sd
    CROSS JOIN (SELECT SEQ4() AS slot FROM TABLE(GENERATOR(ROWCOUNT => 96))) sl
), q AS (
    -- uniformly random unit quaternion, scalar-first, q0 >= 0
    SELECT t.*, IFF(g0 < 0, -1, 1) / SQRT(g0*g0 + g1*g1 + g2*g2 + g3*g3) AS k FROM t
)
SELECT OBJECT_CONSTRUCT(
    'satellite_id', satellite_id,
    'program_code', program_code,
    'ts', DATEADD(minute, slot * 15, day::TIMESTAMP_NTZ),
    'bus', OBJECT_CONSTRUCT('voltage', ROUND(28.0 - 1.1 * h + NORMAL(0, 0.25, RANDOM()), 3),
                            'current', ROUND(4.0 + 0.3 * h + NORMAL(0, 0.2, RANDOM()), 3)),
    'thermal', OBJECT_CONSTRUCT('panel_c',   ROUND(20 + 15 * SIN(slot * 0.98) + NORMAL(0, 3, RANDOM()), 2),
                                'battery_c', ROUND(15 + 7 * h + NORMAL(0, 1.2, RANDOM()), 2)),
    'attitude', OBJECT_CONSTRUCT('q0', ROUND(g0*k, 6), 'q1', ROUND(g1*k, 6), 'q2', ROUND(g2*k, 6), 'q3', ROUND(g3*k, 6)),
    'subsystems', ARRAY_CONSTRUCT(
        OBJECT_CONSTRUCT('name','EPS',   'status', IFF(UNIFORM(0::FLOAT,1::FLOAT,RANDOM()) < 0.004 + 0.07*h*IFF(focus_subsystem='EPS',  2.2,0.4),'ANOMALY','NOMINAL'), 'reading', ROUND(50 + 12*h + NORMAL(0,5,RANDOM()),2)),
        OBJECT_CONSTRUCT('name','ADCS',  'status', IFF(UNIFORM(0::FLOAT,1::FLOAT,RANDOM()) < 0.004 + 0.07*h*IFF(focus_subsystem='ADCS', 2.2,0.4),'ANOMALY','NOMINAL'), 'reading', ROUND(50 + 12*h + NORMAL(0,5,RANDOM()),2)),
        OBJECT_CONSTRUCT('name','COMMS', 'status', IFF(UNIFORM(0::FLOAT,1::FLOAT,RANDOM()) < 0.004 + 0.07*h*IFF(focus_subsystem='COMMS',2.2,0.4),'ANOMALY','NOMINAL'), 'reading', ROUND(50 + 12*h + NORMAL(0,5,RANDOM()),2)),
        OBJECT_CONSTRUCT('name','TCS',   'status', IFF(UNIFORM(0::FLOAT,1::FLOAT,RANDOM()) < 0.004 + 0.07*h*IFF(focus_subsystem='TCS',  2.2,0.4),'ANOMALY','NOMINAL'), 'reading', ROUND(50 + 12*h + NORMAL(0,5,RANDOM()),2)))
) AS v
FROM q;

REMOVE @AERO_DEMO.RAW.LANDING/telemetry/;
COPY INTO @AERO_DEMO.RAW.LANDING/telemetry/batch_
  FROM (SELECT v FROM AERO_DEMO.RAW.TMP_TELEMETRY)
  FILE_FORMAT = (TYPE = JSON COMPRESSION = GZIP) MAX_FILE_SIZE = 4194304 OVERWRITE = TRUE;

-- ---------------- FACILITIES: buildings + hourly IoT JSON (100 sensors x 1000 h = 100,000) -> stage ----------------
INSERT OVERWRITE INTO AERO_DEMO.FACILITIES.BUILDINGS VALUES
  ('DEMO_BLDG_A1', 'Demo Headquarters Office', 'OFFICE',      120000),
  ('DEMO_BLDG_B2', 'Demo Environmental Test Lab', 'TEST_LAB',  60000),
  ('DEMO_BLDG_C3', 'Demo Mission Data Center', 'DATA_CENTER',  40000),
  ('DEMO_BLDG_D4', 'Demo Logistics Warehouse', 'WAREHOUSE',   200000);

CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_BLDG_HOUR AS
WITH hrs AS (
    SELECT SEQ4() AS hi, DATEADD(hour, SEQ4(), '2026-10-06 08:00:00'::TIMESTAMP_NTZ) AS ts
    FROM TABLE(GENERATOR(ROWCOUNT => 1000))
), w AS (
    -- outside temp: diurnal cycle, cooling trend into November
    SELECT hi, ts, HOUR(ts) AS hr, DAYOFWEEKISO(ts) AS dow,
           58 + 10 * SIN(2 * PI() * (HOUR(ts) - 9) / 24) - 0.15 * (hi / 24) + NORMAL(0, 2, RANDOM()) AS temp_f
    FROM hrs
)
SELECT b.building, b.use_type, w.ts, w.hr, w.dow, ROUND(w.temp_f, 1) AS temp_f,
       GREATEST(5,
         CASE b.use_type WHEN 'OFFICE' THEN 80 WHEN 'TEST_LAB' THEN 220 WHEN 'DATA_CENTER' THEN 300 ELSE 40 END
       + CASE WHEN b.use_type = 'OFFICE'      AND w.dow <= 5 AND w.hr BETWEEN 7 AND 18 THEN 150
              WHEN b.use_type = 'TEST_LAB'    AND w.dow <= 5 AND w.hr BETWEEN 6 AND 21 THEN 60
              WHEN b.use_type = 'WAREHOUSE'   AND w.dow <= 6 AND w.hr BETWEEN 6 AND 17 THEN 40
              WHEN b.use_type = 'DATA_CENTER' THEN 10 ELSE 0 END
       + CASE b.use_type WHEN 'OFFICE' THEN 6 WHEN 'TEST_LAB' THEN 4 WHEN 'DATA_CENTER' THEN 3 ELSE 2 END
         * (GREATEST(0, w.temp_f - 68) + 0.5 * GREATEST(0, 58 - w.temp_f))
       ) * (1 + NORMAL(0, 0.04, RANDOM())) AS building_kw
FROM AERO_DEMO.FACILITIES.BUILDINGS b CROSS JOIN w;

CREATE OR REPLACE TEMPORARY TABLE AERO_DEMO.RAW.TMP_IOT AS
WITH sensors AS (
    SELECT SEQ4() + 1 AS sn FROM TABLE(GENERATOR(ROWCOUNT => 100))
)
SELECT OBJECT_CONSTRUCT(
    'building', bh.building,
    'sensor_id', 'SNS-' || LPAD(s.sn::STRING, 4, '0'),
    'ts', bh.ts,
    'outside_temp_f', bh.temp_f,
    'hvac', OBJECT_CONSTRUCT('supply_temp_f', ROUND(55 + NORMAL(0, 1.5, RANDOM()), 1),
                             'return_temp_f', ROUND(70 + 0.08 * (bh.temp_f - 60) + NORMAL(0, 1.5, RANDOM()), 1),
                             'fan_pct', LEAST(100, GREATEST(15, ROUND(30 + 2 * ABS(bh.temp_f - 63) + NORMAL(0, 5, RANDOM()))))),
    'power', OBJECT_CONSTRUCT('kw', ROUND(bh.building_kw / 25 * (1 + NORMAL(0, 0.03, RANDOM())), 3),
                              'pf', ROUND(UNIFORM(0.88::FLOAT, 0.99::FLOAT, RANDOM()), 3))
) AS v
FROM sensors s
JOIN AERO_DEMO.RAW.TMP_BLDG_HOUR bh
  ON bh.building = ARRAY_CONSTRUCT('DEMO_BLDG_A1','DEMO_BLDG_B2','DEMO_BLDG_C3','DEMO_BLDG_D4')[FLOOR((s.sn - 1) / 25)]::STRING;

REMOVE @AERO_DEMO.RAW.LANDING/iot/;
COPY INTO @AERO_DEMO.RAW.LANDING/iot/batch_
  FROM (SELECT v FROM AERO_DEMO.RAW.TMP_IOT)
  FILE_FORMAT = (TYPE = JSON COMPRESSION = GZIP) MAX_FILE_SIZE = 4194304 OVERWRITE = TRUE;

-- 7-day hourly outside-temperature forecast (input to the energy forecast model)
INSERT OVERWRITE INTO AERO_DEMO.FACILITIES.WEATHER_FORECAST
SELECT DATEADD(hour, SEQ4(), '2026-11-17 00:00:00'::TIMESTAMP_NTZ),
       ROUND(58 + 10 * SIN(2 * PI() * (HOUR(DATEADD(hour, SEQ4(), '2026-11-17 00:00:00'::TIMESTAMP_NTZ)) - 9) / 24)
             - 0.15 * ((1000 + SEQ4()) / 24) + NORMAL(0, 1, RANDOM()), 1)
FROM TABLE(GENERATOR(ROWCOUNT => 168));

-- ---------------- SPACE_OPS: ground contacts (5,000) ----------------
INSERT OVERWRITE INTO AERO_DEMO.SPACE_OPS.GROUND_CONTACTS
WITH p AS (
    SELECT SEQ4() AS i, UNIFORM(1, 12, RANDOM()) AS n,
           ARRAY_CONSTRUCT('DEMO_GS_NORTH','DEMO_GS_SOUTH','DEMO_GS_EAST','DEMO_GS_WEST')[UNIFORM(0,3,RANDOM())]::STRING AS gs,
           DATEADD(minute, UNIFORM(0, 174*1440 - 1, RANDOM()), '2026-05-27 00:00:00'::TIMESTAMP_NTZ) AS aos
    FROM TABLE(GENERATOR(ROWCOUNT => 5000))
)
SELECT 'PASS-' || LPAD(i::STRING, 6, '0'), 'AURORA-' || n, gs, aos,
       UNIFORM(4, 14, RANDOM()), ROUND(UNIFORM(0.5::FLOAT, 12::FLOAT, RANDOM()), 2),
       IFF(UNIFORM(0::FLOAT,1::FLOAT,RANDOM()) < 0.03 + IFF(gs = 'DEMO_GS_SOUTH', 0.07, 0) + IFF(MOD(n,4) = 2, 0.05, 0),
           'DROPPED', 'COMPLETE')
FROM p;

-- ---------------- SUPPLY_CHAIN: suppliers (80; 12 chronically late) ----------------
INSERT OVERWRITE INTO AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS
SELECT 'DEMO_SUPPLIER_' || LPAD(n::STRING, 3, '0'),
       ARRAY_CONSTRUCT('Demo Precision','Sample Aero','Fictus Metals','Synth Avionics','Placeholder Thermal','Testman Composites','Demo Fastener','Sample Power','Fictus Fluidics','Synth Optics')[MOD(n,10)]::STRING
         || ' ' || ARRAY_CONSTRUCT('Works','Industries','Systems','Supply','Group','Labs','Corp','Partners')[MOD(n,8)]::STRING || ' ' || n,
       ARRAY_CONSTRUCT('MACHINED_PARTS','ELECTRONICS','COMPOSITES','FASTENERS','THERMAL_HARDWARE','PROPULSION_COMPONENTS','POWER_SYSTEMS','OPTICS')[MOD(n,8)]::STRING,
       ARRAY_CONSTRUCT('WEST','MOUNTAIN','CENTRAL','SOUTHEAST','NORTHEAST')[MOD(n,5)]::STRING,
       (MOD(n,7) <> 3 AND n <> 80 AND MOD(n,3) = 0)
FROM (SELECT SEQ4() + 1 AS n FROM TABLE(GENERATOR(ROWCOUNT => 80)));

-- ---------------- ENGINEERING: part master (500) ----------------
INSERT OVERWRITE INTO AERO_DEMO.ENGINEERING.PARTS
SELECT 'DEMO-PN-' || LPAD(p::STRING, 4, '0'),
       ARRAY_CONSTRUCT('STRUCTURE','AVIONICS','THERMAL','PROPULSION','POWER')[FLOOR((p - 1) / 100)]::STRING,
       ARRAY_CONSTRUCT('STRUCTURE','AVIONICS','THERMAL','PROPULSION','POWER')[FLOOR((p - 1) / 100)]::STRING || ' '
         || ARRAY_CONSTRUCT('bracket','assembly','harness','module','housing','valve','sensor','controller','panel','fitting')[MOD(p,10)]::STRING,
       'DEMO_SUPPLIER_' || LPAD((1 + MOD(p * 37, 80))::STRING, 3, '0')
FROM (SELECT SEQ4() + 1 AS p FROM TABLE(GENERATOR(ROWCOUNT => 500)));

-- ---------------- ENGINEERING: test results (20,000 in 2026) ----------------
INSERT OVERWRITE INTO AERO_DEMO.ENGINEERING.TEST_RESULTS
WITH t AS (
    SELECT SEQ4() AS i, UNIFORM(1, 500, RANDOM()) AS p,
           ARRAY_CONSTRUCT('THERMAL_VACUUM','VIBRATION','SHOCK','EMI')[UNIFORM(0,3,RANDOM())]::STRING AS tt,
           DATEADD(minute, UNIFORM(0, 320*1440 - 1, RANDOM()), '2026-01-01 00:00:00'::TIMESTAMP_NTZ) AS ts,
           UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS u
    FROM TABLE(GENERATOR(ROWCOUNT => 20000))
), f AS (
    SELECT t.*, 1 + MOD(p * 37, 80) AS sup_n,
           (MOD(1 + MOD(p * 37, 80), 7) = 3 OR 1 + MOD(p * 37, 80) = 80) AND MOD(p, 5) < 2 AS weak_part
    FROM t
), r AS (
    SELECT f.*,
           u < CASE tt WHEN 'THERMAL_VACUUM' THEN 0.06 WHEN 'VIBRATION' THEN 0.05 WHEN 'SHOCK' THEN 0.03 ELSE 0.04 END
               + IFF(weak_part AND tt = 'THERMAL_VACUUM', 0.38, IFF(weak_part, 0.05, 0)) AS failed
    FROM f
)
SELECT 'TST-' || LPAD(i::STRING, 6, '0'), 'DEMO-PN-' || LPAD(p::STRING, 4, '0'),
       'DEMO_CAMPAIGN_' || UNIFORM(1, 25, RANDOM()), tt, ts,
       ROUND(IFF(failed, 2.4 + ABS(NORMAL(0, 0.8, RANDOM())), ABS(NORMAL(0, 0.7, RANDOM()))), 3),
       IFF(failed, 'FAIL', 'PASS'),
       IFF(failed,
         ARRAY_CONSTRUCT(
           'Exceeded limit on channel ' || UNIFORM(1,32,RANDOM()) || '; unit placed on quality hold pending review.',
           'Response outside envelope during dwell; fixture checked nominal, part suspected.',
           'Out-of-family reading after cycle ' || UNIFORM(2,8,RANDOM()) || '; retest requested with new unit.',
           'Workmanship defect found at post-test inspection; nonconformance report opened.')[UNIFORM(0,3,RANDOM())]::STRING,
         ARRAY_CONSTRUCT(
           'All channels nominal. No anomalies noted.',
           'Fixture torque verified before run; readings stable through dwell.',
           'Minor thermocouple dropout at cycle ' || UNIFORM(2,8,RANDOM()) || ', resolved after reseating connector.',
           'Resonance near ' || UNIFORM(120,400,RANDOM()) || ' Hz within margin; logged for trending.',
           'Chamber stable throughout; post-test functional check passed.')[UNIFORM(0,4,RANDOM())]::STRING)
FROM r;

-- ---------------- SUPPLY_CHAIN: purchase orders (50,000 over 24 months; OPEN if not yet received) ----------------
INSERT OVERWRITE INTO AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS
WITH o AS (
    SELECT SEQ4() AS i, UNIFORM(1, 500, RANDOM()) AS p,
           DATEADD(day, UNIFORM(0, 729, RANDOM()), '2024-11-17'::DATE) AS od,
           UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS u_sup, UNIFORM(1, 80, RANDOM()) AS rand_sup,
           UNIFORM(1, 500, RANDOM()) AS qty, UNIFORM(20, 120, RANDOM()) AS quoted,
           UNIFORM(0.6::FLOAT, 1.4::FLOAT, RANDOM()) AS cost_mult
    FROM TABLE(GENERATOR(ROWCOUNT => 50000))
), s AS (
    SELECT o.*, IFF(u_sup < 0.8, 1 + MOD(p * 37, 80), rand_sup) AS sup_n,
           ROUND(ARRAY_CONSTRUCT(800, 12000, 3000, 9000, 5000)[FLOOR((p - 1) / 100)]::NUMBER * cost_mult, 2) AS unit_cost
    FROM o
), l AS (
    SELECT s.*,
           IFF(MOD(sup_n, 7) = 3 OR sup_n = 80, NORMAL(26, 9, RANDOM()), NORMAL(1, 4, RANDOM()))
           + IFF(MONTH(od) IN (10, 11, 12), 6, 0) + qty / 100 + IFF(unit_cost > 8000, 4, 0) AS slip
    FROM s
), a AS (
    SELECT l.*, GREATEST(5, quoted + ROUND(slip)) AS actual FROM l
)
SELECT 'PO-' || LPAD(i::STRING, 7, '0'), 'DEMO_SUPPLIER_' || LPAD(sup_n::STRING, 3, '0'),
       'DEMO-PN-' || LPAD(p::STRING, 4, '0'), od, qty, unit_cost, quoted,
       DATEADD(day, quoted, od),
       IFF(DATEADD(day, actual, od) <= '2026-11-16'::DATE, DATEADD(day, actual, od), NULL),
       IFF(DATEADD(day, actual, od) <= '2026-11-16'::DATE, actual, NULL),
       IFF(DATEADD(day, actual, od) <= '2026-11-16'::DATE, 'RECEIVED', 'OPEN')
FROM a;

-- ---------------- ENGINEERING: anomaly reports (2,000, tied to unhealthy satellite-days) ----------------
INSERT OVERWRITE INTO AERO_DEMO.ENGINEERING.ANOMALY_REPORTS
WITH phrases AS (
    SELECT column1 AS sub, PARSE_JSON(column2) AS symptoms, PARSE_JSON(column3) AS causes FROM VALUES
    ('EPS',
     '["battery temperature rose {a} C above prediction during eclipse charging","bus voltage sagged to {v} V during a high-load downlink","battery depth of discharge reached {b} percent above the planned limit","solar array current dropped {b} percent for {a} minutes","a charge controller reset occurred during sunlight entry","the power distribution unit reported an overcurrent trip on heater bus {a}","battery cell imbalance grew to {a}0 mV across the pack","automatic load shed triggered at {v} V"]',
     '["heater controller hysteresis","degraded battery cell capacity","solar array string shadowing at high beta angle","charge controller firmware timing","unexpected payload load during eclipse"]'),
    ('ADCS',
     '["the star tracker lost lock for {a}0 seconds during eclipse exit","reaction wheel {a} current draw increased {b} percent","attitude error peaked at 0.{a} degrees during a slew","gyro bias drifted {a} arc-seconds per hour","the star tracker reported {b} invalid frames in one orbit","magnetorquer duty cycle saturated for {a} minutes","sun sensor and star tracker solutions disagreed by 0.{a} degrees","momentum dump frequency doubled over {a} days"]',
     '["stray light from the solar array entering the star tracker baffle","reaction wheel bearing wear","a stale star catalog after a software load","thermal distortion of the optical bench","magnetic field model error at high latitude"]'),
    ('COMMS',
     '["X-band bit error rate rose to 1e-{a}","the downlink dropped {a} times during passes over DEMO_GS_SOUTH","transponder temperature exceeded {a}5 C","carrier lock took {a}0 seconds longer than nominal","the S-band command uplink was rejected {a} times","transmit power fell {b} percent below nominal","receiver AGC level fluctuated by {a} dB","an unexpected switchover to the redundant transmitter occurred"]',
     '["transponder thermal drift","an antenna pointing offset","ground station weather fade","oscillator aging","RF connector intermittency"]'),
    ('TCS',
     '["the propulsion tank heater cycled every {a} minutes","a radiator panel ran {a} C warmer than predicted","battery heater duty cycle rose to {b} percent","the payload deck dropped below its {a} C survival limit","a thermistor reading jumped {a}0 C and returned","the thermal control loop oscillated with a {a}2 minute period","heater line {a} drew current with the thermostat open","louver position telemetry froze at {b} percent"]',
     '["thermostat setpoint drift","degraded radiator coating","a sensor placement change after integration","heater controller gain mistuning","multilayer insulation damage"]'),
    ('PROPULSION',
     '["tank pressure decayed {a} kPa per day","thruster {a} showed a {b} percent impulse shortfall","catalyst bed temperature spiked to {a}50 C","a latch valve position indicator disagreed with the commanded state","propellant line temperature fell near freezing","a thruster firing caused an unexpected attitude transient","pressure transducer {a} showed a {b} percent offset","a delta-V maneuver underperformed by {b} percent"]',
     '["a slow leak at a fill-drain valve","catalyst bed degradation","valve seat contamination","a line heater failure","transducer calibration drift"]')
), picks AS (
    SELECT sd.satellite_id, sd.day, sd.h, sd.focus_subsystem,
           UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS u_sub, UNIFORM(0, 4, RANDOM()) AS rand_sub
    FROM AERO_DEMO.RAW.TMP_SAT_DAY sd
    CROSS JOIN (SELECT SEQ4() FROM TABLE(GENERATOR(ROWCOUNT => 12)))
    WHERE UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) < 0.02 + 0.55 * sd.h
    ORDER BY RANDOM()
    LIMIT 2000
), labeled AS (
    SELECT picks.*, ROW_NUMBER() OVER (ORDER BY day, satellite_id, u_sub) AS rn,
           IFF(u_sub < 0.7 AND h > 0.2, focus_subsystem,
               ARRAY_CONSTRUCT('EPS','ADCS','COMMS','TCS','PROPULSION')[rand_sub]::STRING) AS sub
    FROM picks
)
SELECT 'AR-' || LPAD(rn::STRING, 5, '0'), l.satellite_id, l.day,
       CASE WHEN l.h > 0.6 THEN 'HIGH' WHEN l.h > 0.3 THEN 'MEDIUM' ELSE 'LOW' END,
       l.sub,
       'During operations on ' || TO_CHAR(l.day, 'YYYY-MM-DD') || ', ' || l.satellite_id || ' reported that '
       || REPLACE(REPLACE(REPLACE(ph.symptoms[UNIFORM(0,7,RANDOM())]::STRING,
            '{a}', UNIFORM(2,9,RANDOM())::STRING), '{b}', UNIFORM(12,45,RANDOM())::STRING),
            '{v}', TO_CHAR(ROUND(UNIFORM(26.1::FLOAT, 27.4::FLOAT, RANDOM()), 1)))
       || '. ' || ARRAY_CONSTRUCT('The trend stabilized within ' || UNIFORM(2,6,RANDOM()) || ' orbits.',
                                  'No other subsystems were affected.',
                                  'The behavior repeated on ' || UNIFORM(2,5,RANDOM()) || ' consecutive passes.',
                                  'Ground station equipment checked nominal.')[UNIFORM(0,3,RANDOM())]::STRING
       || ' The suspected cause is ' || ph.causes[UNIFORM(0,4,RANDOM())]::STRING || '. '
       || ARRAY_CONSTRUCT('Operations reduced load and are monitoring the trend over the next ' || UNIFORM(3,12,RANDOM()) || ' orbits.',
                          'A parameter update is recommended and has been scheduled for engineering review.',
                          'The redundant unit was enabled and the primary unit was placed in standby.',
                          'Engineering opened a root-cause investigation and requested higher-rate telemetry.')[UNIFORM(0,3,RANDOM())]::STRING
FROM labeled l JOIN phrases ph ON ph.sub = l.sub;

-- ---------------- WORKFORCE: employees with synthetic PII (5,000) ----------------
INSERT OVERWRITE INTO AERO_DEMO.WORKFORCE.EMPLOYEES
SELECT 'EMP-' || LPAD(SEQ4()::STRING, 5, '0'),
       ARRAY_CONSTRUCT('Avery','Jordan','Riley','Casey','Morgan','Quinn','Taylor','Skyler','Rowan','Emerson')[UNIFORM(0,9,RANDOM())]::STRING,
       ARRAY_CONSTRUCT('Demo','Sample','Testman','Fictus','Placeholder','Synth','Example','Mockley')[UNIFORM(0,7,RANDOM())]::STRING,
       'user' || SEQ4() || '@demo-aero.example',
       '555-01' || LPAD(UNIFORM(0,99,RANDOM())::STRING, 2, '0') || '-' || LPAD(UNIFORM(0,9999,RANDOM())::STRING, 4, '0'),
       ARRAY_CONSTRUCT('DEMO_LEVEL_1','DEMO_LEVEL_2','DEMO_LEVEL_3')[UNIFORM(0,2,RANDOM())]::STRING,
       ARRAY_CONSTRUCT('SPACE_OPS','ENGINEERING','SUPPLY_CHAIN','FACILITIES','HR')[UNIFORM(0,4,RANDOM())]::STRING
FROM TABLE(GENERATOR(ROWCOUNT => 5000));

-- ---------------- Verify: row counts ----------------
SELECT 'SATELLITES' t, COUNT(*) n FROM AERO_DEMO.SPACE_OPS.SATELLITES
UNION ALL SELECT 'TELEMETRY (staged rows)', COUNT(*) FROM AERO_DEMO.RAW.TMP_TELEMETRY
UNION ALL SELECT 'IOT (staged rows)',       COUNT(*) FROM AERO_DEMO.RAW.TMP_IOT
UNION ALL SELECT 'GROUND_CONTACTS', COUNT(*) FROM AERO_DEMO.SPACE_OPS.GROUND_CONTACTS
UNION ALL SELECT 'PARTS',           COUNT(*) FROM AERO_DEMO.ENGINEERING.PARTS
UNION ALL SELECT 'TEST_RESULTS',    COUNT(*) FROM AERO_DEMO.ENGINEERING.TEST_RESULTS
UNION ALL SELECT 'ANOMALY_REPORTS', COUNT(*) FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS
UNION ALL SELECT 'SUPPLIERS',       COUNT(*) FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS
UNION ALL SELECT 'PURCHASE_ORDERS', COUNT(*) FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS
UNION ALL SELECT 'EMPLOYEES',       COUNT(*) FROM AERO_DEMO.WORKFORCE.EMPLOYEES
UNION ALL SELECT 'BUILDINGS',       COUNT(*) FROM AERO_DEMO.FACILITIES.BUILDINGS
UNION ALL SELECT 'WEATHER_FORECAST',COUNT(*) FROM AERO_DEMO.FACILITIES.WEATHER_FORECAST;

LIST @AERO_DEMO.RAW.LANDING;
