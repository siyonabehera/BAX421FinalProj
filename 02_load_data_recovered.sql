-- Recovered UTF-8 CSVs, CRLF, no headers. 33 complaint rows have only first 19 fields recovered.
-- Run selected sections only. Step 1 drops staging tables; Step 3 assumes empty normalized tables.
-- =====================================================================
-- NHTSA Vehicle Safety Database  |  Phase 3: Populate the tables
-- Team: Diya, Siyona
--
-- Run AFTER 01_create_tables.sql.
--
-- Before running:
--   1. Server:  SET GLOBAL local_infile = 1;   (needs admin rights)
--   2. Client:  In MySQL Workbench, edit the connection > Advanced tab >
--               Others box, add:  OPT_LOCAL_INFILE=1   then reconnect.
--               (Command line: mysql --local-infile=1 -u root -p)
--   3. Change the three file paths below to where the cleaned CSV files are
--      saved. On Windows use forward slashes, e.g. 'C:/nhtsa/FLAT_INV.txt'.
--
-- Approach: load each raw flat file into a STAGING table (one column per
-- field we need, everything as text), clean values with SET expressions
-- during the load, then INSERT ... SELECT DISTINCT into the normalized
-- tables in dependency order (parents before children).
-- =====================================================================

USE nhtsa_vehicle_safety;

-- ---------------------------------------------------------------------
-- Helper function: convert 'YYYYMMDD' text to a DATE.
-- Returns NULL for blanks, impossible dates (e.g. 20100231), and dates
-- outside 1900-2099, so strict SQL mode never rejects a whole insert.
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_to_date;
DELIMITER //
CREATE FUNCTION fn_to_date(s VARCHAR(20)) RETURNS DATE
DETERMINISTIC NO SQL
BEGIN
    IF s IS NULL OR s NOT REGEXP '^(19|20)[0-9]{2}(0[1-9]|1[0-2])[0-9]{2}$' THEN
        RETURN NULL;
    END IF;
    IF CAST(SUBSTRING(s,7,2) AS UNSIGNED) NOT BETWEEN 1 AND
       DAY(LAST_DAY(CONCAT(SUBSTRING(s,1,4),'-',SUBSTRING(s,5,2),'-01'))) THEN
        RETURN NULL;
    END IF;
    RETURN STR_TO_DATE(s, '%Y%m%d');
END //
DELIMITER ;

-- =====================================================================
-- STEP 1. Staging tables (raw text, only the fields we use)
-- =====================================================================
DROP TABLE IF EXISTS stg_complaints, stg_recalls, stg_investigations;

CREATE TABLE stg_complaints (
    cmplid       VARCHAR(9),
    odino        VARCHAR(9),
    mfr_name     VARCHAR(255),
    make         VARCHAR(100),
    model        VARCHAR(256),
    model_year   SMALLINT,
    year_unknown BOOLEAN,
    crash        CHAR(1),
    faildate     VARCHAR(8),
    fire         CHAR(1),
    injured      INT,
    deaths       INT,
    compdesc     VARCHAR(255),
    city         VARCHAR(50),
    state        CHAR(2),
    vin          VARCHAR(11),
    datea        VARCHAR(8),
    ldate        VARCHAR(8),
    miles        INT,
    cdescr       TEXT,
    cmpl_type    VARCHAR(4),
    police_rpt   CHAR(1),
    veh_speed    INT,
    prod_type    CHAR(1),
    repaired     CHAR(1),
    medical      CHAR(1),
    towed        CHAR(1)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE stg_recalls (
    record_id    BIGINT,
    campno       VARCHAR(12),
    make         VARCHAR(100),
    model        VARCHAR(256),
    model_year   SMALLINT,
    year_unknown BOOLEAN,
    mfgcampno    VARCHAR(20),
    compname     VARCHAR(255),
    bgman        VARCHAR(8),
    endman       VARCHAR(8),
    potaff       BIGINT,
    mfgtxt       VARCHAR(255),
    rcdate       VARCHAR(8),
    desc_defect  TEXT,
    consequence  TEXT,
    corrective   TEXT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE stg_investigations (
    action_number VARCHAR(7),
    make          VARCHAR(100),
    model         VARCHAR(256),
    yeartxt       VARCHAR(4),
    compname      VARCHAR(255),
    mfr_name      VARCHAR(255),
    odate         VARCHAR(8),
    cdate         VARCHAR(8),
    campno        VARCHAR(12),
    subject       VARCHAR(255),
    summary       MEDIUMTEXT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- =====================================================================
-- STEP 2. Bulk-load the flat files
--   * Files have NO header row, so nothing is skipped.
--   * ESCAPED BY '' because complaint narratives contain backslashes.
--   * The recalls file uses Windows line endings (\r\n).
--   * Component names: spaces around ':' removed and text upper-cased so
--     'FUEL SYSTEM, DIESEL: PRE-HEATER' matches 'FUEL SYSTEM, DIESEL:PRE-HEATER'.
--   * Year 9999 = unknown  ->  model_year NULL, year_unknown TRUE.
--   * Failure date 19691231 is a Unix-epoch placeholder, not a real date -> NULL.
-- =====================================================================

-- Complaints: 51 CSV fields; no header.
LOAD DATA LOCAL INFILE '/Users/siyona/Downloads/BAX421FinalProj-main/RECOVERED_COMPLAINTS.csv'
INTO TABLE stg_complaints
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '"'
LINES TERMINATED BY '\r\n'
(@cmplid, @odino, @mfr, @make, @model, @year, @crash, @faildate, @fire,
 @injured, @deaths, @compdesc, @city, @state, @vin, @datea, @ldate, @miles,
 @occurences, @cdescr, @cmpl_type, @police, @purch_dt, @orig_owner, @abs,
 @cruise, @cyls, @drivetrain, @fuel_sys, @fuel_type, @trans, @speed, @dot,
 @tire_size, @tire_loc, @tire_fail, @orig_equip, @manuf_dt, @seat_type,
 @restraint, @dealer, @dealer_tel, @dealer_city, @dealer_state, @dealer_zip,
 @prod_type, @repaired, @medical, @towed, @extra1, @extra2)
SET cmplid       = TRIM(@cmplid),
    odino        = NULLIF(TRIM(@odino), ''),
    mfr_name     = NULLIF(TRIM(@mfr), ''),
    make         = UPPER(TRIM(@make)),
    model        = UPPER(TRIM(@model)),
    model_year   = IF(@year IN ('', '9999'), NULL, @year),
    year_unknown = (@year IN ('', '9999')),
    crash        = NULLIF(@crash, ''),
    faildate     = IF(@faildate = '19691231', NULL, @faildate),  -- Unix-epoch placeholder
    fire         = NULLIF(@fire, ''),
    injured      = NULLIF(@injured, ''),
    deaths       = NULLIF(@deaths, ''),
    compdesc     = UPPER(REGEXP_REPLACE(TRIM(@compdesc), '[[:space:]]*:[[:space:]]*', ':')),
    city         = NULLIF(TRIM(@city), ''),
    state        = NULLIF(TRIM(@state), ''),
    vin          = NULLIF(TRIM(@vin), ''),
    datea        = @datea,
    ldate        = @ldate,
    miles        = NULLIF(@miles, ''),
    cdescr       = NULLIF(@cdescr, ''),
    cmpl_type    = NULLIF(@cmpl_type, ''),
    police_rpt   = NULLIF(@police, ''),
    veh_speed    = NULLIF(@speed, ''),
    prod_type    = NULLIF(@prod_type, ''),
    repaired     = NULLIF(@repaired, ''),
    medical      = NULLIF(@medical, ''),
    towed        = NULLIF(@towed, '');
SHOW WARNINGS LIMIT 30;

-- Recalls: 29 tab-separated fields (RCL.txt field order)
LOAD DATA LOCAL INFILE '/Users/siyona/Downloads/BAX421FinalProj-main/CLEAN_FLAT_RCL_POST_2010.csv'
INTO TABLE stg_recalls
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '"'
LINES TERMINATED BY '\r\n'
(@record_id, @campno, @make, @model, @year, @mfgcampno, @compname, @mfgname,
 @bgman, @endman, @rcltype, @potaff, @odate, @influenced, @mfgtxt, @rcdate,
 @datea, @rpno, @fmvss, @desc, @conseq, @corrective, @notes, @cmpt_id,
 @mfr_comp_name, @mfr_comp_desc, @mfr_comp_ptno, @do_not_drive, @park_outside)
SET record_id    = @record_id,
    campno       = TRIM(@campno),
    make         = UPPER(TRIM(@make)),
    model        = UPPER(TRIM(@model)),
    model_year   = IF(@year IN ('', '9999'), NULL, @year),
    year_unknown = (@year IN ('', '9999')),
    mfgcampno    = NULLIF(TRIM(@mfgcampno), ''),
    compname     = UPPER(REGEXP_REPLACE(TRIM(@compname), '[[:space:]]*:[[:space:]]*', ':')),
    bgman        = @bgman,
    endman       = @endman,
    potaff       = NULLIF(@potaff, ''),
    mfgtxt       = NULLIF(TRIM(@mfgtxt), ''),
    rcdate       = @rcdate,
    desc_defect  = NULLIF(TRIM(@desc), ''),
    consequence  = NULLIF(TRIM(@conseq), ''),
    corrective   = NULLIF(TRIM(@corrective), '');
SHOW WARNINGS LIMIT 30;

-- Investigations: 11 tab-separated fields (INV.txt field order)
LOAD DATA LOCAL INFILE '/Users/siyona/Downloads/BAX421FinalProj-main/CLEAN_FLAT_INV.csv'
INTO TABLE stg_investigations
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY '"'
LINES TERMINATED BY '\r\n'
(@action, @make, @model, @year, @compname, @mfr, @odate, @cdate, @campno,
 @subject, @summary)
SET action_number = TRIM(@action),
    make          = UPPER(TRIM(@make)),
    model         = UPPER(TRIM(@model)),
    yeartxt       = @year,
    compname      = @compname,
    mfr_name      = NULLIF(TRIM(@mfr), ''),
    odate         = @odate,
    cdate         = @cdate,
    campno        = NULLIF(TRIM(@campno), ''),
    subject       = NULLIF(TRIM(@subject), ''),
    summary       = NULLIF(TRIM(@summary), '');
SHOW WARNINGS LIMIT 30;

-- STOP HERE: verify counts and warnings before executing indexes or Step 3.
SELECT 'complaints' AS dataset, COUNT(*) AS row_count FROM stg_complaints
UNION ALL SELECT 'recalls', COUNT(*) FROM stg_recalls
UNION ALL SELECT 'investigations', COUNT(*) FROM stg_investigations;

-- Indexes on staging columns used in joins (makes Step 3 much faster)
CREATE INDEX ix_sc_vehicle ON stg_complaints (make, model, model_year);
CREATE INDEX ix_sr_vehicle ON stg_recalls (make, model, model_year);
CREATE INDEX ix_sr_campno  ON stg_recalls (campno, record_id);
CREATE INDEX ix_si_action  ON stg_investigations (action_number);

-- =====================================================================
-- STEP 3. Populate normalized tables, parents first
-- =====================================================================

-- 3.1 Manufacturers: union of the names used in all three files.
--     The recall file's MFGTXT column uses the same naming convention as
--     complaints and investigations ('Ford Motor Company'), so we use it
--     instead of the all-caps MFGNAME column. The UNIQUE key and the
--     case-insensitive collation collapse duplicates; INSERT IGNORE
--     skips names that differ only by letter case.
INSERT IGNORE INTO Manufacturers (manufacturer_name)
SELECT mfr_name FROM stg_complaints     WHERE mfr_name IS NOT NULL
UNION
SELECT mfgtxt   FROM stg_recalls        WHERE mfgtxt   IS NOT NULL
UNION
SELECT mfr_name FROM stg_investigations WHERE mfr_name IS NOT NULL
ORDER BY 1;

-- 3.2 Makes
INSERT INTO Makes (make_name)
SELECT make FROM stg_complaints
UNION
SELECT make FROM stg_recalls
ORDER BY 1;

-- 3.3 Models (a model name belongs to one make)
INSERT INTO Models (make_id, model_name)
SELECT DISTINCT mk.make_id, s.model
FROM (SELECT make, model FROM stg_complaints
      UNION
      SELECT make, model FROM stg_recalls) s
JOIN Makes mk ON mk.make_name = s.make
ORDER BY mk.make_id, s.model;

-- 3.4 Vehicles (model + model year). One statement over both sources so
--     "unknown year" rows (model_year NULL) are not duplicated.
INSERT INTO Vehicles (model_id, model_year, year_unknown)
SELECT DISTINCT m.model_id, s.model_year, s.year_unknown
FROM (SELECT make, model, model_year, year_unknown FROM stg_complaints
      UNION
      SELECT make, model, model_year, year_unknown FROM stg_recalls) s
JOIN Makes  mk ON mk.make_name = s.make
JOIN Models m  ON m.make_id = mk.make_id AND m.model_name = s.model
ORDER BY m.model_id, s.model_year;

-- 3.5 Component hierarchy.
--     'SERVICE BRAKES, HYDRAULIC:FOUNDATION COMPONENTS:DISC' becomes three
--     rows, each pointing to its parent:
--       SERVICE BRAKES, HYDRAULIC
--       SERVICE BRAKES, HYDRAULIC:FOUNDATION COMPONENTS
--       SERVICE BRAKES, HYDRAULIC:FOUNDATION COMPONENTS:DISC
--     The full path is stored as component_name so it is unique.
--     component_id has no AUTO_INCREMENT, so IDs come from ROW_NUMBER().
-- (A regular table, not TEMPORARY: MySQL cannot self-join a temporary table.)
DROP TABLE IF EXISTS tmp_component;
CREATE TABLE tmp_component (
    component_id INT PRIMARY KEY,
    full_path    VARCHAR(255) NOT NULL UNIQUE,
    parent_path  VARCHAR(255),
    depth        INT
);

INSERT INTO tmp_component (component_id, full_path, parent_path, depth)
WITH RECURSIVE
leaf AS (
    SELECT compdesc AS p FROM stg_complaints WHERE compdesc <> ''
    UNION
    SELECT compname      FROM stg_recalls    WHERE compname <> ''
),
levels AS (            -- walk up from each leaf to its top-level parent
    SELECT p AS full_path FROM leaf
    UNION
    SELECT LEFT(full_path, CHAR_LENGTH(full_path)
                - CHAR_LENGTH(SUBSTRING_INDEX(full_path, ':', -1)) - 1)
    FROM levels
    WHERE full_path LIKE '%:%'
)
SELECT ROW_NUMBER() OVER (ORDER BY depth, full_path),
       full_path,
       IF(depth = 1, NULL,
          LEFT(full_path, CHAR_LENGTH(full_path)
               - CHAR_LENGTH(SUBSTRING_INDEX(full_path, ':', -1)) - 1)),
       depth
FROM (SELECT DISTINCT full_path,
             CHAR_LENGTH(full_path) - CHAR_LENGTH(REPLACE(full_path, ':', '')) + 1 AS depth
      FROM levels) x;

INSERT INTO Component (component_id, component_name, parent_component_id)
SELECT c.component_id, c.full_path, p.component_id
FROM tmp_component c
LEFT JOIN tmp_component p ON p.full_path = c.parent_path
ORDER BY c.depth, c.component_id;          -- parents always inserted first

-- 3.6 Recalls: the file has one row per vehicle x component, so a campaign
--     repeats. Campaign-level facts are identical on every row; we take
--     them from the campaign's first row (lowest RECORD_ID). Campaigns that
--     list several components keep the first one in component_name.
INSERT INTO Recalls (campaign_no, manufacturer_id, component_name,
                     potential_units_affected, report_received_date,
                     defect_summary, consequence_summary, corrective_action)
SELECT r.campno, mf.manufacturer_id, NULLIF(r.compname, ''),
       r.potaff, fn_to_date(r.rcdate),
       r.desc_defect, r.consequence, r.corrective
FROM (SELECT s.*,
             ROW_NUMBER() OVER (PARTITION BY campno ORDER BY record_id) AS rn
      FROM stg_recalls s) r
JOIN Manufacturers mf ON mf.manufacturer_name = r.mfgtxt
WHERE r.rn = 1;

-- 3.7 Recall_Vehicle: one row per (campaign, vehicle). The lowest source
--     RECORD_ID becomes record_id; the build window spans all rows.
INSERT INTO Recall_Vehicle (record_id, campaign_no, vehicle_id,
                            manufacture_start, manufacture_end,
                            manufacturer_campaign_no)
SELECT MIN(s.record_id), s.campno, v.vehicle_id,
       MIN(fn_to_date(s.bgman)), MAX(fn_to_date(s.endman)), MAX(s.mfgcampno)
FROM stg_recalls s
JOIN Makes    mk ON mk.make_name = s.make
JOIN Models   m  ON m.make_id = mk.make_id AND m.model_name = s.model
JOIN Vehicles v  ON v.model_id = m.model_id
                AND v.model_year <=> s.model_year          -- NULL-safe
                AND v.year_unknown = s.year_unknown
GROUP BY s.campno, v.vehicle_id;

-- 3.8 Investigations: one row per action number (rows repeat per vehicle).
--     Investigation type = 2-letter prefix (PE, EA, DP, RQ, AQ ...).
INSERT INTO Investigation (action_number, manufacturer_id, investigation_type,
                           open_date, close_date, subject, summary)
SELECT i.action_number, mf.manufacturer_id, LEFT(i.action_number, 2),
       fn_to_date(i.odate), fn_to_date(i.cdate), i.subject, i.summary
FROM (SELECT s.*,
             ROW_NUMBER() OVER (PARTITION BY action_number
                                ORDER BY mfr_name IS NULL, mfr_name) AS rn
      FROM stg_investigations s) i
LEFT JOIN Manufacturers mf ON mf.manufacturer_name = i.mfr_name
WHERE i.rn = 1;

-- 3.9 Complaints (CMPLID is unique per row in the source file)
INSERT INTO Complaint (cmplid, vehicle_id, odi_number, failure_date, date_added,
                       date_received, crash_flag, fire_flag, injured_count,
                       death_count, city, state, vin_prefix, miles, vehicle_speed,
                       complaint_type, product_type, police_report_flag,
                       medical_attn_flag, towed_flag, repaired_flag, description)
SELECT s.cmplid, v.vehicle_id, s.odino, fn_to_date(s.faildate),
       fn_to_date(s.datea), fn_to_date(s.ldate), s.crash, s.fire, s.injured,
       s.deaths, s.city, s.state, s.vin, s.miles, s.veh_speed, s.cmpl_type,
       s.prod_type, s.police_rpt, s.medical, s.towed, s.repaired, s.cdescr
FROM stg_complaints s
JOIN Makes    mk ON mk.make_name = s.make
JOIN Models   m  ON m.make_id = mk.make_id AND m.model_name = s.model
JOIN Vehicles v  ON v.model_id = m.model_id
                AND v.model_year <=> s.model_year
                AND v.year_unknown = s.year_unknown;

-- 3.10 Complaint_Component
INSERT INTO Complaint_Component (cmplid, component_id)
SELECT DISTINCT s.cmplid, c.component_id
FROM stg_complaints s
JOIN Component c ON c.component_name = s.compdesc;

-- =====================================================================
-- STEP 4. Verify row counts, then drop staging objects
-- =====================================================================
SELECT 'Manufacturers' AS table_name, COUNT(*) AS row_count FROM Manufacturers
UNION ALL SELECT 'Makes',               COUNT(*) FROM Makes
UNION ALL SELECT 'Models',              COUNT(*) FROM Models
UNION ALL SELECT 'Vehicles',            COUNT(*) FROM Vehicles
UNION ALL SELECT 'Component',           COUNT(*) FROM Component
UNION ALL SELECT 'Recalls',             COUNT(*) FROM Recalls
UNION ALL SELECT 'Recall_Vehicle',      COUNT(*) FROM Recall_Vehicle
UNION ALL SELECT 'Investigation',       COUNT(*) FROM Investigation
UNION ALL SELECT 'Complaint',           COUNT(*) FROM Complaint
UNION ALL SELECT 'Complaint_Component', COUNT(*) FROM Complaint_Component;

-- Uncomment once the counts look right:
-- DROP TABLE stg_complaints, stg_recalls, stg_investigations;
-- DROP TABLE tmp_component;
