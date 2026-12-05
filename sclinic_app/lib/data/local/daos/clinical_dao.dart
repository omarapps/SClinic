import 'package:drift/drift.dart';

import '../database.dart';
import '../tables/clinical_tables.dart';

part 'clinical_dao.g.dart';

@DriftAccessor(
  tables: [
    Patients,
    PatientContacts,
    MedicalHistories,
    ToothRecords,
    TreatmentPlans,
    TreatmentLines,
    ProgressNotes,
    Prescriptions,
    PrescriptionItems,
    Consents,
    ClinicalAttachments,
  ],
)
class ClinicalDao extends DatabaseAccessor<AppDatabase>
    with _$ClinicalDaoMixin {
  ClinicalDao(super.db);

  // --- Patients ---
  Future<List<Patient>> listPatients({String? search}) {
    final q = select(patients)..where((p) => p.deletedAt.isNull());
    if (search != null && search.trim().isNotEmpty) {
      final term = '%${search.trim()}%';
      q.where(
        (p) =>
            p.nameAr.like(term) |
            p.nameEn.like(term) |
            p.phone.like(term) |
            p.patientCode.like(term) |
            p.nationalId.like(term),
      );
    }
    q.orderBy([(p) => OrderingTerm.desc(p.id)]);
    return q.get();
  }

  Future<Patient?> getPatientById(int id) =>
      (select(patients)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<Patient?> getPatientByUuid(String uuid) =>
      (select(patients)..where((p) => p.uuid.equals(uuid))).getSingleOrNull();

  Future<List<Patient>> findDuplicateCandidates({
    required String phone,
    String? nationalId,
  }) {
    final normalizedPhone = phone.trim();
    final nid = (nationalId ?? '').trim();
    return (select(patients)
          ..where(
            (p) =>
                p.deletedAt.isNull() &
                (p.phone.equals(normalizedPhone) |
                    (nid.isNotEmpty
                        ? p.nationalId.equals(nid)
                        : const Constant(false))),
          ))
        .get();
  }

  Future<int> insertPatient(PatientsCompanion entry) =>
      into(patients).insert(entry);

  Future<void> updatePatient(int id, PatientsCompanion entry) async {
    await (update(patients)..where((p) => p.id.equals(id))).write(entry);
  }

  // --- Patient Contacts ---
  Future<List<PatientContact>> listContactsForPatient(int patientId) =>
      (select(patientContacts)
            ..where((c) => c.deletedAt.isNull() & c.patientId.equals(patientId)))
          .get();

  Future<int> insertContact(PatientContactsCompanion entry) =>
      into(patientContacts).insert(entry);

  // --- Medical History ---
  Future<MedicalHistory?> getMedicalHistory(int patientId) =>
      (select(medicalHistories)
            ..where(
              (h) => h.deletedAt.isNull() & h.patientId.equals(patientId),
            ))
          .getSingleOrNull();

  Future<void> upsertMedicalHistory(MedicalHistoriesCompanion entry) async {
    await into(medicalHistories).insertOnConflictUpdate(entry);
  }

  // --- Tooth Records (Odontogram) ---
  Future<List<ToothRecord>> listToothRecords(int patientId) =>
      (select(toothRecords)
            ..where((t) => t.deletedAt.isNull() & t.patientId.equals(patientId))
            ..orderBy([(t) => OrderingTerm.asc(t.toothNumber)]))
          .get();

  Future<ToothRecord?> getToothRecord(int patientId, int toothNumber) =>
      (select(toothRecords)
            ..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.patientId.equals(patientId) &
                  t.toothNumber.equals(toothNumber),
            ))
          .getSingleOrNull();

  Future<int> upsertToothRecord(ToothRecordsCompanion entry) async {
    final existing = await getToothRecord(
      entry.patientId.value,
      entry.toothNumber.value,
    );
    if (existing != null) {
      await (update(toothRecords)..where((t) => t.id.equals(existing.id)))
          .write(
        entry.copyWith(
          uuid: const Value.absent(),
          updatedAt: Value(DateTime.now()),
        ),
      );
      return existing.id;
    }
    return into(toothRecords).insert(entry);
  }

  // --- Treatment Plans & Lines ---
  Future<List<TreatmentPlan>> listTreatmentPlans(int patientId) =>
      (select(treatmentPlans)
            ..where((p) => p.deletedAt.isNull() & p.patientId.equals(patientId))
            ..orderBy([(p) => OrderingTerm.desc(p.id)]))
          .get();

  Future<TreatmentPlan?> getTreatmentPlanById(int id) =>
      (select(treatmentPlans)..where((p) => p.id.equals(id)))
          .getSingleOrNull();

  Future<int> insertTreatmentPlan(TreatmentPlansCompanion entry) =>
      into(treatmentPlans).insert(entry);

  Future<void> updateTreatmentPlan(int id, TreatmentPlansCompanion entry) async {
    await (update(treatmentPlans)..where((p) => p.id.equals(id))).write(entry);
  }

  Future<List<TreatmentLine>> listTreatmentLines(int planId) =>
      (select(treatmentLines)
            ..where((l) => l.deletedAt.isNull() & l.planId.equals(planId))
            ..orderBy([(l) => OrderingTerm.asc(l.lineOrder)]))
          .get();

  Future<TreatmentLine?> getTreatmentLineById(int id) =>
      (select(treatmentLines)..where((l) => l.id.equals(id)))
          .getSingleOrNull();

  Future<int> insertTreatmentLine(TreatmentLinesCompanion entry) =>
      into(treatmentLines).insert(entry);

  Future<void> updateTreatmentLine(int id, TreatmentLinesCompanion entry) async {
    await (update(treatmentLines)..where((l) => l.id.equals(id))).write(entry);
  }

  // --- Progress Notes (SOAP) ---
  Future<List<ProgressNote>> listProgressNotes(int patientId) =>
      (select(progressNotes)
            ..where((n) => n.deletedAt.isNull() & n.patientId.equals(patientId))
            ..orderBy([(n) => OrderingTerm.desc(n.noteDate)]))
          .get();

  Future<ProgressNote?> getProgressNoteById(int id) =>
      (select(progressNotes)..where((n) => n.id.equals(id))).getSingleOrNull();

  Future<int> insertProgressNote(ProgressNotesCompanion entry) =>
      into(progressNotes).insert(entry);

  Future<void> updateProgressNote(int id, ProgressNotesCompanion entry) async {
    await (update(progressNotes)..where((n) => n.id.equals(id))).write(entry);
  }

  // --- Prescriptions ---
  Future<List<Prescription>> listPrescriptions(int patientId) =>
      (select(prescriptions)
            ..where((rx) => rx.deletedAt.isNull() & rx.patientId.equals(patientId))
            ..orderBy([(rx) => OrderingTerm.desc(rx.issuedAt)]))
          .get();

  Future<List<PrescriptionItem>> listPrescriptionItems(int rxId) =>
      (select(prescriptionItems)..where((i) => i.prescriptionId.equals(rxId)))
          .get();

  Future<int> insertPrescription(PrescriptionsCompanion entry) =>
      into(prescriptions).insert(entry);

  Future<int> insertPrescriptionItem(PrescriptionItemsCompanion entry) =>
      into(prescriptionItems).insert(entry);

  // --- Consents ---
  Future<List<Consent>> listConsents(int patientId) =>
      (select(consents)
            ..where((c) => c.deletedAt.isNull() & c.patientId.equals(patientId))
            ..orderBy([(c) => OrderingTerm.desc(c.signedAt)]))
          .get();

  Future<int> insertConsent(ConsentsCompanion entry) =>
      into(consents).insert(entry);

  // --- Clinical Attachments ---
  Future<List<ClinicalAttachment>> listAttachments(int patientId) =>
      (select(clinicalAttachments)
            ..where((a) => a.deletedAt.isNull() & a.patientId.equals(patientId))
            ..orderBy([(a) => OrderingTerm.desc(a.capturedAt)]))
          .get();

  Future<int> insertAttachment(ClinicalAttachmentsCompanion entry) =>
      into(clinicalAttachments).insert(entry);
}
