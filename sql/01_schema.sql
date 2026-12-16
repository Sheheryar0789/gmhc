-- GMHC Healthcare Management System : Task 1 - Relational schema
-- Usage:  createdb gmhc  &&  psql -d gmhc -f 01_schema.sql
DROP TABLE IF EXISTS appointment_audit, bill, prescription, medicine, consultation,
                     appointment, doctor_schedule, doctor, specialization, patient CASCADE;

CREATE TABLE specialization (
    specialization_id SERIAL PRIMARY KEY,
    name              VARCHAR(80) NOT NULL UNIQUE
);

CREATE TABLE patient (
    patient_id    SERIAL PRIMARY KEY,
    -- unique human-readable patient ID, generated automatically from the key
    patient_code  VARCHAR(15) GENERATED ALWAYS AS ('GMHC-P-' || LPAD(patient_id::text, 4, '0')) STORED UNIQUE,
    full_name     VARCHAR(100) NOT NULL,
    gender        CHAR(1)      NOT NULL CHECK (gender IN ('M','F','O')),
    date_of_birth DATE         NOT NULL CHECK (date_of_birth > DATE '1900-01-01'),
    category      VARCHAR(10)  NOT NULL CHECK (category IN ('Student','Faculty','Employee')),
    institute_id  VARCHAR(20)  NOT NULL UNIQUE,          -- reg. no / employee no
    phone         VARCHAR(20)  NOT NULL,
    email         VARCHAR(100) UNIQUE CHECK (email LIKE '%_@_%._%'),
    blood_group   VARCHAR(3)   CHECK (blood_group IN ('A+','A-','B+','B-','AB+','AB-','O+','O-')),
    address       TEXT,
    registered_on TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE doctor (
    doctor_id         SERIAL PRIMARY KEY,
    full_name         VARCHAR(100) NOT NULL,
    specialization_id INT NOT NULL REFERENCES specialization(specialization_id),
    phone             VARCHAR(20) NOT NULL,
    email             VARCHAR(100) UNIQUE,
    consultation_fee  NUMERIC(10,2) NOT NULL CHECK (consultation_fee >= 0),
    is_active         BOOLEAN NOT NULL DEFAULT TRUE
);

-- weekly availability (day_of_week follows ISO: 1=Mon ... 7=Sun)
CREATE TABLE doctor_schedule (
    schedule_id SERIAL PRIMARY KEY,
    doctor_id   INT NOT NULL REFERENCES doctor(doctor_id) ON DELETE CASCADE,
    day_of_week SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
    start_time  TIME NOT NULL,
    end_time    TIME NOT NULL,
    CHECK (end_time > start_time),
    UNIQUE (doctor_id, day_of_week, start_time)
);

CREATE TABLE appointment (
    appointment_id   SERIAL PRIMARY KEY,
    patient_id       INT  NOT NULL REFERENCES patient(patient_id),
    doctor_id        INT  NOT NULL REFERENCES doctor(doctor_id),
    appointment_date DATE NOT NULL,
    appointment_time TIME NOT NULL,
    status           VARCHAR(10) NOT NULL DEFAULT 'Scheduled'
                     CHECK (status IN ('Scheduled','Completed','Cancelled','No-Show')),
    reason           TEXT,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Safety net against race conditions: one ACTIVE booking per doctor per slot.
CREATE UNIQUE INDEX uq_doctor_slot ON appointment (doctor_id, appointment_date, appointment_time)
    WHERE status = 'Scheduled';

CREATE TABLE consultation (
    consultation_id         SERIAL PRIMARY KEY,
    appointment_id          INT NOT NULL UNIQUE REFERENCES appointment(appointment_id),
    diagnosis               TEXT NOT NULL,
    treatment_recommendation TEXT,
    consulted_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    mongo_note_id           VARCHAR(24)      -- _id of the matching MongoDB consultation_notes document
);

CREATE TABLE medicine (
    medicine_id SERIAL PRIMARY KEY,
    name        VARCHAR(100) NOT NULL UNIQUE,
    unit_price  NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0)
);

CREATE TABLE prescription (
    prescription_id SERIAL PRIMARY KEY,
    consultation_id INT NOT NULL REFERENCES consultation(consultation_id) ON DELETE CASCADE,
    patient_id      INT NOT NULL REFERENCES patient(patient_id),
    medicine_id     INT NOT NULL REFERENCES medicine(medicine_id),
    dosage          VARCHAR(50) NOT NULL,
    frequency       VARCHAR(50) NOT NULL,
    duration_days   INT NOT NULL CHECK (duration_days > 0),
    quantity        INT NOT NULL CHECK (quantity > 0),
    instructions    TEXT
);

CREATE TABLE bill (
    bill_id             SERIAL PRIMARY KEY,
    consultation_id     INT NOT NULL UNIQUE REFERENCES consultation(consultation_id),
    consultation_charge NUMERIC(10,2) NOT NULL CHECK (consultation_charge >= 0),
    medicine_charge     NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (medicine_charge >= 0),
    total_amount        NUMERIC(10,2) GENERATED ALWAYS AS (consultation_charge + medicine_charge) STORED,
    payment_status      VARCHAR(10) NOT NULL DEFAULT 'Pending' CHECK (payment_status IN ('Pending','Paid','Waived')),
    payment_method      VARCHAR(10) CHECK (payment_method IN ('Cash','Card','Online','Payroll')),
    billed_on           TIMESTAMPTZ NOT NULL DEFAULT now(),
    paid_on             TIMESTAMPTZ,
    CONSTRAINT chk_paid_details CHECK (payment_status <> 'Paid' OR (payment_method IS NOT NULL AND paid_on IS NOT NULL))
);

CREATE TABLE appointment_audit (
    audit_id       SERIAL PRIMARY KEY,
    appointment_id INT NOT NULL,
    old_status     VARCHAR(10),
    new_status     VARCHAR(10),
    changed_by     TEXT NOT NULL DEFAULT current_user,
    changed_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Supporting indexes for FK joins / frequent filters
CREATE INDEX idx_appt_patient     ON appointment (patient_id);
CREATE INDEX idx_appt_doctor_date ON appointment (doctor_id, appointment_date);
CREATE INDEX idx_presc_consult    ON prescription (consultation_id);
CREATE INDEX idx_bill_status      ON bill (payment_status);
