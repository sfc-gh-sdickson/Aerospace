<img src="Snowflake_Logo.svg" width="200">

# Governance

All policy objects live in `AERO_DEMO.GOVERNANCE`, owned by `AERO_DATA_STEWARD`. Defined in `sql/views/06_governance_policies.sql`. Policies key on `CURRENT_ROLE()` (primary role), so switching roles on screen changes results even though the presenter holds every demo role.

## Roles

| Role | Owns schema | Key privileges |
|---|---|---|
| ACCOUNTADMIN | RAW, PRODUCTS | Deploys everything; entitled to all programs |
| SPACE_OPS_ENG | SPACE_OPS | Create table / dynamic table in SPACE_OPS |
| ENGINEERING_ANALYST | ENGINEERING | Create table / dynamic table in ENGINEERING |
| SUPPLY_CHAIN_ANALYST | SUPPLY_CHAIN | Create table / dynamic table in SUPPLY_CHAIN |
| HR_ANALYST | WORKFORCE | Sees unmasked PII in EMPLOYEES |
| FACILITIES_ANALYST | FACILITIES | Create table in FACILITIES and RAW (IoT landing) |
| AERO_DATA_STEWARD | GOVERNANCE | APPLY MASKING POLICY, APPLY ROW ACCESS POLICY, APPLY TAG (account level); SNOWFLAKE.CORTEX_USER |
| DATA_PRODUCT_CONSUMER | none | Read on PRODUCTS and published data products only |

## Masking policy

- Tag: `GOVERNANCE.PII_LEVEL`, set to `'HIGH'` on `WORKFORCE.EMPLOYEES.email` and `phone` (phone is tagged explicitly because classification does not recognize the synthetic 555-01xx format).
- Policy: `GOVERNANCE.MASK_PII_STRING (STRING) RETURNS STRING`, attached to the tag (tag-based masking).

| Condition | Result |
|---|---|
| `CURRENT_ROLE()` IN (HR_ANALYST, AERO_DATA_STEWARD) | Clear value |
| Value is NULL | NULL |
| Value contains `@` | `*****@demo-aero.example` (domain kept) |
| Value is digits and dashes | `***-****-` + last 4 digits |
| Anything else | `*****` |

Note: the policy body in `06_governance_policies.sql` also unmasks for AERO_DATA_STEWARD. Among the domain analyst roles, only HR_ANALYST sees clear values.

## Row access policy

- Policy: `GOVERNANCE.RAP_PROGRAM (row_program STRING) RETURNS BOOLEAN`
- Body: row visible if `PROGRAM_ENTITLEMENTS` has a row where `role_name = CURRENT_ROLE()` and `program_code = row_program`.
- Attached on `program_code` to `SPACE_OPS.SATELLITE_HEALTH_DAILY` and `SPACE_OPS.TELEMETRY_SUBSYSTEM_DT`.

## Entitlement table

`GOVERNANCE.PROGRAM_ENTITLEMENTS`

| role_name | DEMO_ALPHA | DEMO_BRAVO | DEMO_CHARLIE |
|---|---|---|---|
| SPACE_OPS_ENG | Yes | Yes | Yes |
| ENGINEERING_ANALYST | Yes | Yes | No |
| AERO_DATA_STEWARD | Yes | Yes | Yes |
| ACCOUNTADMIN | Yes | Yes | Yes |
| SYSADMIN | Yes | Yes | Yes |
| DATA_PRODUCT_CONSUMER | Yes | No | No |

Roles with no row (SUPPLY_CHAIN_ANALYST, HR_ANALYST, FACILITIES_ANALYST) see zero rows in the protected tables.

## Verification

Masking:

```sql
USE ROLE HR_ANALYST;
SELECT employee_id, email, phone FROM AERO_DEMO.WORKFORCE.EMPLOYEES ORDER BY employee_id LIMIT 3;
-- clear email (name@demo-aero.example) and full phone

USE ROLE ENGINEERING_ANALYST;   -- or any non-HR role with SELECT
SELECT employee_id, email, phone FROM AERO_DEMO.WORKFORCE.EMPLOYEES ORDER BY employee_id LIMIT 3;
-- *****@demo-aero.example and ***-****-01xx
```

Row access:

```sql
USE ROLE ACCOUNTADMIN;
SELECT DISTINCT program_code FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY ORDER BY 1;
-- DEMO_ALPHA, DEMO_BRAVO, DEMO_CHARLIE

USE ROLE ENGINEERING_ANALYST;
SELECT DISTINCT program_code FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY ORDER BY 1;
-- DEMO_ALPHA, DEMO_BRAVO

USE ROLE DATA_PRODUCT_CONSUMER;
SELECT DISTINCT program_code FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY ORDER BY 1;
-- DEMO_ALPHA
```

Policy inventory:

```sql
USE ROLE ACCOUNTADMIN;
SELECT * FROM TABLE(AERO_DEMO.INFORMATION_SCHEMA.POLICY_REFERENCES(
  REF_ENTITY_NAME => 'AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY', REF_ENTITY_DOMAIN => 'TABLE'));
-- RAP_PROGRAM on PROGRAM_CODE
```

The agent inherits these policies: questions asked as DATA_PRODUCT_CONSUMER return only DEMO_ALPHA data.
