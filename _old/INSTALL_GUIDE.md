<img src="images/Snowflake_Logo.svg" width="200">

# Aerospace Data Mesh Demo — Install Guide

Step-by-step instructions to deploy, verify, and tear down the `AERO_DEMO` environment.

<img src="images/deployment_flow.svg" width="800">

## Prerequisites

| Requirement | Why |
|-------------|-----|
| A Snowflake account | Any edition works for Phase 0 and Phase 1 |
| The `ACCOUNTADMIN` role | Both scripts run `USE ROLE ACCOUNTADMIN`. The setup grants account-level privileges (`APPLY MASKING POLICY`, `APPLY ROW ACCESS POLICY`, `APPLY TAG`) and creates roles and a warehouse |
| A SQL client | Snowsight worksheet, a Snowflake Workspace, SnowSQL, or Snowflake CLI (`snow sql`) |
| No existing objects with these names | `AERO_DEMO`, `AERO_DEMO_WH`, and the 7 roles listed in Step 1. The scripts use `IF NOT EXISTS`, so pre-existing objects with the same names are reused, not replaced |

> Masking and row-access policies require Enterprise Edition or higher. Phase 0 only **grants** the privileges to apply them, which works on any edition; you only need Enterprise when you actually create policies.

## Step 1: Run Phase 0 — Setup

**File:** `sql/00_setup.sql`

Run the whole file as one script (in Snowsight: open it in a worksheet and use **Run All**).

**What it creates:**

| Object | Detail |
|--------|--------|
| Warehouse | `AERO_DEMO_WH` — XSMALL, auto-suspend 60s, auto-resume, created suspended |
| Database | `AERO_DEMO` |
| Schemas | `RAW`, `SPACE_OPS`, `ENGINEERING`, `SUPPLY_CHAIN`, `WORKFORCE`, `FACILITIES`, `GOVERNANCE`, `PRODUCTS` |
| Roles | `SPACE_OPS_ENG`, `ENGINEERING_ANALYST`, `SUPPLY_CHAIN_ANALYST`, `HR_ANALYST`, `FACILITIES_ANALYST`, `DATA_STEWARD`, `DATA_PRODUCT_CONSUMER` |
| Role hierarchy | All 7 roles granted to `SYSADMIN` and to the current user |
| Ownership | Each domain schema is transferred to its domain role (`COPY CURRENT GRANTS`) |
| Stage | `@AERO_DEMO.RAW.LANDING` (internal, directory table enabled) |
| File format | `AERO_DEMO.RAW.JSON_FF` (`TYPE = JSON`, `STRIP_OUTER_ARRAY = TRUE`) |

**Verify:**

```sql
SHOW SCHEMAS IN DATABASE AERO_DEMO;
-- Expected: RAW, SPACE_OPS, ENGINEERING, SUPPLY_CHAIN, WORKFORCE,
--           FACILITIES, GOVERNANCE, PRODUCTS (plus INFORMATION_SCHEMA, PUBLIC)

SHOW ROLES LIKE '%ANALYST';             -- Expected: 4 roles
SHOW ROLES LIKE 'SPACE_OPS_ENG';        -- Expected: 1 role
SHOW ROLES LIKE 'DATA_%';               -- Expected: DATA_STEWARD, DATA_PRODUCT_CONSUMER

SHOW WAREHOUSES LIKE 'AERO_DEMO_WH';    -- Expected: size X-Small, auto_suspend 60

SHOW STAGES IN SCHEMA AERO_DEMO.RAW;    -- Expected: LANDING
SHOW FILE FORMATS IN SCHEMA AERO_DEMO.RAW;  -- Expected: JSON_FF
```

Check schema ownership:

```sql
SELECT schema_name, schema_owner
FROM AERO_DEMO.INFORMATION_SCHEMA.SCHEMATA
ORDER BY schema_name;
-- Expected owners:
--   ENGINEERING  -> ENGINEERING_ANALYST
--   FACILITIES   -> FACILITIES_ANALYST
--   GOVERNANCE   -> DATA_STEWARD
--   SPACE_OPS    -> SPACE_OPS_ENG
--   SUPPLY_CHAIN -> SUPPLY_CHAIN_ANALYST
--   WORKFORCE    -> HR_ANALYST
--   RAW, PRODUCTS, PUBLIC -> ACCOUNTADMIN
```

## Step 2: Run Phase 1 — Synthetic Data

**File:** `sql/01_synthetic_data.sql`

Run the whole file as one script, **in a single session**. The JSON generators write to temporary tables (`RAW.TMP_TELEMETRY`, `RAW.TMP_IOT`) that exist only for the session; running the statements one at a time across different sessions breaks the `COPY INTO` steps.

**What it does, in order:**

| # | Step | Result |
|---|------|--------|
| 1.1 | Generate telemetry JSON, unload to stage | 200,000 records in `@RAW.LANDING/telemetry/` (gzip) |
| 1.2 | Generate building IoT JSON, unload to stage | 100,000 records in `@RAW.LANDING/iot/` (gzip) |
| 1.3 | Create domain tables | `GROUND_CONTACTS`, `TEST_RESULTS`, `ANOMALY_REPORTS`, `PURCHASE_ORDERS`, `EMPLOYEES` |
| 1.4 | Hand table ownership to domain roles | Each table owned by its domain role |
| 1.5 | Verify | Row-count query and `LIST @AERO_DEMO.RAW.LANDING` |

**Verify — row counts** (the script runs this at the end):

| Table | Expected rows |
|-------|---------------|
| `SPACE_OPS.GROUND_CONTACTS` | 5,000 |
| `ENGINEERING.TEST_RESULTS` | 20,000 |
| `ENGINEERING.ANOMALY_REPORTS` | 2,000 |
| `SUPPLY_CHAIN.PURCHASE_ORDERS` | 50,000 |
| `WORKFORCE.EMPLOYEES` | 5,000 |

**Verify — staged files:**

```sql
LIST @AERO_DEMO.RAW.LANDING;
-- Expected: files under telemetry/batch_ and iot/batch_, all ending .json.gz
```

Confirm the record count inside the files (should be exactly 200,000 and 100,000):

```sql
SELECT 'telemetry' AS feed, COUNT(*) AS records
FROM @AERO_DEMO.RAW.LANDING/telemetry/ (FILE_FORMAT => 'AERO_DEMO.RAW.JSON_FF')
UNION ALL
SELECT 'iot', COUNT(*)
FROM @AERO_DEMO.RAW.LANDING/iot/ (FILE_FORMAT => 'AERO_DEMO.RAW.JSON_FF');
```

Peek at a telemetry record to show the nested structure:

```sql
SELECT $1:satellite_id::STRING  AS satellite_id,
       $1:bus:voltage::FLOAT    AS bus_voltage,
       $1:subsystems[0]:name::STRING   AS first_subsystem,
       $1:subsystems[0]:status::STRING AS first_status
FROM @AERO_DEMO.RAW.LANDING/telemetry/ (FILE_FORMAT => 'AERO_DEMO.RAW.JSON_FF')
LIMIT 5;
```

Check table ownership:

```sql
SELECT table_schema, table_name, table_owner, row_count
FROM AERO_DEMO.INFORMATION_SCHEMA.TABLES
WHERE table_type = 'BASE TABLE'
ORDER BY table_schema, table_name;
```

## Step 3: Smoke-Test the Role Model

Switch into a domain role and confirm it sees only its own domain:

> **Turn off secondary roles first.** If your user has `DEFAULT_SECONDARY_ROLES = ('ALL')` (common, and the case in AWS161), every role you hold, including `ACCOUNTADMIN`, adds its privileges on top of the role you `USE`. Every query then succeeds and isolation looks broken. Run `USE SECONDARY ROLES NONE;` before switching roles, and `USE SECONDARY ROLES ALL;` when you're done.

```sql
USE SECONDARY ROLES NONE;
USE ROLE SUPPLY_CHAIN_ANALYST;
USE WAREHOUSE AERO_DEMO_WH;

SELECT COUNT(*) FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS;  -- Works: 50,000
SELECT COUNT(*) FROM AERO_DEMO.WORKFORCE.EMPLOYEES;           -- Fails: not authorized
```

Confirm the consumer role cannot reach domain data:

```sql
USE ROLE DATA_PRODUCT_CONSUMER;
SELECT COUNT(*) FROM AERO_DEMO.ENGINEERING.TEST_RESULTS;      -- Fails: not authorized
```

Switch back when done:

```sql
USE ROLE ACCOUNTADMIN;
USE SECONDARY ROLES ALL;
```

Full results verified in AWS161 (secondary roles off):

| Role | Allowed | Denied |
|------|---------|--------|
| `SUPPLY_CHAIN_ANALYST` | `PURCHASE_ORDERS` (50,000) | `EMPLOYEES` |
| `HR_ANALYST` | `EMPLOYEES` (5,000) | `PURCHASE_ORDERS` |
| `ENGINEERING_ANALYST` | `TEST_RESULTS` (20,000) | `GROUND_CONTACTS` |
| `SPACE_OPS_ENG` | `GROUND_CONTACTS` (5,000), `@LANDING/telemetry` (200,000) | `EMPLOYEES` |
| `FACILITIES_ANALYST` | `@LANDING/iot` (100,000) | `TEST_RESULTS` |
| `DATA_PRODUCT_CONSUMER` | — | `TEST_RESULTS`, `EMPLOYEES` |

## Re-running the Scripts

Both scripts are idempotent:

- `00_setup.sql` uses `CREATE ... IF NOT EXISTS`; re-running it re-applies grants without dropping anything.
- `01_synthetic_data.sql` uses `CREATE OR REPLACE TABLE` and `COPY INTO ... OVERWRITE = TRUE`. Re-running regenerates every table and overwrites staged files of the same name.

Row counts stay the same on every run. **Individual values change**, because the generators use unseeded `RANDOM()`. Don't hard-code specific values (a particular satellite's anomaly count, say) into a demo script.

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| `Insufficient privileges to operate on account` | Not running as `ACCOUNTADMIN` | `USE ROLE ACCOUNTADMIN;` and re-run |
| `Object 'AERO_DEMO.RAW.TMP_TELEMETRY' does not exist` during `COPY INTO` | The generator and `COPY INTO` ran in different sessions | Run `01_synthetic_data.sql` as one script in a single session |
| `No active warehouse` | Session has no warehouse | `USE WAREHOUSE AERO_DEMO_WH;` |
| A domain role can't see its tables | Phase 1 not run, or ownership handoff failed | Re-run `01_synthetic_data.sql` and check the ownership query in Step 2 |
| `LIST @AERO_DEMO.RAW.LANDING` returns nothing | Phase 1 not run, or `COPY INTO` failed | Re-run `01_synthetic_data.sql` and check its output for errors |

## Teardown

There is no teardown script in the repository. Run this as `ACCOUNTADMIN` to remove everything the demo created:

```sql
USE ROLE ACCOUNTADMIN;

DROP DATABASE  IF EXISTS AERO_DEMO;       -- schemas, tables, stage, files, file format
DROP WAREHOUSE IF EXISTS AERO_DEMO_WH;

DROP ROLE IF EXISTS SPACE_OPS_ENG;
DROP ROLE IF EXISTS ENGINEERING_ANALYST;
DROP ROLE IF EXISTS SUPPLY_CHAIN_ANALYST;
DROP ROLE IF EXISTS HR_ANALYST;
DROP ROLE IF EXISTS FACILITIES_ANALYST;
DROP ROLE IF EXISTS DATA_PRODUCT_CONSUMER;

-- DATA_STEWARD is NOT dropped: in AWS161 it existed before this demo and is
-- reused. Revoke only the privileges the demo granted to it:
REVOKE APPLY MASKING POLICY    ON ACCOUNT FROM ROLE DATA_STEWARD;
REVOKE APPLY ROW ACCESS POLICY ON ACCOUNT FROM ROLE DATA_STEWARD;
REVOKE APPLY TAG               ON ACCOUNT FROM ROLE DATA_STEWARD;
REVOKE DATABASE ROLE SNOWFLAKE.CORTEX_USER FROM ROLE DATA_STEWARD;
```

> Check before running the `REVOKE` statements: if `DATA_STEWARD` held any of those privileges **before** the demo was installed, leave that line out. If you created `DATA_STEWARD` fresh for this demo, you can instead `DROP ROLE IF EXISTS DATA_STEWARD;`. Drop the database **before** the roles; otherwise ownership of the domain schemas passes to the role that runs the `DROP ROLE`.

## Next Steps

- [DATA_MODEL.md](DATA_MODEL.md) — every table, column, and JSON field
- [ROLES_AND_ACCESS.md](ROLES_AND_ACCESS.md) — the grant matrix and demo talking points
- [../README.md](../README.md) — project overview
