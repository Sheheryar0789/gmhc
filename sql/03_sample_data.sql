-- =====================================================================
-- Sample (synthetic) data. Run on a fresh database after 01 and 02.
-- =====================================================================
INSERT INTO specialization (name) VALUES ('General Physician'),('Dentist'),('Dermatologist'),('Psychologist');

INSERT INTO patient (full_name, gender, date_of_birth, category, institute_id, phone, email, blood_group, address) VALUES
('Ali Raza',        'M','2004-03-12','Student','2023011','0300-1110001','ali.raza@example.com','B+','Hostel 3, GIKI'),
('Fatima Noor',     'F','2003-07-25','Student','2022145','0300-1110002','fatima.noor@example.com','O+','Girls Hostel, GIKI'),
('Hamza Sheikh',    'M','2005-01-09','Student','2024078','0300-1110003','hamza.sheikh@example.com','A+','Hostel 5, GIKI'),
('Dr. Imran Qureshi','M','1978-11-30','Faculty','F-1021','0300-1110004','imran.q@example.com','AB+','Faculty Colony, GIKI'),
('Maryam Siddiqui', 'F','1985-05-18','Employee','E-3307','0300-1110005','maryam.s@example.com','A-','Staff Colony, GIKI'),
('Zain Abbas',      'M','2002-09-02','Student','2021099','0300-1110006','zain.abbas@example.com','O-','Hostel 1, GIKI'),
('Sara Pervaiz',    'F','2004-12-21','Student','2023120','0300-1110007','sara.pervaiz@example.com','B-','Girls Hostel, GIKI'),
('Usama Farooq',    'M','1990-04-15','Employee','E-2210','0300-1110008','usama.f@example.com','AB-','Staff Colony, GIKI'),
('Dr. Nadia Rehman','F','1982-08-08','Faculty','F-0988','0300-1110009','nadia.r@example.com','A+','Faculty Colony, GIKI'),
('Bilal Hussain',   'M','2003-02-27','Student','2022201','0300-1110010','bilal.h@example.com','B+','Hostel 4, GIKI'),
('Hira Anwar',      'F','2004-06-14','Student','2023155','0300-1110011','hira.anwar@example.com','O+','Girls Hostel, GIKI');

INSERT INTO doctor (full_name, specialization_id, phone, email, consultation_fee) VALUES
('Dr. Ayesha Khan', 1,'0333-2000001','ayesha.khan@gmhc.example',500),
('Dr. Bilal Ahmed', 1,'0333-2000002','bilal.ahmed@gmhc.example',500),
('Dr. Sana Malik',  2,'0333-2000003','sana.malik@gmhc.example',800),
('Dr. Usman Tariq', 3,'0333-2000004','usman.tariq@gmhc.example',1000),
('Dr. Hira Zafar',  4,'0333-2000005','hira.zafar@gmhc.example',700);

-- availability (ISO days: 1=Mon .. 5=Fri)
INSERT INTO doctor_schedule (doctor_id, day_of_week, start_time, end_time)
SELECT 1, d, '09:00','13:00' FROM generate_series(1,5) d;
INSERT INTO doctor_schedule (doctor_id, day_of_week, start_time, end_time)
SELECT 2, d, '14:00','18:00' FROM generate_series(1,5) d;
INSERT INTO doctor_schedule (doctor_id, day_of_week, start_time, end_time)
SELECT 3, d, '09:00','14:00' FROM unnest(ARRAY[1,3,5]) d;
INSERT INTO doctor_schedule (doctor_id, day_of_week, start_time, end_time)
SELECT 4, d, '10:00','15:00' FROM unnest(ARRAY[2,4]) d;
INSERT INTO doctor_schedule (doctor_id, day_of_week, start_time, end_time)
SELECT 5, d, '10:00','16:00' FROM generate_series(1,4) d;

INSERT INTO medicine (name, unit_price) VALUES
('Paracetamol 500mg',2),('Amoxicillin 500mg',15),('Cetirizine 10mg',5),('Ibuprofen 400mg',6),
('Omeprazole 20mg',12),('Hydrocortisone Cream',150),('Chlorhexidine Mouthwash',220),('Vitamin D3 1000IU',25);

-- Past appointments (1-8) and upcoming ones (9-12). Ids rely on a fresh database.
INSERT INTO appointment (patient_id, doctor_id, appointment_date, appointment_time, status, reason) VALUES
(1,1,'2026-11-02','09:00','Completed','Fever and sore throat'),
(2,1,'2026-11-02','09:30','Completed','Seasonal allergy'),
(3,3,'2026-11-04','10:00','Completed','Toothache'),
(4,4,'2026-11-03','10:30','Completed','Skin rash'),
(5,5,'2026-11-09','11:00','Completed','Stress and insomnia'),
(6,2,'2026-11-10','14:30','Completed','Stomach pain'),
(7,1,'2026-11-16','10:00','Cancelled','Routine check-up'),
(1,1,'2026-11-23','09:00','Completed','Follow-up visit');
INSERT INTO appointment (patient_id, doctor_id, appointment_date, appointment_time, status, reason) VALUES
(8, 1,'2026-12-17','09:00','Scheduled','Fever'),
(9, 3,'2026-12-18','10:00','Scheduled','Dental cleaning'),
(10,4,'2026-12-17','11:00','Scheduled','Acne consultation'),
(2, 5,'2026-12-21','10:30','Scheduled','Counselling session');

INSERT INTO consultation (appointment_id, diagnosis, treatment_recommendation, consulted_at) VALUES
(1,'Acute pharyngitis','Rest, warm fluids, antibiotics for 5 days','2026-11-02 09:15+05'),
(2,'Allergic rhinitis','Avoid dust, antihistamine at night','2026-11-02 09:40+05'),
(3,'Dental caries (lower molar)','Filling recommended, mouthwash twice daily','2026-11-04 10:10+05'),
(4,'Contact dermatitis','Topical steroid, avoid irritant soap','2026-11-03 10:40+05'),
(5,'Insomnia due to academic stress','Sleep hygiene plan, follow-up in 2 weeks','2026-11-09 11:10+05'),
(6,'Gastritis','Omeprazole before meals, avoid spicy food','2026-11-10 14:40+05'),
(8,'Pharyngitis - resolved','Complete vitamin course','2026-11-23 09:10+05');

-- patient_id is filled by trigger trg_prescription_patient
INSERT INTO prescription (consultation_id, medicine_id, dosage, frequency, duration_days, quantity, instructions) VALUES
(1,1,'500mg','3 times daily',5,15,'After meals'),
(1,2,'500mg','3 times daily',5,15,'Complete full course'),
(2,3,'10mg','Once daily',7,7,'At bedtime'),
(3,7,'10ml','Twice daily',14,1,'Rinse 30 seconds, do not swallow'),
(3,4,'400mg','When needed',5,6,'Max 3 per day'),
(4,6,'Thin layer','Twice daily',10,1,'Apply on affected area'),
(6,5,'20mg','Once daily',14,14,'30 minutes before breakfast'),
(7,8,'1000IU','Once daily',30,30,'With breakfast');

-- Bills through the stored procedure, then record some payments
DO $$ DECLARE r RECORD; BEGIN
  FOR r IN SELECT consultation_id FROM consultation ORDER BY 1 LOOP
     CALL sp_generate_bill(r.consultation_id);
  END LOOP; END $$;

UPDATE bill SET payment_status='Paid', payment_method='Cash',    paid_on=billed_on WHERE bill_id IN (1,2);
UPDATE bill SET payment_status='Paid', payment_method='Card',    paid_on=billed_on WHERE bill_id = 3;
UPDATE bill SET payment_status='Paid', payment_method='Payroll', paid_on=billed_on WHERE bill_id = 5;
