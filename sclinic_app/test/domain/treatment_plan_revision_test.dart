import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/usecases/clinical_records_usecases.dart';
import 'package:sclinic_app/domain/usecases/treatment_plan_usecases.dart';

void main() {
  late AppDatabase db;
  late int patientId, providerId, serviceId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await DatabaseSeeder(db).seedIfEmpty();
    providerId = (await db.clinicSetupDao.listActiveProviders()).first.id;
    serviceId = (await db.clinicSetupDao.listActiveServices())
        .firstWhere((s) => s.triggersRecall)
        .id;
    patientId = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-tp-1',
        patientCode: 'PAT-TP1',
        nameAr: 'كريم محمد',
        phone: '01033334444',
      ),
    );
  });

  tearDown(() async => db.close());

  test('revising an approved plan creates revision 2 and preserves revision 1',
      () async {
    final outbox = OutboxEnqueuer(db.syncDao);
    final audit = AuditLogger(db);
    final createPlan = CreateTreatmentPlanUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final approvePlan = ApproveTreatmentPlanUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final revisePlan = ReviseTreatmentPlanUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final completeLine = CompleteTreatmentLineUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );

    final rev1 = await createPlan(
      CreateTreatmentPlanInput(
        patientId: patientId,
        providerId: providerId,
        title: 'خطة أصلية',
        lines: [
          PlanLineDraft(
            serviceId: serviceId,
            toothUniversalKey: '36MO',
            unitFeeMinor: 60000,
          ),
        ],
      ),
    );
    final approved1 = await approvePlan(planId: rev1.id);
    expect(approved1.status, TreatmentPlanStatus.active.dbValue);
    expect(approved1.approvedAt, isNotNull);

    final rev2 = await revisePlan(
      existingPlanId: approved1.id,
      newLines: [
        PlanLineDraft(
          serviceId: serviceId,
          toothUniversalKey: '36MO',
          unitFeeMinor: 60000,
        ),
        PlanLineDraft(
          serviceId: serviceId,
          toothUniversalKey: '46',
          unitFeeMinor: 60000,
        ),
      ],
    );
    expect(rev2.revision, 2);
    expect(rev2.parentPlanId, rev1.id);

    final lines2 = await db.clinicalDao.listTreatmentLines(rev2.id);
    await completeLine(lineId: lines2.first.id);
    final recalls = await db.bookingDao.listAllRecalls();
    expect(recalls.length, 1);
  });

  test('signed SOAP note refuses subsequent edits (ADR-SCL-08)', () async {
    final noteUseCase = SignProgressNoteUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      outboxEnqueuer: OutboxEnqueuer(db.syncDao),
      auditLogger: AuditLogger(db),
    );

    final signed = await noteUseCase.saveAndSign(
      patientId: patientId,
      providerId: providerId,
      subjective: 'ألم عند المضغ',
      assessment: 'تسوس عميق 36',
      signNow: true,
    );
    expect(signed.isSigned, isTrue);

    expect(
      () => noteUseCase.saveAndSign(
        existingNoteId: signed.id,
        patientId: patientId,
        providerId: providerId,
        subjective: 'تعديل مرفوض',
        signNow: true,
      ),
      throwsA(isA<SignedNoteImmutableException>()),
    );
  });
}
