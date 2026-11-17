-- =====================================================================
-- AERO_DEMO  08 - Cortex Search services
-- Three services for the agent's Search tools:
--   ENGINEERING.ANOMALY_SEARCH         anomaly report narratives
--   ENGINEERING.PROCEDURES_SEARCH      test procedures and ops runbooks
--   SUPPLY_CHAIN.AGREEMENTS_SEARCH     supplier quality and delivery agreements
-- Each has filterable attributes so the agent can narrow results by
-- satellite, subsystem, test type, supplier, clause type, etc.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- The search services need SELECT on the source tables and CREATE on the schema.
-- Domain roles already own their schemas; grant CREATE CORTEX SEARCH SERVICE.
GRANT CREATE CORTEX SEARCH SERVICE ON SCHEMA AERO_DEMO.ENGINEERING TO ROLE ENGINEERING_ANALYST;
GRANT CREATE CORTEX SEARCH SERVICE ON SCHEMA AERO_DEMO.SUPPLY_CHAIN TO ROLE SUPPLY_CHAIN_ANALYST;

-- 1. ANOMALY_SEARCH — narrative text from anomaly reports
USE ROLE ENGINEERING_ANALYST;
CREATE OR REPLACE CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.ANOMALY_SEARCH
  ON narrative
  ATTRIBUTES satellite_id, subsystem_truth, severity, reported_date
  WAREHOUSE = AERO_DEMO_WH
  TARGET_LAG = '1 hour'
  COMMENT = 'Semantic search over on-orbit anomaly report narratives (synthetic)'
  AS (
    SELECT report_id, satellite_id, reported_date, severity, subsystem_truth, narrative
    FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS
  );

-- 2. PROCEDURES_SEARCH — test procedure and ops runbook sections
CREATE OR REPLACE CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.PROCEDURES_SEARCH
  ON content
  ATTRIBUTES procedure_id, test_type, section, title
  WAREHOUSE = AERO_DEMO_WH
  TARGET_LAG = '1 hour'
  COMMENT = 'Semantic search over test procedures and operations runbooks (synthetic)'
  AS (
    SELECT chunk_id, procedure_id, title, test_type, revision, section, section_order, content
    FROM AERO_DEMO.ENGINEERING.PROCEDURES
  );

-- 3. AGREEMENTS_SEARCH — supplier quality and delivery agreement clauses
USE ROLE SUPPLY_CHAIN_ANALYST;
CREATE OR REPLACE CORTEX SEARCH SERVICE AERO_DEMO.SUPPLY_CHAIN.AGREEMENTS_SEARCH
  ON content
  ATTRIBUTES supplier_id, clause_type, clause_title, agreement_id
  WAREHOUSE = AERO_DEMO_WH
  TARGET_LAG = '1 hour'
  COMMENT = 'Semantic search over supplier quality and delivery agreements (synthetic)'
  AS (
    SELECT chunk_id, agreement_id, supplier_id, clause_type, clause_title, content
    FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_AGREEMENTS
  );

-- Grant search usage to the roles that will use the agent
USE ROLE ENGINEERING_ANALYST;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.ANOMALY_SEARCH    TO ROLE SPACE_OPS_ENG;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.ANOMALY_SEARCH    TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.ANOMALY_SEARCH    TO ROLE ACCOUNTADMIN;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.PROCEDURES_SEARCH TO ROLE SPACE_OPS_ENG;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.PROCEDURES_SEARCH TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.ENGINEERING.PROCEDURES_SEARCH TO ROLE ACCOUNTADMIN;

USE ROLE SUPPLY_CHAIN_ANALYST;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.SUPPLY_CHAIN.AGREEMENTS_SEARCH TO ROLE ENGINEERING_ANALYST;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.SUPPLY_CHAIN.AGREEMENTS_SEARCH TO ROLE SPACE_OPS_ENG;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.SUPPLY_CHAIN.AGREEMENTS_SEARCH TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON CORTEX SEARCH SERVICE AERO_DEMO.SUPPLY_CHAIN.AGREEMENTS_SEARCH TO ROLE ACCOUNTADMIN;

-- Verify: services exist and are building
USE ROLE ACCOUNTADMIN;
SHOW CORTEX SEARCH SERVICES IN DATABASE AERO_DEMO;
