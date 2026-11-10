<img src="images/Snowflake_Logo.svg" width="200">

# Aerospace Data Mesh Demo — Roles and Access

How `sql/00_setup.sql` and `sql/01_synthetic_data.sql` set up access, and how to use the roles during a live demo.

<img src="images/access_model.svg" width="800">

## Design Principles

1. **One domain, one schema, one owner role.** Each domain role owns its schema, so it controls who else can read its data.
2. **Shared landing zone.** `RAW` stays owned by `ACCOUNTADMIN`; producers that ingest files (`SPACE_OPS_ENG`, `FACILITIES_ANALYST`) get explicit stage and file-format grants.
3. **Central governance, federated data.** `DATA_STEWARD` owns no domain data, but holds account-level privileges to apply masking policies, row-access policies, and tags anywhere.
4. **Consumers see products, not raw domains.** `DATA_PRODUCT_CONSUMER` can only use the `PRODUCTS` schema.
5. **Admins keep visibility.** All 7 roles are granted to `SYSADMIN`.

## Roles

| Role | Persona | Owns |
|------|---------|------|
| `SPACE_OPS_ENG` | Spacecraft operations engineer | `SPACE_OPS` schema, `GROUND_CONTACTS` |
| `ENGINEERING_ANALYST` | Test and reliability engineer | `ENGINEERING` schema, `TEST_RESULTS`, `ANOMALY_REPORTS` |
| `SUPPLY_CHAIN_ANALYST` | Procurement / supplier analyst | `SUPPLY_CHAIN` schema, `PURCHASE_ORDERS` |
| `HR_ANALYST` | People-data analyst | `WORKFORCE` schema, `EMPLOYEES` |
| `FACILITIES_ANALYST` | Facilities / building systems | `FACILITIES` schema |
| `DATA_STEWARD` | Governance lead | `GOVERNANCE` schema |
| `DATA_PRODUCT_CONSUMER` | Business user | Nothing |

## Grant Matrix

| Privilege | SPACE_OPS_ENG | ENGINEERING_ANALYST | SUPPLY_CHAIN_ANALYST | HR_ANALYST | FACILITIES_ANALYST | DATA_STEWARD | DATA_PRODUCT_CONSUMER |
|---|---|---|---|---|---|---|---|
| USAGE on `AERO_DEMO` | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| USAGE on `AERO_DEMO_WH` | Yes | Yes | Yes | Yes | Yes | Yes | Yes |
| Owns domain schema | `SPACE_OPS` | `ENGINEERING` | `SUPPLY_CHAIN` | `WORKFORCE` | `FACILITIES` | `GOVERNANCE` | — |
| `RAW`: USAGE | Yes | — | — | — | Yes | — | — |
| `RAW`: CREATE TABLE, STAGE, FILE FORMAT, DYNAMIC TABLE | Yes | — | — | — | — | — | — |
| `@RAW.LANDING`: READ, WRITE | Yes | — | — | — | Yes | — | — |
| `RAW.JSON_FF`: USAGE | Yes | — | — | — | Yes | — | — |
| `PRODUCTS`: USAGE | — | — | — | — | — | — | Yes |
| APPLY MASKING POLICY on ACCOUNT | — | — | — | — | — | Yes | — |
| APPLY ROW ACCESS POLICY on ACCOUNT | — | — | — | — | — | Yes | — |
| APPLY TAG on ACCOUNT | — | — | — | — | — | Yes | — |
| `SNOWFLAKE.CORTEX_USER` database role | — | — | — | — | — | Yes | — |

Notes:

- Schema ownership is transferred with `COPY CURRENT GRANTS`, so existing grants on the schema survive the transfer.
- In Phase 1, `ACCOUNTADMIN` creates the tables, then transfers ownership of each table to its domain role, also with `COPY CURRENT GRANTS`.
- `PRODUCTS` has no `SELECT` grants yet; Phase 1 publishes nothing into it.
- No role has cross-domain read access except through `SYSADMIN` / `ACCOUNTADMIN`.

## Role Hierarchy

```
ACCOUNTADMIN
  └── SYSADMIN
        ├── SPACE_OPS_ENG
        ├── ENGINEERING_ANALYST
        ├── SUPPLY_CHAIN_ANALYST
        ├── HR_ANALYST
        ├── FACILITIES_ANALYST
        ├── DATA_STEWARD
        └── DATA_PRODUCT_CONSUMER
```

The user who runs `00_setup.sql` is also granted every role directly (`GRANT ROLE ... TO USER IDENTIFIER($me)`), so the presenter can `USE ROLE` into any persona.

## Demo Talking Points

> **Before switching roles live, run `USE SECONDARY ROLES NONE;`.** With secondary roles set to `ALL`, the presenter's other roles (including `ACCOUNTADMIN`) stay active, so "Not authorized" queries succeed and the isolation story falls apart. Run `USE SECONDARY ROLES ALL;` afterwards to restore your normal session.

**1. Domain isolation**

```sql
USE ROLE HR_ANALYST;
SELECT * FROM AERO_DEMO.WORKFORCE.EMPLOYEES LIMIT 5;          -- Sees synthetic PII
SELECT * FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS LIMIT 5; -- Not authorized
```

**2. The consumer sees nothing until a domain publishes**

```sql
USE ROLE DATA_PRODUCT_CONSUMER;
SHOW SCHEMAS IN DATABASE AERO_DEMO;   -- Only PRODUCTS (and INFORMATION_SCHEMA) visible
```

**3. Admin view across the mesh**

```sql
USE ROLE SYSADMIN;
SELECT table_schema, table_name, table_owner, row_count
FROM AERO_DEMO.INFORMATION_SCHEMA.TABLES
WHERE table_type = 'BASE TABLE';
```

**4. Where governance plugs in.** `DATA_STEWARD` already holds `APPLY MASKING POLICY`, `APPLY ROW ACCESS POLICY`, and `APPLY TAG`, and owns the `GOVERNANCE` schema to keep policies in. The `EMPLOYEES.email`, `phone`, and `clearance_level` columns are the natural targets. No policies are created in Phase 0 or Phase 1.

> Masking and row-access policies require Enterprise Edition or higher.

## Related Docs

- [INSTALL_GUIDE.md](INSTALL_GUIDE.md) — install, verify, teardown
- [DATA_MODEL.md](DATA_MODEL.md) — tables, columns, JSON structures
- [../README.md](../README.md) — project overview
