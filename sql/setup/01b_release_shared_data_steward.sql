-- =====================================================================
-- AERO_DEMO  01b - One-time cleanup (only needed in AWS161)
-- An earlier run (Nov 9 2026) granted AERO privileges to the account's
-- pre-existing DATA_STEWARD role. Run AFTER 01 so AERO_DATA_STEWARD already
-- owns GOVERNANCE. Only reverses the Nov 9 grants; DATA_STEWARD's 2022
-- RBAC_DEMO ownership and its SYSADMIN grant are untouched.
-- =====================================================================
USE ROLE ACCOUNTADMIN;

REVOKE APPLY MASKING POLICY    ON ACCOUNT FROM ROLE DATA_STEWARD;
REVOKE APPLY ROW ACCESS POLICY ON ACCOUNT FROM ROLE DATA_STEWARD;
REVOKE APPLY TAG               ON ACCOUNT FROM ROLE DATA_STEWARD;
REVOKE USAGE ON DATABASE AERO_DEMO    FROM ROLE DATA_STEWARD;
REVOKE USAGE ON WAREHOUSE AERO_DEMO_WH FROM ROLE DATA_STEWARD;
REVOKE DATABASE ROLE SNOWFLAKE.CORTEX_USER FROM ROLE DATA_STEWARD;
SET me = CURRENT_USER();
REVOKE ROLE DATA_STEWARD FROM USER IDENTIFIER($me);

-- Verify: only RBAC_DEMO ownership should remain
SHOW GRANTS TO ROLE DATA_STEWARD;
