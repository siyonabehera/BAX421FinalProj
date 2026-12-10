-- ============================================================
-- NHTSA VEHICLE SAFETY DATABASE
-- BAX 421: Final Project
-- Database Validation and Data Quality Checks
-- ============================================================

USE nhtsa_vehicle_safety;


-- SECTION 1: SCHEMA VERIFICATION
-- ============================================================

-- 1.1 Confirm all ten tables exist
SHOW TABLES;


-- 1.2 Inspect individual table structures
DESCRIBE Manufacturers;
DESCRIBE Makes;
DESCRIBE Models;
DESCRIBE Vehicles;
DESCRIBE Recalls;
DESCRIBE Recall_Vehicle;
DESCRIBE Component;
DESCRIBE Complaint;
DESCRIBE Complaint_Component;
DESCRIBE Investigation;


-- 1.3 Verify total number of tables
SELECT COUNT(*) AS total_tables
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'nhtsa_vehicle_safety'
  AND TABLE_TYPE = 'BASE TABLE';


-- 1.4 Verify total number of attributes
SELECT COUNT(*) AS total_attributes
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'nhtsa_vehicle_safety';


-- 1.5 Retrieve complete data dictionary
SELECT
    TABLE_NAME,
    ORDINAL_POSITION,
    COLUMN_NAME,
    COLUMN_TYPE,
    IS_NULLABLE,
    COLUMN_KEY,
    EXTRA
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'nhtsa_vehicle_safety'
ORDER BY TABLE_NAME, ORDINAL_POSITION;


-- 1.6 Verify foreign key relationships
SELECT
    TABLE_NAME,
    COLUMN_NAME,
    CONSTRAINT_NAME,
    REFERENCED_TABLE_NAME,
    REFERENCED_COLUMN_NAME
FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE
WHERE TABLE_SCHEMA = 'nhtsa_vehicle_safety'
  AND REFERENCED_TABLE_NAME IS NOT NULL
ORDER BY TABLE_NAME, COLUMN_NAME;


-- 1.7 Verify table-level constraints
SELECT
    TABLE_NAME,
    CONSTRAINT_NAME,
    CONSTRAINT_TYPE
FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS
WHERE TABLE_SCHEMA = 'nhtsa_vehicle_safety'
ORDER BY TABLE_NAME, CONSTRAINT_TYPE;


-- SECTION 2: TABLE POPULATION
-- ============================================================

-- 2.1 Confirm row counts across all ten tables
SELECT 'Manufacturers' AS table_name,
       COUNT(*) AS row_count
FROM Manufacturers

UNION ALL
SELECT 'Makes', COUNT(*) FROM Makes

UNION ALL
SELECT 'Models', COUNT(*) FROM Models

UNION ALL
SELECT 'Vehicles', COUNT(*) FROM Vehicles

UNION ALL
SELECT 'Recalls', COUNT(*) FROM Recalls

UNION ALL
SELECT 'Recall_Vehicle', COUNT(*) FROM Recall_Vehicle

UNION ALL
SELECT 'Component', COUNT(*) FROM Component

UNION ALL
SELECT 'Complaint', COUNT(*) FROM Complaint

UNION ALL
SELECT 'Complaint_Component', COUNT(*) FROM Complaint_Component

UNION ALL
SELECT 'Investigation', COUNT(*) FROM Investigation;


-- SECTION 3: DATE COVERAGE
-- ============================================================

-- 3.1 Consumer complaint date range
SELECT
    MIN(date_received) AS earliest_complaint,
    MAX(date_received) AS latest_complaint,
    COUNT(*) AS complaint_records,
    COUNT(DISTINCT odi_number) AS unique_complaints
FROM Complaint;


-- 3.2 Recall date range
SELECT
    MIN(report_received_date) AS earliest_recall,
    MAX(report_received_date) AS latest_recall,
    COUNT(DISTINCT campaign_no) AS unique_campaigns
FROM Recalls;


-- 3.3 Investigation date range
SELECT
    MIN(open_date) AS earliest_investigation,
    MAX(open_date) AS latest_investigation,
    COUNT(DISTINCT action_number) AS unique_investigations
FROM Investigation;


-- SECTION 4: DATA QUALITY CHECKS
-- ============================================================

-- 4.1 Inspect crash flag values
SELECT
    crash_flag,
    COUNT(*) AS row_count
FROM Complaint
GROUP BY crash_flag;


-- 4.2 Inspect fire flag values
SELECT
    fire_flag,
    COUNT(*) AS row_count
FROM Complaint
GROUP BY fire_flag;


-- 4.3 Check missing consumer complaint identifiers
SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT odi_number) AS unique_complaints,
    SUM(CASE
        WHEN odi_number IS NULL OR TRIM(odi_number) = ''
        THEN 1 ELSE 0
    END) AS missing_odi_numbers
FROM Complaint;


-- 4.4 Inspect unknown vehicle model years
SELECT
    year_unknown,
    COUNT(*) AS vehicle_count
FROM Vehicles
GROUP BY year_unknown;


-- 4.5 Identify placeholder vehicle makes and models
SELECT
    mk.make_name,
    md.model_name,
    COUNT(DISTINCT c.odi_number) AS unique_complaints
FROM Complaint c
JOIN Vehicles v
    ON c.vehicle_id = v.vehicle_id
JOIN Models md
    ON v.model_id = md.model_id
JOIN Makes mk
    ON md.make_id = mk.make_id
WHERE UPPER(TRIM(mk.make_name)) IN ('UNKNOWN', 'TBD_TEST')
   OR UPPER(TRIM(md.model_name)) IN ('UNKNOWN', 'TBD_TEST')
GROUP BY mk.make_name, md.model_name;


-- 4.6 Check repeated consumer complaint identifiers
SELECT
    odi_number,
    COUNT(*) AS record_count
FROM Complaint
WHERE odi_number IS NOT NULL
  AND TRIM(odi_number) <> ''
GROUP BY odi_number
HAVING COUNT(*) > 1
ORDER BY record_count DESC
LIMIT 20;


-- 4.7 Check repeated recall campaign and vehicle pairs
SELECT
    campaign_no,
    vehicle_id,
    COUNT(*) AS record_count
FROM Recall_Vehicle
GROUP BY campaign_no, vehicle_id
HAVING COUNT(*) > 1
ORDER BY record_count DESC
LIMIT 20;


-- END OF VALIDATION SCRIPT
-- ============================================================
-- Additional Phase 4 checks (read-only)
SELECT COUNT(*) AS missing_recall_units FROM Recalls WHERE report_received_date >= '2020-01-01' AND potential_units_affected IS NULL;
SELECT investigation_type, COUNT(*) AS records FROM Investigation GROUP BY investigation_type;
SELECT state, COUNT(*) AS records FROM Complaint GROUP BY state ORDER BY records DESC;
SELECT odi_number, COUNT(DISTINCT UPPER(TRIM(state))) AS distinct_states FROM Complaint WHERE odi_number IS NOT NULL AND TRIM(odi_number) <> '' AND date_received BETWEEN '2025-01-01' AND '2026-12-31' GROUP BY odi_number HAVING COUNT(DISTINCT UPPER(TRIM(state))) > 1;
SELECT c.odi_number, COUNT(DISTINCT v.model_id) AS models FROM Complaint c JOIN Vehicles v ON v.vehicle_id=c.vehicle_id WHERE c.odi_number IS NOT NULL AND TRIM(c.odi_number) <> '' AND c.date_received BETWEEN '2025-01-01' AND '2026-12-31' GROUP BY c.odi_number HAVING COUNT(DISTINCT v.model_id)>1;
SELECT COUNT(*) AS invalid_investigation_dates FROM Investigation WHERE open_date IS NULL OR close_date < open_date;
