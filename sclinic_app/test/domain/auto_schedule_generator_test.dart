import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/services/answer_machine_reminder_service.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/core/services/reminder_template_engine.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/services/appointment_conflict_engine.dart';
import 'package:sclinic_app/domain/services/auto_schedule_generator_service.dart';
import 'package:sclinic_app/domain/services/slot_generator_service.dart';
import 'package:sclinic_app/domain/usecases/book_appointment_usecase.dart';

class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> _m = {};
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
      _m.remove(key);
    } else {
      _m[key] = value;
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
      _m[key];
}

void main() {
  late AppDatabase db;
  late AutoScheduleGeneratorService generator;
  late int providerId;
  late int chairId;
  late int patientId;
  late int otherPatientId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final outbox = OutboxEnqueuer(db.syncDao);
    final audit = AuditLogger(db);
    final reminderService = AnswerMachineReminderService(
      bookingDao: db.bookingDao,
      syncDao: db.syncDao,
      outboxEnqueuer: outbox,
      dio: Dio(),
      secureStorage: _MemStorage(),
    );
    final conflictEngine = AppointmentConflictEngine(
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
    );
    final slotGenerator = SlotGeneratorService(
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
    );
    final bookAppt = BookAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      conflictEngine: conflictEngine,
      templateEngine: ReminderTemplateEngine(db.clinicSetupDao),
      reminderService: reminderService,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    generator = AutoScheduleGeneratorService(
      slotGenerator: slotGenerator,
      bookAppointment: bookAppt,
      setupDao: db.clinicSetupDao,
    );

    chairId = await db.clinicSetupDao.insertChair(
      ChairsCompanion.insert(uuid: 'c1', code: 'CHR-1', nameAr: 'كرسي 1'),
    );
    providerId = await db.clinicSetupDao.insertProvider(
      ProvidersCompanion.insert(
        uuid: 'p1',
        code: 'DR-1',
        nameAr: 'د. سارة',
        defaultChairId: Value(chairId),
      ),
    );
    patientId = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-1',
        patientCode: 'PAT-1',
        nameAr: 'أحمد علي',
        phone: '01012345678',
      ),
    );
    otherPatientId = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-2',
        patientCode: 'PAT-2',
        nameAr: 'منى حسن',
        phone: '01099887766',
      ),
    );

    // Monday + Tuesday 10:00 - 14:00
    for (final day in [DateTime.monday, DateTime.tuesday]) {
      await db.clinicSetupDao.insertSchedule(
        ProviderSchedulesCompanion.insert(
          uuid: 'sch-$day',
          providerId: providerId,
          chairId: Value(chairId),
          dayOfWeek: day,
          startTimeMinutes: 10 * 60,
          endTimeMinutes: 14 * 60,
        ),
      );
    }
  });

  tearDown(() async {
    await db.close();
  });

  test(
      'previewRecurringSeries avoids same-day and holiday conflicts and shifts automatically',
      () async {
    // 2026-12-07 is Monday
    final firstMonday = DateTime(2026, 12, 7);
    final secondMonday = DateTime(2026, 12, 14);
    final thirdMonday = DateTime(2026, 12, 21);

    // Block 11:00 on first Monday with another patient
    await db.bookingDao.insertAppointment(
      AppointmentsCompanion.insert(
        uuid: 'busy-1',
        patientId: otherPatientId,
        providerId: providerId,
        chairId: Value(chairId),
        startAt: DateTime(2026, 12, 7, 11, 0),
        endAt: DateTime(2026, 12, 7, 11, 30),
        durationMin: 30,
      ),
    );

    // Mark second Monday as closed -> should shift to Tuesday Dec 15
    await db.clinicSetupDao.insertScheduleException(
      ScheduleExceptionsCompanion.insert(
        uuid: 'exc-2',
        providerId: Value(providerId),
        exceptionDate: secondMonday,
        isClosed: const Value(true),
        reason: const Value('إجازة'),
      ),
    );

    final req = AutoSeriesRequest(
      patientId: patientId,
      providerId: providerId,
      chairId: chairId,
      startDate: firstMonday,
      preferredMinutesOfDay: 11 * 60,
      durationMin: 30,
      sessionCount: 3,
      recurrence: RecurrencePattern.weekly,
      autoShiftOnConflict: true,
    );

    final previews = await generator.previewRecurringSeries(req);
    expect(previews.length, 3);

    // Session 1: stays on Dec 7, picked nearby open slot (10:30 or 11:30)
    expect(previews[0].scheduledStartAt!.day, 7);
    expect(previews[0].scheduledStartAt!.hour == 11 && previews[0].scheduledStartAt!.minute == 0, isFalse);

    // Session 2: Monday Dec 14 is closed -> auto-shifted to Tuesday Dec 15 at 11:00
    expect(previews[1].status, GeneratedSlotStatus.shifted);
    expect(previews[1].scheduledStartAt, DateTime(2026, 12, 15, 11, 0));

    // Session 3: Monday Dec 21 is free -> exact 11:00
    expect(previews[2].status, GeneratedSlotStatus.exact);
    expect(previews[2].scheduledStartAt, thirdMonday.add(const Duration(hours: 11)));

    // Commit all 3 sessions -> creates appointments linked via followUpOfId
    final commit = await generator.commitRecurringSeries(req, previews);
    expect(commit.bookedCount, 3);
    expect(commit.skippedCount, 0);
    expect(commit.errors, isEmpty);

    final firstId = commit.bookedAppointments.first.id;
    expect(commit.bookedAppointments[0].followUpOfId, isNull);
    expect(commit.bookedAppointments[1].followUpOfId, firstId);
    expect(commit.bookedAppointments[2].followUpOfId, firstId);
    expect(commit.bookedAppointments[0].notes, contains('جلسة 1/3'));
  });

  test(
      'applyWeeklyShiftTemplate splits shift around midday break and replaces previous day schedules',
      () async {
    final res = await generator.applyWeeklyShiftTemplate(
      const ShiftTemplateRequest(
        providerId: 1,
        chairId: 1,
        daysOfWeek: [DateTime.saturday, DateTime.sunday, DateTime.monday],
        startTimeMinutes: 10 * 60,
        endTimeMinutes: 18 * 60,
        breakStartMinutes: 14 * 60,
        breakEndMinutes: 15 * 60,
        replaceExisting: true,
      ),
      previewSlotDurationMin: 30,
    );

    // 3 days x 2 windows/day = 6 windows; each day = (240 + 180)/30 = 14 slots => 42 weekly slots
    expect(res.createdWindows, 6);
    expect(res.estimatedWeeklySlots, 42);

    final monWindows =
        await db.clinicSetupDao.getSchedulesForProvider(1, dayOfWeek: DateTime.monday);
    expect(monWindows.length, 2);
    expect(monWindows[0].startTimeMinutes, 10 * 60);
    expect(monWindows[0].endTimeMinutes, 14 * 60);
    expect(monWindows[1].startTimeMinutes, 15 * 60);
    expect(monWindows[1].endTimeMinutes, 18 * 60);
  });

  test(
      'previewRecurringSeries skips/shifts day when patient already has an active booking on that day',
      () async {
    final firstMonday = DateTime(2026, 12, 7);
    await db.bookingDao.insertAppointment(
      AppointmentsCompanion.insert(
        uuid: 'pat-existing-monday',
        patientId: patientId,
        providerId: providerId,
        chairId: Value(chairId),
        startAt: DateTime(2026, 12, 7, 10, 0),
        endAt: DateTime(2026, 12, 7, 10, 30),
        durationMin: 30,
      ),
    );

    final previews = await generator.previewRecurringSeries(
      AutoSeriesRequest(
        patientId: patientId,
        providerId: providerId,
        chairId: chairId,
        startDate: firstMonday,
        preferredMinutesOfDay: 12 * 60,
        durationMin: 30,
        sessionCount: 1,
        autoShiftOnConflict: true,
      ),
    );

    expect(previews.length, 1);
    expect(previews.first.status, GeneratedSlotStatus.shifted);
    expect(previews.first.scheduledStartAt, DateTime(2026, 12, 8, 12, 0));
  });
}
