<img src="docs/images/Snowflake_Logo.svg" width="200">

# Aerospace Data Mesh Demo (AERO_DEMO)

A self-contained Snowflake demo environment that models an aerospace organization as a **data mesh**: each business domain (space operations, engineering, supply chain, workforce, facilities) owns its own schema, its own role, and its own data. It ships with realistic, multi-format **synthetic** data — nested JSON telemetry and IoT files on a stage, structured domain tables, free-text engineering narratives, and synthetic PII — so it can be used to demonstrate ingestion, cross-domain joins, governance, and AI on unstructured text.

> **Synthetic data only.** Every name is fictional (`DEMO_*`, `AURORA-n`, `@demo-aero.example`). The dataset contains no CUI, no ITAR-controlled data, and no real programs, people, or suppliers.

## Overview

Everything lives in one database (`AERO_DEMO`) and one XSMALL warehouse (`AERO_DEMO_WH`), so the whole demo can be removed with a single teardown. The scripts are idempotent and safe to re-run.

| Phase | Script | What it builds |
|-------|--------|----------------|
| 0 — Setup | `sql/00_setup.sql` | Warehouse, database, 8 schemas, 7 roles, grants, schema ownership, landing stage, JSON file format |
| 1 — Synthetic data | `sql/01_synthetic_data.sql` | 300K JSON records unloaded as gzip files to `@RAW.LANDING`, plus 5 structured domain tables (82K rows) |

The script comments refer to a Phase 2 (ingesting the staged files) and a Phase 3 (cross-domain joins between ENGINEERING and SUPPLY_CHAIN). Those scripts are **not in this repository yet**; the `RAW`, `GOVERNANCE`, and `PRODUCTS` schemas are created now so those phases have somewhere to land.

## Architecture

<img src="docs/images/architecture.svg" width="800">

## Domains and Data

| Schema | Owner role | Contents (after Phase 1) |
|--------|-----------|--------------------------|
| `RAW` | ACCOUNTADMIN (shared landing zone) | `@LANDING` stage with `telemetry/` (200K records) and `iot/` (100K records) gzip JSON files; `JSON_FF` file format |
| `SPACE_OPS` | `SPACE_OPS_ENG` | `GROUND_CONTACTS` (5,000) |
| `ENGINEERING` | `ENGINEERING_ANALYST` | `TEST_RESULTS` (20,000), `ANOMALY_REPORTS` (2,000) |
| `SUPPLY_CHAIN` | `SUPPLY_CHAIN_ANALYST` | `PURCHASE_ORDERS` (50,000) |
| `WORKFORCE` | `HR_ANALYST` | `EMPLOYEES` (5,000, synthetic PII) |
| `FACILITIES` | `FACILITIES_ANALYST` | No tables yet — building IoT JSON is staged in `RAW` |
| `GOVERNANCE` | `DATA_STEWARD` | Empty — reserved for masking/row-access policies and tags |
| `PRODUCTS` | ACCOUNTADMIN | Empty — reserved for published data products |

<img src="docs/images/data_model.svg" width="800">

Full column-level detail: [docs/DATA_MODEL.md](docs/DATA_MODEL.md).

## Roles and Access

Seven roles are created, all granted to `SYSADMIN` and to the user who runs the setup script so the presenter can switch between them live.

<img src="docs/images/access_model.svg" width="800">

Full grant matrix: [docs/ROLES_AND_ACCESS.md](docs/ROLES_AND_ACCESS.md).

## Installation

See [docs/INSTALL_GUIDE.md](docs/INSTALL_GUIDE.md) for the complete step-by-step install, verification, and teardown guide.

### File Execution Order

Run the files in this exact order, as `ACCOUNTADMIN`:

1. `sql/00_setup.sql`
2. `sql/01_synthetic_data.sql`

<img src="docs/images/deployment_flow.svg" width="800">

## Repository Layout

```
Aerospace Demo/
├── README.md                    # This file
├── Snowflake_Logo.svg
├── sql/
│   ├── 00_setup.sql             # Phase 0: infrastructure, roles, grants, stage
│   └── 01_synthetic_data.sql    # Phase 1: synthetic JSON files + domain tables
└── docs/
    ├── INSTALL_GUIDE.md         # Step-by-step install, verify, teardown
    ├── DATA_MODEL.md            # Tables, columns, JSON structures, join keys
    ├── ROLES_AND_ACCESS.md      # Roles, grants, ownership, demo talking points
    └── images/
        ├── Snowflake_Logo.svg
        ├── architecture.svg
        ├── deployment_flow.svg
        ├── data_model.svg
        └── access_model.svg
```

## What the Demo Shows

- **Data mesh ownership** — each domain role owns its schema and tables; consumers only get `PRODUCTS`.
- **File-based ingestion** — telemetry and IoT arrive as compressed JSON files on a stage, not as `INSERT`s.
- **Semi-structured data** — nested objects (`bus`, `thermal`, `attitude`, `hvac`, `power`) and an array of subsystem readings per telemetry record.
- **Cross-domain joins** — `part_number` links ENGINEERING test results to SUPPLY_CHAIN purchase orders; `satellite_id` links ground contacts, anomaly reports, and telemetry.
- **Governance-ready data** — synthetic email, phone, and clearance level in `EMPLOYEES`, with a `DATA_STEWARD` role that holds account-level `APPLY MASKING POLICY`, `APPLY ROW ACCESS POLICY`, and `APPLY TAG`.
- **AI-ready unstructured text** — `TEST_RESULTS.engineer_notes` and `ANOMALY_REPORTS.narrative`; `DATA_STEWARD` is granted `SNOWFLAKE.CORTEX_USER`.

## Technology Stack

- **Snowflake virtual warehouse** — `AERO_DEMO_WH`, XSMALL, 60-second auto-suspend
- **Internal stage with directory table** — `@AERO_DEMO.RAW.LANDING`
- **Semi-structured data** — `VARIANT`, `OBJECT_CONSTRUCT`, `ARRAY_CONSTRUCT`, JSON file format
- **COPY INTO location** — unloads gzip JSON files to the stage
- **Role-based access control** — domain roles, schema ownership, account-level policy privileges

## Cost

The warehouse is XSMALL with `AUTO_SUSPEND = 60` and `INITIALLY_SUSPENDED = TRUE`. The Phase 1 script generates ~382K records in total, a small workload for an XSMALL warehouse.

## Version

- **v1.0** — November 2026
- **Domain**: Aerospace and space operations (synthetic)
- **Scope**: Phase 0 (setup) and Phase 1 (synthetic data)
