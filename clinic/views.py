"""
GMHC views. Data access uses raw SQL through Django's PostgreSQL connection so the
database-side programming (functions, procedures, triggers) is clearly exercised.
Clinical free-form data lives in MongoDB and is linked by consultation_id / patient_id.
"""
from django.contrib import messages
from django.contrib.auth.decorators import login_required
from django.db import DatabaseError, connection, transaction
from django.shortcuts import redirect, render
from django.views.decorators.http import require_POST

from .mongo import get_db

# ----------------------------------------------------------------- helpers
def rows(sql, params=None):
    with connection.cursor() as cur:
        cur.execute(sql, params or [])
        cols = [c[0] for c in cur.description]
        return [dict(zip(cols, r)) for r in cur.fetchall()]

def one(sql, params=None):
    r = rows(sql, params)
    return r[0] if r else None

def run(sql, params=None):
    with connection.cursor() as cur:
        cur.execute(sql, params or [])
        return cur.fetchone() if cur.description else None

def fail(request, exc):
    """Show only the first line of a database error (our RAISE EXCEPTION text)."""
    messages.error(request, str(exc).split("\n")[0])

def num(value):
    try:
        return float(value) if value not in (None, "") else None
    except ValueError:
        return None

def csv_list(value):
    return [x.strip() for x in (value or "").split(",") if x.strip()]

# --------------------------------------------------------------- dashboard
@login_required
def dashboard(request):
    stats = one("""
        SELECT (SELECT COUNT(*) FROM patient)  AS patients,
               (SELECT COUNT(*) FROM doctor WHERE is_active) AS doctors,
               (SELECT COUNT(*) FROM appointment WHERE status='Scheduled' AND appointment_date >= CURRENT_DATE) AS upcoming,
               (SELECT COALESCE(SUM(total_amount),0) FROM bill WHERE payment_status='Pending') AS pending_amount""")
    upcoming = rows("""
        SELECT a.appointment_id, p.full_name AS patient, d.full_name AS doctor, a.appointment_date, a.appointment_time
        FROM appointment a JOIN patient p ON p.patient_id=a.patient_id JOIN doctor d ON d.doctor_id=a.doctor_id
        WHERE a.status='Scheduled' AND a.appointment_date >= CURRENT_DATE
        ORDER BY a.appointment_date, a.appointment_time LIMIT 8""")
    try:
        mongo_notes = get_db().consultation_notes.count_documents({})
    except Exception:
        mongo_notes = None
    return render(request, "clinic/dashboard.html", {"stats": stats, "upcoming": upcoming, "mongo_notes": mongo_notes})

# ---------------------------------------------------------------- patients
PATIENT_FIELDS = ["full_name", "gender", "date_of_birth", "category", "institute_id",
                  "phone", "email", "blood_group", "address"]

@login_required
def patients(request):
    q = request.GET.get("q", "").strip()
    data = rows("""SELECT * FROM patient
                   WHERE full_name ILIKE %s OR patient_code ILIKE %s OR institute_id ILIKE %s
                   ORDER BY patient_id""", [f"%{q}%"] * 3)
    return render(request, "clinic/patients.html", {"patients": data, "q": q})

@login_required
def patient_save(request, pid=None):
    patient = one("SELECT * FROM patient WHERE patient_id=%s", [pid]) if pid else {}
    if request.method == "POST":
        vals = [request.POST.get(f, "").strip() or None for f in PATIENT_FIELDS]
        try:
            if pid:
                sets = ", ".join(f"{f}=%s" for f in PATIENT_FIELDS)
                run(f"UPDATE patient SET {sets} WHERE patient_id=%s", vals + [pid])
            else:
                cols = ", ".join(PATIENT_FIELDS)
                marks = ", ".join(["%s"] * len(PATIENT_FIELDS))
                pid = run(f"INSERT INTO patient ({cols}) VALUES ({marks}) RETURNING patient_id", vals)[0]
            messages.success(request, "Patient saved.")
            return redirect("patient_detail", pid=pid)
        except DatabaseError as e:
            fail(request, e)
            patient = dict(zip(PATIENT_FIELDS, vals))
    return render(request, "clinic/patient_form.html", {"p": patient, "editing": bool(pid)})

@login_required
def patient_detail(request, pid):
    patient = one("SELECT * FROM patient WHERE patient_id=%s", [pid])
    if not patient:
        messages.error(request, "Patient not found.")
        return redirect("patients")
    appts = rows("""SELECT a.*, d.full_name AS doctor, c.consultation_id
                    FROM appointment a JOIN doctor d ON d.doctor_id=a.doctor_id
                    LEFT JOIN consultation c ON c.appointment_id=a.appointment_id
                    WHERE a.patient_id=%s ORDER BY a.appointment_date DESC, a.appointment_time DESC""", [pid])
    try:
        history = get_db().patient_history.find_one({"patient_id": pid})   # MongoDB
    except Exception as e:
        history = None
        messages.warning(request, f"MongoDB unavailable: {e.__class__.__name__}")
    return render(request, "clinic/patient_detail.html", {"p": patient, "appts": appts, "history": history})

@login_required
@require_POST
def patient_history_save(request, pid):
    """Upsert additional patient history in MongoDB (document keyed by PostgreSQL patient_id)."""
    from datetime import datetime, timezone
    try:
        get_db().patient_history.update_one(
            {"patient_id": pid},
            {"$set": {"allergies": csv_list(request.POST.get("allergies")),
                      "chronic_conditions": csv_list(request.POST.get("chronic_conditions")),
                      "family_history": csv_list(request.POST.get("family_history")),
                      "updated_at": datetime.now(timezone.utc)},
             "$setOnInsert": {"past_surgeries": []}},
            upsert=True)
        messages.success(request, "Medical history saved to MongoDB.")
    except Exception as e:
        messages.error(request, f"Could not save history: {e}")
    return redirect("patient_detail", pid=pid)

# ----------------------------------------------------------------- doctors
@login_required
def doctors(request):
    data = rows("""
        SELECT d.*, s.name AS specialization,
          (SELECT string_agg((ARRAY['Mon','Tue','Wed','Thu','Fri','Sat','Sun'])[ds.day_of_week] || ' ' ||
                  to_char(ds.start_time,'HH24:MI') || '-' || to_char(ds.end_time,'HH24:MI'), ', ' ORDER BY ds.day_of_week)
             FROM doctor_schedule ds WHERE ds.doctor_id = d.doctor_id) AS availability
        FROM doctor d JOIN specialization s ON s.specialization_id = d.specialization_id
        ORDER BY d.doctor_id""")
    return render(request, "clinic/doctors.html", {"doctors": data})

# ------------------------------------------------------------ appointments
@login_required
def appointments(request):
    status = request.GET.get("status", "")
    data = rows("""
        SELECT a.*, p.full_name AS patient, p.patient_code, d.full_name AS doctor, c.consultation_id
        FROM appointment a
        JOIN patient p ON p.patient_id=a.patient_id
        JOIN doctor d  ON d.doctor_id=a.doctor_id
        LEFT JOIN consultation c ON c.appointment_id=a.appointment_id
        WHERE (%s = '' OR a.status = %s)
        ORDER BY a.appointment_date DESC, a.appointment_time DESC""", [status, status])
    return render(request, "clinic/appointments.html", {"appts": data, "status": status})

@login_required
def appointment_book(request):
    if request.method == "POST":
        f = request.POST
        try:
            aid = run("SELECT fn_book_appointment(%s,%s,%s,%s,%s)",
                      [f["patient_id"], f["doctor_id"], f["date"], f["time"], f.get("reason") or None])[0]
            messages.success(request, f"Appointment #{aid} booked.")
            return redirect("appointments")
        except DatabaseError as e:
            fail(request, e)
    ctx = {"patients": rows("SELECT patient_id, patient_code, full_name FROM patient ORDER BY full_name"),
           "doctors": rows("""SELECT d.doctor_id, d.full_name, s.name AS spec FROM doctor d
                              JOIN specialization s USING (specialization_id) WHERE is_active ORDER BY d.full_name"""),
           "form": request.POST}
    return render(request, "clinic/appointment_book.html", ctx)

@login_required
@require_POST
def appointment_cancel(request, aid):
    try:
        run("CALL sp_cancel_appointment(%s)", [aid])
        messages.success(request, f"Appointment #{aid} cancelled.")
    except DatabaseError as e:
        fail(request, e)
    return redirect("appointments")

@login_required
@require_POST
def appointment_reschedule(request, aid):
    try:
        with connection.cursor() as cur:
            cur.execute("""UPDATE appointment SET appointment_date=%s, appointment_time=%s
                           WHERE appointment_id=%s AND status='Scheduled'""",
                        [request.POST["date"], request.POST["time"], aid])
            if cur.rowcount == 0:
                raise DatabaseError("Only scheduled appointments can be rescheduled.")
        messages.success(request, f"Appointment #{aid} rescheduled.")
    except DatabaseError as e:
        fail(request, e)
    return redirect("appointments")

# ----------------------------------------------------------- consultations
@login_required
def consultations(request):
    data = rows("""
        SELECT c.consultation_id, c.diagnosis, c.consulted_at, c.mongo_note_id, p.full_name AS patient,
               d.full_name AS doctor, b.total_amount, b.payment_status
        FROM consultation c
        JOIN appointment a ON a.appointment_id=c.appointment_id
        JOIN patient p ON p.patient_id=a.patient_id
        JOIN doctor d  ON d.doctor_id=a.doctor_id
        LEFT JOIN bill b ON b.consultation_id=c.consultation_id
        ORDER BY c.consulted_at DESC""")
    return render(request, "clinic/consultations.html", {"items": data})

@login_required
def consultation_new(request, aid):
    appt = one("""SELECT a.*, p.full_name AS patient, d.full_name AS doctor FROM appointment a
                  JOIN patient p ON p.patient_id=a.patient_id JOIN doctor d ON d.doctor_id=a.doctor_id
                  WHERE a.appointment_id=%s""", [aid])
    if not appt or appt["status"] != "Scheduled":
        messages.error(request, "Only scheduled appointments can start a consultation.")
        return redirect("appointments")
    if request.method == "POST":
        from datetime import datetime, timezone
        f = request.POST
        vitals = {k: num(f.get(k)) for k in ("bp_systolic", "bp_diastolic", "temperature_c", "pulse_bpm", "weight_kg")}
        vitals = {k: v for k, v in vitals.items() if v is not None}
        note = {"patient_id": appt["patient_id"], "doctor_id": appt["doctor_id"],
                "symptoms": csv_list(f.get("symptoms")) or ["not recorded"],
                "observations": f.get("observations", ""),
                "follow_up_required": bool(f.get("follow_up_required")),
                "follow_up_date": f.get("follow_up_date") or None,
                "created_at": datetime.now(timezone.utc)}
        if vitals:
            note["vitals"] = vitals
        try:
            # One atomic unit across both databases: if MongoDB fails, PostgreSQL rolls back too.
            with transaction.atomic():
                cid = run("""INSERT INTO consultation (appointment_id, diagnosis, treatment_recommendation)
                             VALUES (%s,%s,%s) RETURNING consultation_id""",
                          [aid, f["diagnosis"], f.get("treatment") or None])[0]
                note["consultation_id"] = cid
                res = get_db().consultation_notes.insert_one(note)
                run("UPDATE consultation SET mongo_note_id=%s WHERE consultation_id=%s", [str(res.inserted_id), cid])
            messages.success(request, "Consultation saved (PostgreSQL + MongoDB).")
            return redirect("consultation_detail", cid=cid)
        except Exception as e:
            messages.error(request, f"Consultation not saved: {str(e).splitlines()[0]}")
    return render(request, "clinic/consultation_form.html", {"a": appt})

@login_required
def consultation_detail(request, cid):
    c = one("""SELECT c.*, a.patient_id, a.doctor_id, a.appointment_date, p.full_name AS patient, p.patient_code,
                      d.full_name AS doctor
               FROM consultation c JOIN appointment a ON a.appointment_id=c.appointment_id
               JOIN patient p ON p.patient_id=a.patient_id JOIN doctor d ON d.doctor_id=a.doctor_id
               WHERE c.consultation_id=%s""", [cid])
    if not c:
        messages.error(request, "Consultation not found.")
        return redirect("consultations")
    try:
        note = get_db().consultation_notes.find_one({"consultation_id": cid})   # MongoDB side of the link
    except Exception as e:
        note = None
        messages.warning(request, f"MongoDB unavailable: {e.__class__.__name__}")
    ctx = {"c": c, "note": note,
           "prescriptions": rows("""SELECT pr.*, m.name AS medicine, m.unit_price FROM prescription pr
                                    JOIN medicine m ON m.medicine_id=pr.medicine_id
                                    WHERE pr.consultation_id=%s ORDER BY pr.prescription_id""", [cid]),
           "medicines": rows("SELECT medicine_id, name FROM medicine ORDER BY name"),
           "bill": one("SELECT * FROM bill WHERE consultation_id=%s", [cid])}
    return render(request, "clinic/consultation_detail.html", ctx)

@login_required
@require_POST
def prescribe(request, cid):
    f = request.POST
    try:
        run("""INSERT INTO prescription (consultation_id, medicine_id, dosage, frequency, duration_days, quantity, instructions)
               VALUES (%s,%s,%s,%s,%s,%s,%s)""",
            [cid, f["medicine_id"], f["dosage"], f["frequency"], f["duration_days"], f["quantity"], f.get("instructions") or None])
        messages.success(request, "Medicine added. Regenerate the bill to include it.")
    except DatabaseError as e:
        fail(request, e)
    return redirect("consultation_detail", cid=cid)

@login_required
@require_POST
def bill_generate(request, cid):
    try:
        run("CALL sp_generate_bill(%s)", [cid])
        messages.success(request, "Bill generated / refreshed.")
    except DatabaseError as e:
        fail(request, e)
    return redirect("consultation_detail", cid=cid)

# ------------------------------------------------------------------- bills
@login_required
def bills(request):
    data = rows("""
        SELECT b.*, p.full_name AS patient, d.full_name AS doctor
        FROM bill b JOIN consultation c ON c.consultation_id=b.consultation_id
        JOIN appointment a ON a.appointment_id=c.appointment_id
        JOIN patient p ON p.patient_id=a.patient_id JOIN doctor d ON d.doctor_id=a.doctor_id
        ORDER BY b.bill_id DESC""")
    return render(request, "clinic/bills.html", {"bills": data})

@login_required
@require_POST
def bill_pay(request, bid):
    try:
        with connection.cursor() as cur:
            cur.execute("""UPDATE bill SET payment_status='Paid', payment_method=%s, paid_on=now()
                           WHERE bill_id=%s AND payment_status='Pending'""", [request.POST["method"], bid])
            if cur.rowcount == 0:
                raise DatabaseError("Bill is already settled.")
        messages.success(request, f"Bill #{bid} marked as paid.")
    except DatabaseError as e:
        fail(request, e)
    return redirect("bills")

# ----------------------------------------------------------------- reports
@login_required
def reports(request):
    ctx = {
        "monthly": rows("""
            WITH monthly AS (
              SELECT date_trunc('month', appointment_date)::date AS month, COUNT(*) AS total,
                     COUNT(*) FILTER (WHERE status='Completed') AS completed,
                     COUNT(*) FILTER (WHERE status='Cancelled') AS cancelled
              FROM appointment GROUP BY 1)
            SELECT month, total, completed, cancelled, ROUND(100.0*cancelled/total,1) AS cancel_pct
            FROM monthly ORDER BY month"""),
        "doctor_rev": rows("""
            SELECT d.full_name, s.name AS specialization, COUNT(c.consultation_id) AS consultations,
                   COALESCE(SUM(b.total_amount),0) AS billed,
                   COALESCE(SUM(b.total_amount) FILTER (WHERE b.payment_status='Paid'),0) AS collected
            FROM doctor d JOIN specialization s ON s.specialization_id=d.specialization_id
            LEFT JOIN appointment a ON a.doctor_id=d.doctor_id
            LEFT JOIN consultation c ON c.appointment_id=a.appointment_id
            LEFT JOIN bill b ON b.consultation_id=c.consultation_id
            GROUP BY d.doctor_id, d.full_name, s.name ORDER BY billed DESC"""),
        "billing": rows("SELECT payment_status, COUNT(*) AS bills, SUM(total_amount) AS amount FROM bill GROUP BY payment_status ORDER BY 1"),
        "top_meds": rows("""SELECT m.name, SUM(p.quantity) AS units FROM prescription p
                            JOIN medicine m ON m.medicine_id=p.medicine_id GROUP BY m.name ORDER BY units DESC LIMIT 5"""),
        "symptoms": [], "vitals": [],
    }
    try:   # MongoDB aggregation pipelines
        db = get_db()
        ctx["symptoms"] = [{"name": r["_id"], "cases": r["cases"]} for r in db.consultation_notes.aggregate([
            {"$unwind": "$symptoms"}, {"$group": {"_id": "$symptoms", "cases": {"$sum": 1}}},
            {"$sort": {"cases": -1, "_id": 1}}, {"$limit": 6}])]
        ctx["vitals"] = [{**{k: v for k, v in r.items() if k != "_id"}, "doctor_id": r["_id"]} for r in db.consultation_notes.aggregate([
            {"$group": {"_id": "$doctor_id", "notes": {"$sum": 1},
                        "avg_pulse": {"$avg": "$vitals.pulse_bpm"},
                        "follow_ups": {"$sum": {"$cond": ["$follow_up_required", 1, 0]}}}},
            {"$sort": {"_id": 1}}])]
    except Exception as e:
        messages.warning(request, f"MongoDB reports unavailable: {e.__class__.__name__}")
    return render(request, "clinic/reports.html", ctx)
