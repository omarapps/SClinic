import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/services/answer_machine_reminder_service.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/core/services/reminder_template_engine.dart';
import 'package:sclinic_app/core/utils/arabic_labels.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/services/appointment_conflict_engine.dart';
import 'package:sclinic_app/domain/services/slot_generator_service.dart';
import 'package:sclinic_app/domain/usecases/book_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/cancel_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/reschedule_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/transition_appointment_usecase.dart';
import 'package:sclinic_app/presentation/blocs/booking/booking_calendar_bloc.dart';
import 'package:sclinic_app/presentation/screens/booking/booking_calendar_screen.dart';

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
  late BookingCalendarCubit cubit;
  late int appt1Id;
  late int appt2Id;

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
    final templateEngine = ReminderTemplateEngine(db.clinicSetupDao);
    final conflictEngine = AppointmentConflictEngine(
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
    );
    final slotGenerator = SlotGeneratorService(
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
    );

    cubit = BookingCalendarCubit(
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
      clinicalDao: db.clinicalDao,
      slotGenerator: slotGenerator,
      bookAppointment: BookAppointmentUseCase(
        db: db,
        bookingDao: db.bookingDao,
        setupDao: db.clinicSetupDao,
        clinicalDao: db.clinicalDao,
        conflictEngine: conflictEngine,
        templateEngine: templateEngine,
        reminderService: reminderService,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      ),
      rescheduleAppointment: RescheduleAppointmentUseCase(
        db: db,
        bookingDao: db.bookingDao,
        setupDao: db.clinicSetupDao,
        clinicalDao: db.clinicalDao,
        conflictEngine: conflictEngine,
        templateEngine: templateEngine,
        reminderService: reminderService,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      ),
      transitionAppointment: TransitionAppointmentUseCase(
        db: db,
        bookingDao: db.bookingDao,
        clinicalDao: db.clinicalDao,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      ),
      cancelAppointment: CancelAppointmentUseCase(
        db: db,
        bookingDao: db.bookingDao,
        setupDao: db.clinicSetupDao,
        clinicalDao: db.clinicalDao,
        templateEngine: templateEngine,
        reminderService: reminderService,
        outboxEnqueuer: outbox,
        auditLogger: audit,
      ),
    );

    final chairId = await db.clinicSetupDao.insertChair(
      ChairsCompanion.insert(uuid: 'c1', code: 'CHR-1', nameAr: 'كرسي 1'),
    );
    final providerId = await db.clinicSetupDao.insertProvider(
      ProvidersCompanion.insert(
        uuid: 'p1',
        code: 'DR-1',
        nameAr: 'د. كريم محمود',
        defaultChairId: Value(chairId),
      ),
    );
    await db.clinicSetupDao.insertService(
      ServicesCompanion.insert(
        uuid: 'srv-1',
        code: 'CONS',
        nameAr: 'كشف وتشخيص',
        defaultDurationMin: const Value(30),
      ),
    );

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Seed weekly schedule for all weekdays so generator finds slots any day
    for (var d = 1; d <= 7; d++) {
      await db.clinicSetupDao.insertSchedule(
        ProviderSchedulesCompanion.insert(
          uuid: 'sch-$d',
          providerId: providerId,
          chairId: Value(chairId),
          dayOfWeek: d,
          startTimeMinutes: 10 * 60,
          endTimeMinutes: 20 * 60,
        ),
      );
    }

    final pat1 = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-1',
        patientCode: 'PAT-1',
        nameAr: 'ياسر ابراهيم',
        phone: '01011111111',
      ),
    );
    final pat2 = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-2',
        patientCode: 'PAT-2',
        nameAr: 'سلمى عادل',
        phone: '01022222222',
      ),
    );

    appt1Id = await db.bookingDao.insertAppointment(
      AppointmentsCompanion.insert(
        uuid: 'appt-1',
        patientId: pat1,
        providerId: providerId,
        chairId: Value(chairId),
        startAt: today.add(const Duration(hours: 10)),
        endAt: today.add(const Duration(hours: 10, minutes: 30)),
        durationMin: 30,
        status: const Value('scheduled'),
      ),
    );
    appt2Id = await db.bookingDao.insertAppointment(
      AppointmentsCompanion.insert(
        uuid: 'appt-2',
        patientId: pat2,
        providerId: providerId,
        chairId: Value(chairId),
        startAt: today.add(const Duration(hours: 13)),
        endAt: today.add(const Duration(hours: 13, minutes: 45)),
        durationMin: 45,
        status: const Value('checked_in'),
      ),
    );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  testWidgets(
      'BookingCalendarScreen renders KPI timeline, filters appointments, and opens AutoScheduleDialog',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: BlocProvider<BookingCalendarCubit>.value(
            value: cubit,
            child: BookingCalendarScreen(clinicalDao: db.clinicalDao),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // KPI counts + both proportional cards rendered
    expect(find.text('الكل (2)'), findsOneWidget);
    expect(find.byKey(ValueKey('appt_card_$appt1Id')), findsOneWidget);
    expect(find.byKey(ValueKey('appt_card_$appt2Id')), findsOneWidget);

    // Search filters down to matching patient
    await tester.enterText(
      find.byKey(const ValueKey('calendar_search_field')),
      'سلمى',
    );
    await tester.pump();
    expect(find.byKey(ValueKey('appt_card_$appt1Id')), findsNothing);
    expect(find.byKey(ValueKey('appt_card_$appt2Id')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('calendar_search_field')),
      '',
    );
    await tester.pump();

    // Click appointment card -> opens detail dialog with quick actions
    await tester.tap(find.byKey(ValueKey('appt_card_$appt1Id')));
    await tester.pumpAndSettle();
    expect(find.text('حجز متابعة تلقائية (أقرب موعد متاح):'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    // Open Auto-Schedule Generator dialog -> preview & verify both tabs
    await tester.tap(find.byKey(const ValueKey('open_auto_schedule_btn')));
    await tester.pumpAndSettle();
    expect(find.text('التوليد التلقائي للمواعيد وجداول الأطباء'), findsOneWidget);
    expect(find.text('توليد سلسلة جلسات لمريض'), findsOneWidget);
    expect(find.text('توليد جدول شفتات الطبيب'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('auto_gen_preview_btn')));
    await tester.pumpAndSettle();
    expect(find.text('تأكيد وتوليد (4) موعد'), findsOneWidget);

    // Switch to Shift Template tab
    await tester.tap(find.text('توليد جدول شفتات الطبيب'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shift_gen_apply_btn')), findsOneWidget);

    await tester.tap(find.text('إغلاق').first);
    await tester.pumpAndSettle();

    // Open Quick Book dialog -> first patient already has booking today -> duplicate warning shows
    await tester.tap(find.byKey(const ValueKey('open_quick_book_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('same_day_duplicate_warning')),
      findsOneWidget,
    );

    // Toggle inline new patient -> age field is visible
    await tester.tap(find.text('مريض جديد (تسجيل سريع)'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('quick_patient_age_field')),
      findsOneWidget,
    );
  });

  test('ArabicLabels age helpers convert years <-> DOB accurately', () {
    final ref = DateTime(2026, 12, 3);
    final dob = ArabicLabels.dateOfBirthFromAge(28, referenceDate: ref);
    expect(dob, DateTime(1998, 12, 3));
    expect(ArabicLabels.ageFromDateOfBirth(dob, referenceDate: ref), 28);
    expect(ArabicLabels.ageLabel(dob, referenceDate: ref), '28 سنة');
    expect(
      ArabicLabels.ageFromDateOfBirth(DateTime(1998, 12, 15), referenceDate: ref),
      27,
    );
    expect(ArabicLabels.dateOfBirthFromAge(150, referenceDate: ref), isNull);
  });
}
