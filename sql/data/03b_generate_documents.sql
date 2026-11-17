-- =====================================================================
-- AERO_DEMO  03b - Synthetic documents for Cortex Search
--   ENGINEERING.PROCEDURES        60 procedures x 7 sections = 420 chunks
--   SUPPLY_CHAIN.SUPPLIER_AGREEMENTS  80 agreements x 6 clauses = 480 chunks
-- Fictional content only. Terms for chronically late suppliers are
-- stricter (shorter cure periods, higher penalties) so answers differ.
-- =====================================================================
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE AERO_DEMO_WH;

-- ---------------- Procedures ----------------
INSERT OVERWRITE INTO AERO_DEMO.ENGINEERING.PROCEDURES
WITH types AS (
    SELECT column1 AS tt, column2 AS code, column3 AS title, column4 AS equipment, column5 AS limits, column6 AS contingency, column7 AS hazard FROM VALUES
    ('THERMAL_VACUUM', 'TVAC', 'Thermal Vacuum Test',
     'the thermal vacuum chamber, shroud temperature controller, and calibrated thermocouples on every unit interface',
     'chamber pressure below 1e-5 torr before the first thermal transition, interface temperatures within 3 C of the predicted profile, and functional checks passing at each hot and cold plateau',
     'If a chamber pressure excursion above 1e-4 torr occurs during a ramp, stop the transition, hold the shroud at its current setpoint, and power down the unit under test if pressure exceeds 1e-3 torr to avoid corona discharge. Record the excursion peak and duration, inspect for outgassing sources, and resume only after pressure has been below 1e-5 torr for 30 minutes and the test conductor has signed the deviation log. A thermocouple dropout must be reseated or bypassed with a redundant sensor before the next plateau.',
     'cryogenic shroud surfaces and high-voltage hazards during low-pressure operation'),
    ('VIBRATION', 'VIB', 'Random and Sine Vibration Test',
     'the electrodynamic shaker, slip table, fixture, and triaxial control and response accelerometers',
     'response within plus or minus 3 dB of the specified acceleration spectral density, no frequency shift above 5 percent between pre- and post-test low-level sine sweeps, and no visible damage',
     'If a control accelerometer fails or the shaker aborts, stop the run and perform a low-level sine sweep before restarting. If the post-test sweep shows a frequency shift above 5 percent, place the unit on quality hold and open a nonconformance report. Fixture bolts must be re-torqued and verified after any abort.',
     'pinch points at the slip table and unexpected shaker motion'),
    ('SHOCK', 'SHK', 'Pyroshock Test',
     'the shock table, mounting fixture, and high-frequency accelerometers',
     'shock response spectrum within plus 6 dB and minus 3 dB of the requirement on all three axes, and functional checks passing after each axis',
     'If the shock response spectrum falls outside tolerance, do not repeat the event more than twice on the same axis without engineering approval. Inspect connectors and fasteners after every out-of-tolerance event and document findings before proceeding.',
     'high acoustic levels and fragment hazards near the shock table'),
    ('EMI', 'EMI', 'Electromagnetic Interference Test',
     'the shielded anechoic chamber, line impedance stabilization networks, and calibrated antennas',
     'conducted and radiated emissions below the specified limits with at least 6 dB margin, and no susceptibility failures at the specified field strengths',
     'If emissions exceed a limit, repeat the measurement with the ambient scan to rule out chamber contamination. A confirmed failure requires a design review before retest. Susceptibility failures must be characterized by frequency and field strength before the unit is removed from the chamber.',
     'RF exposure during radiated susceptibility testing'),
    ('SAFE_MODE', 'OPS-SAFE', 'Spacecraft Safe Mode Recovery',
     'the mission operations console, command database, and ground station contact schedule',
     'spacecraft power positive, attitude within 5 degrees of sun-pointing, and all critical telemetry within limits before exiting safe mode',
     'If the spacecraft enters safe mode, confirm power positive and sun-pointing on the next contact, downlink the fault log, and do not command payload operations until the root cause is identified. If a second safe mode entry occurs within 48 hours, convene an anomaly review board and hold all non-essential commanding.',
     'commanding errors during degraded operations'),
    ('ECLIPSE_OPS', 'OPS-ECL', 'Eclipse Season Operations',
     'the power and thermal prediction tools, battery state-of-charge telemetry, and heater configuration tables',
     'battery depth of discharge below 30 percent, battery temperature between 5 C and 20 C, and star tracker lock reacquired within 120 seconds of eclipse exit',
     'If battery depth of discharge exceeds 30 percent, shed non-essential loads in the order defined in the load shed table. If the star tracker fails to reacquire lock within 120 seconds of eclipse exit, hold attitude on gyros, review the stray-light exclusion angles, and request a star catalog check. Battery temperature above 20 C requires a heater setpoint review.',
     'battery over-discharge and loss of attitude knowledge')
), units AS (
    SELECT SEQ4() + 1 AS u, ARRAY_CONSTRUCT('avionics units','power units','thermal hardware','propulsion components','structural assemblies','optical payloads','RF units','harness assemblies','batteries','reaction wheels')[SEQ4()]::STRING AS unit_class
    FROM TABLE(GENERATOR(ROWCOUNT => 10))
), docs AS (
    SELECT t.*, u.u, u.unit_class,
           'PROC-' || t.code || '-' || LPAD(u.u::STRING, 3, '0') AS procedure_id,
           'Rev ' || ARRAY_CONSTRUCT('A','B','C','D')[MOD(u.u, 4)]::STRING AS revision
    FROM types t CROSS JOIN units u
), sections AS (
    SELECT column1 AS so, column2 AS sname FROM VALUES
      (1,'PURPOSE'),(2,'PREREQUISITES'),(3,'PROCEDURE'),(4,'ACCEPTANCE_CRITERIA'),(5,'CONTINGENCY'),(6,'SAFETY'),(7,'RECORDS')
)
SELECT d.procedure_id || '-S' || s.so, d.procedure_id,
       d.title || ' for ' || d.unit_class, d.tt, d.revision, s.sname, s.so,
       d.title || ' for ' || d.unit_class || ' (' || d.procedure_id || ', ' || d.revision || '). ' ||
       CASE s.sname
         WHEN 'PURPOSE' THEN 'This procedure defines how to perform the ' || LOWER(d.title) || ' on ' || d.unit_class || ' to verify they meet their environmental and operational requirements before integration or continued operation.'
         WHEN 'PREREQUISITES' THEN 'Before starting, confirm the test readiness review is closed, the unit configuration is recorded, and ' || d.equipment || ' are calibrated within the last 12 months. A quality assurance representative must be present for all ' || d.unit_class || '.'
         WHEN 'PROCEDURE' THEN 'Install the unit using ' || d.equipment || '. Perform a pre-test functional check, execute the profile defined in the test plan, and perform a post-test functional check. Record all data at the rates specified in the test plan.'
         WHEN 'ACCEPTANCE_CRITERIA' THEN 'The unit passes when it meets ' || d.limits || '.'
         WHEN 'CONTINGENCY' THEN d.contingency
         WHEN 'SAFETY' THEN 'Personnel must be briefed on ' || d.hazard || ' before operations. Stop work immediately if any safety interlock trips, and notify the facility safety officer.'
         ELSE 'Archive the as-run procedure, raw data, deviation log, and nonconformance reports in the engineering records system within 5 business days. Failed units are tagged and placed on quality hold.'
       END
FROM docs d CROSS JOIN sections s;

-- ---------------- Supplier agreements ----------------
INSERT OVERWRITE INTO AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_AGREEMENTS
WITH s AS (
    SELECT supplier_id, supplier_name, category,
           TO_NUMBER(RIGHT(supplier_id, 3)) AS n,
           (MOD(TO_NUMBER(RIGHT(supplier_id, 3)), 7) = 3 OR supplier_id = 'DEMO_SUPPLIER_080') AS on_watch
    FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIERS
), c AS (
    SELECT column1 AS co, column2 AS ctype, column3 AS ctitle FROM VALUES
      (1,'DELIVERY_COMMITMENT','Delivery Commitment'),(2,'LATE_DELIVERY_PENALTY','Late Delivery Penalty'),
      (3,'QUALITY_HOLD','Quality Hold'),(4,'INSPECTION','Inspection and Acceptance'),
      (5,'ESCALATION','Escalation'),(6,'TERM','Term and Corrective Action')
)
SELECT 'AGR-' || RIGHT(s.supplier_id, 3) || '-C' || c.co, 'AGR-' || RIGHT(s.supplier_id, 3), s.supplier_id, c.ctype, c.ctitle,
       'Supply agreement AGR-' || RIGHT(s.supplier_id, 3) || ' between Demo Aerospace and ' || s.supplier_name || ' (' || s.supplier_id || ') for ' || LOWER(REPLACE(s.category, '_', ' ')) || '. ' || c.ctitle || ': ' ||
       CASE c.ctype
         WHEN 'DELIVERY_COMMITMENT' THEN 'The supplier commits to deliver against the quoted lead time on each purchase order, with on-time delivery measured as receipt within ' || IFF(s.on_watch, '3', '7') || ' calendar days of the promised date. The supplier shall notify the buyer of any expected delay at least ' || IFF(s.on_watch, '15', '10') || ' business days in advance.'
         WHEN 'LATE_DELIVERY_PENALTY' THEN 'For each full week a delivery is late beyond the grace period, the supplier credits ' || IFF(s.on_watch, '2.0', '0.5') || ' percent of the line value, capped at ' || IFF(s.on_watch, '15', '5') || ' percent per purchase order. ' || IFF(s.on_watch, 'Because this supplier is on the delivery watch list, three late deliveries in a rolling quarter trigger a formal corrective action request and may suspend new awards.', 'Repeated late deliveries are reviewed at the quarterly business review.')
         WHEN 'QUALITY_HOLD' THEN 'The buyer may place any lot on quality hold if a unit fails acceptance testing, including thermal vacuum, vibration, shock or EMI testing. Held lots are not paid until the supplier delivers a root-cause analysis within ' || IFF(s.on_watch, '10', '20') || ' business days and an approved corrective action. ' || IFF(s.on_watch, 'Two quality holds within 12 months require 100 percent source inspection on the next five lots.', 'Recurring holds are escalated per the escalation clause.')
         WHEN 'INSPECTION' THEN 'Incoming parts are subject to receiving inspection within 15 business days. ' || IFF(s.on_watch, 'Source inspection at the supplier facility is required for all flight hardware lots.', 'Source inspection is required only for flight-critical parts.') || ' Certificates of conformance must accompany every shipment.'
         WHEN 'ESCALATION' THEN 'Delivery or quality issues are escalated first to the supplier account manager, then to the supplier quality director within ' || IFF(s.on_watch, '2', '5') || ' business days if unresolved, and finally to the executive sponsors. The buyer escalation contact is the Demo Aerospace supply chain manager for ' || LOWER(REPLACE(s.category, '_', ' ')) || '.'
         ELSE 'This agreement runs for ' || IFF(s.on_watch, '12', '36') || ' months and renews only by written amendment. ' || IFF(s.on_watch, 'Renewal is contingent on achieving 90 percent on-time delivery for two consecutive quarters.', 'Either party may terminate with 90 days written notice.')
       END
FROM s CROSS JOIN c;

-- Verify
SELECT 'PROCEDURES' t, COUNT(*) chunks, COUNT(DISTINCT procedure_id) docs FROM AERO_DEMO.ENGINEERING.PROCEDURES
UNION ALL SELECT 'SUPPLIER_AGREEMENTS', COUNT(*), COUNT(DISTINCT agreement_id) FROM AERO_DEMO.SUPPLY_CHAIN.SUPPLIER_AGREEMENTS;
