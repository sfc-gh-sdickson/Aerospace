-- =====================================================================
-- AERO_DEMO  12 - Apache Iceberg table (open interoperability)
-- Creates a Snowflake-managed Iceberg copy of ENERGY_USAGE_HOURLY.
-- External engines (Spark, Trino) can read it via Horizon Catalog's
-- Iceberg REST interface while masking policies are enforced.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- Grant CREATE ICEBERG TABLE to the facilities role
GRANT CREATE ICEBERG TABLE ON SCHEMA AERO_DEMO.FACILITIES TO ROLE FACILITIES_ANALYST;

USE ROLE FACILITIES_ANALYST;

CREATE OR REPLACE ICEBERG TABLE AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY_ICE
  CATALOG = 'SNOWFLAKE'
  EXTERNAL_VOLUME = 'ICEBERG_DEMO_EXT_VOL'
  BASE_LOCATION = 'aero_demo/energy_hourly_ice/'
AS
SELECT building, use_type, usage_hour::TIMESTAMP_NTZ(6) AS usage_hour, 
       energy_kwh, avg_power_factor, outside_temp_f, hvac_delta_t_f, sensors_reporting
FROM AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY;

-- Verify
SELECT 'ENERGY_USAGE_HOURLY_ICE' AS t, COUNT(*) AS n FROM AERO_DEMO.FACILITIES.ENERGY_USAGE_HOURLY_ICE;

-- PySpark connection snippet (COMMENTED — do not execute)
-- from pyspark.sql import SparkSession
-- spark = SparkSession.builder \
--     .config("spark.sql.catalog.snowflake", "org.apache.iceberg.spark.SparkCatalog") \
--     .config("spark.sql.catalog.snowflake.type", "rest") \
--     .config("spark.sql.catalog.snowflake.uri", "https://<account>.snowflakecomputing.com/polaris/api/catalog") \
--     .config("spark.sql.catalog.snowflake.credential", "<pat>") \
--     .config("spark.sql.catalog.snowflake.warehouse", "AERO_DEMO") \
--     .config("spark.sql.catalog.snowflake.scope", "PRINCIPAL_ROLE:ALL") \
--     .getOrCreate()
-- df = spark.read.table("snowflake.FACILITIES.ENERGY_USAGE_HOURLY_ICE")
-- df.show()
