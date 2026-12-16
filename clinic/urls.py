from django.urls import path
from . import views as v

urlpatterns = [
    path("", v.dashboard, name="dashboard"),
    path("patients/", v.patients, name="patients"),
    path("patients/new/", v.patient_save, name="patient_new"),
    path("patients/<int:pid>/", v.patient_detail, name="patient_detail"),
    path("patients/<int:pid>/edit/", v.patient_save, name="patient_edit"),
    path("patients/<int:pid>/history/", v.patient_history_save, name="patient_history"),
    path("doctors/", v.doctors, name="doctors"),
    path("appointments/", v.appointments, name="appointments"),
    path("appointments/book/", v.appointment_book, name="appointment_book"),
    path("appointments/<int:aid>/cancel/", v.appointment_cancel, name="appointment_cancel"),
    path("appointments/<int:aid>/reschedule/", v.appointment_reschedule, name="appointment_reschedule"),
    path("consultations/", v.consultations, name="consultations"),
    path("consultations/new/<int:aid>/", v.consultation_new, name="consultation_new"),
    path("consultations/<int:cid>/", v.consultation_detail, name="consultation_detail"),
    path("consultations/<int:cid>/prescribe/", v.prescribe, name="prescribe"),
    path("consultations/<int:cid>/bill/", v.bill_generate, name="bill_generate"),
    path("bills/", v.bills, name="bills"),
    path("bills/<int:bid>/pay/", v.bill_pay, name="bill_pay"),
    path("reports/", v.reports, name="reports"),
]
