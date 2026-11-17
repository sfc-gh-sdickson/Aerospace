<img src="Snowflake_Logo.svg" width="200">

# Snowflake Features Used

Edition shown is the minimum edition generally required. Cortex AI features additionally depend on region availability; verify current availability in Snowflake documentation, especially for government regions.

## Compute

| Feature | Where used | Edition |
|---|---|---|
| Virtual warehouse (XSMALL, auto-suspend 60s) | `AERO_DEMO_WH` | Standard |
| Dynamic tables | 5 DTs (telemetry flatten, health, test summary, supplier risk, energy) | Standard |
| Python stored procedures | ML serving procedures | Standard |

## Storage

| Feature | Where used | Edition |
|---|---|---|
| Internal stage with directory table | `@RAW.LANDING` | Standard |
| JSON file format, `VARIANT`, `FLATTEN` | `JSON_FF`, `TELEMETRY_RAW`, `IOT_RAW` | Standard |
| `COPY INTO` table / location | Load and unload of gzip JSON | Standard |
| Time Travel (default 1 day) | All tables | Standard |

## Governance

| Feature | Where used | Edition |
|---|---|---|
| RBAC, schema ownership | 8 roles, domain schemas | Standard |
| Object tagging | `PII_LEVEL` | Enterprise |
| Masking policies, tag-based masking | `MASK_PII_STRING` | Enterprise |
| Row access policies | `RAP_PROGRAM` | Enterprise |
| Access History, lineage | `06b_lineage_audit_demo.sql` | Enterprise |
| Data classification | PII detection on `EMPLOYEES` | Enterprise |

## AI/ML

| Feature | Where used | Edition |
|---|---|---|
| Cortex AI functions | `07a_ai_enrichment.sql` (`ANOMALY_REPORTS_ENRICHED`) | Standard (region-dependent) |
| Cortex Search | 3 services | Standard (region-dependent) |
| Cortex Analyst / semantic views | 4 semantic views | Standard (region-dependent) |
| Snowflake ML (XGBoost training) | `09_train_models.sql` | Standard |
| Model Registry | 3 registered models | Standard |

## Agent

| Feature | Where used | Edition |
|---|---|---|
| Cortex Agents | `AERO_MISSION_ANALYST` | Standard (region-dependent) |
| Snowflake Intelligence | Agent UI | Standard (region-dependent) |
| Cortex Code (CoCo) | JSON flow prompts in the runbook | Region-dependent |

## Interop

| Feature | Where used | Edition |
|---|---|---|
| Snowflake CLI (`snow sql`) | Script execution | Any |
| Git integration (GitHub repository) | https://github.com/sfc-gh-sdickson/Aerospace.git | Any |
| `sql/interop/` | Reserved; currently empty | n/a |
