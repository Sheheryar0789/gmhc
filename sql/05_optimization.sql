-- =====================================================================
-- Task 5a - Indexing and EXPLAIN ANALYZE
-- Uses a separate benchmark table so the real tables are not polluted.
-- Take screenshots of the BEFORE and AFTER plans for your report.
-- =====================================================================
DROP TABLE IF EXISTS appointment_bench;
CREATE TABLE appointment_bench AS
SELECT g AS bench_id,
       (random()*50000)::int + 1                         AS patient_id,
       (random()*4)::int + 1                             AS doctor_id,
       DATE '2025-01-01' + (random()*700)::int           AS appointment_date,
       (ARRAY['Scheduled','Completed','Cancelled'])[1 + (random()*2)::int] AS status
FROM generate_series(1, 1000000) g;
ANALYZE appointment_bench;

-- BEFORE: sequential scan
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointment_bench WHERE patient_id = 12345 AND appointment_date >= '2026-01-01';

-- Create the index
CREATE INDEX idx_bench_patient_date ON appointment_bench (patient_id, appointment_date);
ANALYZE appointment_bench;

-- AFTER: index scan / bitmap scan
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM appointment_bench WHERE patient_id = 12345 AND appointment_date >= '2026-01-01';

-- Partial index on the real table: speeds up the "upcoming appointments" screen
CREATE INDEX IF NOT EXISTS idx_appt_upcoming ON appointment (appointment_date, appointment_time) WHERE status = 'Scheduled';
EXPLAIN ANALYZE SELECT * FROM appointment WHERE status='Scheduled' AND appointment_date >= CURRENT_DATE ORDER BY appointment_date, appointment_time;

-- Query optimisation example: join + aggregate on real tables
EXPLAIN ANALYZE
SELECT d.full_name, COUNT(*) FROM appointment a JOIN doctor d ON d.doctor_id = a.doctor_id
WHERE a.appointment_date BETWEEN '2026-11-01' AND '2026-11-30' GROUP BY d.full_name;

DROP TABLE appointment_bench;   -- optional clean-up after screenshots
