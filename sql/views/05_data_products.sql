-- =====================================================================
-- AERO_DEMO  05 - Domain data products (data mesh)
-- Each product is built and owned by its domain role, in its own schema,
-- documented with table and column comments, refreshed as a dynamic table.
-- Cross-domain composition uses grants only - no data is copied.
-- =====================================================================
USE WAREHOUSE AERO_DEMO_WH;

-- ---------------- SPACE_OPS: SATELLITE_HEALTH_DAILY ----------------
USE ROLE SPACE_OPS_ENG;
CREATE OR REPLACE DYNAMIC TABLE AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY (
  satellite_id         COMMENT 'Fictional satellite AURORA-1 .. AURORA-12',
  program_code         COMMENT 'Fictional program; drives row access',
  orbit_type           COMMENT 'LEO, MEO or GEO',
  health_date          COMMENT 'UTC day',
  avg_bus_voltage      COMMENT 'Average bus voltage (V); nominal is about 28 V',
  min_bus_voltage      COMMENT 'Lowest bus voltage of the day (V)',
  avg_battery_temp_c   COMMENT 'Average battery temperature (C)',
  max_battery_temp_c   COMMENT 'Highest battery temperature of the day (C)',
  avg_panel_temp_c     COMMENT 'Average solar panel temperature (C)',
  subsystem_readings   COMMENT 'Subsystem readings received (4 per telemetry frame)',
  anomaly_readings     COMMENT 'Subsystem readings flagged ANOMALY',
  anomaly_rate_pct     COMMENT 'anomaly_readings / subsystem_readings x 100',
  eps_anomalies        COMMENT 'Anomalies in the electrical power subsystem',
  adcs_anomalies       COMMENT 'Anomalies in attitude determination and control',
  comms_anomalies      COMMENT 'Anomalies in communications',
  tcs_anomalies        COMMENT 'Anomalies in thermal control',
  is_nominal           COMMENT 'TRUE when anomaly_rate_pct is below 1 percent'
)
  TARGET_LAG = '1 hour' WAREHOUSE = AERO_DEMO_WH
  COMMENT = 'DATA PRODUCT (Space Ops): daily health per satellite. Owner SPACE_OPS_ENG. Source TELEMETRY_SUBSYSTEM_DT.'
AS
SELECT d.satellite_id, d.program_code, s.orbit_type,
       DATE(d.reading_ts)                                AS health_date,
       ROUND(AVG(d.bus_voltage), 3)                      AS avg_bus_voltage,
       ROUND(MIN(d.bus_voltage), 3)                      AS min_bus_voltage,
       ROUND(AVG(d.battery_temp_c), 2)                   AS avg_battery_temp_c,
       ROUND(MAX(d.battery_temp_c), 2)                   AS max_battery_temp_c,
       ROUND(AVG(d.panel_temp_c), 2)                     AS avg_panel_temp_c,
       COUNT(*)                                          AS subsystem_readings,
       COUNT_IF(d.status = 'ANOMALY')                    AS anomaly_readings,
       ROUND(100 * COUNT_IF(d.status = 'ANOMALY') / COUNT(*), 3) AS anomaly_rate_pct,
       COUNT_IF(d.status = 'ANOMALY' AND d.subsystem = 'EPS')   AS eps_anomalies,
       COUNT_IF(d.status = 'ANOMALY' AND d.subsystem = 'ADCS')  AS adcs_anomalies,
       COUNT_IF(d.status = 'ANOMALY' AND d.subsystem = 'COMMS') AS comms_anomalies,
       COUNT_IF(d.status = 'ANOMALY' AND d.subsystem = 'TCS')   AS tcs_anomalies,
       (100 * COUNT_IF(d.status = 'ANOMALY') / COUNT(*)) < 1    AS is_nominal
FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT d
JOIN AERO_DEMO.SPACE_OPS.SATELLITES s ON s.satellite_id = d.satellite_id
GROUP BY d.satellite_id, d.program_code, s.orbit_type, DATE(d.reading_ts);

-- ---------------- ENGINEERING: TEST_CAMPAIGN_SUMMARY ----------------
USE ROLE ENGINEERING_ANALYST;
CREATE OR REPLACE DYNAMIC TABLE AERO_DEMO.ENGINEERING.TEST_CAMPAIGN_SUMMARY (
  campaign_id       COMMENT 'Test campaign',
  part_number       COMMENT 'Part tested; joins to SUPPLY_CHAIN.SUPPLIER_RISK',
  part_family       COMMENT 'STRUCTURE, AVIONICS, THERMAL, PROPULSION or POWER',
  test_type         COMMENT 'THERMAL_VACUUM, VIBRATION, SHOCK or EMI',
  test_quarter      COMMENT 'First day of the calendar quarter',
  tests_run         COMMENT 'Tests completed',
  tests_failed      COMMENT 'Tests with result FAIL',
  pass_rate_pct     COMMENT 'Passed / run x 100',
  avg_deviation_sigma COMMENT 'Average worst-channel deviation (sigma)'
)
  TARGET_LAG = '1 hour' WAREHOUSE = AERO_DEMO_WH
  COMMENT = 'DATA PRODUCT (Engineering): test outcomes by campaign, part, test type and quarter. Owner ENGINEERING_ANALYST.'
AS
SELECT t.campaign_id, t.part_number, p.part_family, t.test_type,
       DATE_TRUNC('quarter', t.test_ts)::DATE  AS test_quarter,
       COUNT(*)                                AS tests_run,
       COUNT_IF(t.result = 'FAIL')             AS tests_failed,
       ROUND(100 * COUNT_IF(t.result = 'PASS') / COUNT(*), 2) AS pass_rate_pct,
       ROUND(AVG(t.deviation_sigma), 3)        AS avg_deviation_sigma
FROM AERO_DEMO.ENGINEERING.TEST_RESULTS t
JOIN AERO_DEMO.ENGINEERING.PARTS p ON p.part_number = t.part_number
GROUP BY 1, 2, 3, 4, 5;

-- ---------------- SUPPLY_CHAIN: SUPPLIER_RISK ----------------
USE ROLE SUPPLY_CHAIN_ANALYST;
CREATE OR REPLACE DYNAMIC TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_RISK (
  supplier_id          COMMENT 'Fictional supplier',
  supplier_name        COMMENT 'Fictional supplier name',
  category             COMMENT 'Commodity category',
  part_number          COMMENT 'Part supplied; joins to ENGINEERING.TEST_CAMPAIGN_SUMMARY',
  po_count             COMMENT 'Purchase orders placed',
  open_po_count        COMMENT 'Purchase orders not yet received',
  received_po_count    COMMENT 'Purchase orders received',
  avg_lead_slip_days   COMMENT 'Average actual minus quoted lead time, received POs (days)',
  on_time_pct          COMMENT 'Received POs within 7 days of promise date, percent',
  total_spend_usd      COMMENT 'Sum of quantity x unit cost',
  risk_tier            COMMENT 'HIGH (slip > 20 d), MEDIUM (slip > 7 d) or LOW'
)
  TARGET_LAG = '1 hour' WAREHOUSE = AERO_DEMO_WH
  COMMENT = 'DATA PRODUCT (Supply Chain): delivery risk by supplier and part. Owner SUPPLY_CHAIN_ANALYST.'
AS
SELECT o.supplier_id, s.supplier_name, s.category, o.part_number,
       COUNT(*)                                        AS po_count,
       COUNT_IF(o.po_status = 'OPEN')                  AS open_po_count,
       COUNT_IF(o.po_status = 'RECEIVED')              AS received_po_count,
       ROUND(AVG(o.actual_lead_days - o.quoted_lead_days), 1) AS avg_lead_slip_days,
       ROUND(100 * COUNT_IF(o.received_date <= DATEADD(day, 7, o.promised_date)) / NULLIF(COUNT_IF(o.po_status = 'RECEIVED'), 0), 1) AS on_time_pct,
       ROUND(SUM(o.quantity * o.unit_cost_usd), 2)      AS total_spend_usd,
       CASE WHEN AVG(o.actual_lead_days - o.quoted_lead_days) > 20 THEN 'HIGH'
            WHEN AVG(o.actual_lead_days - o.quoted_lead_days) > 7  THEN 'MEDIUM' ELSE 'LOW' END AS risk_tier
FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS o
JOIN AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS s ON s.supplier_id = o.supplier_id
GROUP BY 1, 2, 3, 4;

-- ---------------- FACILITIES: ENERGY_USAGE_HOURLY ----------------
USE ROLE FACILITIES_ANALYST;
CREATE OR REPLACE DYNAMIC TABLE AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY (
  building          COMMENT 'Fictional building code',
  use_type          COMMENT 'OFFICE, TEST_LAB, DATA_CENTER or WAREHOUSE',
  usage_hour        COMMENT 'Hour bucket',
  energy_kwh        COMMENT 'Energy used in the hour (kWh), summed across sensors',
  avg_power_factor  COMMENT 'Average power factor',
  outside_temp_f    COMMENT 'Outside air temperature (F)',
  hvac_delta_t_f    COMMENT 'Average return minus supply air temperature (F)',
  sensors_reporting COMMENT 'Sensors with a reading in the hour'
)
  TARGET_LAG = '1 hour' WAREHOUSE = AERO_DEMO_WH
  COMMENT = 'DATA PRODUCT (Facilities): hourly energy per building. Owner FACILITIES_ANALYST. Source RAW.IOT_RAW.'
AS
SELECT r.src:building::STRING                         AS building,
       b.use_type,
       DATE_TRUNC('hour', r.src:ts::TIMESTAMP_NTZ)    AS usage_hour,
       ROUND(SUM(r.src:power.kw::FLOAT), 2)           AS energy_kwh,
       ROUND(AVG(r.src:power.pf::FLOAT), 3)           AS avg_power_factor,
       ROUND(AVG(r.src:outside_temp_f::FLOAT), 1)     AS outside_temp_f,
       ROUND(AVG(r.src:hvac.return_temp_f::FLOAT - r.src:hvac.supply_temp_f::FLOAT), 2) AS hvac_delta_t_f,
       COUNT(DISTINCT r.src:sensor_id::STRING)        AS sensors_reporting
FROM AERO_DEMO.RAW.IOT_RAW r
JOIN AERO_DEMO.FACILITIES.BUILDINGS b ON b.building = r.src:building::STRING
GROUP BY 1, 2, 3;

-- ---------------- Publish products to consumers (grants, not copies) ----------------
USE ROLE SPACE_OPS_ENG;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON SCHEMA AERO_DEMO.SPACE_OPS TO ROLE DATA_PRODUCT_CONSUMER;
-- Engineering reads Space Ops data for anomaly investigations (row policy limits programs)
GRANT USAGE ON SCHEMA AERO_DEMO.SPACE_OPS TO ROLE ENGINEERING_ANALYST;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY TO ROLE ENGINEERING_ANALYST;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT TO ROLE ENGINEERING_ANALYST;

USE ROLE ENGINEERING_ANALYST;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.ENGINEERING.TEST_CAMPAIGN_SUMMARY TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON SCHEMA AERO_DEMO.ENGINEERING TO ROLE DATA_PRODUCT_CONSUMER;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.ENGINEERING.TEST_CAMPAIGN_SUMMARY TO ROLE SUPPLY_CHAIN_ANALYST;
GRANT USAGE ON SCHEMA AERO_DEMO.ENGINEERING TO ROLE SUPPLY_CHAIN_ANALYST;

USE ROLE SUPPLY_CHAIN_ANALYST;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_RISK TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON SCHEMA AERO_DEMO.SUPPLY_CHAIN TO ROLE DATA_PRODUCT_CONSUMER;
-- Cross-domain composition: Engineering may read Supply Chain's product
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_RISK TO ROLE ENGINEERING_ANALYST;
GRANT USAGE ON SCHEMA AERO_DEMO.SUPPLY_CHAIN TO ROLE ENGINEERING_ANALYST;

USE ROLE FACILITIES_ANALYST;
GRANT SELECT ON DYNAMIC TABLE AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON SCHEMA AERO_DEMO.FACILITIES TO ROLE DATA_PRODUCT_CONSUMER;

-- ---------------- Cross-domain query (no copies): failing parts that also ship late ----------------
USE ROLE ENGINEERING_ANALYST;
SELECT t.part_number, t.part_family,
       SUM(t.tests_failed) AS tvac_failures,
       ROUND(100 * SUM(t.tests_run - t.tests_failed) / SUM(t.tests_run), 1) AS tvac_pass_rate_pct,
       r.supplier_id, r.risk_tier, r.avg_lead_slip_days
FROM AERO_DEMO.ENGINEERING.TEST_CAMPAIGN_SUMMARY t
JOIN AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_RISK r ON r.part_number = t.part_number
WHERE t.test_type = 'THERMAL_VACUUM' AND r.risk_tier = 'HIGH'
GROUP BY t.part_number, t.part_family, r.supplier_id, r.risk_tier, r.avg_lead_slip_days
HAVING SUM(t.tests_run) >= 5
ORDER BY tvac_pass_rate_pct ASC, tvac_failures DESC
LIMIT 10;

-- ---------------- Verify ----------------
USE ROLE ACCOUNTADMIN;
SELECT 'SATELLITE_HEALTH_DAILY' p, COUNT(*) n FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY
UNION ALL SELECT 'TEST_CAMPAIGN_SUMMARY', COUNT(*) FROM AERO_DEMO.ENGINEERING.TEST_CAMPAIGN_SUMMARY
UNION ALL SELECT 'SUPPLIER_RISK',         COUNT(*) FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_RISK
UNION ALL SELECT 'ENERGY_USAGE_HOURLY',   COUNT(*) FROM AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY;
