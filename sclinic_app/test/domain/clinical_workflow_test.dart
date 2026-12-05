import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/usecases/chart_tooth_usecase.dart';
import 'package:sclinic_app/domain/usecases/register_patient_usecase.dart';
import 'package:sclinic_app/domain/usecases/upsert_medical_history_usecase.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async => db.close());

  test('patient registration enforces duplicate phone check and medical alerts work',
      () async {
    final outbox = OutboxEnqueuer(db.syncDao);
    final audit = AuditLogger(db);
    final register = RegisterPatientUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final upsertHistory = UpsertMedicalHistoryUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final chartTooth = ChartToothUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: outbox,
    );

    final pat = await register(
      const RegisterPatientInput(
        nameAr: 'محمود فؤاد',
        phone: '01055556666',
        nationalId: '29001011234567',
      ),
    );
    expect(pat.patientCode, startsWith('PAT-'));

    expect(
      () => register(
        const RegisterPatientInput(
          nameAr: 'مكرر',
          phone: '01055556666',
        ),
      ),
      throwsA(isA<DuplicatePatientWarningException>()),
    );

    final history = await upsertHistory(
      UpsertMedicalHistoryInput(
        patientId: pat.id,
        onAnticoagulants: true,
        allergies: const ['Penicillin'],
        diabetesStatus: DiabetesStatus.type2,
        lastHba1c: 8.1,
        asaStatus: AsaStatus.iii,
      ),
    );
    final alerts = MedicalHistoryAlertEvaluator.extractAlerts(history);
    expect(alerts.length, greaterThanOrEqualTo(4));

    final rec = await chartTooth(
      patientId: pat.id,
      toothNumber: 36,
      toothStatus: ToothStatus.carious,
      surfaces: {'m': 'carious', 'o': 'carious'},
    );
    expect(rec.toothNumber, 36);
    expect(rec.isPrimary, isFalse);

    expect(
      () => chartTooth(
        patientId: pat.id,
        toothNumber: 99,
        toothStatus: ToothStatus.sound,
        surfaces: const {},
      ),
      throwsArgumentError,
    );
  });
}
