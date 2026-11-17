<img src="docs/images/Snowflake_Logo.svg" width="200">

# Aerospace FFRDC Data Mesh Demo (AERO_DEMO)

A self-contained Snowflake demo that models an aerospace FFRDC as a **data mesh**: space operations, engineering, supply chain, workforce, and facilities each own a schema, a role, and their data. Nested JSON telemetry and building IoT land on a stage and flow through dynamic tables into governed data products, which are exposed through four semantic views, three Cortex Search services, and three ML models. A single Cortex Agent, `AERO_MISSION_ANALYST`, answers cross-domain questions in natural language with charts, citations, and predictions.

> **Synthetic data only.** Every name is fictional (`DEMO_*`, `AURORA-n` satellites, `@demo-aero.example` emails). No CUI, no ITAR-controlled data, no real programs, people, or suppliers.

## Architecture

<img src="docs/images/architecture.svg" width="800">

## Data Model

One database (`AERO_DEMO`), one warehouse (`AERO_DEMO_WH`, XSMALL, 60s auto-suspend), 8 schemas, 14 base tables, 3 views, 5 dynamic tables.

| Schema | Owner role | Objects |
|---|---|---|
| `RAW` | ACCOUNTADMIN | `@LANDING` stage, `JSON_FF` file format, `TELEMETRY_RAW`, `IOT_RAW` |
| `SPACE_OPS` | SPACE_OPS_ENG | `SATELLITES`, `GROUND_CONTACTS`, DT `TELEMETRY_SUBSYSTEM_DT`, DT `SATELLITE_HEALTH_DAILY` |
| `ENGINEERING` | ENGINEERING_ANALYST | `PARTS`, `TEST_RESULTS`, `ANOMALY_REPORTS`, `ANOMALY_REPORTS_ENRICHED`, `PROCEDURES`, view `ANOMALY_REPORTS_AI`, view `PART_QUALITY`, DT `TEST_CAMPAIGN_SUMMARY` |
| `SUPPLY_CHAIN` | SUPPLY_CHAIN_ANALYST | `SUPPLIERS`, `PURCHASE_ORDERS`, `SUPPLIER_AGREEMENTS`, view `SUPPLIER_SCORECARD`, DT `SUPPLIER_RISK` |
| `WORKFORCE` | HR_ANALYST | `EMPLOYEES` (synthetic PII, tag-masked) |
| `FACILITIES` | FACILITIES_ANALYST | `BUILDINGS`, `WEATHER_FORECAST`, DT `ENERGY_USAGE_HOURLY` |
| `GOVERNANCE` | AERO_DATA_STEWARD | `PII_LEVEL` tag, `MASK_PII_STRING`, `RAP_PROGRAM`, `PROGRAM_ENTITLEMENTS` |
| `PRODUCTS` | ACCOUNTADMIN | 4 semantic views, 3 Cortex Search services, 3 models, 3 ML procedures, agent |

## Agent Tools

`AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST`

| # | Tool | Type | Purpose |
|---|---|---|---|
| 1 | SpaceOpsAnalyst | Cortex Analyst (`SPACE_OPS_SV`) | Satellite health, telemetry, ground contacts |
| 2 | EngineeringAnalyst | Cortex Analyst (`ENGINEERING_SV`) | Test results, pass rates, part quality |
| 3 | SupplyChainAnalyst | Cortex Analyst (`SUPPLY_CHAIN_SV`) | POs, spend, supplier lead-time slip and risk |
| 4 | FacilitiesAnalyst | Cortex Analyst (`FACILITIES_SV`) | Building energy use and weather |
| 5 | AnomalySearch | Cortex Search (`ANOMALY_SEARCH`) | 2,000 anomaly report narratives |
| 6 | ProceduresSearch | Cortex Search (`PROCEDURES_SEARCH`) | 420 test procedure chunks |
| 7 | AgreementsSearch | Cortex Search (`AGREEMENTS_SEARCH`) | 480 supplier agreement chunks |
| 8 | PredictSatelliteRisk | Procedure `PREDICT_SATELLITE_RISK(VARCHAR)` | Next-day anomaly risk per satellite |
| 9 | PredictPOLate | Procedure `PREDICT_PO_LATE(VARCHAR, VARCHAR)` | Late-delivery probability for open POs |
| 10 | ForecastEnergy | Procedure `FORECAST_BUILDING_ENERGY(VARCHAR, NUMBER)` | Hourly building energy forecast |

The agent also has the built-in `data_to_chart` capability for chart output.

## File Execution Order

Run as `ACCOUNTADMIN`, in order. Step-by-step instructions with verification: [docs/AGENT_SETUP.md](docs/AGENT_SETUP.md).

1. `sql/setup/01_database_schemas_roles.sql`
2. `sql/setup/01b_release_shared_data_steward.sql`
3. `sql/setup/02_create_tables.sql`
4. `sql/data/03_generate_synthetic_data.sql`
5. `sql/data/03b_generate_documents.sql`
6. `sql/ingest/04_json_ingest_dynamic_table.sql`
7. `sql/ingest/04b_schema_drift_demo.sql`
8. `sql/views/05_data_products.sql`
9. `sql/views/06_governance_policies.sql`
10. `sql/views/06b_lineage_audit_demo.sql`
11. `sql/views/07_create_semantic_views.sql`
12. `sql/views/07a_ai_enrichment.sql`
13. `sql/search/08_create_cortex_search.sql`
14. `sql/models/09_train_models.sql`
15. `sql/models/10_ml_model_functions.sql`
16. `sql/agent/11_create_agent.sql`

Teardown: `sql/ops/RESET.sql`.

<img src="docs/images/deployment_flow.svg" width="800">

## ML Models

Registered in the Snowflake Model Registry under `AERO_DEMO.PRODUCTS`.

| Model | Algorithm | Target | Metric | Serving procedure |
|---|---|---|---|---|
| `SAT_ANOMALY_RISK` | XGBoost classifier | Anomaly next day | AUC 0.9851 | `PREDICT_SATELLITE_RISK(VARCHAR)` |
| `PO_LATE_DELIVERY` | XGBoost classifier | PO arrives late | AUC 0.8665 | `PREDICT_PO_LATE(VARCHAR, VARCHAR)` |
| `BUILDING_ENERGY_FORECAST` | XGBoost regressor | Hourly kWh | MAPE 3.61% | `FORECAST_BUILDING_ENERGY(VARCHAR, NUMBER)` |

<img src="docs/images/ml_models.svg" width="800">

## Governance

- **Tag-based masking**: `PII_LEVEL` tag on `EMPLOYEES.email` and `phone` drives `MASK_PII_STRING`; HR_ANALYST sees clear values, other domain roles see masked values.
- **Row access**: `RAP_PROGRAM` filters `SATELLITE_HEALTH_DAILY` and `TELEMETRY_SUBSYSTEM_DT` on `program_code` using `PROGRAM_ENTITLEMENTS`.
- **Stewardship**: `AERO_DATA_STEWARD` owns `GOVERNANCE` and holds `APPLY MASKING POLICY`, `APPLY ROW ACCESS POLICY`, and `APPLY TAG`.
- **Roles**: SPACE_OPS_ENG, ENGINEERING_ANALYST, SUPPLY_CHAIN_ANALYST, HR_ANALYST, FACILITIES_ANALYST, AERO_DATA_STEWARD, DATA_PRODUCT_CONSUMER, plus ACCOUNTADMIN.

Details: [docs/GOVERNANCE.md](docs/GOVERNANCE.md).

## Sample Questions

15 sample questions by domain, with the tool each uses: [docs/questions.md](docs/questions.md).

## Documentation

- [docs/AGENT_SETUP.md](docs/AGENT_SETUP.md) - setup and verification
- [docs/DEPLOYMENT_SUMMARY.md](docs/DEPLOYMENT_SUMMARY.md) - component inventory
- [docs/RUNBOOK.md](docs/RUNBOOK.md) - live demo script
- [docs/GOVERNANCE.md](docs/GOVERNANCE.md) - roles and policies
- [docs/FEATURES.md](docs/FEATURES.md) - features and editions

## Technology Stack

- Virtual warehouse, internal stage with directory table, `VARIANT` / JSON file format
- Dynamic tables (incremental JSON flattening, daily health, risk, energy rollups)
- Object tagging, tag-based masking, row access policies, Access History / lineage
- Cortex AI functions (enrichment), Cortex Search, Cortex Analyst semantic views
- Snowflake ML (XGBoost training, Model Registry, Python stored procedures)
- Cortex Agents

## Version

| | |
|---|---|
| Version | 2.0 |
| Date | November 2026 |
| Repository | https://github.com/sfc-gh-sdickson/Aerospace.git |
