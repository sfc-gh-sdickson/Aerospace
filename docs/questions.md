<img src="Snowflake_Logo.svg" width="200">

# Sample Questions

The 15 sample questions configured on `AERO_DEMO.PRODUCTS.AERO_MISSION_ANALYST`.

## Space Ops

| # | Question | Tool | Chart |
|---|---|---|---|
| 1 | Show the daily anomaly rate for each AURORA satellite over the last 30 days as a line chart. | SpaceOpsAnalyst | Yes (line) |
| 2 | Compare average battery temperature by program code for October 2026. | SpaceOpsAnalyst | Yes (bar) |
| 3 | Which ground stations had the most dropped passes in the last 90 days? | SpaceOpsAnalyst | Optional |
| 4 | What have engineers reported about star tracker loss of lock on AURORA-7? Cite report IDs. | AnomalySearch | No |

## Engineering

| # | Question | Tool | Chart |
|---|---|---|---|
| 5 | Plot test pass rate by test type for each quarter of 2026. | EngineeringAnalyst | Yes |
| 6 | Which 10 part numbers have the lowest thermal vacuum pass rate? | EngineeringAnalyst | Optional |
| 7 | What does the thermal vacuum procedure say to do after a chamber pressure excursion? | ProceduresSearch | No |

## Supply Chain

| # | Question | Tool | Chart |
|---|---|---|---|
| 8 | Show the top 10 suppliers by average lead-time slip. | SupplyChainAnalyst | Yes (bar) |
| 9 | What is the monthly purchase order spend trend over the last 24 months? | SupplyChainAnalyst | Yes (line) |
| 10 | What are the late-delivery penalty and quality-hold terms in the DEMO_SUPPLIER_017 agreement? | AgreementsSearch | No |

## Facilities

| # | Question | Tool | Chart |
|---|---|---|---|
| 11 | Forecast hourly energy use for DEMO_BLDG_B2 for the next 7 days and chart it. | ForecastEnergy | Yes (line) |

## Cross-Domain

| # | Question | Tool | Chart |
|---|---|---|---|
| 12 | For parts with a thermal vacuum pass rate below 80%, compare average lead-time slip by supplier risk tier. | EngineeringAnalyst + SupplyChainAnalyst | Yes (bar) |
| 13 | AURORA-4 is our highest-risk satellite. Summarize its recent anomalies and the procedures that apply. | PredictSatelliteRisk + AnomalySearch + ProceduresSearch | No |

## Predictions

| # | Question | Tool | Chart |
|---|---|---|---|
| 14 | Which satellites are most likely to have an anomaly tomorrow, and what is driving the risk? | PredictSatelliteRisk | Optional |
| 15 | Which open purchase orders for DEMO-PN-0346 are predicted to arrive late? | PredictPOLate | No |

"Optional" means the agent may add a chart for ranked results but the question does not ask for one.
