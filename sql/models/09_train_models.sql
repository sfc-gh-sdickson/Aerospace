-- =====================================================================
-- AERO_DEMO  09 - ML model training stored procedure
-- Trains 3 XGBoost models inside Snowflake using Snowpark ML, registers
-- them in the Model Registry, logs metrics, and writes scoring tables.
-- Runs on XS warehouse; takes ~2-4 minutes.
--
-- Models:
--   1. SAT_ANOMALY_RISK       binary classifier, next-day anomaly
--   2. PO_LATE_DELIVERY       binary classifier, slip > 14 days
--   3. BUILDING_ENERGY_FORECAST  regressor, hourly kWh
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;
USE DATABASE AERO_DEMO;
USE SCHEMA PRODUCTS;

-- Grant needed privs for model registry
GRANT CREATE MODEL ON SCHEMA AERO_DEMO.PRODUCTS TO ROLE ACCOUNTADMIN;

CREATE OR REPLACE PROCEDURE AERO_DEMO.PRODUCTS.TRAIN_ALL_MODELS()
RETURNS STRING
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
PACKAGES = ('snowflake-snowpark-python', 'snowflake-ml-python', 'xgboost', 'scikit-learn', 'pandas', 'numpy')
HANDLER = 'run'
EXECUTE AS CALLER
AS
$$
import json
import numpy as np
import pandas as pd
from sklearn.metrics import roc_auc_score, mean_absolute_percentage_error
from xgboost import XGBClassifier, XGBRegressor

from snowflake.snowpark import Session
from snowflake.ml.registry import Registry


def run(session: Session) -> str:
    results = {}
    reg = Registry(session=session, database_name="AERO_DEMO", schema_name="PRODUCTS")

    # ================================================================
    # MODEL 1: SAT_ANOMALY_RISK — next-day anomaly binary classifier
    # ================================================================
    df1 = session.sql("""
        WITH daily AS (
            SELECT satellite_id, DATE(reading_ts) AS d,
                   AVG(bus_voltage) AS avg_volt, AVG(battery_temp_c) AS avg_batt,
                   AVG(panel_temp_c) AS avg_panel,
                   COUNT_IF(status='ANOMALY') AS anom_count, COUNT(*) AS readings
            FROM AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT
            GROUP BY 1, 2
        ), features AS (
            SELECT d.*, d.anom_count / NULLIF(d.readings, 0) AS anom_rate,
                   AVG(d.avg_volt) OVER (PARTITION BY d.satellite_id ORDER BY d.d ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS volt_7d,
                   AVG(d.avg_batt) OVER (PARTITION BY d.satellite_id ORDER BY d.d ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS batt_7d,
                   SUM(d.anom_count) OVER (PARTITION BY d.satellite_id ORDER BY d.d ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS anom_7d,
                   LEAD(IFF(d.anom_count / NULLIF(d.readings, 0) > 0.02, 1, 0)) OVER (PARTITION BY d.satellite_id ORDER BY d.d) AS target
            FROM daily d
        )
        SELECT avg_volt, avg_batt, avg_panel, anom_rate, volt_7d, batt_7d, anom_7d, target
        FROM features WHERE target IS NOT NULL AND volt_7d IS NOT NULL
    """).to_pandas()

    feature_cols_1 = ["AVG_VOLT", "AVG_BATT", "AVG_PANEL", "ANOM_RATE", "VOLT_7D", "BATT_7D", "ANOM_7D"]
    df1 = df1.dropna()
    # Time-based split: last 20% by row order (data is ordered by date)
    split_idx = int(len(df1) * 0.8)
    train1, test1 = df1.iloc[:split_idx], df1.iloc[split_idx:]

    m1 = XGBClassifier(n_estimators=100, max_depth=4, learning_rate=0.1, use_label_encoder=False, eval_metric="logloss")
    m1.fit(train1[feature_cols_1], train1["TARGET"])
    preds1 = m1.predict_proba(test1[feature_cols_1])[:, 1]
    auc1 = round(roc_auc_score(test1["TARGET"], preds1), 4)
    results["SAT_ANOMALY_RISK"] = {"roc_auc": auc1, "train_rows": len(train1), "test_rows": len(test1)}

    # Register
    try:
        reg.delete_model("SAT_ANOMALY_RISK")
    except:
        pass
    mv1 = reg.log_model(
        m1,
        model_name="SAT_ANOMALY_RISK",
        version_name="v1",
        sample_input_data=train1[feature_cols_1].head(5),
        metrics={"roc_auc": auc1},
        comment=f"XGBoost binary classifier: next-day satellite anomaly risk. AUC={auc1}"
    )

    # ================================================================
    # MODEL 2: PO_LATE_DELIVERY — binary classifier, slip > 14 days
    # ================================================================
    df2 = session.sql("""
        SELECT o.quantity, o.unit_cost_usd, o.quoted_lead_days,
               MONTH(o.order_date) AS order_month,
               IFF(MONTH(o.order_date) IN (10,11,12), 1, 0) AS is_q4,
               p.part_family,
               sc.avg_lead_slip_days AS supplier_hist_slip,
               sc.on_time_pct AS supplier_on_time,
               IFF(o.actual_lead_days - o.quoted_lead_days > 14, 1, 0) AS target
        FROM AERO_DEMO.SUPPLY_CHAIN.PURCHASE_ORDERS o
        JOIN AERO_DEMO.ENGINEERING.PARTS p ON p.part_number = o.part_number
        JOIN AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_SCORECARD sc ON sc.supplier_id = o.supplier_id
        WHERE o.po_status = 'RECEIVED'
    """).to_pandas()

    # Encode part_family
    family_map = {f: i for i, f in enumerate(sorted(df2["PART_FAMILY"].unique()))}
    df2["PART_FAMILY_ENC"] = df2["PART_FAMILY"].map(family_map)
    feature_cols_2 = ["QUANTITY", "UNIT_COST_USD", "QUOTED_LEAD_DAYS", "ORDER_MONTH", "IS_Q4",
                      "PART_FAMILY_ENC", "SUPPLIER_HIST_SLIP", "SUPPLIER_ON_TIME"]
    df2 = df2.dropna(subset=feature_cols_2 + ["TARGET"])
    split_idx2 = int(len(df2) * 0.8)
    train2, test2 = df2.iloc[:split_idx2], df2.iloc[split_idx2:]

    m2 = XGBClassifier(n_estimators=100, max_depth=4, learning_rate=0.1, use_label_encoder=False, eval_metric="logloss")
    m2.fit(train2[feature_cols_2], train2["TARGET"])
    preds2 = m2.predict_proba(test2[feature_cols_2])[:, 1]
    auc2 = round(roc_auc_score(test2["TARGET"], preds2), 4)
    results["PO_LATE_DELIVERY"] = {"roc_auc": auc2, "train_rows": len(train2), "test_rows": len(test2)}

    try:
        reg.delete_model("PO_LATE_DELIVERY")
    except:
        pass
    mv2 = reg.log_model(
        m2,
        model_name="PO_LATE_DELIVERY",
        version_name="v1",
        sample_input_data=train2[feature_cols_2].head(5),
        metrics={"roc_auc": auc2},
        comment=f"XGBoost binary classifier: PO late delivery (slip > 14 days). AUC={auc2}"
    )

    # ================================================================
    # MODEL 3: BUILDING_ENERGY_FORECAST — regressor, hourly kWh
    # ================================================================
    df3 = session.sql("""
        SELECT e.building, b.use_type, HOUR(e.usage_hour) AS hour_of_day,
               DAYOFWEEKISO(e.usage_hour) AS dow, IFF(DAYOFWEEKISO(e.usage_hour) <= 5, 1, 0) AS is_weekday,
               e.outside_temp_f, e.energy_kwh AS target
        FROM AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY e
        JOIN AERO_DEMO.FACILITIES.BUILDINGS b ON b.building = e.building
    """).to_pandas()

    bldg_map = {b: i for i, b in enumerate(sorted(df3["BUILDING"].unique()))}
    use_map = {u: i for i, u in enumerate(sorted(df3["USE_TYPE"].unique()))}
    df3["BUILDING_ENC"] = df3["BUILDING"].map(bldg_map)
    df3["USE_TYPE_ENC"] = df3["USE_TYPE"].map(use_map)
    feature_cols_3 = ["BUILDING_ENC", "USE_TYPE_ENC", "HOUR_OF_DAY", "DOW", "IS_WEEKDAY", "OUTSIDE_TEMP_F"]
    df3 = df3.dropna()
    split_idx3 = int(len(df3) * 0.8)
    train3, test3 = df3.iloc[:split_idx3], df3.iloc[split_idx3:]

    m3 = XGBRegressor(n_estimators=150, max_depth=5, learning_rate=0.1)
    m3.fit(train3[feature_cols_3], train3["TARGET"])
    preds3 = m3.predict(test3[feature_cols_3])
    mape3 = round(mean_absolute_percentage_error(test3["TARGET"], preds3) * 100, 2)
    results["BUILDING_ENERGY_FORECAST"] = {"mape_pct": mape3, "train_rows": len(train3), "test_rows": len(test3)}

    try:
        reg.delete_model("BUILDING_ENERGY_FORECAST")
    except:
        pass
    mv3 = reg.log_model(
        m3,
        model_name="BUILDING_ENERGY_FORECAST",
        version_name="v1",
        sample_input_data=train3[feature_cols_3].head(5),
        metrics={"mape_pct": mape3},
        comment=f"XGBoost regressor: hourly building energy forecast. MAPE={mape3}%"
    )

    return json.dumps(results, indent=2)
$$;

-- Run it
CALL AERO_DEMO.PRODUCTS.TRAIN_ALL_MODELS();

-- Verify: models in the registry
SHOW MODELS IN SCHEMA AERO_DEMO.PRODUCTS;
