-- =====================================================================
-- Task 2 - PL/pgSQL: functions, procedures, triggers, business rules
-- Run AFTER 01_schema.sql and BEFORE 03_sample_data.sql
-- =====================================================================

-- ---------- TRIGGER 1: appointment business rules ----------
-- Rules: no past bookings, doctor active, inside doctor's schedule, 30-min slot grid,
--        no double-booking of the doctor, no overlapping booking for the patient.
CREATE OR REPLACE FUNCTION trg_validate_appointment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_active BOOLEAN;
BEGIN
    IF NEW.status <> 'Scheduled' THEN
        RETURN NEW;                       -- rules only apply to live bookings
    END IF;

    -- Enforce this here as well as in fn_book_appointment so reschedules and
    -- direct SQL updates cannot move an active appointment into the past.
    IF NEW.appointment_date < CURRENT_DATE
       OR (NEW.appointment_date = CURRENT_DATE AND NEW.appointment_time < LOCALTIME) THEN
        RAISE EXCEPTION 'Cannot schedule an appointment in the past (% %)',
              NEW.appointment_date, NEW.appointment_time;
    END IF;

    SELECT is_active INTO v_active FROM doctor WHERE doctor_id = NEW.doctor_id;
    IF NOT COALESCE(v_active, FALSE) THEN
        RAISE EXCEPTION 'Doctor % is inactive or does not exist', NEW.doctor_id;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM doctor_schedule ds
                   WHERE ds.doctor_id = NEW.doctor_id
                     AND ds.day_of_week = EXTRACT(ISODOW FROM NEW.appointment_date)::int
                     AND NEW.appointment_time >= ds.start_time
                     AND NEW.appointment_time <  ds.end_time) THEN
        RAISE EXCEPTION 'Doctor % is not available on % at %', NEW.doctor_id, NEW.appointment_date, NEW.appointment_time;
    END IF;

    IF EXTRACT(MINUTE FROM NEW.appointment_time)::int % 30 <> 0 THEN
        RAISE EXCEPTION 'Appointments must start on a 30-minute slot (got %)', NEW.appointment_time;
    END IF;

    IF EXISTS (SELECT 1 FROM appointment a
               WHERE a.doctor_id = NEW.doctor_id AND a.appointment_date = NEW.appointment_date
                 AND a.appointment_time = NEW.appointment_time AND a.status = 'Scheduled'
                 AND a.appointment_id IS DISTINCT FROM NEW.appointment_id) THEN
        RAISE EXCEPTION 'Double booking: doctor % already has an appointment on % at %',
              NEW.doctor_id, NEW.appointment_date, NEW.appointment_time
              USING ERRCODE = '23505';
    END IF;

    IF EXISTS (SELECT 1 FROM appointment a
               WHERE a.patient_id = NEW.patient_id AND a.appointment_date = NEW.appointment_date
                 AND a.appointment_time = NEW.appointment_time AND a.status = 'Scheduled'
                 AND a.appointment_id IS DISTINCT FROM NEW.appointment_id) THEN
        RAISE EXCEPTION 'Patient % already has another appointment on % at %',
              NEW.patient_id, NEW.appointment_date, NEW.appointment_time;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_appointment_rules ON appointment;
CREATE TRIGGER trg_appointment_rules BEFORE INSERT OR UPDATE ON appointment
    FOR EACH ROW EXECUTE FUNCTION trg_validate_appointment();

-- ---------- TRIGGER 2: audit trail of status changes ----------
CREATE OR REPLACE FUNCTION trg_audit_appointment() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO appointment_audit (appointment_id, old_status, new_status)
    VALUES (OLD.appointment_id, OLD.status, NEW.status);
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_appointment_audit ON appointment;
CREATE TRIGGER trg_appointment_audit AFTER UPDATE OF status ON appointment
    FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION trg_audit_appointment();

-- ---------- TRIGGER 3: consultation completes its appointment ----------
CREATE OR REPLACE FUNCTION trg_consultation_before_insert() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM appointment WHERE appointment_id = NEW.appointment_id;
    IF v_status IN ('Cancelled','No-Show') THEN
        RAISE EXCEPTION 'Cannot record a consultation for a % appointment', v_status;
    END IF;
    UPDATE appointment SET status = 'Completed'
     WHERE appointment_id = NEW.appointment_id AND status = 'Scheduled';
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_consultation_ins ON consultation;
CREATE TRIGGER trg_consultation_ins BEFORE INSERT ON consultation
    FOR EACH ROW EXECUTE FUNCTION trg_consultation_before_insert();

-- ---------- TRIGGER 4: prescription must belong to the consultation's patient ----------
CREATE OR REPLACE FUNCTION trg_prescription_patient() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_patient INT;
BEGIN
    SELECT a.patient_id INTO v_patient
      FROM consultation c JOIN appointment a ON a.appointment_id = c.appointment_id
     WHERE c.consultation_id = NEW.consultation_id;
    IF v_patient IS NULL THEN
        RAISE EXCEPTION 'Consultation % not found', NEW.consultation_id;
    END IF;
    IF NEW.patient_id IS NOT NULL AND NEW.patient_id <> v_patient THEN
        RAISE EXCEPTION 'Prescription patient % does not match consultation patient %', NEW.patient_id, v_patient;
    END IF;
    NEW.patient_id := v_patient;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_prescription_ins ON prescription;
CREATE TRIGGER trg_prescription_ins BEFORE INSERT OR UPDATE ON prescription
    FOR EACH ROW EXECUTE FUNCTION trg_prescription_patient();

-- ---------- FUNCTION: book an appointment (returns new appointment_id) ----------
CREATE OR REPLACE FUNCTION fn_book_appointment(
    p_patient_id INT, p_doctor_id INT, p_date DATE, p_time TIME, p_reason TEXT DEFAULT NULL)
RETURNS INT LANGUAGE plpgsql AS $$
DECLARE v_id INT;
BEGIN
    IF p_date < CURRENT_DATE OR (p_date = CURRENT_DATE AND p_time < LOCALTIME) THEN
        RAISE EXCEPTION 'Cannot book an appointment in the past (% %)', p_date, p_time;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM patient WHERE patient_id = p_patient_id) THEN
        RAISE EXCEPTION 'Patient % does not exist', p_patient_id;
    END IF;

    INSERT INTO appointment (patient_id, doctor_id, appointment_date, appointment_time, reason)
    VALUES (p_patient_id, p_doctor_id, p_date, p_time, p_reason)
    RETURNING appointment_id INTO v_id;     -- trigger enforces the remaining rules
    RETURN v_id;
EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'Slot already taken for doctor % on % at %', p_doctor_id, p_date, p_time;
END $$;

-- ---------- PROCEDURE: cancel an appointment ----------
CREATE OR REPLACE PROCEDURE sp_cancel_appointment(p_appointment_id INT)
LANGUAGE plpgsql AS $$
DECLARE v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM appointment WHERE appointment_id = p_appointment_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Appointment % not found', p_appointment_id;
    ELSIF v_status <> 'Scheduled' THEN
        RAISE EXCEPTION 'Only scheduled appointments can be cancelled (current status: %)', v_status;
    END IF;
    UPDATE appointment SET status = 'Cancelled' WHERE appointment_id = p_appointment_id;
END $$;

-- ---------- PROCEDURE: generate / refresh a bill for a consultation ----------
-- SECURITY DEFINER: runs with the owner's rights so front-desk staff can bill
-- without being granted SELECT on clinical tables (prescription/consultation).
CREATE OR REPLACE PROCEDURE sp_generate_bill(p_consultation_id INT)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
    v_fee NUMERIC(10,2);
    v_med NUMERIC(10,2);
BEGIN
    SELECT d.consultation_fee INTO v_fee
      FROM consultation c
      JOIN appointment a ON a.appointment_id = c.appointment_id
      JOIN doctor d      ON d.doctor_id = a.doctor_id
     WHERE c.consultation_id = p_consultation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Consultation % not found', p_consultation_id;
    END IF;

    SELECT COALESCE(SUM(m.unit_price * p.quantity), 0) INTO v_med
      FROM prescription p JOIN medicine m ON m.medicine_id = p.medicine_id
     WHERE p.consultation_id = p_consultation_id;

    INSERT INTO bill (consultation_id, consultation_charge, medicine_charge)
    VALUES (p_consultation_id, v_fee, v_med)
    ON CONFLICT (consultation_id) DO UPDATE      -- refresh only while still unpaid
        SET consultation_charge = EXCLUDED.consultation_charge,
            medicine_charge     = EXCLUDED.medicine_charge,
            billed_on           = now()
        WHERE bill.payment_status = 'Pending';
END $$;
