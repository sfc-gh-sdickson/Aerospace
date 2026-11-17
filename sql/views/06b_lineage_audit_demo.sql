-- =====================================================================
-- AERO_DEMO  06b - Live demo: lineage and audit
-- Lineage is built automatically from the DDL/DML that created each
-- object; nothing to configure. ACCESS_HISTORY lags by up to 3 hours,
-- so run the "pre-meeting" queries at least 3 hours before the demo.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- 1. Object lineage: raw JSON -> telemetry DT -> data product (downstream of the raw table)
SELECT distance, source_object_schema || '.' || source_object_name AS source,
       target_object_schema || '.' || target_object_name AS target, target_details:dataset_type::STRING AS target_type
FROM TABLE(SNOWFLAKE.CORE.GET_LINEAGE('AERO_DEMO.RAW.TELEMETRY_RAW', 'TABLE', 'DOWNSTREAM', 3))
ORDER BY distance, target;

-- 2. Column lineage: where does SATELLITE_HEALTH_DAILY.AVG_BATTERY_TEMP_C come from?
SELECT distance, source_object_name || '.' || source_column_name AS source_column,
       target_object_name || '.' || target_column_name AS target_column
FROM TABLE(SNOWFLAKE.CORE.GET_LINEAGE('AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY.AVG_BATTERY_TEMP_C', 'COLUMN', 'UPSTREAM', 3))
ORDER BY distance;

-- 3. Audit: who read which PII columns, and as which role (pre-run 3 hours before the meeting)
SELECT ah.query_start_time, ah.user_name, q.role_name,
       obj.value:objectName::STRING AS object_name, col.value:columnName::STRING AS column_name
FROM SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY ah
JOIN SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY q ON q.query_id = ah.query_id,
     LATERAL FLATTEN(ah.base_objects_accessed) obj,
     LATERAL FLATTEN(obj.value:columns) col
WHERE obj.value:objectName::STRING = 'AERO_DEMO.WORKFORCE.EMPLOYEES'
  AND col.value:columnName::STRING IN ('EMAIL', 'PHONE')
  AND ah.query_start_time > DATEADD(day, -7, CURRENT_TIMESTAMP())
ORDER BY ah.query_start_time DESC
LIMIT 25;

-- 4. Which policies protect which columns (no latency; information schema)
SELECT policy_name, policy_kind, ref_entity_name, ref_column_name
FROM TABLE(AERO_DEMO.INFORMATION_SCHEMA.POLICY_REFERENCES(REF_ENTITY_NAME => 'AERO_DEMO.WORKFORCE.EMPLOYEES', REF_ENTITY_DOMAIN => 'table'))
UNION ALL
SELECT policy_name, policy_kind, ref_entity_name, ref_column_name
FROM TABLE(AERO_DEMO.INFORMATION_SCHEMA.POLICY_REFERENCES(REF_ENTITY_NAME => 'AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY', REF_ENTITY_DOMAIN => 'table'));
