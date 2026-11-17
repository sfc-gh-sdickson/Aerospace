-- =====================================================================
-- AERO_DEMO  07 - Semantic views for Cortex Analyst (agent tools)
--   PRODUCTS.SPACE_OPS_SV     satellite health, telemetry anomalies, ground passes
--   PRODUCTS.ENGINEERING_SV   test outcomes, part quality, AI-enriched anomaly reports
--   PRODUCTS.SUPPLY_CHAIN_SV  purchase orders, supplier delivery risk, part quality
--   PRODUCTS.FACILITIES_SV    hourly building energy
-- Semantic views run with owner's rights (callers need SELECT on the view
-- only), but row access policies still evaluate the CALLER's role, so the
-- program-level row policy on SATELLITE_HEALTH_DAILY applies through the view.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- ---------------- Helper views: one row per part / per supplier ----------------
USE ROLE ENGINEERING_ANALYST;
CREATE OR REPLACE VIEW AERO_DEMO.ENGINEERING.PART_QUALITY
  COMMENT = 'One row per part: family, primary supplier and environmental test pass rates (synthetic)'
AS
SELECT p.part_number, p.part_family, p.part_description, p.primary_supplier_id,
       COUNT(t.test_id)                                                            AS tests_run,
       ROUND(100 * COUNT_IF(t.result = 'PASS') / NULLIF(COUNT(t.test_id), 0), 1)    AS overall_pass_rate_pct,
       COUNT_IF(t.test_type = 'THERMAL_VACUUM')                                    AS tvac_tests_run,
       ROUND(100 * COUNT_IF(t.test_type = 'THERMAL_VACUUM' AND t.result = 'PASS')
             / NULLIF(COUNT_IF(t.test_type = 'THERMAL_VACUUM'), 0), 1)             AS tvac_pass_rate_pct,
       COALESCE(ROUND(100 * COUNT_IF(t.test_type = 'THERMAL_VACUUM' AND t.result = 'PASS')
             / NULLIF(COUNT_IF(t.test_type = 'THERMAL_VACUUM'), 0), 1), 100) < 80   AS is_tvac_weak
FROM AERO_DEMO.ENGINEERING.PARTS p
LEFT JOIN AERO_DEMO.ENGINEERING.TEST_RESULTS t ON t.part_number = p.part_number
GROUP BY 1, 2, 3, 4;

USE ROLE SUPPLY_CHAIN_ANALYST;
CREATE OR REPLACE VIEW AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_SCORECARD
  COMMENT = 'One row per supplier: delivery performance and risk tier across all received POs (synthetic)'
AS
SELECT s.supplier_id, s.supplier_name, s.category, s.region, s.is_preferred,
       COUNT(o.po_id)                                                        AS po_count,
       COUNT_IF(o.po_status = 'OPEN')                                        AS open_po_count,
       ROUND(AVG(o.actual_lead_days - o.quoted_lead_days), 1)                AS avg_lead_slip_days,
       ROUND(100 * COUNT_IF(o.received_date <= DATEADD(day, 7, o.promised_date))
             / NULLIF(COUNT_IF(o.po_status = 'RECEIVED'), 0), 1)             AS on_time_pct,
       CASE WHEN AVG(o.actual_lead_days - o.quoted_lead_days) > 20 THEN 'HIGH'
            WHEN AVG(o.actual_lead_days - o.quoted_lead_days) > 7  THEN 'MEDIUM' ELSE 'LOW' END AS risk_tier
FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS s
LEFT JOIN AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS o ON o.supplier_id = s.supplier_id
GROUP BY 1, 2, 3, 4, 5;

-- Semantic views are owned by ACCOUNTADMIN (shared PRODUCTS schema); it needs to read the helper views
USE ROLE ACCOUNTADMIN;

-- =====================================================================
-- 1. SPACE_OPS_SV
-- =====================================================================
CREATE OR REPLACE SEMANTIC VIEW AERO_DEMO.PRODUCTS.SPACE_OPS_SV
  TABLES (
    satellites AS AERO_DEMO.SPACE_OPS.SATELLITES
      PRIMARY KEY (satellite_id)
      WITH SYNONYMS ('satellite', 'spacecraft', 'fleet', 'vehicle')
      COMMENT = 'Satellite fleet reference: program, orbit and bus platform',
    health AS AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY
      PRIMARY KEY (satellite_id, health_date)
      WITH SYNONYMS ('satellite health', 'daily health', 'telemetry summary', 'anomalies')
      COMMENT = 'Daily health per satellite from telemetry: voltages, temperatures and subsystem anomaly counts',
    passes AS AERO_DEMO.SPACE_OPS.GROUND_CONTACTS
      PRIMARY KEY (pass_id)
      WITH SYNONYMS ('ground contact', 'ground pass', 'contact', 'downlink pass')
      COMMENT = 'Ground station contact passes, complete or dropped'
  )
  RELATIONSHIPS (
    health_to_satellites AS health (satellite_id) REFERENCES satellites,
    passes_to_satellites AS passes (satellite_id) REFERENCES satellites
  )
  FACTS (
    health.subsystem_readings AS subsystem_readings COMMENT = 'Subsystem readings received in the day',
    health.anomaly_readings   AS anomaly_readings   COMMENT = 'Subsystem readings flagged ANOMALY in the day',
    health.eps_anomalies      AS eps_anomalies      COMMENT = 'Electrical power subsystem anomalies',
    health.adcs_anomalies     AS adcs_anomalies     COMMENT = 'Attitude determination and control anomalies',
    health.comms_anomalies    AS comms_anomalies    COMMENT = 'Communications anomalies',
    health.tcs_anomalies      AS tcs_anomalies      COMMENT = 'Thermal control anomalies',
    health.avg_bus_voltage    AS avg_bus_voltage    COMMENT = 'Average bus voltage (V) for the day',
    health.min_bus_voltage    AS min_bus_voltage    COMMENT = 'Lowest bus voltage (V) for the day',
    health.avg_battery_temp_c AS avg_battery_temp_c COMMENT = 'Average battery temperature (C) for the day',
    health.max_battery_temp_c AS max_battery_temp_c COMMENT = 'Highest battery temperature (C) for the day',
    passes.downlink_gb        AS downlink_gb        COMMENT = 'Data downlinked in the pass (GB)',
    passes.duration_min       AS duration_min       COMMENT = 'Pass duration (minutes)',
    passes.is_dropped         AS IFF(pass_status = 'DROPPED', 1, 0) COMMENT = '1 if the pass dropped, else 0'
  )
  DIMENSIONS (
    satellites.satellite_id AS satellite_id
      WITH SYNONYMS = ('satellite', 'satellite name', 'AURORA') COMMENT = 'Satellite identifier AURORA-1 .. AURORA-12'
      SAMPLE_VALUES ('AURORA-1', 'AURORA-4', 'AURORA-7', 'AURORA-11'),
    satellites.program_code AS program_code
      WITH SYNONYMS = ('program', 'mission program') COMMENT = 'Program the satellite belongs to'
      SAMPLE_VALUES ('DEMO_ALPHA', 'DEMO_BRAVO', 'DEMO_CHARLIE') IS_ENUM,
    satellites.orbit_type AS orbit_type
      WITH SYNONYMS = ('orbit', 'orbit regime') COMMENT = 'Orbit regime' SAMPLE_VALUES ('LEO', 'MEO', 'GEO') IS_ENUM,
    satellites.bus_platform AS bus_platform COMMENT = 'Spacecraft bus platform',
    health.health_date AS health_date
      WITH SYNONYMS = ('date', 'day', 'telemetry date') COMMENT = 'UTC day of the health record',
    health.health_month AS DATE_TRUNC('month', health_date) COMMENT = 'Month of the health record',
    health.is_nominal AS is_nominal
      WITH SYNONYMS = ('nominal', 'healthy day') COMMENT = 'TRUE when the day''s anomaly rate is below 1 percent',
    passes.ground_station AS ground_station
      WITH SYNONYMS = ('station', 'ground site', 'antenna site') COMMENT = 'Ground station'
      SAMPLE_VALUES ('DEMO_GS_NORTH', 'DEMO_GS_SOUTH', 'DEMO_GS_EAST', 'DEMO_GS_WEST') IS_ENUM,
    passes.pass_status AS pass_status COMMENT = 'COMPLETE or DROPPED' SAMPLE_VALUES ('COMPLETE', 'DROPPED') IS_ENUM,
    passes.pass_date AS DATE(aos_ts) WITH SYNONYMS = ('contact date') COMMENT = 'Date of the pass'
  )
  METRICS (
    health.anomaly_rate_pct AS ROUND(100 * SUM(health.anomaly_readings) / NULLIF(SUM(health.subsystem_readings), 0), 3)
      WITH SYNONYMS = ('anomaly rate', 'fault rate', 'anomaly percentage')
      COMMENT = 'Anomalous readings as a percent of all subsystem readings',
    health.total_anomalies AS SUM(health.anomaly_readings) WITH SYNONYMS = ('anomaly count', 'number of anomalies') COMMENT = 'Total anomalous readings',
    health.avg_battery_temp AS ROUND(AVG(health.avg_battery_temp_c), 2) WITH SYNONYMS = ('battery temperature') COMMENT = 'Average battery temperature (C)',
    health.avg_voltage AS ROUND(AVG(health.avg_bus_voltage), 3) WITH SYNONYMS = ('bus voltage', 'voltage') COMMENT = 'Average bus voltage (V)',
    health.nominal_days AS COUNT_IF(health.is_nominal) COMMENT = 'Satellite-days with anomaly rate below 1 percent',
    health.satellite_days AS COUNT(*) COMMENT = 'Satellite-days observed',
    passes.pass_count AS COUNT(passes.pass_id) WITH SYNONYMS = ('number of passes', 'contacts') COMMENT = 'Ground passes',
    passes.dropped_passes AS SUM(passes.is_dropped) WITH SYNONYMS = ('dropped contacts', 'failed passes') COMMENT = 'Dropped ground passes',
    passes.dropped_pass_rate_pct AS ROUND(100 * SUM(passes.is_dropped) / NULLIF(COUNT(passes.pass_id), 0), 2) COMMENT = 'Dropped passes as a percent of passes',
    passes.total_downlink_gb AS ROUND(SUM(passes.downlink_gb), 1) COMMENT = 'Total data downlinked (GB)'
  )
  COMMENT = 'Space Operations: satellite health, subsystem anomalies and ground station passes (synthetic AURORA fleet)'
  AI_SQL_GENERATION 'Data runs from 2026-05-27 to 2026-11-16. Compute anomaly rate as a ratio of sums, never an average of daily rates. Round percentages to 2 decimals. Order time series by date ascending.'
  AI_VERIFIED_QUERIES (
    daily_anomaly_rate_by_satellite AS (
      QUESTION 'Show the daily anomaly rate for each AURORA satellite over the last 30 days'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT h.health_date, s.satellite_id,
                  ROUND(100 * SUM(h.anomaly_readings) / NULLIF(SUM(h.subsystem_readings), 0), 3) AS anomaly_rate_pct
           FROM health AS h JOIN satellites AS s ON h.satellite_id = s.satellite_id
           WHERE h.health_date >= DATEADD(day, -30, CURRENT_DATE)
           GROUP BY h.health_date, s.satellite_id
           ORDER BY h.health_date, s.satellite_id'
    ),
    battery_temp_by_program_oct AS (
      QUESTION 'Compare average battery temperature by program code for October 2026'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT s.program_code, ROUND(AVG(h.avg_battery_temp_c), 2) AS avg_battery_temp_c
           FROM health AS h JOIN satellites AS s ON h.satellite_id = s.satellite_id
           WHERE h.health_date >= ''2026-10-01'' AND h.health_date < ''2026-11-01''
           GROUP BY s.program_code ORDER BY s.program_code'
    ),
    dropped_passes_by_station AS (
      QUESTION 'Which ground stations had the most dropped passes in the last 90 days?'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT p.ground_station, SUM(p.is_dropped) AS dropped_passes, COUNT(p.pass_id) AS pass_count,
                  ROUND(100 * SUM(p.is_dropped) / NULLIF(COUNT(p.pass_id), 0), 2) AS dropped_pass_rate_pct
           FROM passes AS p
           WHERE p.pass_date >= DATEADD(day, -90, CURRENT_DATE)
           GROUP BY p.ground_station ORDER BY dropped_passes DESC'
    )
  );

-- =====================================================================
-- 2. ENGINEERING_SV
-- =====================================================================
CREATE OR REPLACE SEMANTIC VIEW AERO_DEMO.PRODUCTS.ENGINEERING_SV
  TABLES (
    parts AS AERO_DEMO.ENGINEERING.PART_QUALITY
      PRIMARY KEY (part_number)
      WITH SYNONYMS ('part', 'component', 'part number', 'hardware')
      COMMENT = 'Part master with environmental test pass rates',
    tests AS AERO_DEMO.ENGINEERING.TEST_RESULTS
      PRIMARY KEY (test_id)
      WITH SYNONYMS ('test', 'test result', 'environmental test', 'qualification test')
      COMMENT = 'Individual environmental test results (thermal vacuum, vibration, shock, EMI)',
    anomalies AS AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI
      PRIMARY KEY (report_id)
      WITH SYNONYMS ('anomaly report', 'anomaly', 'incident', 'on-orbit anomaly')
      COMMENT = 'On-orbit anomaly reports with AI-derived subsystem, component, symptom, cause and summary',
    satellites AS AERO_DEMO.SPACE_OPS.SATELLITES
      PRIMARY KEY (satellite_id)
      WITH SYNONYMS ('satellite', 'spacecraft')
      COMMENT = 'Satellite fleet reference'
  )
  RELATIONSHIPS (
    tests_to_parts AS tests (part_number) REFERENCES parts,
    anomalies_to_satellites AS anomalies (satellite_id) REFERENCES satellites
  )
  FACTS (
    tests.deviation_sigma AS deviation_sigma COMMENT = 'Worst-channel deviation (standard deviations)',
    tests.is_pass AS IFF(result = 'PASS', 1, 0) COMMENT = '1 if the test passed',
    tests.is_fail AS IFF(result = 'FAIL', 1, 0) COMMENT = '1 if the test failed'
  )
  DIMENSIONS (
    parts.part_number AS part_number WITH SYNONYMS = ('part', 'PN') COMMENT = 'Part number DEMO-PN-0001 .. 0500',
    parts.part_family AS part_family WITH SYNONYMS = ('family', 'part type') COMMENT = 'Part family'
      SAMPLE_VALUES ('STRUCTURE', 'AVIONICS', 'THERMAL', 'PROPULSION', 'POWER') IS_ENUM,
    parts.primary_supplier_id AS primary_supplier_id WITH SYNONYMS = ('supplier') COMMENT = 'Default supplier for the part',
    parts.tvac_pass_rate_pct AS tvac_pass_rate_pct COMMENT = 'Part-level thermal vacuum pass rate (percent, all tests)',
    parts.is_tvac_weak AS is_tvac_weak COMMENT = 'TRUE when the part''s thermal vacuum pass rate is below 80 percent',
    tests.test_id AS test_id COMMENT = 'Test identifier',
    tests.test_type AS test_type WITH SYNONYMS = ('test kind', 'environment')
      COMMENT = 'Test type. THERMAL_VACUUM is also called TVAC.'
      SAMPLE_VALUES ('THERMAL_VACUUM', 'VIBRATION', 'SHOCK', 'EMI') IS_ENUM,
    tests.campaign_id AS campaign_id WITH SYNONYMS = ('campaign', 'test campaign') COMMENT = 'Test campaign',
    tests.result AS result COMMENT = 'PASS or FAIL' SAMPLE_VALUES ('PASS', 'FAIL') IS_ENUM,
    tests.test_date AS DATE(test_ts) WITH SYNONYMS = ('date tested') COMMENT = 'Test date',
    tests.test_quarter AS DATE(DATE_TRUNC('quarter', test_ts)) WITH SYNONYMS = ('quarter') COMMENT = 'First day of the test quarter',
    anomalies.report_id AS report_id COMMENT = 'Anomaly report identifier',
    anomalies.reported_date AS reported_date COMMENT = 'Date the anomaly was reported',
    anomalies.severity AS severity COMMENT = 'Severity' SAMPLE_VALUES ('LOW', 'MEDIUM', 'HIGH') IS_ENUM,
    anomalies.ai_subsystem AS ai_subsystem WITH SYNONYMS = ('subsystem', 'affected subsystem')
      COMMENT = 'Subsystem assigned by Cortex AI_CLASSIFY'
      SAMPLE_VALUES ('EPS', 'ADCS', 'COMMS', 'TCS', 'PROPULSION') IS_ENUM,
    anomalies.component AS component COMMENT = 'Component extracted by Cortex AI_EXTRACT',
    anomalies.suspected_cause AS suspected_cause COMMENT = 'Suspected cause extracted by Cortex AI_EXTRACT',
    anomalies.ai_summary AS ai_summary COMMENT = 'One-sentence summary generated by Cortex AI_COMPLETE',
    satellites.satellite_id AS satellite_id WITH SYNONYMS = ('satellite') COMMENT = 'Satellite AURORA-1 .. AURORA-12',
    satellites.program_code AS program_code COMMENT = 'Program' SAMPLE_VALUES ('DEMO_ALPHA', 'DEMO_BRAVO', 'DEMO_CHARLIE') IS_ENUM
  )
  METRICS (
    tests.tests_run AS COUNT(tests.test_id) WITH SYNONYMS = ('number of tests', 'test count') COMMENT = 'Tests run',
    tests.tests_failed AS SUM(tests.is_fail) WITH SYNONYMS = ('failures', 'failed tests') COMMENT = 'Failed tests',
    tests.pass_rate_pct AS ROUND(100 * SUM(tests.is_pass) / NULLIF(COUNT(tests.test_id), 0), 2)
      WITH SYNONYMS = ('test pass rate', 'pass percentage', 'yield') COMMENT = 'Passed tests as a percent of tests run',
    tests.avg_deviation AS ROUND(AVG(tests.deviation_sigma), 3) COMMENT = 'Average worst-channel deviation (sigma)',
    anomalies.anomaly_report_count AS COUNT(anomalies.report_id) WITH SYNONYMS = ('number of anomaly reports') COMMENT = 'Anomaly reports'
  )
  COMMENT = 'Engineering: environmental test outcomes, part quality and AI-enriched on-orbit anomaly reports (synthetic)'
  AI_SQL_GENERATION 'TVAC means THERMAL_VACUUM. Compute pass rate as passed tests divided by tests run, never an average of rates. When ranking parts by pass rate, require at least 5 tests. Round percentages to 2 decimals.'
  AI_VERIFIED_QUERIES (
    pass_rate_by_type_quarter AS (
      QUESTION 'Plot test pass rate by test type for each quarter of 2026'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT t.test_quarter, t.test_type,
                  ROUND(100 * SUM(t.is_pass) / NULLIF(COUNT(t.test_id), 0), 2) AS pass_rate_pct, COUNT(t.test_id) AS tests_run
           FROM tests AS t
           WHERE t.test_date >= ''2026-01-01'' AND t.test_date < ''2027-01-01''
           GROUP BY t.test_quarter, t.test_type ORDER BY t.test_quarter, t.test_type'
    ),
    lowest_tvac_parts AS (
      QUESTION 'Which 10 part numbers have the lowest thermal vacuum pass rate?'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT p.part_number, p.part_family, COUNT(t.test_id) AS tvac_tests,
                  ROUND(100 * SUM(t.is_pass) / NULLIF(COUNT(t.test_id), 0), 2) AS tvac_pass_rate_pct
           FROM tests AS t JOIN parts AS p ON t.part_number = p.part_number
           WHERE t.test_type = ''THERMAL_VACUUM''
           GROUP BY p.part_number, p.part_family
           HAVING COUNT(t.test_id) >= 5
           ORDER BY tvac_pass_rate_pct ASC, tvac_tests DESC LIMIT 10'
    ),
    anomalies_by_subsystem AS (
      QUESTION 'How many anomaly reports are there by subsystem?'
      SQL 'SELECT a.ai_subsystem, COUNT(a.report_id) AS anomaly_report_count
           FROM anomalies AS a GROUP BY a.ai_subsystem ORDER BY anomaly_report_count DESC'
    )
  );

-- =====================================================================
-- 3. SUPPLY_CHAIN_SV
-- =====================================================================
CREATE OR REPLACE SEMANTIC VIEW AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV
  TABLES (
    suppliers AS AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_SCORECARD
      PRIMARY KEY (supplier_id)
      WITH SYNONYMS ('supplier', 'vendor', 'supplier scorecard')
      COMMENT = 'Supplier master with delivery performance and risk tier',
    parts AS AERO_DEMO.ENGINEERING.PART_QUALITY
      PRIMARY KEY (part_number)
      WITH SYNONYMS ('part', 'component')
      COMMENT = 'Part master with environmental test pass rates',
    orders AS AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS
      PRIMARY KEY (po_id)
      WITH SYNONYMS ('purchase order', 'PO', 'order', 'procurement')
      COMMENT = 'Purchase orders with quoted and actual lead times'
  )
  RELATIONSHIPS (
    orders_to_suppliers AS orders (supplier_id) REFERENCES suppliers,
    orders_to_parts AS orders (part_number) REFERENCES parts
  )
  FACTS (
    orders.quantity AS quantity COMMENT = 'Units ordered',
    orders.unit_cost_usd AS unit_cost_usd COMMENT = 'Unit cost (USD)',
    orders.line_value_usd AS quantity * unit_cost_usd COMMENT = 'Order value: quantity x unit cost (USD)',
    orders.quoted_lead_days AS quoted_lead_days COMMENT = 'Quoted lead time (days)',
    orders.actual_lead_days AS actual_lead_days COMMENT = 'Actual lead time (days); NULL while OPEN',
    orders.lead_slip_days AS actual_lead_days - quoted_lead_days COMMENT = 'Actual minus quoted lead time (days); NULL while OPEN',
    orders.is_late AS IFF(actual_lead_days - quoted_lead_days > 14, 1, 0) COMMENT = '1 if received more than 14 days after quoted lead time'
  )
  DIMENSIONS (
    suppliers.supplier_id AS supplier_id WITH SYNONYMS = ('supplier', 'vendor id') COMMENT = 'Supplier DEMO_SUPPLIER_001 .. 080',
    suppliers.supplier_name AS supplier_name WITH SYNONYMS = ('vendor name') COMMENT = 'Supplier name',
    suppliers.category AS category WITH SYNONYMS = ('commodity') COMMENT = 'Commodity category',
    suppliers.region AS region COMMENT = 'Supplier region' SAMPLE_VALUES ('WEST', 'MOUNTAIN', 'CENTRAL', 'SOUTHEAST', 'NORTHEAST') IS_ENUM,
    suppliers.is_preferred AS is_preferred COMMENT = 'On the preferred supplier list',
    suppliers.risk_tier AS risk_tier WITH SYNONYMS = ('supplier risk', 'delivery risk')
      COMMENT = 'Supplier delivery risk tier: HIGH (avg slip > 20 days), MEDIUM (> 7), LOW'
      SAMPLE_VALUES ('HIGH', 'MEDIUM', 'LOW') IS_ENUM,
    parts.part_number AS part_number WITH SYNONYMS = ('part', 'PN') COMMENT = 'Part number',
    parts.part_family AS part_family COMMENT = 'Part family' SAMPLE_VALUES ('STRUCTURE', 'AVIONICS', 'THERMAL', 'PROPULSION', 'POWER') IS_ENUM,
    parts.tvac_pass_rate_pct AS tvac_pass_rate_pct WITH SYNONYMS = ('thermal vacuum pass rate', 'TVAC pass rate')
      COMMENT = 'Part-level thermal vacuum pass rate (percent)',
    parts.is_tvac_weak AS is_tvac_weak COMMENT = 'TRUE when the part''s thermal vacuum pass rate is below 80 percent',
    orders.po_id AS po_id COMMENT = 'Purchase order identifier',
    orders.po_status AS po_status COMMENT = 'OPEN or RECEIVED' SAMPLE_VALUES ('OPEN', 'RECEIVED') IS_ENUM,
    orders.order_date AS order_date COMMENT = 'Order date',
    orders.order_month AS DATE_TRUNC('month', order_date) WITH SYNONYMS = ('month') COMMENT = 'Month the order was placed',
    orders.promised_date AS promised_date COMMENT = 'Promised receipt date'
  )
  METRICS (
    orders.po_count AS COUNT(orders.po_id) WITH SYNONYMS = ('number of orders', 'order count') COMMENT = 'Purchase orders',
    orders.total_spend_usd AS ROUND(SUM(orders.line_value_usd), 2) WITH SYNONYMS = ('spend', 'PO spend', 'purchase value') COMMENT = 'Total order value (USD)',
    orders.avg_lead_slip_days AS ROUND(AVG(orders.lead_slip_days), 1)
      WITH SYNONYMS = ('lead time slip', 'average delay', 'late days') COMMENT = 'Average actual minus quoted lead time, received orders (days)',
    orders.late_po_pct AS ROUND(100 * SUM(orders.is_late) / NULLIF(COUNT(orders.actual_lead_days), 0), 2)
      WITH SYNONYMS = ('late rate', 'late delivery rate') COMMENT = 'Received orders more than 14 days late, percent',
    orders.open_po_count AS COUNT_IF(orders.po_status = 'OPEN') COMMENT = 'Open purchase orders'
  )
  COMMENT = 'Supply Chain: purchase orders, supplier delivery risk and part quality (synthetic suppliers)'
  AI_SQL_GENERATION 'Lead-time slip is only meaningful for RECEIVED orders. Round currency to 2 decimals and days to 1 decimal. Months run from 2024-11 to 2026-11.'
  AI_VERIFIED_QUERIES (
    top_suppliers_by_slip AS (
      QUESTION 'Show the top 10 suppliers by average lead-time slip'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT s.supplier_id, s.supplier_name, s.risk_tier, ROUND(AVG(o.lead_slip_days), 1) AS avg_lead_slip_days, COUNT(o.po_id) AS po_count
           FROM orders AS o JOIN suppliers AS s ON o.supplier_id = s.supplier_id
           WHERE o.po_status = ''RECEIVED''
           GROUP BY s.supplier_id, s.supplier_name, s.risk_tier
           ORDER BY avg_lead_slip_days DESC LIMIT 10'
    ),
    monthly_spend AS (
      QUESTION 'What is the monthly purchase order spend trend over the last 24 months?'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT o.order_month, ROUND(SUM(o.line_value_usd), 2) AS total_spend_usd
           FROM orders AS o
           WHERE o.order_date >= DATEADD(month, -24, CURRENT_DATE)
           GROUP BY o.order_month ORDER BY o.order_month'
    ),
    weak_parts_slip_by_tier AS (
      QUESTION 'For parts with a thermal vacuum pass rate below 80%, compare average lead-time slip by supplier risk tier'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT s.risk_tier, ROUND(AVG(o.lead_slip_days), 1) AS avg_lead_slip_days, COUNT(o.po_id) AS po_count
           FROM orders AS o
           JOIN suppliers AS s ON o.supplier_id = s.supplier_id
           JOIN parts AS p ON o.part_number = p.part_number
           WHERE p.tvac_pass_rate_pct < 80 AND o.po_status = ''RECEIVED''
           GROUP BY s.risk_tier ORDER BY avg_lead_slip_days DESC'
    )
  );

-- =====================================================================
-- 4. FACILITIES_SV (supporting view for energy questions)
-- =====================================================================
CREATE OR REPLACE SEMANTIC VIEW AERO_DEMO.PRODUCTS.FACILITIES_SV
  TABLES (
    buildings AS AERO_DEMO.FACILITIES.BUILDINGS
      PRIMARY KEY (building) WITH SYNONYMS ('building', 'facility', 'site') COMMENT = 'Campus buildings',
    energy AS AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY
      PRIMARY KEY (building, usage_hour) WITH SYNONYMS ('energy', 'power use', 'electricity') COMMENT = 'Hourly energy use per building'
  )
  RELATIONSHIPS (energy_to_buildings AS energy (building) REFERENCES buildings)
  FACTS (
    energy.energy_kwh AS energy_kwh COMMENT = 'Energy used in the hour (kWh)',
    energy.outside_temp_f AS outside_temp_f COMMENT = 'Outside air temperature (F)',
    energy.avg_power_factor AS avg_power_factor COMMENT = 'Average power factor'
  )
  DIMENSIONS (
    buildings.building AS building COMMENT = 'Building code'
      SAMPLE_VALUES ('DEMO_BLDG_A1', 'DEMO_BLDG_B2', 'DEMO_BLDG_C3', 'DEMO_BLDG_D4') IS_ENUM,
    buildings.building_name AS name COMMENT = 'Building name',
    buildings.use_type AS use_type COMMENT = 'Building use' SAMPLE_VALUES ('OFFICE', 'TEST_LAB', 'DATA_CENTER', 'WAREHOUSE') IS_ENUM,
    energy.usage_hour AS usage_hour COMMENT = 'Hour bucket',
    energy.usage_date AS DATE(usage_hour) COMMENT = 'Date',
    energy.hour_of_day AS HOUR(usage_hour) COMMENT = 'Hour of day 0-23',
    energy.is_weekday AS DAYOFWEEKISO(usage_hour) <= 5 COMMENT = 'TRUE Monday to Friday'
  )
  METRICS (
    energy.total_kwh AS ROUND(SUM(energy.energy_kwh), 1) WITH SYNONYMS = ('energy use', 'consumption') COMMENT = 'Total energy (kWh)',
    energy.avg_hourly_kwh AS ROUND(AVG(energy.energy_kwh), 1) COMMENT = 'Average hourly energy (kWh)',
    energy.peak_hourly_kwh AS ROUND(MAX(energy.energy_kwh), 1) COMMENT = 'Peak hourly energy (kWh)'
  )
  COMMENT = 'Facilities: hourly energy use per building (synthetic campus)';

-- ---------------- Access: SELECT on the semantic views only ----------------
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SPACE_OPS_SV    TO ROLE SPACE_OPS_ENG;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SPACE_OPS_SV    TO ROLE ENGINEERING_ANALYST;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SPACE_OPS_SV    TO ROLE DATA_PRODUCT_CONSUMER;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.ENGINEERING_SV  TO ROLE SPACE_OPS_ENG;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.ENGINEERING_SV  TO ROLE ENGINEERING_ANALYST;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.ENGINEERING_SV  TO ROLE DATA_PRODUCT_CONSUMER;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV TO ROLE SUPPLY_CHAIN_ANALYST;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV TO ROLE ENGINEERING_ANALYST;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV TO ROLE SPACE_OPS_ENG;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV TO ROLE DATA_PRODUCT_CONSUMER;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.FACILITIES_SV   TO ROLE FACILITIES_ANALYST;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.FACILITIES_SV   TO ROLE SPACE_OPS_ENG;
GRANT SELECT ON SEMANTIC VIEW AERO_DEMO.PRODUCTS.FACILITIES_SV   TO ROLE DATA_PRODUCT_CONSUMER;

-- ---------------- Verify: each view answers through SEMANTIC_VIEW() ----------------
SELECT * FROM SEMANTIC_VIEW(AERO_DEMO.PRODUCTS.SPACE_OPS_SV
  DIMENSIONS satellites.satellite_id METRICS health.anomaly_rate_pct, health.satellite_days)
ORDER BY anomaly_rate_pct DESC LIMIT 5;

SELECT * FROM SEMANTIC_VIEW(AERO_DEMO.PRODUCTS.ENGINEERING_SV
  DIMENSIONS tests.test_type METRICS tests.pass_rate_pct, tests.tests_run)
ORDER BY test_type;

SELECT * FROM SEMANTIC_VIEW(AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV
  DIMENSIONS suppliers.risk_tier METRICS orders.avg_lead_slip_days, orders.po_count)
ORDER BY risk_tier;

SELECT * FROM SEMANTIC_VIEW(AERO_DEMO.PRODUCTS.FACILITIES_SV
  DIMENSIONS buildings.building METRICS energy.total_kwh, energy.peak_hourly_kwh)
ORDER BY building;
