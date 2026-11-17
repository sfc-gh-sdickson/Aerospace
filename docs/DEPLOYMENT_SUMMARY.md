<img src="Snowflake_Logo.svg" width="200">

# Deployment Summary

| Property | Value |
|---|---|
| Database | `AERO_DEMO` |
| Schemas | RAW, SPACE_OPS, ENGINEERING, SUPPLY_CHAIN, WORKFORCE, FACILITIES, GOVERNANCE, PRODUCTS |
| Warehouse | `AERO_DEMO_WH` (XSMALL, auto-suspend 60s) |
| Agent | `AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST` |
| Created | November 2026 |
| Version | 2.0 |
| Data | Synthetic only (`DEMO_*`, `AURORA-n`, `@demo-aero.example`) |

## Component Status

| Component | Count | Objects | Status |
|---|---|---|---|
| Warehouse | 1 | AERO_DEMO_WH | Deployed |
| Database | 1 | AERO_DEMO | Deployed |
| Schemas | 8 | See above | Deployed |
| Roles | 8 | 7 demo roles + ACCOUNTADMIN | Deployed |
| Stage / file format | 1 / 1 | RAW.LANDING, RAW.JSON_FF | Deployed |
| Base tables | 14 | Domain, raw, enrichment, entitlement tables | Deployed |
| Views | 3 | ANOMALY_REPORTS_AI, PART_QUALITY, SUPPLIER_SCORECARD | Deployed |
| Dynamic tables | 5 | TELEMETRY_SUBSYSTEM_DT, SATELLITE_HEALTH_DAILY, TEST_CAMPAIGN_SUMMARY, SUPPLIER_RISK, ENERGY_USAGE_HOURLY | Active |
| Tags | 1 | GOVERNANCE.PII_LEVEL | Deployed |
| Masking policies | 1 | GOVERNANCE.MASK_PII_STRING (tag-based) | Attached |
| Row access policies | 1 | GOVERNANCE.RAP_PROGRAM | Attached to 2 DTs |
| Semantic views | 4 | SPACE_OPS_SV, ENGINEERING_SV, SUPPLY_CHAIN_SV, FACILITIES_SV | Deployed |
| Cortex Search services | 3 | ANOMALY_SEARCH (2,000), PROCEDURES_SEARCH (420), AGREEMENTS_SEARCH (480) | Active |
| ML models | 3 | SAT_ANOMALY_RISK (AUC 0.9851), PO_LATE_DELIVERY (AUC 0.8665), BUILDING_ENERGY_FORECAST (MAPE 3.61%) | Registered |
| ML procedures | 3 | PREDICT_SATELLITE_RISK, PREDICT_PO_LATE, FORECAST_BUILDING_ENERGY | Deployed |
| Agent | 1 | AERO_MISSION_ANALYST (10 tools, 15 sample questions) | Deployed |

## Verification

```sql
SHOW DYNAMIC TABLES IN DATABASE AERO_DEMO;
SHOW SEMANTIC VIEWS IN SCHEMA AERO_DEMO.PRODUCTS;
SHOW CORTEX SEARCH SERVICES IN SCHEMA AERO_DEMO.PRODUCTS;
SHOW MODELS IN SCHEMA AERO_DEMO.PRODUCTS;
SHOW AGENTS IN SCHEMA AERO_DEMO.PRODUCTS;
```
