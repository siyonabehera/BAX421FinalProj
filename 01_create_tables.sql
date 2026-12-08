-- =====================================================================
-- NHTSA Vehicle Safety Database  |  Create database and tables
-- Team: Diya, Siyona
-- =====================================================================
CREATE DATABASE IF NOT EXISTS nhtsa_vehicle_safety;
USE nhtsa_vehicle_safety;

-- Table 1: Manufacturers
CREATE TABLE Manufacturers (
 manufacturer_id BIGINT AUTO_INCREMENT PRIMARY KEY,
 manufacturer_name VARCHAR(255) NOT NULL UNIQUE
);
-- Table 2: Makes
CREATE TABLE Makes (
 make_id BIGINT AUTO_INCREMENT PRIMARY KEY,
 make_name VARCHAR(100) NOT NULL UNIQUE
);
-- Table 3: Models
CREATE TABLE Models (
 model_id BIGINT AUTO_INCREMENT PRIMARY KEY,
 make_id BIGINT NOT NULL,
 model_name VARCHAR(256) NOT NULL,
 UNIQUE (make_id, model_name),
 FOREIGN KEY (make_id) REFERENCES Makes(make_id)
);
-- Table 4: Vehicles
CREATE TABLE Vehicles (
 vehicle_id BIGINT AUTO_INCREMENT PRIMARY KEY,
 model_id BIGINT NOT NULL,
 model_year SMALLINT NULL,
 year_unknown BOOLEAN NOT NULL DEFAULT FALSE,
 UNIQUE (model_id, model_year, year_unknown),
 FOREIGN KEY (model_id) REFERENCES Models(model_id),
 CHECK (model_year IS NULL OR model_year BETWEEN 1886 AND 2100)
);
-- Table 5: Recalls
CREATE TABLE Recalls (
 campaign_no VARCHAR(12) PRIMARY KEY,
 manufacturer_id BIGINT NOT NULL,
 component_name VARCHAR(256),
 potential_units_affected BIGINT,
 report_received_date DATE,
 defect_summary TEXT,
 consequence_summary TEXT,
 corrective_action TEXT,
 FOREIGN KEY (manufacturer_id) REFERENCES Manufacturers(manufacturer_id)
);
-- Table 6: Recall_Vehicle
CREATE TABLE Recall_Vehicle (
 record_id BIGINT PRIMARY KEY,
 campaign_no VARCHAR(12) NOT NULL,
 vehicle_id BIGINT NOT NULL,
 manufacture_start DATE,
 manufacture_end DATE,
 manufacturer_campaign_no VARCHAR(20),
 FOREIGN KEY (campaign_no) REFERENCES Recalls(campaign_no),
 FOREIGN KEY (vehicle_id) REFERENCES Vehicles(vehicle_id),
 INDEX idx_recall_vehicle (campaign_no, vehicle_id)
);
-- Table 7: Component
CREATE TABLE Component (
    component_id INT NOT NULL PRIMARY KEY,
    component_name VARCHAR(255) UNIQUE,
    parent_component_id INT NULL,
    FOREIGN KEY (parent_component_id)
        REFERENCES Component(component_id)
);
-- Table 8: Complaint
CREATE TABLE Complaint (
    cmplid VARCHAR(9) PRIMARY KEY,
    vehicle_id BIGINT NOT NULL,
    odi_number VARCHAR(9),
    failure_date DATE,
    date_added DATE,
    date_received DATE,
    crash_flag CHAR(1),
    fire_flag CHAR(1),
    injured_count INT,
    death_count INT,
    city VARCHAR(50),
    state CHAR(2),
    vin_prefix CHAR(11),
    miles INT,
    vehicle_speed INT,
    complaint_type VARCHAR(4),
    product_type CHAR(1),
    police_report_flag CHAR(1),
    medical_attn_flag CHAR(1),
    towed_flag CHAR(1),
    repaired_flag CHAR(1),
    description TEXT,
    FOREIGN KEY (vehicle_id)
        REFERENCES Vehicles(vehicle_id)
);
-- Table 9: Complaint_Component
CREATE TABLE Complaint_Component (
    cmplid VARCHAR(9) NOT NULL,
    component_id INT NOT NULL,
    PRIMARY KEY (cmplid, component_id),
    FOREIGN KEY (cmplid)
        REFERENCES Complaint(cmplid),
    FOREIGN KEY (component_id)
        REFERENCES Component(component_id)
);
-- Table 10: Investigation
CREATE TABLE Investigation (
    action_number CHAR(7) NOT NULL PRIMARY KEY,
    manufacturer_id BIGINT NULL,
    investigation_type CHAR(2),
    open_date DATE,
    close_date DATE,
    subject VARCHAR(255),
    summary TEXT,
    FOREIGN KEY (manufacturer_id)
        REFERENCES Manufacturers(manufacturer_id)
);
