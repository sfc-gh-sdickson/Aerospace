<img src="Snowflake_Logo.svg" width="200">

# Live Demo Runbook

Total run time: about 25 minutes. Pre-deploy everything with [AGENT_SETUP.md](AGENT_SETUP.md) before the session; live steps re-run only the JSON flow and switch roles.

## Before you start

- Warehouse `AERO_DEMO_WH` resumed; Snowsight open on `AERO_DEMO`
- CoCo (Cortex Code) open in the repository
- Snowflake Intelligence open with `AERO_MISSION_ANALYST` selected
- Role switcher ready: ACCOUNTADMIN, HR_ANALYST, ENGINEERING_ANALYST, DATA_PRODUCT_CONSUMER

## Run order

| Phase | Time | What you show | Script / surface |
|---|---|---|---|
| 1. Framing | 2 min | Data mesh: 5 domains, 8 schemas, one database, synthetic data | README architecture |
| 2. JSON flow with CoCo | 6 min | Nested JSON on stage to dynamic table, then schema drift | CoCo, `04`, `04b` |
| 3. Data products | 3 min | Dynamic tables and views as published products | `05` |
| 4. Governance | 5 min | Same query, different roles; lineage | `06`, `06b` |
| 5. AI and ML | 3 min | AI enrichment, search, model registry | `07a`, `08`, `09` |
| 6. Agent | 6 min | Five live questions | Snowflake Intelligence |

## Phase 2 - CoCo prompts for the JSON flow

Prompt 1:

```
Look at the gzip JSON files in @AERO_DEMO.RAW.LANDING/telemetry/. Infer the structure, load them into AERO_DEMO.RAW.TELEMETRY_RAW as VARIANT, and build a dynamic table AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT that flattens the subsystem readings array with one row per satellite, timestamp, and subsystem.
```

Prompt 2:

```
New telemetry files just landed with an extra field. Show me which fields are new compared to what TELEMETRY_SUBSYSTEM_DT exposes, and update the dynamic table to include them without breaking downstream SATELLITE_HEALTH_DAILY.
```

Talking points:
- Files arrive as files, not INSERTs; `VARIANT` keeps the raw record intact.
- Dynamic tables replace hand-built task and stream pipelines; refresh is declarative with a target lag.
- Schema drift is absorbed at the raw layer and promoted when the domain is ready.

## Talking points per phase

1. **Framing**: each domain owns its schema and role; consumers only get `PRODUCTS`. Everything tears down with one script.
3. **Data products**: `SATELLITE_HEALTH_DAILY`, `SUPPLIER_RISK`, `ENERGY_USAGE_HOURLY` stay fresh automatically; `part_number` and `satellite_id` are the cross-domain join keys.
4. **Governance**: run `SELECT email, phone FROM AERO_DEMO.WORKFORCE.EMPLOYEES LIMIT 3` as HR_ANALYST, then ENGINEERING_ANALYST. Run `SELECT DISTINCT program_code FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY` as ACCOUNTADMIN, then DATA_PRODUCT_CONSUMER (only DEMO_ALPHA). Policies are defined once in `GOVERNANCE` and follow the data, including into the agent.
5. **AI and ML**: AI functions classify anomaly narratives in SQL; Cortex Search indexes narratives, procedures, and agreements; XGBoost models are trained and registered without data leaving Snowflake.
6. **Agent**: one agent, 10 tools, routing across structured, unstructured, and predictive tools.

## The 5 best questions to ask live

1. Show the daily anomaly rate for each AURORA satellite over the last 30 days as a line chart.
2. For parts with a thermal vacuum pass rate below 80%, compare average lead-time slip by supplier risk tier.
3. Which satellites are most likely to have an anomaly tomorrow, and what is driving the risk?
4. AURORA-4 is our highest-risk satellite. Summarize its recent anomalies and the procedures that apply.
5. What are the late-delivery penalty and quality-hold terms in the DEMO_SUPPLIER_017 agreement?

Optional closer: switch to DATA_PRODUCT_CONSUMER and re-ask question 1; the agent only returns DEMO_ALPHA satellites.

## Gov-region caveats to say out loud

- This demo runs in a commercial region. Feature availability in Snowflake government regions (for example AWS GovCloud / FedRAMP High) differs and changes over time; confirm each Cortex feature (Agents, Analyst, Search, CoCo, specific LLMs) against current Snowflake documentation for the target region before committing.
- LLM model choice in gov regions may be narrower; cross-region inference may not be permitted under the customer's authorization boundary.
- All data shown is synthetic. No CUI or ITAR data was used, and the demo does not imply an authorization for CUI workloads.
- Governance patterns (tags, masking, row access, lineage) are core platform features; still verify edition requirements in the target account.
