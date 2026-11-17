-- =====================================================================
-- AERO_DEMO  02 - Table definitions (synthetic data only)
-- Column comments are deliberate: semantic views and AI-generated
-- descriptions build on them. Idempotent (CREATE OR REPLACE).
-- Telemetry and building-IoT data are NOT tables here: they land as JSON
-- files on @RAW.LANDING (script 03) and are ingested in script 04.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- ---------------- SPACE_OPS ----------------
CREATE OR REPLACE TABLE AERO_DEMO.SPACE_OPS.SATELLITES (
  satellite_id   STRING  COMMENT 'Fictional satellite identifier, AURORA-1 .. AURORA-12',
  program_code   STRING  COMMENT 'Fictional program the satellite belongs to (DEMO_ALPHA, DEMO_BRAVO, DEMO_CHARLIE); drives row access',
  orbit_type     STRING  COMMENT 'LEO, MEO or GEO',
  bus_platform   STRING  COMMENT 'Fictional spacecraft bus platform',
  launch_date    DATE    COMMENT 'Launch date'
) COMMENT = 'Satellite fleet reference (synthetic)';

CREATE OR REPLACE TABLE AERO_DEMO.SPACE_OPS.GROUND_CONTACTS (
  pass_id        STRING        COMMENT 'Ground contact pass identifier',
  satellite_id   STRING        COMMENT 'Satellite contacted',
  ground_station STRING        COMMENT 'Fictional ground station (DEMO_GS_NORTH/SOUTH/EAST/WEST)',
  aos_ts         TIMESTAMP_NTZ COMMENT 'Acquisition of signal time',
  duration_min   NUMBER(4,0)   COMMENT 'Pass duration in minutes',
  downlink_gb    NUMBER(6,2)   COMMENT 'Data downlinked in GB',
  pass_status    STRING        COMMENT 'COMPLETE or DROPPED'
) COMMENT = 'Ground station contact passes (synthetic)';

-- ---------------- ENGINEERING ----------------
CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.PARTS (
  part_number         STRING COMMENT 'Fictional part number DEMO-PN-0001 .. DEMO-PN-0500',
  part_family         STRING COMMENT 'STRUCTURE, AVIONICS, THERMAL, PROPULSION or POWER',
  part_description    STRING COMMENT 'Short description',
  primary_supplier_id STRING COMMENT 'Default supplier for this part'
) COMMENT = 'Part master shared by Engineering and Supply Chain (synthetic)';

CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.TEST_RESULTS (
  test_id         STRING        COMMENT 'Test identifier',
  part_number     STRING        COMMENT 'Part under test; joins to PARTS and PURCHASE_ORDERS',
  campaign_id     STRING        COMMENT 'Test campaign DEMO_CAMPAIGN_1 .. 25',
  test_type       STRING        COMMENT 'THERMAL_VACUUM, VIBRATION, SHOCK or EMI',
  test_ts         TIMESTAMP_NTZ COMMENT 'Test completion time',
  deviation_sigma NUMBER(6,3)   COMMENT 'Worst-channel deviation from expected, in standard deviations',
  result          STRING        COMMENT 'PASS or FAIL',
  engineer_notes  STRING        COMMENT 'Free-text engineer notes'
) COMMENT = 'Environmental test lab results (synthetic)';

CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS (
  report_id       STRING COMMENT 'Anomaly report identifier AR-00001 ..',
  satellite_id    STRING COMMENT 'Affected satellite',
  reported_date   DATE   COMMENT 'Date the report was filed',
  severity        STRING COMMENT 'LOW, MEDIUM or HIGH',
  subsystem_truth STRING COMMENT 'Generator ground-truth subsystem (EPS, ADCS, COMMS, TCS, PROPULSION); used to score AI classification',
  narrative       STRING COMMENT 'Free-text engineer narrative of the anomaly'
) COMMENT = 'On-orbit anomaly reports, unstructured narrative (synthetic)';

CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.PROCEDURES (
  chunk_id      STRING      COMMENT 'Unique section identifier',
  procedure_id  STRING      COMMENT 'Procedure document identifier',
  title         STRING      COMMENT 'Procedure title',
  test_type     STRING      COMMENT 'Activity the procedure governs',
  revision      STRING      COMMENT 'Document revision',
  section       STRING      COMMENT 'Section name',
  section_order NUMBER(2,0) COMMENT 'Section order within the document',
  content       STRING      COMMENT 'Section text'
) COMMENT = 'Test procedures and operations runbooks, one row per section (synthetic)';

-- ---------------- SUPPLY_CHAIN ----------------
CREATE OR REPLACE TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS (
  supplier_id   STRING COMMENT 'Fictional supplier DEMO_SUPPLIER_001 .. 080',
  supplier_name STRING COMMENT 'Fictional supplier name',
  category      STRING COMMENT 'Commodity category supplied',
  region        STRING COMMENT 'US region',
  is_preferred  BOOLEAN COMMENT 'On the preferred supplier list'
) COMMENT = 'Supplier master (synthetic; non-aerospace business data)';

CREATE OR REPLACE TABLE AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS (
  po_id            STRING       COMMENT 'Purchase order identifier',
  supplier_id      STRING       COMMENT 'Supplier',
  part_number      STRING       COMMENT 'Part ordered; joins to PARTS and TEST_RESULTS',
  order_date       DATE         COMMENT 'Order placed',
  quantity         NUMBER(6,0)  COMMENT 'Units ordered',
  unit_cost_usd    NUMBER(10,2) COMMENT 'Unit cost in USD',
  quoted_lead_days NUMBER(4,0)  COMMENT 'Lead time quoted by the supplier',
  promised_date    DATE         COMMENT 'order_date + quoted_lead_days',
  received_date    DATE         COMMENT 'Actual receipt date; NULL while OPEN',
  actual_lead_days NUMBER(4,0)  COMMENT 'Actual lead time; NULL while OPEN',
  po_status        STRING       COMMENT 'OPEN or RECEIVED'
) COMMENT = 'Purchase orders (synthetic)';

CREATE OR REPLACE TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_AGREEMENTS (
  chunk_id     STRING COMMENT 'Unique clause identifier',
  agreement_id STRING COMMENT 'Agreement document identifier',
  supplier_id  STRING COMMENT 'Supplier the agreement covers',
  clause_type  STRING COMMENT 'DELIVERY_COMMITMENT, LATE_DELIVERY_PENALTY, QUALITY_HOLD, INSPECTION, ESCALATION or TERM',
  clause_title STRING COMMENT 'Clause heading',
  content      STRING COMMENT 'Clause text'
) COMMENT = 'Supplier quality and delivery agreements, one row per clause (synthetic)';

-- ---------------- WORKFORCE ----------------
CREATE OR REPLACE TABLE AERO_DEMO.WORKFORCE.EMPLOYEES (
  employee_id     STRING COMMENT 'Employee identifier',
  first_name      STRING COMMENT 'First name (synthetic)',
  last_name       STRING COMMENT 'Last name (synthetic)',
  email           STRING COMMENT 'Work email (synthetic, @demo-aero.example)',
  phone           STRING COMMENT 'Phone (synthetic 555-01xx-xxxx)',
  clearance_level STRING COMMENT 'Fictional clearance level DEMO_LEVEL_1 .. 3',
  department      STRING COMMENT 'Department'
) COMMENT = 'Employee directory with synthetic PII';

-- ---------------- FACILITIES ----------------
CREATE OR REPLACE TABLE AERO_DEMO.FACILITIES.BUILDINGS (
  building  STRING      COMMENT 'Fictional building code DEMO_BLDG_A1 .. D4',
  name      STRING      COMMENT 'Building name',
  use_type  STRING      COMMENT 'OFFICE, TEST_LAB, DATA_CENTER or WAREHOUSE',
  sq_ft     NUMBER(8,0) COMMENT 'Floor area'
) COMMENT = 'Campus buildings (synthetic)';

CREATE OR REPLACE TABLE AERO_DEMO.FACILITIES.WEATHER_FORECAST (
  forecast_ts    TIMESTAMP_NTZ COMMENT 'Forecast hour',
  outside_temp_f NUMBER(5,1)   COMMENT 'Forecast outside air temperature, F'
) COMMENT = 'Hourly outside-temperature forecast for the next 7 days, input to the energy forecast model (synthetic)';

-- Domain ownership (data mesh)
GRANT OWNERSHIP ON TABLE AERO_DEMO.SPACE_OPS.SATELLITES             TO ROLE SPACE_OPS_ENG        COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.SPACE_OPS.GROUND_CONTACTS        TO ROLE SPACE_OPS_ENG        COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.ENGINEERING.PARTS                TO ROLE ENGINEERING_ANALYST  COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.ENGINEERING.TEST_RESULTS         TO ROLE ENGINEERING_ANALYST  COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS      TO ROLE ENGINEERING_ANALYST  COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.ENGINEERING.PROCEDURES           TO ROLE ENGINEERING_ANALYST  COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS           TO ROLE SUPPLY_CHAIN_ANALYST COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS     TO ROLE SUPPLY_CHAIN_ANALYST COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_AGREEMENTS TO ROLE SUPPLY_CHAIN_ANALYST COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.WORKFORCE.EMPLOYEES              TO ROLE HR_ANALYST           COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.FACILITIES.BUILDINGS             TO ROLE FACILITIES_ANALYST   COPY CURRENT GRANTS;
GRANT OWNERSHIP ON TABLE AERO_DEMO.FACILITIES.WEATHER_FORECAST      TO ROLE FACILITIES_ANALYST   COPY CURRENT GRANTS;

-- Verify
SELECT table_schema, COUNT(*) AS tables
FROM AERO_DEMO.INFORMATION_SCHEMA.TABLES
WHERE table_schema NOT IN ('INFORMATION_SCHEMA') GROUP BY 1 ORDER BY 1;
