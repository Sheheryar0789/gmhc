-- =====================================================================
-- Task 1 - Advanced SQL: joins, subqueries, aggregation, CTEs, transactions
-- =====================================================================

-- Q1 (JOINs) Upcoming appointments with patient, doctor, specialization
SELECT a.appointment_id, p.patient_code, p.full_name AS patient, d.full_name AS doctor,
       s.name AS specialization, a.appointment_date, a.appointment_time, a.status
FROM appointment a
JOIN patient p        ON p.patient_id = a.patient_id
JOIN doctor d         ON d.doctor_id = a.doctor_id
JOIN specialization s ON s.specialization_id = d.specialization_id
WHERE a.status = 'Scheduled'
ORDER BY a.appointment_date, a.appointment_time;

-- Q2 (Aggregation + LEFT JOIN) Consultations and revenue per doctor (includes doctors with none)
SELECT d.full_name, COUNT(c.consultation_id) AS consultations,
       COALESCE(SUM(b.total_amount),0) AS billed,
       COALESCE(SUM(b.total_amount) FILTER (WHERE b.payment_status='Paid'),0) AS collected
FROM doctor d
LEFT JOIN appointment a  ON a.doctor_id = d.doctor_id
LEFT JOIN consultation c ON c.appointment_id = a.appointment_id
LEFT JOIN bill b         ON b.consultation_id = c.consultation_id
GROUP BY d.doctor_id, d.full_name
ORDER BY billed DESC;

-- Q3 (Subquery) Patients with more completed visits than the average patient
SELECT p.patient_code, p.full_name, COUNT(*) AS visits
FROM appointment a JOIN patient p ON p.patient_id = a.patient_id
WHERE a.status = 'Completed'
GROUP BY p.patient_id, p.patient_code, p.full_name
HAVING COUNT(*) > (SELECT AVG(v) FROM (SELECT COUNT(*) AS v FROM appointment
                                        WHERE status='Completed' GROUP BY patient_id) t);

-- Q4 (Correlated subquery) Patients who have never had an appointment
SELECT full_name FROM patient p
WHERE NOT EXISTS (SELECT 1 FROM appointment a WHERE a.patient_id = p.patient_id);

-- Q5 (CTE + window functions) Revenue share and rank per doctor
WITH doctor_rev AS (
    SELECT d.doctor_id, d.full_name, SUM(b.total_amount) AS revenue, COUNT(*) AS consultations
    FROM bill b
    JOIN consultation c ON c.consultation_id = b.consultation_id
    JOIN appointment a  ON a.appointment_id = c.appointment_id
    JOIN doctor d       ON d.doctor_id = a.doctor_id
    GROUP BY d.doctor_id, d.full_name
), total AS (SELECT SUM(revenue) AS t FROM doctor_rev)
SELECT dr.full_name, dr.consultations, dr.revenue,
       ROUND(100 * dr.revenue / total.t, 1) AS pct_of_total,
       RANK() OVER (ORDER BY dr.revenue DESC) AS revenue_rank
FROM doctor_rev dr CROSS JOIN total;

-- Q6 (CTE) Monthly visits report with cancellation rate
WITH monthly AS (
    SELECT date_trunc('month', appointment_date)::date AS month,
           COUNT(*) AS total,
           COUNT(*) FILTER (WHERE status='Completed') AS completed,
           COUNT(*) FILTER (WHERE status='Cancelled') AS cancelled
    FROM appointment GROUP BY 1)
SELECT month, total, completed, cancelled, ROUND(100.0*cancelled/total,1) AS cancel_pct FROM monthly ORDER BY month;

-- Q7 Most prescribed medicines
SELECT m.name, SUM(p.quantity) AS units, COUNT(DISTINCT p.consultation_id) AS prescriptions
FROM prescription p JOIN medicine m ON m.medicine_id = p.medicine_id
GROUP BY m.name ORDER BY units DESC LIMIT 5;

-- Q8 Outstanding (unpaid) bills with patient details
SELECT b.bill_id, p.full_name, b.total_amount, b.payment_status
FROM bill b
JOIN consultation c ON c.consultation_id = b.consultation_id
JOIN appointment a  ON a.appointment_id = c.appointment_id
JOIN patient p      ON p.patient_id = a.patient_id
WHERE b.payment_status = 'Pending';

-- ---------------------------------------------------------------------
-- TRANSACTIONS
-- ---------------------------------------------------------------------
-- T1: atomic payment - both statements succeed or neither does
BEGIN;
  UPDATE bill SET payment_status='Paid', payment_method='Online', paid_on=now() WHERE bill_id = 4;
  SELECT bill_id, payment_status, total_amount FROM bill WHERE bill_id = 4;
COMMIT;

-- T2: ROLLBACK demonstration (data is restored)
BEGIN;
  UPDATE bill SET payment_status='Waived' WHERE bill_id = 6;
  SELECT bill_id, payment_status FROM bill WHERE bill_id = 6;   -- shows Waived
ROLLBACK;
SELECT bill_id, payment_status FROM bill WHERE bill_id = 6;     -- back to Pending

-- T3: SAVEPOINT - undo only the failing part (the ERROR below is intentional; do NOT use ON_ERROR_STOP)
BEGIN;
  UPDATE bill SET payment_method='Cash', payment_status='Paid', paid_on=now() WHERE bill_id = 6;
  SAVEPOINT before_bad;
  UPDATE bill SET payment_status='Paid', payment_method=NULL WHERE bill_id = 7;  -- violates chk_paid_details
ROLLBACK TO SAVEPOINT before_bad;
COMMIT;   -- bill 6 stays paid, bill 7 untouched

-- ---------------------------------------------------------------------
-- TESTING FUNCTIONS / TRIGGERS (each test prints a NOTICE)
-- ---------------------------------------------------------------------
-- Next Monday, used so the tests never depend on today's date
-- (Dr. Ayesha Khan works Mon-Fri 09:00-13:00)
DO $$
DECLARE
    v_mon DATE := (date_trunc('week', CURRENT_DATE) + INTERVAL '7 days')::date;
    v_id  INT;
BEGIN
    -- Test 1: valid booking
    v_id := fn_book_appointment(3, 1, v_mon, '11:00', 'Test booking');
    RAISE NOTICE 'TEST 1 PASS: booked appointment %', v_id;

    -- Test 2: duplicate slot for same doctor -> must fail
    BEGIN
        PERFORM fn_book_appointment(4, 1, v_mon, '11:00', 'Duplicate');
        RAISE NOTICE 'TEST 2 FAIL: duplicate was allowed';
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'TEST 2 PASS (duplicate blocked): %', SQLERRM; END;

    -- Test 3: outside doctor schedule -> must fail
    BEGIN
        PERFORM fn_book_appointment(4, 1, v_mon, '16:00');
        RAISE NOTICE 'TEST 3 FAIL';
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'TEST 3 PASS (outside schedule): %', SQLERRM; END;

    -- Test 4: past date -> must fail
    BEGIN
        PERFORM fn_book_appointment(4, 1, CURRENT_DATE - 3, '10:00');
        RAISE NOTICE 'TEST 4 FAIL';
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'TEST 4 PASS (past date): %', SQLERRM; END;

    -- Test 5: cancel via procedure, then slot becomes free again
    CALL sp_cancel_appointment(v_id);
    v_id := fn_book_appointment(4, 1, v_mon, '11:00', 'Rebook after cancel');
    RAISE NOTICE 'TEST 5 PASS: slot reusable after cancel (appointment %)', v_id;

    -- Test 6: cancelling twice -> must fail
    BEGIN
        CALL sp_cancel_appointment(1);
        RAISE NOTICE 'TEST 6 FAIL';
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'TEST 6 PASS: %', SQLERRM; END;

    -- Test 7: prescription for the wrong patient -> blocked by trigger
    BEGIN
        INSERT INTO prescription (consultation_id, patient_id, medicine_id, dosage, frequency, duration_days, quantity)
        VALUES (1, 9, 1, '500mg', 'daily', 1, 1);
        RAISE NOTICE 'TEST 7 FAIL';
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'TEST 7 PASS: %', SQLERRM; END;

    -- clean up the test appointments
    DELETE FROM appointment WHERE reason IN ('Test booking','Rebook after cancel');
END $$;

-- audit log produced by trigger
SELECT * FROM appointment_audit ORDER BY audit_id;
