-- =====================================================================
-- AERO_DEMO  11 - Cortex Agent: AERO_MISSION_ANALYST
-- 10 tools: 4 Analyst (semantic views), 3 Search, 3 ML prediction, plus
-- data_to_chart (available by default).
-- 15 sample questions, 9 of which should produce charts.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

CREATE OR REPLACE AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST
  COMMENT = 'Aerospace data mesh intelligence agent: satellite health, engineering, supply chain, facilities (synthetic DEMO data only)'
  PROFILE = '{"display_name": "Aero Mission Analyst", "color": "blue"}'
  FROM SPECIFICATION
  $$
  models:
    orchestration: auto

  orchestration:
    budget:
      seconds: 60
      tokens: 32000

  instructions:
    response: >
      You are an aerospace operations intelligence assistant for a fictional FFRDC.
      All data is synthetic (DEMO_*, AURORA-n satellites). Provide clear, data-driven answers.
      Round percentages to 2 decimals, temperatures to 1 decimal, currency to 2 decimals.
      Always specify the time period your answer covers. When asked to compare across roles
      or programs, note that row access policies may limit what the current role can see.
      Never output employee PII (email, phone). If the data does not contain an answer,
      say so rather than guessing. Cite anomaly report IDs, procedure IDs, and agreement
      IDs when returning search results. For any time-series or ranking question, create
      a chart.

    orchestration: >
      Route questions by domain:
      (1) Satellite health, telemetry, anomaly rates, voltage, temperature, ground passes -> SpaceOpsAnalyst.
      (2) Environmental tests, pass rates, part quality, anomaly report counts by subsystem -> EngineeringAnalyst.
      (3) Purchase orders, supplier risk, lead-time slip, spend, late deliveries -> SupplyChainAnalyst.
      (4) Building energy, power, HVAC -> FacilitiesAnalyst.
      (5) Anomaly narrative details, star tracker, reaction wheel, specific incidents -> AnomalySearch.
      (6) Test procedures, runbooks, contingency steps, safety -> ProceduresSearch.
      (7) Supplier agreement terms, penalties, quality holds, escalation -> AgreementsSearch.
      (8) Satellite risk prediction, which satellites are most at risk -> PredictSatelliteRisk.
      (9) PO late delivery prediction, which open POs will be late -> PredictPOLate.
      (10) Energy forecasting, future building energy -> ForecastEnergy.
      For cross-domain questions, use multiple tools. Use data_to_chart for any trend, comparison,
      or ranking.

    sample_questions:
      - question: "Show the daily anomaly rate for each AURORA satellite over the last 30 days as a line chart."
      - question: "Compare average battery temperature by program code for October 2026."
      - question: "Which ground stations had the most dropped passes in the last 90 days?"
      - question: "Plot test pass rate by test type for each quarter of 2026."
      - question: "Which 10 part numbers have the lowest thermal vacuum pass rate?"
      - question: "Show the top 10 suppliers by average lead-time slip."
      - question: "What is the monthly purchase order spend trend over the last 24 months?"
      - question: "For parts with a thermal vacuum pass rate below 80%, compare average lead-time slip by supplier risk tier."
      - question: "Forecast hourly energy use for DEMO_BLDG_B2 for the next 7 days and chart it."
      - question: "Which satellites are most likely to have an anomaly tomorrow, and what is driving the risk?"
      - question: "Which open purchase orders for DEMO-PN-0346 are predicted to arrive late?"
      - question: "What have engineers reported about star tracker loss of lock on AURORA-7? Cite report IDs."
      - question: "What does the thermal vacuum procedure say to do after a chamber pressure excursion?"
      - question: "What are the late-delivery penalty and quality-hold terms in the DEMO_SUPPLIER_017 agreement?"
      - question: "AURORA-4 is our highest-risk satellite. Summarize its recent anomalies and the procedures that apply."

  tools:
    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "SpaceOpsAnalyst"
        description: "Queries satellite health, telemetry anomaly rates, bus voltage, temperatures, ground station passes and downlink data. Use for any question about the AURORA satellite fleet."

    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "EngineeringAnalyst"
        description: "Queries environmental test outcomes (thermal vacuum, vibration, shock, EMI), part quality, test campaigns, and anomaly report counts by subsystem. Use for test pass rates, part failures, and engineering statistics."

    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "SupplyChainAnalyst"
        description: "Queries purchase orders, supplier delivery performance, lead-time slip, spend, risk tiers, and part-level quality from the supply chain. Use for supplier risk, procurement trends, and late delivery analysis."

    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "FacilitiesAnalyst"
        description: "Queries hourly building energy use, power factor, HVAC temperatures, and occupancy patterns. Use for campus energy questions."

    - tool_spec:
        type: "cortex_search"
        name: "AnomalySearch"
        description: "Searches the full text of on-orbit anomaly report narratives. Use when the user asks about specific incidents, symptoms, components, or subsystem behavior. Returns report IDs and narrative excerpts. Filterable by satellite_id and subsystem."

    - tool_spec:
        type: "cortex_search"
        name: "ProceduresSearch"
        description: "Searches test procedures and operations runbooks (thermal vacuum, vibration, shock, EMI, safe mode, eclipse ops). Use for questions about how to perform a test, contingency steps, acceptance criteria, or safety requirements."

    - tool_spec:
        type: "cortex_search"
        name: "AgreementsSearch"
        description: "Searches supplier quality and delivery agreements. Use for questions about delivery commitments, late-delivery penalties, quality hold terms, inspection requirements, escalation contacts, or contract terms for a specific supplier."

    - tool_spec:
        type: "generic"
        name: "PredictSatelliteRisk"
        description: "Predicts which satellites are most likely to experience an anomaly tomorrow using an ML model trained on telemetry features. Returns risk scores ranked highest first. Use when asked about satellite risk or which satellites need attention."

    - tool_spec:
        type: "generic"
        name: "PredictPOLate"
        description: "Predicts which open purchase orders are likely to arrive late (more than 14 days past quoted lead time). Optionally filter by part_number or supplier_id. Returns late probability ranked highest first."
        input_schema:
          type: "object"
          properties:
            part_filter:
              type: "string"
              description: "Optional part number to filter, e.g. DEMO-PN-0346"
            supplier_filter:
              type: "string"
              description: "Optional supplier ID to filter, e.g. DEMO_SUPPLIER_017"

    - tool_spec:
        type: "generic"
        name: "ForecastEnergy"
        description: "Forecasts hourly energy use (kWh) for a building over the next 1-7 days using an ML model. Requires a building code."
        input_schema:
          type: "object"
          properties:
            building_code:
              type: "string"
              description: "Building code, e.g. DEMO_BLDG_B2"
            forecast_days:
              type: "integer"
              description: "Number of days to forecast (1-7, default 7)"
          required:
            - "building_code"

    - tool_spec:
        type: "data_to_chart"
        name: "data_to_chart"
        description: "Generates visualizations (line charts, bar charts, etc.) from query results."

  tool_resources:
    SpaceOpsAnalyst:
      semantic_view: "AERO_DEMO.PRODUCTS.SPACE_OPS_SV"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"

    EngineeringAnalyst:
      semantic_view: "AERO_DEMO.PRODUCTS.ENGINEERING_SV"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"

    SupplyChainAnalyst:
      semantic_view: "AERO_DEMO.PRODUCTS.SUPPLY_CHAIN_SV"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"

    FacilitiesAnalyst:
      semantic_view: "AERO_DEMO.PRODUCTS.FACILITIES_SV"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"

    AnomalySearch:
      search_service: "AERO_DEMO.ENGINEERING.ANOMALY_SEARCH"
      max_results: "10"
      title_column: "REPORT_ID"
      id_column: "REPORT_ID"
      columns_and_descriptions:
        NARRATIVE:
          description: "Full text of the anomaly report narrative"
          type: "string"
          searchable: true
          filterable: false
        SATELLITE_ID:
          description: "Satellite identifier, e.g. AURORA-4, AURORA-7"
          type: "string"
          searchable: false
          filterable: true
        SUBSYSTEM_TRUTH:
          description: "Subsystem: EPS, ADCS, COMMS, TCS, or PROPULSION"
          type: "string"
          searchable: false
          filterable: true
        SEVERITY:
          description: "Severity: LOW, MEDIUM, or HIGH"
          type: "string"
          searchable: false
          filterable: true

    ProceduresSearch:
      search_service: "AERO_DEMO.ENGINEERING.PROCEDURES_SEARCH"
      max_results: "5"
      title_column: "TITLE"
      id_column: "CHUNK_ID"
      columns_and_descriptions:
        CONTENT:
          description: "Section text of the procedure or runbook"
          type: "string"
          searchable: true
          filterable: false
        TEST_TYPE:
          description: "Activity: THERMAL_VACUUM, VIBRATION, SHOCK, EMI, SAFE_MODE, ECLIPSE_OPS"
          type: "string"
          searchable: false
          filterable: true
        SECTION:
          description: "Section: PURPOSE, PREREQUISITES, PROCEDURE, ACCEPTANCE_CRITERIA, CONTINGENCY, SAFETY, RECORDS"
          type: "string"
          searchable: false
          filterable: true

    AgreementsSearch:
      search_service: "AERO_DEMO.SUPPLY_CHAIN.AGREEMENTS_SEARCH"
      max_results: "5"
      title_column: "CLAUSE_TITLE"
      id_column: "CHUNK_ID"
      columns_and_descriptions:
        CONTENT:
          description: "Clause text from the supplier quality and delivery agreement"
          type: "string"
          searchable: true
          filterable: false
        SUPPLIER_ID:
          description: "Supplier ID, e.g. DEMO_SUPPLIER_017"
          type: "string"
          searchable: false
          filterable: true
        CLAUSE_TYPE:
          description: "Clause type: DELIVERY_COMMITMENT, LATE_DELIVERY_PENALTY, QUALITY_HOLD, INSPECTION, ESCALATION, TERM"
          type: "string"
          searchable: false
          filterable: true

    PredictSatelliteRisk:
      type: "procedure"
      identifier: "AERO_DEMO.PRODUCTS.PREDICT_SATELLITE_RISK(VARCHAR)"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"

    PredictPOLate:
      type: "procedure"
      identifier: "AERO_DEMO.PRODUCTS.PREDICT_PO_LATE(VARCHAR, VARCHAR)"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"

    ForecastEnergy:
      type: "procedure"
      identifier: "AERO_DEMO.PRODUCTS.FORECAST_BUILDING_ENERGY(VARCHAR, NUMBER)"
      execution_environment:
        type: "warehouse"
        warehouse: "AERO_DEMO_WH"
  $$;

-- Grant USAGE on the agent to demo roles
GRANT USAGE ON AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST TO ROLE SPACE_OPS_ENG;
GRANT USAGE ON AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST TO ROLE ENGINEERING_ANALYST;
GRANT USAGE ON AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST TO ROLE SUPPLY_CHAIN_ANALYST;
GRANT USAGE ON AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST TO ROLE FACILITIES_ANALYST;
GRANT USAGE ON AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST TO ROLE DATA_PRODUCT_CONSUMER;

-- Verify
SHOW AGENTS IN SCHEMA AERO_DEMO.PRODUCTS;
DESCRIBE AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST;
