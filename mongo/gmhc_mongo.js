// =====================================================================
// Task 3 - MongoDB: collections, schema validation, CRUD, aggregation
// Run:  mongosh < gmhc_mongo.js      (or:  mongosh --file gmhc_mongo.js)
// Link to PostgreSQL: consultation_id / patient_id / doctor_id in every
// document equal the primary keys of the PostgreSQL rows.
// =====================================================================
use("gmhc_clinical");

db.consultation_notes.drop();
db.patient_history.drop();

// ---------- 1. Collections with $jsonSchema validation ----------
db.createCollection("consultation_notes", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["consultation_id", "patient_id", "doctor_id", "symptoms", "created_at"],
    properties: {
      consultation_id: { bsonType: "number", minimum: 1, description: "FK -> PostgreSQL consultation.consultation_id" },
      patient_id:      { bsonType: "number", minimum: 1, description: "FK -> PostgreSQL patient.patient_id" },
      doctor_id:       { bsonType: "number", minimum: 1, description: "FK -> PostgreSQL doctor.doctor_id" },
      symptoms:        { bsonType: "array", minItems: 1, items: { bsonType: "string" } },
      vitals: { bsonType: "object", properties: {
          bp_systolic:   { bsonType: "number", minimum: 50,  maximum: 260 },
          bp_diastolic:  { bsonType: "number", minimum: 30,  maximum: 160 },
          temperature_c: { bsonType: "number", minimum: 30,  maximum: 45  },
          pulse_bpm:     { bsonType: "number", minimum: 30,  maximum: 220 },
          weight_kg:     { bsonType: "number", minimum: 2,   maximum: 300 } } },
      observations:        { bsonType: "string" },
      follow_up_required:  { bsonType: "bool" },
      follow_up_date:      { bsonType: ["string", "null"] },
      created_at:          { bsonType: "date" }
    } } },
  validationLevel: "strict",
  validationAction: "error"
});

db.createCollection("patient_history", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["patient_id", "allergies", "chronic_conditions", "updated_at"],
    properties: {
      patient_id:         { bsonType: "number", minimum: 1 },
      allergies:          { bsonType: "array", items: { bsonType: "string" } },
      chronic_conditions: { bsonType: "array", items: { bsonType: "string" } },
      past_surgeries:     { bsonType: "array", items: { bsonType: "object",
                              required: ["name", "year"],
                              properties: { name: { bsonType: "string" }, year: { bsonType: "number" } } } },
      family_history:     { bsonType: "array", items: { bsonType: "string" } },
      updated_at:         { bsonType: "date" }
    } } }
});

// ---------- 2. Indexes (one note per consultation, one history per patient) ----------
db.consultation_notes.createIndex({ consultation_id: 1 }, { unique: true });
db.consultation_notes.createIndex({ patient_id: 1, created_at: -1 });
db.patient_history.createIndex({ patient_id: 1 }, { unique: true });

// ---------- 3. CREATE: sample BSON documents ----------
db.consultation_notes.insertMany([
  { consultation_id: 1, patient_id: 1, doctor_id: 1, symptoms: ["fever", "sore throat", "headache"],
    vitals: { bp_systolic: 118, bp_diastolic: 76, temperature_c: 38.6, pulse_bpm: 92, weight_kg: 68 },
    observations: "Inflamed tonsils, no pus. Lymph nodes tender.", follow_up_required: true, follow_up_date: "2026-11-23",
    created_at: new Date("2026-11-02T04:15:00Z") },
  { consultation_id: 2, patient_id: 2, doctor_id: 1, symptoms: ["sneezing", "itchy eyes"],
    vitals: { bp_systolic: 110, bp_diastolic: 70, temperature_c: 36.8, pulse_bpm: 80, weight_kg: 54 },
    observations: "Clear nasal discharge. Triggered by dust exposure.", follow_up_required: false, follow_up_date: null,
    created_at: new Date("2026-11-02T04:40:00Z") },
  { consultation_id: 3, patient_id: 3, doctor_id: 3, symptoms: ["toothache", "sensitivity to cold"],
    vitals: { temperature_c: 36.9, pulse_bpm: 78 },
    observations: "Cavity on lower right first molar.", follow_up_required: true, follow_up_date: "2026-11-18",
    created_at: new Date("2026-11-04T05:10:00Z") },
  { consultation_id: 4, patient_id: 4, doctor_id: 4, symptoms: ["rash", "itching"],
    vitals: { bp_systolic: 125, bp_diastolic: 82, pulse_bpm: 74 },
    observations: "Erythema on forearms after new detergent.", follow_up_required: false, follow_up_date: null,
    created_at: new Date("2026-11-03T05:40:00Z") },
  { consultation_id: 5, patient_id: 5, doctor_id: 5, symptoms: ["insomnia", "anxiety", "fatigue"],
    vitals: { bp_systolic: 122, bp_diastolic: 80, pulse_bpm: 88, weight_kg: 62 },
    observations: "Reports 4 hours sleep per night during exams.", follow_up_required: true, follow_up_date: "2026-11-23",
    created_at: new Date("2026-11-09T06:10:00Z") },
  { consultation_id: 6, patient_id: 6, doctor_id: 2, symptoms: ["stomach pain", "nausea"],
    vitals: { bp_systolic: 120, bp_diastolic: 78, temperature_c: 37.1, pulse_bpm: 84, weight_kg: 71 },
    observations: "Epigastric tenderness. No fever.", follow_up_required: false, follow_up_date: null,
    created_at: new Date("2026-11-10T09:40:00Z") },
  { consultation_id: 7, patient_id: 1, doctor_id: 1, symptoms: ["mild fatigue"],
    vitals: { bp_systolic: 116, bp_diastolic: 74, temperature_c: 36.7, pulse_bpm: 76, weight_kg: 68 },
    observations: "Throat clear. Recovery on track.", follow_up_required: false, follow_up_date: null,
    created_at: new Date("2026-11-23T04:10:00Z") }
]);

db.patient_history.insertMany([
  { patient_id: 1, allergies: ["penicillin"], chronic_conditions: [], family_history: ["diabetes"],
    past_surgeries: [{ name: "Appendectomy", year: 2018 }], updated_at: new Date() },
  { patient_id: 2, allergies: ["dust", "pollen"], chronic_conditions: ["asthma"], family_history: [],
    past_surgeries: [], updated_at: new Date() },
  { patient_id: 5, allergies: [], chronic_conditions: ["migraine"], family_history: ["hypertension"],
    past_surgeries: [], updated_at: new Date() }
]);

// ---------- 4. READ ----------
print("--- All notes for patient 1 (newest first)");
printjson(db.consultation_notes.find({ patient_id: 1 }).sort({ created_at: -1 }).toArray());
print("--- Fever cases above 38C");
printjson(db.consultation_notes.find({ "vitals.temperature_c": { $gt: 38 } }, { consultation_id: 1, symptoms: 1, "vitals.temperature_c": 1 }).toArray());
print("--- Note linked to PostgreSQL consultation 3");
printjson(db.consultation_notes.findOne({ consultation_id: 3 }));

// ---------- 5. UPDATE ----------
db.consultation_notes.updateOne({ consultation_id: 2 },
  { $set: { follow_up_required: true, follow_up_date: "2026-11-16" }, $push: { symptoms: "watery eyes" } });
db.patient_history.updateOne({ patient_id: 1 }, { $addToSet: { allergies: "dust" }, $set: { updated_at: new Date() } });

// ---------- 6. DELETE ----------
db.consultation_notes.deleteOne({ consultation_id: 4 });

// ---------- 7. SCHEMA VALIDATION test (must be rejected) ----------
try {
  db.consultation_notes.insertOne({ consultation_id: 99, patient_id: 1, doctor_id: 1, symptoms: ["cough"],
    vitals: { temperature_c: 99 }, created_at: new Date() });          // 99C is outside 30-45
  print("FAIL: invalid document accepted");
} catch (e) { print("Validation rejected invalid document as expected: " + e.codeName); }

try {
  db.consultation_notes.insertOne({ consultation_id: 98, patient_id: 1 });  // missing required fields
  print("FAIL");
} catch (e) { print("Validation rejected incomplete document as expected: " + e.codeName); }

// ---------- 8. AGGREGATION PIPELINES ----------
print("--- A1: most common symptoms");
printjson(db.consultation_notes.aggregate([
  { $unwind: "$symptoms" },
  { $group: { _id: "$symptoms", cases: { $sum: 1 } } },
  { $sort: { cases: -1, _id: 1 } },
  { $limit: 5 }
]).toArray());

print("--- A2: average vitals per doctor");
printjson(db.consultation_notes.aggregate([
  { $group: { _id: "$doctor_id", notes: { $sum: 1 },
              avg_pulse: { $avg: "$vitals.pulse_bpm" }, avg_temp: { $avg: "$vitals.temperature_c" },
              follow_ups: { $sum: { $cond: ["$follow_up_required", 1, 0] } } } },
  { $project: { notes: 1, follow_ups: 1, avg_pulse: { $round: ["$avg_pulse", 1] }, avg_temp: { $round: ["$avg_temp", 1] } } },
  { $sort: { _id: 1 } }
]).toArray());

print("--- A3: patients with history flags joined to their notes ($lookup)");
printjson(db.patient_history.aggregate([
  { $lookup: { from: "consultation_notes", localField: "patient_id", foreignField: "patient_id", as: "notes" } },
  { $project: { _id: 0, patient_id: 1, allergies: 1, chronic_conditions: 1, visits: { $size: "$notes" } } }
]).toArray());
