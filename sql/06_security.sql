-- =====================================================================
-- Task 5b - Roles, privileges, access restriction
-- Run as a superuser (postgres) connected to the gmhc database,
-- AFTER 01-03 (and after 04/05 if you want them run as the owner).
-- =====================================================================
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA public FROM PUBLIC;

DO $$ BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'gmhc_reception') THEN
     DROP OWNED BY gmhc_reception, gmhc_doctor, gmhc_analyst;
  END IF;
END $$;
DROP ROLE IF EXISTS rec_user, doc_user, analyst_user;
DROP ROLE IF EXISTS gmhc_reception, gmhc_doctor, gmhc_analyst;

-- Group roles (no login) describe WHAT may be done
CREATE ROLE gmhc_reception NOLOGIN;   -- front desk: patients, appointments, billing
CREATE ROLE gmhc_doctor    NOLOGIN;   -- clinical: consultations, prescriptions
CREATE ROLE gmhc_analyst   NOLOGIN;   -- management: anonymised reporting views only

-- Login users inherit a group role (demo passwords only)
CREATE ROLE rec_user     LOGIN PASSWORD 'rec_pass_123'     IN ROLE gmhc_reception;
CREATE ROLE doc_user     LOGIN PASSWORD 'doc_pass_123'     IN ROLE gmhc_doctor;
CREATE ROLE analyst_user LOGIN PASSWORD 'analyst_pass_123' IN ROLE gmhc_analyst;

GRANT USAGE ON SCHEMA public TO gmhc_reception, gmhc_doctor, gmhc_analyst;

-- ---- Reception: patients, appointments, billing. NO clinical data. ----
GRANT SELECT, INSERT, UPDATE ON patient, appointment, bill TO gmhc_reception;
GRANT SELECT ON doctor, doctor_schedule, specialization, medicine TO gmhc_reception;
GRANT SELECT (consultation_id, appointment_id, consulted_at) ON consultation TO gmhc_reception;  -- column-level: no diagnosis
GRANT INSERT ON appointment_audit TO gmhc_reception, gmhc_doctor;      -- audit trigger runs as the caller
GRANT EXECUTE ON FUNCTION fn_book_appointment(INT,INT,DATE,TIME,TEXT) TO gmhc_reception;
GRANT EXECUTE ON PROCEDURE sp_cancel_appointment(INT), sp_generate_bill(INT) TO gmhc_reception;

-- ---- Doctor: clinical data; may only change appointment STATUS; billing is read-only ----
GRANT SELECT ON patient, appointment, doctor, doctor_schedule, specialization, medicine, bill TO gmhc_doctor;
GRANT SELECT, INSERT, UPDATE ON consultation, prescription TO gmhc_doctor;
GRANT UPDATE (status) ON appointment TO gmhc_doctor;
GRANT EXECUTE ON PROCEDURE sp_generate_bill(INT) TO gmhc_doctor;

-- ---- Analyst: anonymised aggregate views only ----
CREATE OR REPLACE VIEW v_visit_summary AS
SELECT a.appointment_date, s.name AS specialization, a.status, COUNT(*) AS appointments
FROM appointment a
JOIN doctor d ON d.doctor_id = a.doctor_id
JOIN specialization s ON s.specialization_id = d.specialization_id
GROUP BY a.appointment_date, s.name, a.status;
CREATE OR REPLACE VIEW v_billing_summary AS
SELECT payment_status, COUNT(*) AS bills, SUM(total_amount) AS amount FROM bill GROUP BY payment_status;
GRANT SELECT ON v_visit_summary, v_billing_summary TO gmhc_analyst;

GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO gmhc_reception, gmhc_doctor;

-- ---------------- VERIFY: each test prints a NOTICE ----------------
DO $$ BEGIN
  SET LOCAL ROLE gmhc_reception;
  PERFORM diagnosis FROM consultation;
  RAISE NOTICE 'FAIL: reception read diagnosis';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'Reception reading diagnosis -> denied as expected'; END $$;

DO $$ BEGIN
  SET LOCAL ROLE gmhc_doctor;
  UPDATE bill SET payment_status = 'Waived';
  RAISE NOTICE 'FAIL: doctor updated bill';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'Doctor updating bill -> denied as expected'; END $$;

DO $$ BEGIN
  SET LOCAL ROLE gmhc_analyst;
  PERFORM * FROM patient;
  RAISE NOTICE 'FAIL: analyst read patients';
EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'Analyst reading patient table -> denied as expected'; END $$;

DO $$ BEGIN
  SET LOCAL ROLE gmhc_analyst;
  PERFORM * FROM v_billing_summary;
  RAISE NOTICE 'Analyst reading anonymised view -> allowed';
END $$;

DO $$ BEGIN
  SET LOCAL ROLE gmhc_reception;
  CALL sp_generate_bill(1);
  RAISE NOTICE 'Reception generating bill via SECURITY DEFINER procedure -> allowed';
END $$;

-- For screenshots:   \du    \dp patient    \dp consultation    \dp bill
