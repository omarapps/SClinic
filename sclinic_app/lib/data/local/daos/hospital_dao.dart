import 'package:drift/drift.dart';

import '../database.dart';
import '../tables/clinical_tables.dart';
import '../tables/hospital_tables.dart';

part 'hospital_dao.g.dart';

@DriftAccessor(
  tables: [
    PatientVitals,
    SpecialtyEncounters,
    ClinicalOrders,
    HospitalWards,
    HospitalAdmissions,
    EmergencyVisits,
    Patients,
    Prescriptions,
  ],
)
class HospitalDao extends DatabaseAccessor<AppDatabase> with _$HospitalDaoMixin {
  HospitalDao(super.db);

  // --- Vitals ---
  Future<List<PatientVital>> listPatientVitals(int patientId) {
    return (select(patientVitals)
          ..where((v) => v.patientId.equals(patientId) & v.deletedAt.isNull())
          ..orderBy([(v) => OrderingTerm.desc(v.recordedAt)]))
        .get();
  }

  Future<int> insertPatientVital(PatientVitalsCompanion entry) =>
      into(patientVitals).insert(entry);

  // --- Specialty Encounters ---
  Future<List<SpecialtyEncounter>> listSpecialtyEncounters(
    String specialtyKey, {
    int? patientId,
  }) {
    final q = select(specialtyEncounters)
      ..where(
        (e) => e.specialtyKey.equals(specialtyKey) & e.deletedAt.isNull(),
      );
    if (patientId != null && patientId > 0) {
      q.where((e) => e.patientId.equals(patientId));
    }
    q.orderBy([(e) => OrderingTerm.desc(e.createdAt)]);
    return q.get();
  }

  Future<int> insertSpecialtyEncounter(SpecialtyEncountersCompanion entry) =>
      into(specialtyEncounters).insert(entry);

  // --- Clinical Orders (Lab / Radiology / OR) ---
  Future<List<ClinicalOrder>> listOrdersByType(
    String orderType, {
    String? status,
  }) {
    final q = select(clinicalOrders)
      ..where((o) => o.orderType.equals(orderType) & o.deletedAt.isNull());
    if (status != null && status.isNotEmpty && status != 'all') {
      q.where((o) => o.status.equals(status));
    }
    q.orderBy([(o) => OrderingTerm.desc(o.createdAt)]);
    return q.get();
  }

  Future<int> insertClinicalOrder(ClinicalOrdersCompanion entry) =>
      into(clinicalOrders).insert(entry);

  Future<void> updateClinicalOrder(int id, ClinicalOrdersCompanion entry) async {
    await (update(clinicalOrders)..where((o) => o.id.equals(id))).write(entry);
  }

  // --- Pharmacy Worklist (Prescriptions) ---
  Future<List<Prescription>> listPrescriptionsWorklist() {
    return (select(prescriptions)
          ..where((p) => p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.desc(p.issuedAt)]))
        .get();
  }

  // --- Inpatient Wards & Admissions ---
  Future<List<HospitalWard>> listWards() {
    return (select(hospitalWards)
          ..where((w) => w.deletedAt.isNull())
          ..orderBy([(w) => OrderingTerm.asc(w.code)]))
        .get();
  }

  Future<int> insertWard(HospitalWardsCompanion entry) =>
      into(hospitalWards).insert(entry);

  Future<List<HospitalAdmission>> listAdmissions({String? status}) {
    final q = select(hospitalAdmissions)..where((a) => a.deletedAt.isNull());
    if (status != null && status.isNotEmpty && status != 'all') {
      q.where((a) => a.status.equals(status));
    }
    q.orderBy([(a) => OrderingTerm.desc(a.admittedAt)]);
    return q.get();
  }

  Future<int> insertAdmission(HospitalAdmissionsCompanion entry) =>
      into(hospitalAdmissions).insert(entry);

  Future<void> updateAdmission(int id, HospitalAdmissionsCompanion entry) async {
    await (update(hospitalAdmissions)..where((a) => a.id.equals(id))).write(entry);
  }

  // --- Emergency Triage Board ---
  Future<List<EmergencyVisit>> listEmergencyVisits({String? disposition}) {
    final q = select(emergencyVisits)..where((e) => e.deletedAt.isNull());
    if (disposition != null && disposition.isNotEmpty && disposition != 'all') {
      q.where((e) => e.disposition.equals(disposition));
    }
    q.orderBy([
      (e) => OrderingTerm.asc(e.triageLevel),
      (e) => OrderingTerm.desc(e.triagedAt),
    ]);
    return q.get();
  }

  Future<int> insertEmergencyVisit(EmergencyVisitsCompanion entry) =>
      into(emergencyVisits).insert(entry);

  Future<void> updateEmergencyVisit(int id, EmergencyVisitsCompanion entry) async {
    await (update(emergencyVisits)..where((e) => e.id.equals(id))).write(entry);
  }

  // --- Patients helper ---
  Future<List<Patient>> listActivePatients() {
    return (select(patients)
          ..where((p) => p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.asc(p.nameAr)]))
        .get();
  }
}
