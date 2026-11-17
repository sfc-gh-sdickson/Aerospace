<img src="Snowflake_Logo.svg" width="200">

# Agent Setup Guide

Step-by-step deployment of `AERO_DEMO` and the `AERO_MISSION_ANALYST` agent. Each step has a **Verify** block; do not continue until it matches.

## Prerequisites

- Snowflake account (Enterprise edition or higher) with `ACCOUNTADMIN`
- Cortex AI functions, Cortex Search, Cortex Analyst, and Cortex Agents available in the region (see [FEATURES.md](FEATURES.md))
- Snowflake CLI (`snow`) or a Snowsight worksheet / workspace
- Repository cloned: `git clone https://github.com/sfc-gh-sdickson/Aerospace.git`

Run every script from the repository root as `ACCOUNTADMIN`. Example using the CLI:

```bash
snow sql -f sql/setup/01_database_schemas_roles.sql -c <connection>
```

All scripts are idempotent.

---

## Step 01 - Database, schemas, roles

```bash
snow sql -f sql/setup/01_database_schemas_roles.sql
snow sql -f sql/setup/01b_release_shared_data_steward.sql
```

Creates `AERO_DEMO_WH` (XSMALL, auto-suspend 60), `AERO_DEMO`, 8 schemas, 7 demo roles, schema ownership and grants. `01b` releases any pre-existing shared `DATA_STEWARD` role so `AERO_DATA_STEWARD` is used instead.

**Verify**
```sql
SHOW SCHEMAS IN DATABASE AERO_DEMO;          -- 8 schemas + INFORMATION_SCHEMA, PUBLIC
SHOW ROLES LIKE '%ANALYST%';                 -- ENGINEERING_, SUPPLY_CHAIN_, HR_, FACILITIES_ANALYST
SHOW WAREHOUSES LIKE 'AERO_DEMO_WH';         -- size X-Small, auto_suspend 60
```

## Step 02 - Tables

```bash
snow sql -f sql/setup/02_create_tables.sql
```

Creates the domain base tables in `SPACE_OPS`, `ENGINEERING`, `SUPPLY_CHAIN`, `WORKFORCE`, `FACILITIES`, and `GOVERNANCE`.

**Verify**
```sql
SELECT table_schema, COUNT(*) FROM AERO_DEMO.INFORMATION_SCHEMA.TABLES
WHERE table_type = 'BASE TABLE' GROUP BY 1 ORDER BY 1;
-- one row per domain schema
```

## Step 03 - Synthetic data and documents

```bash
snow sql -f sql/data/03_generate_synthetic_data.sql
snow sql -f sql/data/03b_generate_documents.sql
```

`03` loads structured domain data and unloads telemetry and IoT JSON (gzip) to `@RAW.LANDING`. `03b` generates anomaly narratives, test procedures, and supplier agreements.

**Verify**
```sql
LIST @AERO_DEMO.RAW.LANDING;                                         -- telemetry/ and iot/ files
SELECT COUNT(*) FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS;          -- 2000
SELECT COUNT(*) FROM AERO_DEMO.SPACE_OPS.SATELLITES;                 -- AURORA-n fleet
```

## Step 04 - JSON ingest and dynamic tables

```bash
snow sql -f sql/ingest/04_json_ingest_dynamic_table.sql
snow sql -f sql/ingest/04b_schema_drift_demo.sql
```

`04` copies staged JSON into `TELEMETRY_RAW` / `IOT_RAW` and builds `TELEMETRY_SUBSYSTEM_DT`. `04b` lands files with a new field to show the pipeline absorbing schema drift.

**Verify**
```sql
SHOW DYNAMIC TABLES IN DATABASE AERO_DEMO;   -- scheduling_state = ACTIVE
SELECT COUNT(*) FROM AERO_DEMO.RAW.TELEMETRY_RAW;   -- > 0
```

## Step 05 - Data products

```bash
snow sql -f sql/views/05_data_products.sql
```

Creates `SATELLITE_HEALTH_DAILY`, `TEST_CAMPAIGN_SUMMARY`, `SUPPLIER_RISK`, `ENERGY_USAGE_HOURLY` (dynamic tables) and `PART_QUALITY`, `SUPPLIER_SCORECARD` (views).

**Verify**
```sql
SHOW DYNAMIC TABLES IN DATABASE AERO_DEMO;   -- 5 rows
SELECT * FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_SCORECARD LIMIT 5;
```

## Step 06 - Governance and lineage

```bash
snow sql -f sql/views/06_governance_policies.sql
snow sql -f sql/views/06b_lineage_audit_demo.sql
```

Creates the `PII_LEVEL` tag, `MASK_PII_STRING`, `PROGRAM_ENTITLEMENTS`, `RAP_PROGRAM`, and attaches them. `06b` shows lineage and access-history queries.

**Verify**
```sql
USE ROLE HR_ANALYST;
SELECT email FROM AERO_DEMO.WORKFORCE.EMPLOYEES LIMIT 1;   -- clear text
USE ROLE ENGINEERING_ANALYST;
SELECT email FROM AERO_DEMO.WORKFORCE.EMPLOYEES LIMIT 1;   -- *****@demo-aero.example (if granted)
USE ROLE ACCOUNTADMIN;
```

## Step 07 - Semantic views and AI enrichment

```bash
snow sql -f sql/views/07_create_semantic_views.sql
snow sql -f sql/views/07a_ai_enrichment.sql
```

Creates `SPACE_OPS_SV`, `ENGINEERING_SV`, `SUPPLY_CHAIN_SV`, `FACILITIES_SV`, plus `ANOMALY_REPORTS_ENRICHED` and the `ANOMALY_REPORTS_AI` view.

**Verify**
```sql
SHOW SEMANTIC VIEWS IN SCHEMA AERO_DEMO.PRODUCTS;   -- 4 rows
SELECT COUNT(*) FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_ENRICHED;   -- 2000
```

## Step 08 - Cortex Search

```bash
snow sql -f sql/search/08_create_cortex_search.sql
```

Creates `ANOMALY_SEARCH` (2,000 reports), `PROCEDURES_SEARCH` (420 chunks), `AGREEMENTS_SEARCH` (480 chunks).

**Verify**
```sql
SHOW CORTEX SEARCH SERVICES IN SCHEMA AERO_DEMO.PRODUCTS;   -- 3 rows, indexing_state ACTIVE
```

## Step 09 - Train models

```bash
snow sql -f sql/models/09_train_models.sql
```

Trains and registers `SAT_ANOMALY_RISK`, `PO_LATE_DELIVERY`, `BUILDING_ENERGY_FORECAST`.

**Verify**
```sql
SHOW MODELS IN SCHEMA AERO_DEMO.PRODUCTS;   -- 3 rows
-- Expected metrics: AUC 0.9851, AUC 0.8665, MAPE 3.61%
```

## Step 10 - ML procedures

```bash
snow sql -f sql/models/10_ml_model_functions.sql
```

Creates `PREDICT_SATELLITE_RISK(VARCHAR)`, `PREDICT_PO_LATE(VARCHAR, VARCHAR)`, `FORECAST_BUILDING_ENERGY(VARCHAR, NUMBER)`.

**Verify**
```sql
CALL AERO_DEMO.PRODUCTS.PREDICT_SATELLITE_RISK('AURORA-4');      -- risk score + drivers
CALL AERO_DEMO.PRODUCTS.FORECAST_BUILDING_ENERGY('DEMO_BLDG_B2', 7);
```

## Step 11 - Agent

```bash
snow sql -f sql/agent/11_create_agent.sql
```

Creates `AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST` with 10 tools and 15 sample questions.

**Verify**
```sql
SHOW AGENTS IN SCHEMA AERO_DEMO.PRODUCTS;            -- AERO_MISSION_ANALYST
DESCRIBE AGENT AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST;
```

Then open Snowflake Intelligence, select the agent, and ask a question from [questions.md](questions.md).

## Teardown

```bash
snow sql -f sql/ops/RESET.sql
```
