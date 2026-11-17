-- =====================================================================
-- AERO_DEMO  06 - Horizon governance
--   * Automatic sensitive-data classification on WORKFORCE.EMPLOYEES
--   * Tag-based masking: PII_LEVEL tag -> masking policy (HR_ANALYST only)
--   * Row access by program, driven by an entitlement table
--   * Same policies on the dynamic tables
-- Policies key on CURRENT_ROLE() (the primary role), not IS_ROLE_IN_SESSION(),
-- so switching roles on screen changes what you see even though the
-- presenter's user holds every demo role.
-- =====================================================================
USE WAREHOUSE AERO_DEMO_WH;

-- ---------------- 1. Automatic classification ----------------
USE ROLE ACCOUNTADMIN;
-- Steward needs to resolve the objects it governs (no data access granted)
GRANT USAGE ON SCHEMA AERO_DEMO.WORKFORCE TO ROLE AERO_DATA_STEWARD;
GRANT USAGE ON SCHEMA AERO_DEMO.SPACE_OPS TO ROLE AERO_DATA_STEWARD;

CALL SYSTEM$CLASSIFY('AERO_DEMO.WORKFORCE.EMPLOYEES', {'auto_tag': true});

-- Tags Snowflake applied
SELECT column_name, tag_name, tag_value
FROM TABLE(AERO_DEMO.INFORMATION_SCHEMA.TAG_REFERENCES_ALL_COLUMNS('AERO_DEMO.WORKFORCE.EMPLOYEES', 'table'))
WHERE tag_database = 'SNOWFLAKE'
ORDER BY column_name, tag_name;

-- ---------------- 2. Tag-based masking ----------------
-- Idempotent: policies are created once, then their bodies are updated in
-- place (an attached policy cannot be replaced).
USE ROLE AERO_DATA_STEWARD;
CREATE TAG IF NOT EXISTS AERO_DEMO.GOVERNANCE.PII_LEVEL
  ALLOWED_VALUES 'HIGH', 'MEDIUM', 'LOW'
  COMMENT = 'Sensitivity of personal data. HIGH columns are masked for everyone except HR_ANALYST.';

CREATE MASKING POLICY IF NOT EXISTS AERO_DEMO.GOVERNANCE.MASK_PII_STRING AS (val STRING) RETURNS STRING -> val;
ALTER MASKING POLICY AERO_DEMO.GOVERNANCE.MASK_PII_STRING SET BODY ->
  CASE
    WHEN CURRENT_ROLE() IN ('HR_ANALYST', 'AERO_DATA_STEWARD') THEN val
    WHEN val IS NULL THEN NULL
    WHEN CONTAINS(val, '@') THEN '*****@' || SPLIT_PART(val, '@', 2)            -- keep domain only
    WHEN REGEXP_LIKE(val, '^[0-9-]+$') THEN '***-****-' || RIGHT(val, 4)        -- keep last 4 digits
    ELSE '*****'
  END;
ALTER MASKING POLICY AERO_DEMO.GOVERNANCE.MASK_PII_STRING SET COMMENT = 'Masks PII for every role except HR_ANALYST and AERO_DATA_STEWARD';

-- Attach the policy to the tag (skip if already attached)
EXECUTE IMMEDIATE $$
BEGIN
  ALTER TAG AERO_DEMO.GOVERNANCE.PII_LEVEL SET MASKING POLICY AERO_DEMO.GOVERNANCE.MASK_PII_STRING;
EXCEPTION WHEN OTHER THEN RETURN 'already attached';
END;
$$;
-- PHONE is tagged explicitly: classification does not recognise the synthetic 555-01xx format
ALTER TABLE AERO_DEMO.WORKFORCE.EMPLOYEES MODIFY COLUMN email SET TAG AERO_DEMO.GOVERNANCE.PII_LEVEL = 'HIGH';
ALTER TABLE AERO_DEMO.WORKFORCE.EMPLOYEES MODIFY COLUMN phone SET TAG AERO_DEMO.GOVERNANCE.PII_LEVEL = 'HIGH';

-- ---------------- 3. Row access by program ----------------
CREATE OR REPLACE TABLE AERO_DEMO.GOVERNANCE.PROGRAM_ENTITLEMENTS (
  role_name    STRING COMMENT 'Role granted visibility',
  program_code STRING COMMENT 'Fictional program the role may see'
) COMMENT = 'Which roles may see which satellite programs. Edit rows here to change access; no policy change needed.';

INSERT INTO AERO_DEMO.GOVERNANCE.PROGRAM_ENTITLEMENTS VALUES
  ('SPACE_OPS_ENG',        'DEMO_ALPHA'), ('SPACE_OPS_ENG',        'DEMO_BRAVO'), ('SPACE_OPS_ENG',        'DEMO_CHARLIE'),
  ('ENGINEERING_ANALYST',  'DEMO_ALPHA'), ('ENGINEERING_ANALYST',  'DEMO_BRAVO'),
  ('AERO_DATA_STEWARD',    'DEMO_ALPHA'), ('AERO_DATA_STEWARD',    'DEMO_BRAVO'), ('AERO_DATA_STEWARD',    'DEMO_CHARLIE'),
  ('ACCOUNTADMIN',         'DEMO_ALPHA'), ('ACCOUNTADMIN',         'DEMO_BRAVO'), ('ACCOUNTADMIN',         'DEMO_CHARLIE'),
  ('SYSADMIN',             'DEMO_ALPHA'), ('SYSADMIN',             'DEMO_BRAVO'), ('SYSADMIN',             'DEMO_CHARLIE'),
  ('DATA_PRODUCT_CONSUMER','DEMO_ALPHA');

CREATE ROW ACCESS POLICY IF NOT EXISTS AERO_DEMO.GOVERNANCE.RAP_PROGRAM AS (row_program STRING) RETURNS BOOLEAN -> TRUE;
ALTER ROW ACCESS POLICY AERO_DEMO.GOVERNANCE.RAP_PROGRAM SET BODY ->
  EXISTS (
    SELECT 1 FROM AERO_DEMO.GOVERNANCE.PROGRAM_ENTITLEMENTS e
    WHERE e.role_name = CURRENT_ROLE() AND e.program_code = row_program
  );
ALTER ROW ACCESS POLICY AERO_DEMO.GOVERNANCE.RAP_PROGRAM SET COMMENT = 'Rows visible only for programs entitled to the current role (see PROGRAM_ENTITLEMENTS)';

-- Apply to the data product and to the telemetry dynamic table it is built from
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY DROP ALL ROW ACCESS POLICIES;
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY ADD ROW ACCESS POLICY AERO_DEMO.GOVERNANCE.RAP_PROGRAM ON (program_code);
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT DROP ALL ROW ACCESS POLICIES;
ALTER DYNAMIC TABLE AERO_DEMO.SPACE_OPS.TELEMETRY_SUBSYSTEM_DT ADD ROW ACCESS POLICY AERO_DEMO.GOVERNANCE.RAP_PROGRAM ON (program_code);

-- ---------------- Verify: same query, different roles ----------------
USE ROLE HR_ANALYST;
SELECT CURRENT_ROLE() AS role, employee_id, email, phone FROM AERO_DEMO.WORKFORCE.EMPLOYEES ORDER BY employee_id LIMIT 3;

USE ROLE ACCOUNTADMIN;
SELECT CURRENT_ROLE() AS role, employee_id, email, phone FROM AERO_DEMO.WORKFORCE.EMPLOYEES ORDER BY employee_id LIMIT 3;

USE ROLE SPACE_OPS_ENG;
SELECT CURRENT_ROLE() AS role, program_code, COUNT(*) AS satellite_days
FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY GROUP BY 1, 2 ORDER BY 2;

USE ROLE DATA_PRODUCT_CONSUMER;
SELECT CURRENT_ROLE() AS role, program_code, COUNT(*) AS satellite_days
FROM AERO_DEMO.SPACE_OPS.SATELLITE_HEALTH_DAILY GROUP BY 1, 2 ORDER BY 2;
