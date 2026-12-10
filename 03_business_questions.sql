-- =====================================================================
-- NHTSA Vehicle Safety Database  |  Phase 4: Business question queries
-- Team: Diya, Siyona
-- Database: nhtsa_vehicle_safety (MySQL 8.0, 10 tables)
--
-- Read-only analytical queries; run on the populated database.
-- Results must be compared with the existing PDF before submission.
-- Notes that apply to every query:
--   * One consumer report (odi_number) can name several components, and
--     NHTSA gives each component its own CMPLID row. "Unique complaints"
--     therefore means COUNT(DISTINCT odi_number), not COUNT(*).
--   * The makes/models 'UNKNOWN' and 'TBD_TEST' are placeholder records in the
--     NHTSA file, not real vehicles, so they are excluded.
--   * Questions follow the Phase 3 numbering.
-- =====================================================================
USE nhtsa_vehicle_safety;


-- =====================================================================
-- Q1. Which vehicle manufacturers have issued the highest number of
--     distinct recall campaigns since 2010?
-- Complexity: basic (join, GROUP BY, aggregate, window rank)
-- =====================================================================
SELECT
    DENSE_RANK() OVER (ORDER BY COUNT(DISTINCT r.campaign_no) DESC) AS rank_no,
    m.manufacturer_name,
    COUNT(DISTINCT r.campaign_no)          AS recall_campaigns,
    SUM(r.potential_units_affected)        AS total_units_affected,
    MIN(r.report_received_date)            AS first_recall,
    MAX(r.report_received_date)            AS latest_recall
FROM Recalls r
JOIN Manufacturers m ON m.manufacturer_id = r.manufacturer_id
WHERE r.report_received_date >= '2010-01-01'
GROUP BY m.manufacturer_id, m.manufacturer_name
ORDER BY recall_campaigns DESC, m.manufacturer_name
LIMIT 15;


-- =====================================================================
-- Q2. Which vehicle makes and models received the highest number of
--     unique consumer complaints in 2025-2026, and which components
--     were most frequently reported for those models?
-- Complexity: intermediate (CTEs, 4-table join, recursive CTE to roll
--             components up to their top-level system, ROW_NUMBER to
--             keep the top 3 components per model)
-- =====================================================================
WITH RECURSIVE
-- Map every component to its top-level system, e.g.
-- 'SERVICE BRAKES, HYDRAULIC:FOUNDATION COMPONENTS' -> 'SERVICE BRAKES, HYDRAULIC'
component_root AS (
    SELECT component_id, component_id AS root_id
    FROM Component
    WHERE parent_component_id IS NULL
    UNION ALL
    SELECT c.component_id, cr.root_id
    FROM Component c
    JOIN component_root cr ON c.parent_component_id = cr.component_id
),
-- Complaints in the period, tagged with make and model
model_complaints AS (
    SELECT mk.make_name, mo.model_name, c.odi_number, c.cmplid
    FROM Complaint c
    JOIN Vehicles v  ON v.vehicle_id = c.vehicle_id
    JOIN Models   mo ON mo.model_id  = v.model_id
    JOIN Makes    mk ON mk.make_id   = mo.make_id
    WHERE c.date_received BETWEEN '2025-01-01' AND '2026-12-31'
      AND UPPER(TRIM(mk.make_name)) NOT IN ('', 'UNKNOWN', 'TBD_TEST')
      AND UPPER(TRIM(mo.model_name)) NOT IN ('', 'UNKNOWN', 'TBD_TEST')
      AND c.odi_number IS NOT NULL
      AND TRIM(c.odi_number) <> ''
),
-- Top 10 models by unique complaints
top_models AS (
    SELECT make_name, model_name,
           COUNT(DISTINCT odi_number) AS unique_complaints
    FROM model_complaints
    GROUP BY make_name, model_name
    ORDER BY unique_complaints DESC, make_name, model_name
    LIMIT 10
),
-- Unique complaints per top-level system for each top model
model_systems AS (
    SELECT mc.make_name, mc.model_name,
           root.component_name                AS system_name,
           COUNT(DISTINCT mc.odi_number)      AS system_complaints
    FROM model_complaints mc
    JOIN top_models t            ON t.make_name = mc.make_name AND t.model_name = mc.model_name
    JOIN Complaint_Component cc  ON cc.cmplid = mc.cmplid
    JOIN component_root cr       ON cr.component_id = cc.component_id
    JOIN Component root          ON root.component_id = cr.root_id
    GROUP BY mc.make_name, mc.model_name, root.component_name
),
ranked AS (
    SELECT ms.*,
           ROW_NUMBER() OVER (PARTITION BY make_name, model_name
                              ORDER BY system_complaints DESC, system_name) AS component_rank
    FROM model_systems ms
)
SELECT t.make_name, t.model_name, t.unique_complaints,
       r.component_rank, r.system_name, r.system_complaints,
       ROUND(100 * r.system_complaints / t.unique_complaints, 1) AS pct_of_model_complaints
FROM top_models t
LEFT JOIN ranked r ON r.make_name = t.make_name AND r.model_name = t.model_name
                  AND r.component_rank <= 3
ORDER BY t.unique_complaints DESC, t.make_name, t.model_name, r.component_rank;


-- =====================================================================
-- Q3. Among vehicle makes and models with at least 100 unique consumer
--     complaints in 2025-2026, which have the highest percentage of
--     complaints involving crashes, and how many distinct recall
--     campaigns have been associated with those models since 2010?
-- Complexity: advanced (CTEs, HAVING threshold, conditional aggregation,
--             LEFT JOIN so models with zero recalls still appear,
--             comparison to the overall crash rate)
-- =====================================================================
WITH complaint_level AS (
    -- One row per unique complaint per model; a complaint counts as a
    -- crash if any of its rows has crash_flag = 'Y'
    SELECT mo.model_id, mk.make_name, mo.model_name, c.odi_number,
           MAX(CASE WHEN UPPER(TRIM(c.crash_flag)) = 'Y' THEN 1 ELSE 0 END) AS is_crash
    FROM Complaint c
    JOIN Vehicles v  ON v.vehicle_id = c.vehicle_id
    JOIN Models   mo ON mo.model_id  = v.model_id
    JOIN Makes    mk ON mk.make_id   = mo.make_id
    WHERE c.date_received BETWEEN '2025-01-01' AND '2026-12-31'
      AND UPPER(TRIM(mk.make_name)) NOT IN ('', 'UNKNOWN', 'TBD_TEST')
      AND UPPER(TRIM(mo.model_name)) NOT IN ('', 'UNKNOWN', 'TBD_TEST')
      AND c.odi_number IS NOT NULL
      AND TRIM(c.odi_number) <> ''
    GROUP BY mo.model_id, mk.make_name, mo.model_name, c.odi_number
),
model_stats AS (
    SELECT model_id, make_name, model_name,
           COUNT(*)      AS unique_complaints,
           SUM(is_crash) AS crash_complaints,
           100.0 * SUM(is_crash) / NULLIF(COUNT(*), 0) AS crash_pct
    FROM complaint_level
    GROUP BY model_id, make_name, model_name
    HAVING COUNT(*) >= 100
),
model_recalls AS (
    -- Distinct recall campaigns covering any model year of the model
    SELECT v.model_id, COUNT(DISTINCT rv.campaign_no) AS recall_campaigns
    FROM Recall_Vehicle rv
    JOIN Vehicles v ON v.vehicle_id = rv.vehicle_id
    JOIN Recalls  r ON r.campaign_no = rv.campaign_no
    WHERE r.report_received_date >= '2010-01-01'
    GROUP BY v.model_id
),
overall_complaints AS (
    SELECT odi_number, MAX(is_crash) AS is_crash
    FROM complaint_level
    GROUP BY odi_number
),
overall AS (
    SELECT 100.0 * SUM(is_crash) / NULLIF(COUNT(*), 0) AS overall_crash_pct
    FROM overall_complaints
)
SELECT s.make_name, s.model_name, s.unique_complaints, s.crash_complaints,
       ROUND(s.crash_pct, 1) AS crash_pct,
       ROUND(o.overall_crash_pct, 1) AS overall_crash_pct,
       ROUND(s.crash_pct / NULLIF(o.overall_crash_pct, 0), 1) AS times_overall_rate,
       COALESCE(mr.recall_campaigns, 0)            AS recall_campaigns_since_2010
FROM model_stats s
CROSS JOIN overall o
LEFT JOIN model_recalls mr ON mr.model_id = s.model_id
ORDER BY s.crash_pct DESC, s.unique_complaints DESC, s.make_name, s.model_name
LIMIT 15;


-- =====================================================================
-- Q4. Which five states reported the most complaints involving a fire,
--     an injury or a death in 2025-2026?
-- Complexity: basic (single table, conditional aggregation)
-- =====================================================================
WITH serious AS (
    -- One row per unique complaint; require exactly one valid US state.
    -- Excludes DC, territories and conflicting/missing state assignments.
    SELECT odi_number,
           MAX(CASE WHEN UPPER(TRIM(state)) IN ('AL','AK','AZ','AR','CA','CO','CT','DE','FL','GA','HI','ID','IL','IN','IA','KS','KY','LA','ME','MD','MA','MI','MN','MS','MO','MT','NE','NV','NH','NJ','NM','NY','NC','ND','OH','OK','OR','PA','RI','SC','SD','TN','TX','UT','VT','VA','WA','WV','WI','WY')
                    THEN UPPER(TRIM(state)) END) AS state,
           MAX(CASE WHEN UPPER(TRIM(fire_flag)) = 'Y' THEN 1 ELSE 0 END)    AS had_fire,
           MAX(CASE WHEN injured_count > 0 THEN 1 ELSE 0 END)  AS had_injury,
           MAX(CASE WHEN death_count > 0 THEN 1 ELSE 0 END)    AS had_death
    FROM Complaint
    WHERE date_received BETWEEN '2025-01-01' AND '2026-12-31'
      AND odi_number IS NOT NULL AND TRIM(odi_number) <> ''
    GROUP BY odi_number
    HAVING (had_fire = 1 OR had_injury = 1 OR had_death = 1)
       AND COUNT(DISTINCT CASE WHEN UPPER(TRIM(state)) IN ('AL','AK','AZ','AR','CA','CO','CT','DE','FL','GA','HI','ID','IL','IN','IA','KS','KY','LA','ME','MD','MA','MI','MN','MS','MO','MT','NE','NV','NH','NJ','NM','NY','NC','ND','OH','OK','OR','PA','RI','SC','SD','TN','TX','UT','VT','VA','WA','WV','WI','WY')
                               THEN UPPER(TRIM(state)) END) = 1
)
SELECT state,
       COUNT(*)        AS serious_complaints,
       SUM(had_fire)   AS fire_complaints,
       SUM(had_injury) AS injury_complaints,
       SUM(had_death)  AS death_complaints,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_all_serious
FROM serious
WHERE state IS NOT NULL
GROUP BY state
ORDER BY serious_complaints DESC, state
LIMIT 5;


-- =====================================================================
-- Q5. For each investigation type, how many investigations are still
--     open, and how many days on average did closed investigations
--     stay open?
-- Complexity: intermediate (CASE labels, date arithmetic, a median
--             calculated with window functions)
--
-- Data note: an investigation with no close date is only counted as
-- "presumed open" if it was opened in 2010 or later. Older ones with no close
-- date are classified as missing data under this assumption,
-- so they are reported separately as "missing close date".
-- =====================================================================
WITH inv AS (
    SELECT investigation_type,
           CASE investigation_type
               WHEN 'PE' THEN 'Preliminary Evaluation'
               WHEN 'EA' THEN 'Engineering Analysis'
               WHEN 'DP' THEN 'Defect Petition'
               WHEN 'RQ' THEN 'Recall Query'
               WHEN 'AQ' THEN 'Audit Query'
               WHEN 'SQ' THEN 'Service Query'
               WHEN 'EQ' THEN 'Equipment Query'
               ELSE 'Other'
           END AS type_name,
           open_date, close_date,
           CASE
               WHEN open_date IS NULL THEN 'Invalid dates'
               WHEN close_date IS NOT NULL AND close_date >= open_date THEN 'Closed'
               WHEN close_date IS NULL AND open_date >= '2010-01-01'    THEN 'Presumed open'
               WHEN close_date IS NULL                                  THEN 'Missing close date'
               ELSE 'Invalid dates'
           END AS status,
           DATEDIFF(close_date, open_date) AS days_open
    FROM Investigation
),
closed_ranked AS (
    -- Number each closed investigation by duration to find the median
    SELECT investigation_type, days_open,
           ROW_NUMBER() OVER (PARTITION BY investigation_type ORDER BY days_open) AS rn,
           COUNT(*)     OVER (PARTITION BY investigation_type)                    AS n
    FROM inv
    WHERE status = 'Closed'
),
medians AS (
    SELECT investigation_type, ROUND(AVG(days_open)) AS median_days
    FROM closed_ranked
    WHERE rn IN (FLOOR((n + 1) / 2), CEIL((n + 1) / 2))
    GROUP BY investigation_type
)
SELECT i.investigation_type, i.type_name,
       COUNT(*)                                   AS total_investigations,
       SUM(i.status = 'Presumed open')                     AS still_open, -- presumed open; not independently verified
       SUM(i.status = 'Missing close date')       AS missing_close_date,
       SUM(i.status = 'Invalid dates') AS invalid_date_records,
       SUM(i.status = 'Closed')                   AS closed,
       ROUND(AVG(CASE WHEN i.status = 'Closed' THEN i.days_open END)) AS avg_days_to_close,
       md.median_days                             AS median_days_to_close
FROM inv i
LEFT JOIN medians md ON md.investigation_type <=> i.investigation_type
GROUP BY i.investigation_type, i.type_name, md.median_days
ORDER BY total_investigations DESC;


-- =====================================================================
-- Q6. Which 10 manufacturers have filed the most recall campaigns
--     since January 2020, and how many units did those campaigns
--     potentially affect in total?
-- Complexity: intermediate (CTE, window functions for rank and share
--             of total, comparison with each manufacturer's 2010-2019
--             yearly rate)
-- =====================================================================
WITH by_mfr AS (
    SELECT m.manufacturer_name,
           SUM(r.report_received_date >= '2020-01-01')                    AS campaigns_since_2020,
           SUM(CASE WHEN r.report_received_date >= '2020-01-01'
                    THEN r.potential_units_affected END)           AS units_since_2020,
           SUM(CASE WHEN r.report_received_date >= '2020-01-01' AND r.potential_units_affected IS NOT NULL THEN 1 ELSE 0 END) AS known_unit_campaigns,
           SUM(r.report_received_date <  '2020-01-01')                    AS campaigns_2010_2019
    FROM Recalls r
    JOIN Manufacturers m ON m.manufacturer_id = r.manufacturer_id
    WHERE r.report_received_date >= '2010-01-01'
    GROUP BY m.manufacturer_id, m.manufacturer_name
)
SELECT RANK() OVER (ORDER BY campaigns_since_2020 DESC)          AS rank_no,
       manufacturer_name,
       campaigns_since_2020,
       units_since_2020,
       ROUND(units_since_2020 / NULLIF(known_unit_campaigns, 0))             AS avg_units_per_campaign,
       campaigns_since_2020 - known_unit_campaigns AS missing_unit_campaigns,
       ROUND(100 * units_since_2020
             / NULLIF(SUM(units_since_2020) OVER (), 0), 1)                  AS pct_of_all_units_since_2020,
       -- Recalls per year: 2010-2019 is 10 years; 2020 to Nov 2026 is ~6.9
       ROUND(campaigns_2010_2019 / 10, 1)                         AS per_year_2010_2019,
       ROUND(campaigns_since_2020 /
             NULLIF(DATEDIFF((SELECT MAX(report_received_date) FROM Recalls),
                       '2020-01-01') / 365.25, 0), 1)                AS per_year_since_2020
FROM by_mfr
WHERE campaigns_since_2020 > 0
ORDER BY campaigns_since_2020 DESC, manufacturer_name
LIMIT 10;
