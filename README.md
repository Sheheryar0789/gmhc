# GMHC Healthcare Management System (CS-342 ADBMS OEL)
PostgreSQL (structured data) + MongoDB (semi-structured clinical data) + Django (application).
All patient data is synthetic.

## 1. Setup

Run order matters: **01 -> 02 -> 03** (the sample data uses the triggers and the billing procedure).
Run 03 only on a fresh database (it assumes ids start at 1); re-run 01 to reset.

### 1a. PostgreSQL with pgAdmin (recommended)
1. Tree: right-click **Databases > Create > Database...**, name it `gmhc`, save.
2. Right-click `gmhc` > **Query Tool**.
3. Click the **Open File** (folder) icon, choose `sql/01_schema.sql`, press **F5**. Repeat for `02_programming.sql`, then `03_sample_data.sql`.

pgAdmin shows only the last result grid and stops at the first error, so for the remaining files **highlight one statement and press F5**:

| File | How to run in pgAdmin |
|---|---|
| `04_queries.sql` Q1-Q8 | Highlight each query separately, run, screenshot the grid |
| `04_queries.sql` T1, T2 | Highlight each `BEGIN ... COMMIT/ROLLBACK` block, run separately |
| `04_queries.sql` T3 (SAVEPOINT) | Run in 3 selections: (1) `BEGIN; UPDATE ... bill_id = 6; SAVEPOINT before_bad;` (2) the failing `UPDATE ... bill_id = 7` (intentional error) (3) `ROLLBACK TO SAVEPOINT before_bad; COMMIT;` |
| `04_queries.sql` `DO $$ ... $$` tests | Highlight the whole block, run; the `TEST n PASS` lines appear in the **Messages** tab, not the grid |
| `05_optimization.sql` | Create the benchmark table first (about 1M rows, a few seconds). Run each `EXPLAIN (ANALYZE, BUFFERS)` separately, or use the **Explain Analyze** toolbar button / **Shift+F7** for a graphical plan. Run the final `DROP TABLE` only after your screenshots |
| `06_security.sql` | Connected as `postgres`, run the whole file. Results show in **Messages** |

`psql` meta-commands (`\du`, `\dp`, `\d`) do not work in pgAdmin. Use these:
```sql
-- roles (replaces \du)
SELECT rolname, rolcanlogin FROM pg_roles WHERE rolname LIKE 'gmhc_%' OR rolname LIKE '%_user';

-- table privileges (replaces \dp)
SELECT grantee, table_name, privilege_type FROM information_schema.role_table_grants
WHERE grantee LIKE 'gmhc_%' ORDER BY grantee, table_name;

-- column-level grant on consultation
SELECT grantee, column_name, privilege_type FROM information_schema.column_privileges
WHERE table_name = 'consultation' AND grantee LIKE 'gmhc_%';

-- live access-restriction demo
SET ROLE rec_user;
SELECT * FROM consultation;   -- permission denied
RESET ROLE;
```
GUI screenshots also work: roles under **Login/Group Roles**, privileges under a table's **Properties > Security**, constraints under the table's **Constraints** node.

### 1b. PostgreSQL with psql (alternative)
```bash
createdb gmhc
cd sql
psql -d gmhc -f 01_schema.sql
psql -d gmhc -f 02_programming.sql
psql -d gmhc -f 03_sample_data.sql
psql -d gmhc -f 04_queries.sql       # one ERROR is intentional (SAVEPOINT demo); do not use ON_ERROR_STOP
psql -d gmhc -f 05_optimization.sql
psql -d gmhc -f 06_security.sql      # run as superuser
```

### 1c. MongoDB
```bash
mongosh --file mongo/gmhc_mongo.js
```
Or paste the script into the shell tab of MongoDB Compass. Needs MongoDB 4.2+.

### 1d. Django (with uv)
Run from the folder containing `manage.py`.
```powershell
uv venv
uv pip install -r requirements.txt

# PowerShell (macOS/Linux: export PG_PASSWORD=... PG_PORT=...)
$env:PG_PASSWORD = "your_password"   # the password you set when installing PostgreSQL
$env:PG_PORT = "5432"                # check server Properties > Connection in pgAdmin; may be 5433

uv run python manage.py migrate          # creates Django auth tables only
uv run python manage.py createsuperuser  # your staff login
uv run python manage.py runserver 8080   # then open http://127.0.0.1:8080
```
Instead of environment variables you can edit the `DATABASES` block in `hms/settings.py` (NAME, USER, PASSWORD, HOST, PORT).
Login page: `/accounts/login/`. Sign in with the superuser you created.

### 1e. Troubleshooting
| Problem | Fix |
|---|---|
| `current transaction is aborted, commands ignored until end of transaction block` | A statement failed inside an open `BEGIN`. Run `ROLLBACK;` (or click the Rollback button / open a new Query Tool tab). For T3 use `ROLLBACK TO SAVEPOINT before_bad;` as shown above |
| Duplicate-key errors when running `03_sample_data.sql` | The database is not fresh. Re-run `01_schema.sql` first |
| `VIRTUAL_ENV=venv does not match the project environment path .venv` / `No module named 'django'` | You have an old `venv` active. Run `deactivate`, delete `venv`, then `uv pip install -r requirements.txt` so packages go into `.venv`. Or keep the old one and use `uv run --active ...` |
| `You don't have permission to access that port` | Windows has reserved port 8000. Use another port: `runserver 8080`. Check reserved ranges with `netsh interface ipv4 show excludedportrange protocol=tcp` |
| Django cannot connect to PostgreSQL | Wrong password or port. Check `PG_PASSWORD` / `PG_PORT` against your pgAdmin server's Properties > Connection |
| MongoDB warnings on the pages | MongoDB is not running or `MONGO_URI` is wrong (default `mongodb://localhost:27017`). PostgreSQL pages still work |
| `psycopg` / libpq import error | Install `psycopg[binary]` (with `[binary]`), not plain `psycopg` |

## 2. What was tested
| Part | Status |
|---|---|
| SQL scripts 01-06 | Run on PostgreSQL 16: schema, data, all 7 trigger/function tests PASS, security denials work, index 57 ms -> 0.08 ms |
| Django app | All pages and POST flows (register, book, duplicate-booking rejection, consultation, prescribe, bill, pay, cancel, history) tested against PostgreSQL; MongoDB was simulated with `mongomock` |
| `mongo/gmhc_mongo.js` | **Not executed in my environment (no MongoDB available)** - run it once in `mongosh` and fix anything your version complains about. Needs MongoDB 4.2+ |

## 3. ER diagram (paste into https://mermaid.live for your screenshot)
```mermaid
erDiagram
  PATIENT ||--o{ APPOINTMENT : books
  DOCTOR  ||--o{ APPOINTMENT : attends
  SPECIALIZATION ||--o{ DOCTOR : has
  DOCTOR ||--o{ DOCTOR_SCHEDULE : works
  APPOINTMENT ||--o| CONSULTATION : results_in
  CONSULTATION ||--o{ PRESCRIPTION : contains
  MEDICINE ||--o{ PRESCRIPTION : prescribed_as
  PATIENT ||--o{ PRESCRIPTION : receives
  CONSULTATION ||--o| BILL : billed_by
  APPOINTMENT ||--o{ APPOINTMENT_AUDIT : logs
  CONSULTATION ||..o| CONSULTATION_NOTES : "MongoDB via consultation_id"
  PATIENT ||..o| PATIENT_HISTORY : "MongoDB via patient_id"
```

## 4. Requirement -> where it is
| Requirement | Location |
|---|---|
| 5+ tables, PK/FK/constraints | `01_schema.sql` (10 tables; CHECK, UNIQUE, generated columns, partial unique index) |
| Sample data | `03_sample_data.sql` |
| Joins, subqueries, aggregation, CTEs | `04_queries.sql` Q1-Q8 |
| Transactions | `04_queries.sql` T1-T3 (COMMIT, ROLLBACK, SAVEPOINT); `transaction.atomic()` across PG+Mongo in `views.consultation_new` |
| Function / procedure | `fn_book_appointment`, `sp_cancel_appointment`, `sp_generate_bill` |
| Triggers | `trg_appointment_rules` (**no double booking**), `trg_appointment_audit`, `trg_consultation_ins`, `trg_prescription_ins` |
| Conditionals + exception handling | `IF/ELSIF`, `RAISE EXCEPTION`, `EXCEPTION WHEN unique_violation` in `02_programming.sql` |
| MongoDB collections, BSON, validation | `consultation_notes`, `patient_history` with `$jsonSchema` |
| CRUD + aggregation | sections 3-6 and 8 of `gmhc_mongo.js` |
| PG <-> Mongo association | `consultation.mongo_note_id` + `consultation_id`/`patient_id` in every Mongo document |
| Django features | Patients, Appointments, Consultations(+prescriptions), Billing, Reports |
| Index + EXPLAIN ANALYZE | `05_optimization.sql` |
| Roles & privileges | `06_security.sql` (reception / doctor / analyst, column-level grants, SECURITY DEFINER, anonymised views) |

## 5. Screenshot checklist (Testing Evidence)
1. `\dt` and `\d appointment` (tables/constraints)  2. Output of Q1-Q8  3. The seven `TEST n PASS` notices
4. `appointment_audit` rows  5. EXPLAIN ANALYZE before (Seq Scan) and after (Bitmap/Index Scan)
6. Security notices + `\du`, `\dp consultation`  7. Mongo: validation rejection, CRUD output, aggregation
8. Django: dashboard, book appointment, **duplicate-booking error message**, consultation form, consultation detail showing PG + Mongo data, reports

## 6. Report outline
1 Organization background - 2 Problem statement - 3 Objectives - 4 System design (architecture diagram: Browser -> Django -> PostgreSQL + MongoDB; ER diagram; why each store) - 5 Implementation (Tasks 1-5, with code excerpts) - 6 Results and testing (screenshots) - 7 Conclusion/limitations.

## 7. Likely viva questions (know these)
* *Why two databases?* Fixed, relational, transactional data (billing, bookings) in PG; variable clinical notes (vitals differ per visit) in Mongo.
* *How do you stop double booking?* BEFORE trigger checks first; the partial unique index `uq_doctor_slot` is the race-condition safety net.
* *How are PG and Mongo kept consistent?* PG transaction wraps the Mongo insert; Mongo failure rolls PG back. (Limitation: Mongo write succeeding then PG commit failing is not covered - no distributed transaction.)
* *Why SECURITY DEFINER on `sp_generate_bill`?* Reception can bill without read access to clinical tables.
* *Why did the index help?* Seq scan reads 1M rows; composite B-tree (patient_id, appointment_date) reads ~11.
* *Django connects as `postgres` here* - state that production would use a least-privilege role (e.g. `rec_user`), which you demonstrate separately in `06_security.sql`.
