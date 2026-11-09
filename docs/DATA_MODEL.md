<img src="images/Snowflake_Logo.svg" width="200">

# Aerospace Data Mesh Demo — Data Model

Reference for every object that `sql/01_synthetic_data.sql` produces. All data is synthetic and generated with `TABLE(GENERATOR(ROWCOUNT => n))` and unseeded `RANDOM()`, so **row counts are fixed but values change on every run**.

<img src="images/data_model.svg" width="800">

## Summary

| Object | Location | Format | Rows / records | Owner |
|--------|----------|--------|----------------|-------|
| Telemetry feed | `@RAW.LANDING/telemetry/` | gzip JSON files | 200,000 | (stage) |
| Building IoT feed | `@RAW.LANDING/iot/` | gzip JSON files | 100,000 | (stage) |
| `GROUND_CONTACTS` | `SPACE_OPS` | Table | 5,000 | `SPACE_OPS_ENG` |
| `TEST_RESULTS` | `ENGINEERING` | Table | 20,000 | `ENGINEERING_ANALYST` |
| `ANOMALY_REPORTS` | `ENGINEERING` | Table | 2,000 | `ENGINEERING_ANALYST` |
| `PURCHASE_ORDERS` | `SUPPLY_CHAIN` | Table | 50,000 | `SUPPLY_CHAIN_ANALYST` |
| `EMPLOYEES` | `WORKFORCE` | Table | 5,000 | `HR_ANALYST` |

All timestamps count backwards from `2026-11-01 00:00:00` (`TIMESTAMP_NTZ`).

---

## Semi-Structured Feeds (on stage)

Both feeds are generated into session-scoped temporary tables (`RAW.TMP_TELEMETRY`, `RAW.TMP_IOT`), then unloaded with `COPY INTO @AERO_DEMO.RAW.LANDING/... FILE_FORMAT = (TYPE = JSON COMPRESSION = GZIP) MAX_FILE_SIZE = 16777216 OVERWRITE = TRUE`. The temporary tables disappear when the session ends; only the files remain. Phase 2 (not yet in the repo) is meant to ingest them.

### Spacecraft Telemetry — `telemetry/batch_*.json.gz`

One record every 15 seconds, covering about 35 days (200,000 × 15 s).

```json
{
  "satellite_id": "AURORA-7",
  "program_code": "DEMO_BRAVO",
  "ts": "2026-10-31 23:59:45.000",
  "bus":      { "voltage": 28.112, "current": 3.987 },
  "thermal":  { "panel_c": 24.61, "battery_c": 14.02 },
  "attitude": { "q0": 0.5, "q1": -0.5, "q2": 0.5, "q3": -0.5 },
  "subsystems": [
    { "name": "EPS",   "status": "NOMINAL", "reading": 42.17 },
    { "name": "ADCS",  "status": "NOMINAL", "reading": 88.03 },
    { "name": "COMMS", "status": "NOMINAL", "reading": 12.55 },
    { "name": "TCS",   "status": "ANOMALY", "reading": 67.90 }
  ]
}
```
*Example values are illustrative.*

| Field | Type | Generation |
|-------|------|------------|
| `satellite_id` | string | `AURORA-1` … `AURORA-12` (uniform) |
| `program_code` | string | `DEMO_ALPHA`, `DEMO_BRAVO`, `DEMO_CHARLIE` (uniform) |
| `ts` | timestamp | `2026-11-01` minus `SEQ4() × 15` seconds |
| `bus.voltage` | float | Normal(28, 0.6) |
| `bus.current` | float | Normal(4, 0.3) |
| `thermal.panel_c` | float | Normal(20, 8) °C |
| `thermal.battery_c` | float | Normal(15, 3) °C |
| `attitude.q0`–`q3` | float | Unit quaternion, scalar-first (`q0`). Four Normal(0, 1) draws divided by their norm, giving rotations spread uniformly over all orientations. Sign fixed so `q0 ≥ 0`. Rounded to 6 decimals, so the norm is 1 ± 1e-6 |
| `subsystems[]` | array of 4 objects | Always `EPS`, `ADCS`, `COMMS`, `TCS`, in that order |
| `subsystems[].status` | string | `ANOMALY` rate: EPS 3%, ADCS 2%, COMMS 1%, TCS 4%; otherwise `NOMINAL` |
| `subsystems[].reading` | float | Uniform(0, 100) |

> `satellite_id` and `program_code` are drawn independently, so one satellite appears under all three programs.

### Building IoT — `iot/batch_*.json.gz`

One record per minute, covering about 69 days (100,000 minutes).

```json
{
  "building": "DEMO_BLDG_B2",
  "sensor_id": "SNS-0217",
  "ts": "2026-10-31 23:59:00.000",
  "hvac":  { "supply_temp_f": 55.3, "return_temp_f": 71.8, "fan_pct": 64 },
  "power": { "kw": 132.45, "pf": 0.912 }
}
```
*Example values are illustrative.*

| Field | Type | Generation |
|-------|------|------------|
| `building` | string | `DEMO_BLDG_A1`, `DEMO_BLDG_B2`, `DEMO_BLDG_C3`, `DEMO_BLDG_D4` |
| `sensor_id` | string | `SNS-0001` … `SNS-0400` |
| `ts` | timestamp | `2026-11-01` minus `SEQ4()` minutes |
| `hvac.supply_temp_f` | float | Normal(55, 2) °F |
| `hvac.return_temp_f` | float | Normal(72, 2) °F |
| `hvac.fan_pct` | integer | Uniform(20, 100) |
| `power.kw` | float | Uniform(5, 250) |
| `power.pf` | float | Uniform(0.85, 0.99) power factor |

### Checking the quaternions are unit length

```sql
SELECT MIN(n) AS min_norm, MAX(n) AS max_norm
FROM (
  SELECT SQRT(SQUARE($1:attitude:q0::FLOAT) + SQUARE($1:attitude:q1::FLOAT)
            + SQUARE($1:attitude:q2::FLOAT) + SQUARE($1:attitude:q3::FLOAT)) AS n
  FROM @AERO_DEMO.RAW.LANDING/telemetry/ (FILE_FORMAT => 'AERO_DEMO.RAW.JSON_FF')
);
-- Expected: both values within 1e-6 of 1.0
```

### Querying the files in place

```sql
SELECT $1:satellite_id::STRING          AS satellite_id,
       $1:ts::TIMESTAMP_NTZ             AS ts,
       s.value:name::STRING             AS subsystem,
       s.value:status::STRING           AS status
FROM @AERO_DEMO.RAW.LANDING/telemetry/ (FILE_FORMAT => 'AERO_DEMO.RAW.JSON_FF'),
     LATERAL FLATTEN(input => $1:subsystems) s
WHERE s.value:status::STRING = 'ANOMALY'
LIMIT 20;
```

---

## Structured Domain Tables

### `SPACE_OPS.GROUND_CONTACTS` — 5,000 rows

Ground-station contact passes. One pass every 90 minutes, covering about 312 days.

| Column | Type | Generation |
|--------|------|------------|
| `pass_id` | VARCHAR | `PASS-000000` … (sequence) |
| `satellite_id` | VARCHAR | `AURORA-1` … `AURORA-12` |
| `ground_station` | VARCHAR | `DEMO_GS_NORTH`, `DEMO_GS_SOUTH`, `DEMO_GS_EAST`, `DEMO_GS_WEST` |
| `aos_ts` | TIMESTAMP_NTZ | Acquisition of signal; `2026-11-01` minus `SEQ4() × 90` min |
| `duration_min` | NUMBER | Uniform(4, 14) |
| `downlink_gb` | FLOAT | Uniform(0.5, 12) |
| `pass_status` | VARCHAR | `COMPLETE` 95%, `DROPPED` 5% |

### `ENGINEERING.TEST_RESULTS` — 20,000 rows

Environmental test-lab results. One test every 2 hours, covering about 4.5 years.

| Column | Type | Generation |
|--------|------|------------|
| `test_id` | VARCHAR | `TST-000000` … |
| `part_number` | VARCHAR | `DEMO-PN-0001` … `DEMO-PN-0500` — **join key to `PURCHASE_ORDERS`** |
| `campaign_id` | VARCHAR | `DEMO_CAMPAIGN_1` … `DEMO_CAMPAIGN_25` |
| `test_type` | VARCHAR | `THERMAL_VACUUM`, `VIBRATION`, `SHOCK`, `EMI` |
| `test_ts` | TIMESTAMP_NTZ | `2026-11-01` minus `SEQ4() × 2` hours |
| `deviation_sigma` | FLOAT | Normal(0, 1) |
| `result` | VARCHAR | `PASS` when \|Normal(0,1)\| < 2.2, otherwise `FAIL` (about 97% pass) |
| `engineer_notes` | VARCHAR | One of 5 fixed free-text notes |

> `result` is computed from its **own** random draw, not from `deviation_sigma`. The two columns are uncorrelated, so a high `deviation_sigma` does not predict a `FAIL`. Keep this in mind if you build analysis on them.

### `ENGINEERING.ANOMALY_REPORTS` — 2,000 rows

On-orbit anomaly reports with unstructured narrative text.

| Column | Type | Generation |
|--------|------|------------|
| `report_id` | VARCHAR | `AR-00000` … |
| `satellite_id` | VARCHAR | `AURORA-1` … `AURORA-12` — **join key to `GROUND_CONTACTS` and telemetry** |
| `reported_date` | DATE | 1–365 days before `2026-11-01` |
| `narrative` | VARCHAR | One of 5 fixed narratives (see below) |

The five narrative themes:

1. Battery temperature rise during a pass over `DEMO_GS_NORTH`; heater-controller hysteresis suspected.
2. Star tracker lost lock for 40 s at eclipse exit; stray light from the solar array suspected.
3. X-band downlink bit error rate spike; correlated with transponder temperature.
4. Reaction wheel 2 current draw and vibration increase; bearing wear suspected.
5. Propulsion tank thermal loop oscillation; traced to a sensor placement change.

### `SUPPLY_CHAIN.PURCHASE_ORDERS` — 50,000 rows

Purchase orders for parts from fictional suppliers, over the last 2 years.

| Column | Type | Generation |
|--------|------|------------|
| `po_id` | VARCHAR | `PO-0000000` … |
| `supplier_id` | VARCHAR | `DEMO_SUPPLIER_001` … `DEMO_SUPPLIER_080` |
| `part_number` | VARCHAR | `DEMO-PN-0001` … `DEMO-PN-0500` — **join key to `TEST_RESULTS`** |
| `order_date` | DATE | 1–730 days before `2026-11-01` |
| `quoted_lead_days` | NUMBER | Uniform(10, 180) |
| `actual_lead_days` | NUMBER | Uniform(10, 240), drawn independently of `quoted_lead_days` |
| `quantity` | NUMBER | Uniform(1, 500) |
| `unit_cost_usd` | FLOAT | Uniform(5, 25,000) |

### `WORKFORCE.EMPLOYEES` — 5,000 rows

Employee directory with **synthetic** PII, for masking and row-access demos.

| Column | Type | Sensitivity | Generation |
|--------|------|-------------|------------|
| `employee_id` | VARCHAR | — | `EMP-00000` … |
| `first_name` | VARCHAR | PII | One of 8 placeholder first names |
| `last_name` | VARCHAR | PII | `Demo`, `Sample`, `Testman`, `Fictus`, `Placeholder`, `Synth` |
| `email` | VARCHAR | PII | `user<n>@demo-aero.example` (reserved `.example` domain) |
| `phone` | VARCHAR | PII | `555-01xx-xxxx` pattern |
| `clearance_level` | VARCHAR | Restricted | `DEMO_LEVEL_1`, `DEMO_LEVEL_2`, `DEMO_LEVEL_3` |
| `department` | VARCHAR | — | `SPACE_OPS`, `ENGINEERING`, `SUPPLY_CHAIN`, `FACILITIES`, `HR` |

The `department` values line up with the domain names, which makes a row-access policy keyed on the current role easy to demonstrate.

---

## Join Keys Across Domains

| Key | Values | Joins |
|-----|--------|-------|
| `satellite_id` | `AURORA-1` … `AURORA-12` | `GROUND_CONTACTS` ↔ `ANOMALY_REPORTS` ↔ telemetry JSON |
| `part_number` | `DEMO-PN-0001` … `DEMO-PN-0500` | `TEST_RESULTS` ↔ `PURCHASE_ORDERS` |
| `department` | Domain names | `EMPLOYEES` ↔ domain roles (policy demos) |

Example cross-domain query (run as a role that can read both schemas, such as `SYSADMIN` or `ACCOUNTADMIN`):

```sql
WITH tests AS (
  SELECT part_number, COUNT_IF(result = 'FAIL') AS failed_tests
  FROM AERO_DEMO.ENGINEERING.TEST_RESULTS
  GROUP BY part_number
), pos AS (
  SELECT part_number, AVG(actual_lead_days - quoted_lead_days) AS avg_lead_slip_days
  FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS
  GROUP BY part_number
)
SELECT t.part_number, t.failed_tests, ROUND(p.avg_lead_slip_days, 1) AS avg_lead_slip_days
FROM tests t
JOIN pos p ON p.part_number = t.part_number
ORDER BY t.failed_tests DESC
LIMIT 10;
```

> Both tables have many rows per part (about 40 tests and 100 POs each), so aggregate each side before joining. Joining the raw tables directly multiplies the rows and inflates the counts.

## Known Limitations of the Synthetic Data

- Values are random and unseeded; numbers differ between installs.
- Categorical columns are drawn independently, so there are no built-in correlations (for example, `TEST_RESULTS.result` vs `deviation_sigma`, or `actual_lead_days` vs `quoted_lead_days`).
- Free-text fields reuse 5 fixed strings each, so text analytics will find exactly 5 themes.
- Attitude quaternions are independent per record, so consecutive records for one satellite don't form a smooth attitude trajectory.
