-- =====================================================================
-- AERO_DEMO  10 - ML model inference procedures (agent tools)
-- Each procedure calls the registered model via the Model Registry,
-- runs as CALLER so row/masking policies follow the user's role.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- 1. PREDICT_SATELLITE_RISK
CREATE OR REPLACE PROCEDURE AERO_DEMO.PRODUCTS.PREDICT_SATELLITE_RISK(satellite_filter STRING DEFAULT NULL)
RETURNS TABLE()
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python', 'pandas')
HANDLER = 'run'
EXECUTE AS CALLER
AS
$$
import pandas as pd
from snowflake.snowpark import Session
from snowflake.ml.registry import Registry

def run(session: Session, satellite_filter: str = None):
    filt = f"AND satellite_id = '{satellite_filter}'" if satellite_filter else ""
    df = session.sql(f"""
        WITH daily AS (
            SELECT satellite_id, DATE(reading_ts) AS d,
                   AVG(bus_voltage) AS avg_volt, AVG(battery_temp_c) AS avg_batt,
                   AVG(panel_temp_c) AS avg_panel,
                   COUNT_IF(status='ANOMALY') AS anom_count, COUNT(*) AS readings
            FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT
            WHERE DATE(reading_ts) >= DATEADD(day, -8, CURRENT_DATE) {filt}
            GROUP BY 1, 2
        )
        SELECT satellite_id, d,
               avg_volt, avg_batt, avg_panel,
               anom_count / NULLIF(readings, 0) AS anom_rate,
               AVG(avg_volt) OVER (PARTITION BY satellite_id ORDER BY d ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS volt_7d,
               AVG(avg_batt) OVER (PARTITION BY satellite_id ORDER BY d ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS batt_7d,
               SUM(anom_count) OVER (PARTITION BY satellite_id ORDER BY d ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS anom_7d
        FROM daily
        QUALIFY d = MAX(d) OVER (PARTITION BY satellite_id)
    """).to_pandas()
    if df.empty:
        return session.create_dataframe(pd.DataFrame({"MESSAGE": ["No telemetry data in the last 8 days"]}))
    reg = Registry(session=session, database_name="AERO_DEMO", schema_name="PRODUCTS")
    model = reg.get_model("SAT_ANOMALY_RISK").version("v1")
    features = ["AVG_VOLT", "AVG_BATT", "AVG_PANEL", "ANOM_RATE", "VOLT_7D", "BATT_7D", "ANOM_7D"]
    preds = model.run(df[features], function_name="predict_proba")
    df["RISK_SCORE"] = preds.iloc[:, 1].round(4)
    result = df[["SATELLITE_ID", "D", "AVG_VOLT", "AVG_BATT", "ANOM_7D", "RISK_SCORE"]].sort_values("RISK_SCORE", ascending=False)
    result = result.rename(columns={"D": "AS_OF_DATE"})
    return session.create_dataframe(result)
$$;

-- 2. PREDICT_PO_LATE
CREATE OR REPLACE PROCEDURE AERO_DEMO.PRODUCTS.PREDICT_PO_LATE(part_filter STRING DEFAULT NULL, supplier_filter STRING DEFAULT NULL)
RETURNS TABLE()
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python', 'pandas')
HANDLER = 'run'
EXECUTE AS CALLER
AS
$$
import pandas as pd
from snowflake.snowpark import Session
from snowflake.ml.registry import Registry

def run(session: Session, part_filter: str = None, supplier_filter: str = None):
    wheres = ["o.po_status = 'OPEN'"]
    if part_filter: wheres.append(f"o.part_number = '{part_filter}'")
    if supplier_filter: wheres.append(f"o.supplier_id = '{supplier_filter}'")
    where = " AND ".join(wheres)
    df = session.sql(f"""
        SELECT o.po_id, o.supplier_id, o.part_number, o.quantity, o.unit_cost_usd,
               o.quoted_lead_days, MONTH(o.order_date) AS order_month,
               IFF(MONTH(o.order_date) IN (10,11,12), 1, 0) AS is_q4,
               p.part_family, sc.avg_lead_slip_days AS supplier_hist_slip,
               sc.on_time_pct AS supplier_on_time, o.promised_date
        FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS o
        JOIN AERO_DEMO.ENGINEERING.PARTS p ON p.part_number = o.part_number
        JOIN AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_SCORECARD sc ON sc.supplier_id = o.supplier_id
        WHERE {where}
    """).to_pandas()
    if df.empty:
        return session.create_dataframe(pd.DataFrame({"MESSAGE": ["No open POs matching the filter"]}))
    family_map = {f: i for i, f in enumerate(sorted(df["PART_FAMILY"].unique()))}
    df["PART_FAMILY_ENC"] = df["PART_FAMILY"].map(family_map).fillna(0).astype(int)
    features = ["QUANTITY", "UNIT_COST_USD", "QUOTED_LEAD_DAYS", "ORDER_MONTH", "IS_Q4",
                "PART_FAMILY_ENC", "SUPPLIER_HIST_SLIP", "SUPPLIER_ON_TIME"]
    reg = Registry(session=session, database_name="AERO_DEMO", schema_name="PRODUCTS")
    model = reg.get_model("PO_LATE_DELIVERY").version("v1")
    preds = model.run(df[features], function_name="predict_proba")
    df["LATE_PROBABILITY"] = preds.iloc[:, 1].round(4)
    result = df[["PO_ID", "SUPPLIER_ID", "PART_NUMBER", "PART_FAMILY", "PROMISED_DATE",
                 "SUPPLIER_HIST_SLIP", "LATE_PROBABILITY"]].sort_values("LATE_PROBABILITY", ascending=False)
    return session.create_dataframe(result)
$$;

-- 3. FORECAST_BUILDING_ENERGY
CREATE OR REPLACE PROCEDURE AERO_DEMO.PRODUCTS.FORECAST_BUILDING_ENERGY(building_code STRING, forecast_days INT DEFAULT 7)
RETURNS TABLE()
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python', 'pandas', 'numpy')
HANDLER = 'run'
EXECUTE AS CALLER
AS
$$
import pandas as pd
import numpy as np
from snowflake.snowpark import Session
from snowflake.ml.registry import Registry

def run(session: Session, building_code: str, forecast_days: int = 7):
    bldg = session.sql(f"""
        SELECT building, use_type FROM AERO_DEMO.FACILITIES.BUILDINGS WHERE building = '{building_code}'
    """).to_pandas()
    if bldg.empty:
        return session.create_dataframe(pd.DataFrame({"MESSAGE": [f"Building {building_code} not found"]}))
    bldg_map = {"DEMO_BLDG_A1": 0, "DEMO_BLDG_B2": 1, "DEMO_BLDG_C3": 2, "DEMO_BLDG_D4": 3}
    use_map = {"DATA_CENTER": 0, "OFFICE": 1, "TEST_LAB": 2, "WAREHOUSE": 3}
    bldg_enc = bldg_map.get(building_code, 0)
    use_enc = use_map.get(bldg.iloc[0]["USE_TYPE"], 0)

    weather = session.sql(f"""
        SELECT forecast_ts, outside_temp_f FROM AERO_DEMO.FACILITIES.WEATHER_FORECAST
        ORDER BY forecast_ts LIMIT {forecast_days * 24}
    """).to_pandas()
    if weather.empty:
        return session.create_dataframe(pd.DataFrame({"MESSAGE": ["No weather forecast data available"]}))

    weather["FORECAST_TS"] = pd.to_datetime(weather["FORECAST_TS"])
    weather["HOUR_OF_DAY"] = weather["FORECAST_TS"].dt.hour
    weather["DOW"] = weather["FORECAST_TS"].dt.dayofweek + 1
    weather["IS_WEEKDAY"] = (weather["DOW"] <= 5).astype(int)
    weather["BUILDING_ENC"] = bldg_enc
    weather["USE_TYPE_ENC"] = use_enc

    features = ["BUILDING_ENC", "USE_TYPE_ENC", "HOUR_OF_DAY", "DOW", "IS_WEEKDAY", "OUTSIDE_TEMP_F"]
    reg = Registry(session=session, database_name="AERO_DEMO", schema_name="PRODUCTS")
    model = reg.get_model("BUILDING_ENERGY_FORECAST").version("v1")
    preds = model.run(weather[features], function_name="predict")
    weather["FORECAST_KWH"] = np.round(preds.iloc[:, 0].values, 1)
    result = weather[["FORECAST_TS", "OUTSIDE_TEMP_F", "HOUR_OF_DAY", "DOW", "IS_WEEKDAY", "FORECAST_KWH"]]
    result = result.rename(columns={"FORECAST_TS": "HOUR"})
    return session.create_dataframe(result)
$$;

-- Grant USAGE on procedures to demo roles
GRANT USAGE ON PROCEDURE AERO_DEMO.PRODUCTS.PREDICT_SATELLITE_RISK(STRING) TO ROLE SPACE_OPS_ENG;
GRANT USAGE ON PROCEDURE AERO_DEMO.PRODUCTS.PREDICT_SATELLITE_RISK(STRING) TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON PROCEDURE AERO_DEMO.PRODUCTS.PREDICT_PO_LATE(STRING, STRING) TO ROLE SUPPLY_CHAIN_ANALYST;
GRANT USAGE ON PROCEDURE AERO_DEMO.PRODUCTS.PREDICT_PO_LATE(STRING, STRING) TO ROLE DATA_PRODUCT_CONSUMER;
GRANT USAGE ON PROCEDURE AERO_DEMO.PRODUCTS.FORECAST_BUILDING_ENERGY(STRING, INT) TO ROLE FACILITIES_ANALYST;
GRANT USAGE ON PROCEDURE AERO_DEMO.PRODUCTS.FORECAST_BUILDING_ENERGY(STRING, INT) TO ROLE DATA_PRODUCT_CONSUMER;

-- Verify: quick test calls
CALL AERO_DEMO.PRODUCTS.PREDICT_SATELLITE_RISK(NULL);
CALL AERO_DEMO.PRODUCTS.PREDICT_PO_LATE('DEMO-PN-0346', NULL);
CALL AERO_DEMO.PRODUCTS.FORECAST_BUILDING_ENERGY('DEMO_BLDG_B2', 1);
