-- =====================================================================
-- AERO_DEMO  07a - Cortex AI on unstructured anomaly reports
-- Enriches all 2,000 reports ONCE and stores the result. In the live demo,
-- run the same SELECT on LIMIT 5 so the audience is not kept waiting.
--   AI_CLASSIFY  -> subsystem (scored against the generator's ground truth)
--   AI_EXTRACT   -> component, symptom, suspected cause, action taken
--   AI_COMPLETE  -> one-sentence summary
-- Cost: ~145K narrative tokens x 3 calls + prompt overhead (input floor);
-- summary output tokens bill on top.
-- =====================================================================
USE ROLE ENGINEERING_ANALYST;
USE WAREHOUSE AERO_DEMO_WH;

CREATE OR REPLACE TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_ENRICHED
  COMMENT = 'Anomaly reports enriched with Cortex AI: subsystem, extracted fields and summary (synthetic)'
AS
SELECT r.report_id, r.satellite_id, r.reported_date, r.severity, r.subsystem_truth,
       AI_CLASSIFY(
         r.narrative,
         [
           {'label': 'EPS',        'description': 'electrical power: batteries, solar arrays, charge control, power distribution, bus voltage'},
           {'label': 'ADCS',       'description': 'attitude: star trackers, reaction wheels, gyros, magnetorquers, sun sensors, pointing'},
           {'label': 'COMMS',      'description': 'communications: transponders, downlink and uplink, antennas, RF links, bit error rate'},
           {'label': 'TCS',        'description': 'thermal control: heaters, radiators, thermostats, thermistors, louvers, thermal loops'},
           {'label': 'PROPULSION', 'description': 'propulsion: thrusters, tank pressure, valves, catalyst beds, propellant lines, maneuvers'}
         ],
         {'task_description': 'Identify the spacecraft subsystem where the anomaly occurred. Heaters, even on a propellant tank, belong to thermal control.'}
       ):labels[0]::STRING AS ai_subsystem,
       AI_EXTRACT(
         text => r.narrative,
         responseFormat => {
           'component':       'Which specific component or unit showed the problem?',
           'symptom':         'What was observed? Answer in under 15 words.',
           'suspected_cause': 'What is the suspected cause?',
           'action_taken':    'What action did operations or engineering take or recommend?'
         }
       ):response AS ai_fields,
       AI_COMPLETE('llama3.3-70b',
         'Summarize this spacecraft anomaly report in one sentence of at most 25 words. Return only the sentence.\n\n' || r.narrative
       ) AS ai_summary,
       r.narrative
FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS r;

-- Flatten the extracted fields into columns
CREATE OR REPLACE VIEW AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI
  COMMENT = 'Anomaly reports with AI-derived subsystem, component, symptom, cause, action and summary'
AS
SELECT report_id, satellite_id, reported_date, severity, subsystem_truth, ai_subsystem,
       ai_fields:component::STRING       AS component,
       ai_fields:symptom::STRING         AS symptom,
       ai_fields:suspected_cause::STRING AS suspected_cause,
       ai_fields:action_taken::STRING    AS action_taken,
       TRIM(ai_summary)                  AS ai_summary,
       narrative
FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_ENRICHED;

GRANT SELECT ON TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_ENRICHED TO ROLE DATA_PRODUCT_CONSUMER;
GRANT SELECT ON VIEW  AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI       TO ROLE DATA_PRODUCT_CONSUMER;
GRANT SELECT ON VIEW  AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI       TO ROLE SPACE_OPS_ENG;
GRANT SELECT ON TABLE AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_ENRICHED TO ROLE SPACE_OPS_ENG;

-- ---------------- Verify: completeness and classification accuracy ----------------
SELECT COUNT(*) AS reports,
       COUNT(ai_subsystem) AS classified,
       COUNT(component) AS extracted,
       COUNT(ai_summary) AS summarized,
       ROUND(100 * COUNT_IF(ai_subsystem = subsystem_truth) / COUNT(*), 1) AS classify_accuracy_pct
FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI;

-- Confusion by subsystem
SELECT subsystem_truth, ai_subsystem, COUNT(*) AS n
FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI
GROUP BY 1, 2 ORDER BY 1, 3 DESC;

SELECT report_id, ai_subsystem, component, symptom, suspected_cause, action_taken, ai_summary
FROM AERO_DEMO.ENGINEERING.ANOMALY_REPORTS_AI ORDER BY report_id LIMIT 3;
