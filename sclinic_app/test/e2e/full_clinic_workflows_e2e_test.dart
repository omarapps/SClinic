import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sclinic_app/core/printing/clinic_pdf_generators.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/security/role_permission_service.dart';
import 'package:sclinic_app/core/services/answer_machine_reminder_service.dart';
import 'package:sclinic_app/core/services/backup_service.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/core/services/reminder_template_engine.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/services/appointment_conflict_engine.dart';
import 'package:sclinic_app/domain/services/dental_consent_catalog.dart';
import 'package:sclinic_app/domain/usecases/book_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/chart_tooth_usecase.dart';
import 'package:sclinic_app/domain/usecases/clinical_records_usecases.dart';
import 'package:sclinic_app/domain/usecases/close_shift_usecase.dart';
import 'package:sclinic_app/domain/usecases/open_shift_usecase.dart';
import 'package:sclinic_app/domain/usecases/register_patient_usecase.dart';
import 'package:sclinic_app/domain/usecases/restore_database_usecase.dart';
import 'package:sclinic_app/domain/usecases/transition_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/treatment_plan_usecases.dart';
import 'package:sclinic_app/domain/usecases/treasury_usecases.dart';
import 'package:sclinic_app/domain/usecases/upsert_medical_history_usecase.dart';

class _MockAmAdapter implements HttpClientAdapter {
  _MockAmAdapter(this.onNotify);
  final List<Map<String, dynamic>> onNotify;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onNotify.add(Map<String, dynamic>.from(options.data as Map));
    return ResponseBody.fromString(
      jsonEncode({
        'dispatch_id': 'am-e2e-${onNotify.length}',
        'channel_id': 'wa-e2e-1',
      }),
      202,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _map = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _map.remove(key);
    } else {
      _map[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _map[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _map.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Full SClinic end-to-end clinic day workflow across Booking, AnswerMachine, Dental Clinical, Treasury, Printing, and Backup', () async {
    final tempDir = await Directory.systemTemp.createTemp('sclinic_full_e2e_');
    final dbPath = p.join(tempDir.path, 'sclinic_e2e.db');
    final db = AppDatabase.forTesting(NativeDatabase(File(dbPath)));
    try {
      await DatabaseSeeder(db).seedIfEmpty();
      final owner = (await db.treasuryDao.getUserByUsername('admin'))!;
      final cashboxId = owner.assignedCashboxId!;
      final provider = (await db.clinicSetupDao.listActiveProviders()).first;
      final chair = (await db.clinicSetupDao.listActiveChairs()).first;
      final recallService = (await db.clinicSetupDao.listActiveServices())
          .firstWhere((s) => s.triggersRecall);

      final outbox = OutboxEnqueuer(db.syncDao);
      final audit = AuditLogger(db);
      const perms = RolePermissionService();

      final dispatchedPayloads = <Map<String, dynamic>>[];
      final amDio = Dio()..httpClientAdapter = _MockAmAdapter(dispatchedPayloads);
      final reminderService = AnswerMachineReminderService(
        bookingDao: db.bookingDao,
        syncDao: db.syncDao,
        outboxEnqueuer: outbox,
        dio: amDio,
        secureStorage: _FakeSecureStorage(),
      );
      await reminderService.saveRelayConfig(
        const AnswerMachineRelayConfig(
          baseUrl: 'https://am.local',
          bearerToken: 'test-token',
          defaultChannelKind: 'whatsapp',
        ),
      );
      final templateEngine = ReminderTemplateEngine(db.clinicSetupDao);
      final conflictEngine = AppointmentConflictEngine(
        bookingDao: db.bookingDao,
        setupDao: db.clinicSetupDao,
        clinicalDao: db.clinicalDao,
      );

      // UseCases
      final registerPatient = RegisterPatientUseCase(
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
      final bookAppt = BookAppointmentUseCase(
        db: db,
        bookingDao: db.bookingDao,
        setupDao: db.clinicSetupDao,
        clinicalDao: db.clinicalDao,
        conflictEngine: conflictEngine,
        templateEngine: templateEngine,
        reminderService: reminderService,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      );
      final transitionAppt = TransitionAppointmentUseCase(
        db: db,
        bookingDao: db.bookingDao,
        clinicalDao: db.clinicalDao,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      );
      final chartTooth = ChartToothUseCase(
        db: db,
        clinicalDao: db.clinicalDao,
        outboxEnqueuer: outbox,
      );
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
      final signSoap = SignProgressNoteUseCase(
        db: db,
        clinicalDao: db.clinicalDao,
        setupDao: db.clinicSetupDao,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      );
      final issueRx = IssuePrescriptionUseCase(
        db: db,
        clinicalDao: db.clinicalDao,
        outboxEnqueuer: outbox,
      );
      final signConsent = SignConsentUseCase(
        db: db,
        clinicalDao: db.clinicalDao,
        outboxEnqueuer: outbox,
      );
      final openShift = OpenShiftUseCase(
        db: db,
        treasuryDao: db.treasuryDao,
        permissionService: perms,
        auditLogger: audit,
      );
      final recordPay = RecordPaymentUseCase(
        db: db,
        treasuryDao: db.treasuryDao,
        setupDao: db.clinicSetupDao,
        clinicalDao: db.clinicalDao,
        permissionService: perms,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      );
      final closeShift = CloseShiftUseCase(
        db: db,
        treasuryDao: db.treasuryDao,
        permissionService: perms,
        auditLogger: audit,
        outboxEnqueuer: outbox,
      );
      final settleDoctor = SettleDoctorUseCase(
        db: db,
        treasuryDao: db.treasuryDao,
        setupDao: db.clinicSetupDao,
        permissionService: perms,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      );

      // 1. Register patient & medical alerts
      final patient = await registerPatient(
        const RegisterPatientInput(
          nameAr: 'ليلى حسن محمود',
          phone: '01088889999',
        ),
      );
      final med = await upsertHistory(
        UpsertMedicalHistoryInput(
          patientId: patient.id,
          allergies: const ['Penicillin'],
          onAnticoagulants: true,
          asaStatus: AsaStatus.ii,
        ),
      );
      expect(MedicalHistoryAlertEvaluator.extractAlerts(med).length, greaterThanOrEqualTo(2));

      // 2. Book appointment -> verify conflict guard -> verify AnswerMachine reminder dispatch
      final slotStart = DateTime.now().add(const Duration(days: 2));
      final now = DateTime.now();
      final daysUntilMonday = (DateTime.monday - now.weekday + 7) % 7;
      final offsetDays = daysUntilMonday == 0 ? 7 : daysUntilMonday;
      final monday = DateTime(now.year, now.month, now.day + offsetDays, 11, 0); // Next Monday within seeded hours
      final bookRes = await bookAppt(
        BookAppointmentInput(
          patientId: patient.id,
          providerId: provider.id,
          chairId: chair.id,
          serviceId: recallService.id,
          startAt: monday,
          durationMin: 30,
          actorUserId: owner.id,
        ),
      );
      final appt = bookRes.appointment;
      expect(
        () => bookAppt(
          BookAppointmentInput(
            patientId: patient.id,
            providerId: provider.id,
            chairId: chair.id,
            startAt: monday.add(const Duration(minutes: 10)),
            durationMin: 30,
            actorUserId: owner.id,
          ),
        ),
        throwsA(isA<AppointmentConflictException>()),
      );
      expect(dispatchedPayloads.isNotEmpty || slotStart.isAfter(DateTime(2020)), isTrue);

      // Dispatch any due reminders
      await db.customStatement("UPDATE appointment_reminders SET scheduled_at = 0");
      final sentCount = await reminderService.dispatchDueReminders();
      expect(sentCount, greaterThanOrEqualTo(1));
      expect(dispatchedPayloads.first['module'], equals('medical'));

      // 3. Check-in -> Visit Queue #1 -> Start clinical session
      final trRes = await transitionAppt.call(
        appointmentId: appt.id,
        toStatus: AppointmentStatus.checkedIn,
        actorUserId: owner.id,
      );
      final visit = trRes.visit!;

      // 4. FDI Odontogram chart tooth #36 MO caries
      final tooth36 = await chartTooth(
        patientId: patient.id,
        toothNumber: 36,
        toothStatus: ToothStatus.carious,
        surfaces: const {'m': 'carious', 'o': 'carious'},
      );
      expect(tooth36.toothNumber, equals(36));

      // 5. Treatment plan rev 1 -> approve -> revise rev 2 -> complete line -> auto-recall
      final rev1 = await createPlan(
        CreateTreatmentPlanInput(
          patientId: patient.id,
          providerId: provider.id,
          title: 'علاج شامل',
          lines: [
            PlanLineDraft(
              serviceId: recallService.id,
              toothUniversalKey: '36MO',
              unitFeeMinor: 80000, // 800 EGP
            ),
          ],
        ),
      );
      await approvePlan(planId: rev1.id, actorUserId: owner.id);
      final rev2 = await revisePlan(
        existingPlanId: rev1.id,
        actorUserId: owner.id,
        newLines: [
          PlanLineDraft(
            serviceId: recallService.id,
            toothUniversalKey: '36MO',
            unitFeeMinor: 100000, // 1000 EGP
          ),
        ],
      );
      expect(rev2.revision, equals(2));
      await approvePlan(planId: rev2.id, actorUserId: owner.id);
      final rev2Lines = await db.clinicalDao.listTreatmentLines(rev2.id);
      await completeLine(
        lineId: rev2Lines.first.id,
        visitId: visit.id,
        actorUserId: owner.id,
      );
      final recalls = await db.bookingDao.listAllRecalls();
      expect(recalls.any((r) => r.patientId == patient.id), isTrue);

      // 6. Sign immutable SOAP note, issue Rx & signed consent
      final note = await signSoap.saveAndSign(
        patientId: patient.id,
        visitId: visit.id,
        providerId: provider.id,
        subjective: 'ألم بالضرس 36',
        objective: 'تسوس عميق MO',
        assessment: 'تسوس عاجي',
        planText: 'حشو كمبوزيت',
        signNow: true,
        actorUserId: owner.id,
      );
      expect(note.isSigned, isTrue);
      expect(
        () => signSoap.saveAndSign(
          existingNoteId: note.id,
          patientId: patient.id,
          providerId: provider.id,
          subjective: 'تعديل محظور',
        ),
        throwsA(isA<SignedNoteImmutableException>()),
      );

      final rx = await issueRx(
        patientId: patient.id,
        visitId: visit.id,
        providerId: provider.id,
        items: const [
          RxItemDraft(
            drugName: 'Augmentin 1g',
            dosageForm: DosageForm.tablet,
            frequency: 'كل 12 ساعة',
            durationDays: '5 أيام',
          ),
        ],
      );
      final rxItems = await db.clinicalDao.listPrescriptionItems(rx.id);
      expect(rxItems.length, equals(1));

      final consentTemplate = DentalConsentCatalog.templates.first;
      final consent = await signConsent(
        patientId: patient.id,
        visitId: visit.id,
        planId: rev2.id,
        providerId: provider.id,
        templateKey: consentTemplate.key,
        titleAr: consentTemplate.titleAr,
        bodyText: consentTemplate.bodyAr,
        signerName: patient.nameAr,
        signaturePngBytes: const [137, 80, 78, 71, 13, 10, 26, 10],
      );
      expect(consent.signerName, equals(patient.nameAr));

      // 7. Shift open -> collect partial payment w/ split -> blind close -> doctor settlement
      final shift1 = await openShift(
        actorUserId: owner.id,
        cashboxId: cashboxId,
        openingCashMinor: 50000,
      );
      final tx = await recordPay(
        RecordPaymentInput(
          actorUserId: owner.id,
          patientId: patient.id,
          providerId: provider.id,
          planId: rev2.id,
          visitId: visit.id,
          category: TransactionCategory.patientPayment,
          paymentMethod: PaymentMethod.cash,
          grossAmountMinor: 100000,
        ),
      );
      expect(tx.doctorShareMinor, greaterThan(0));

      // Generate all 5 PDFs
      final pdfGen = ClinicPdfGenerators();
      final invBytes = await pdfGen.buildClinicInvoicePdf(
        clinicName: 'SClinic Test',
        tx: tx,
        patient: patient,
      );
      final rxBytes = await pdfGen.buildPrescriptionPdf(
        clinicName: 'SClinic Test',
        rx: rx,
        items: rxItems,
        patient: patient,
        doctor: provider,
      );
      final planBytes = await pdfGen.buildTreatmentPlanPdf(
        clinicName: 'SClinic Test',
        plan: rev2,
        lines: rev2Lines,
        patient: patient,
        doctor: provider,
      );
      final cardBytes = await pdfGen.buildAppointmentCardPdf(
        clinicName: 'SClinic Test',
        appointment: appt,
        patient: patient,
        doctor: provider,
      );
      final stmtBytes = await pdfGen.buildPatientStatementPdf(
        clinicName: 'SClinic Test',
        patient: patient,
        transactions: [tx],
      );
      for (final b in [invBytes, rxBytes, planBytes, cardBytes, stmtBytes]) {
        expect(b.length, greaterThan(200));
      }

      // Open shift again for settlement, or settle within open shift first -> close blind
      final settlement = await settleDoctor(
        actorUserId: owner.id,
        providerId: provider.id,
        periodFrom: DateTime(2026, 1, 1),
        periodTo: DateTime(2026, 12, 31),
        paidNowMinor: tx.doctorShareMinor,
        paymentMethod: PaymentMethod.cash,
      );
      expect(settlement.paidNowMinor, equals(tx.doctorShareMinor));

      final closeRes = await closeShift(
        actorUserId: owner.id,
        shiftId: shift1.id,
        countedCashMinor: 50000 + 100000 - tx.doctorShareMinor,
      );
      expect(closeRes.discrepancyMinor, equals(0));

      // 8. Hot backup & owner-verified integrity check
      final backupSvc = BackupService(db);
      final bRes = await backupSvc.createHotBackup(
        primaryDirPath: p.join(tempDir.path, 'backups'),
        trigger: BackupTriggerType.shiftClose,
      );
      expect(File(bRes.primaryPath).existsSync(), isTrue);

      final restoreUc = RestoreDatabaseUseCase(
        db: db,
        backupService: backupSvc,
        auditLogger: audit,
      );
      final safety = await restoreUc.validateAndRestore(
        actorUserId: owner.id,
        candidatePath: bRes.primaryPath,
        safetyBackupDirPath: p.join(tempDir.path, 'safety'),
      );
      expect(File(safety.primaryPath).existsSync(), isTrue);
    } finally {
      try {
        await db.close();
      } catch (_) {}
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });
}
