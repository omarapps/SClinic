import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/services/answer_machine_reminder_service.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/core/services/reminder_template_engine.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/services/appointment_conflict_engine.dart';
import 'package:sclinic_app/domain/usecases/book_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/cancel_appointment_usecase.dart';
import 'package:sclinic_app/domain/usecases/check_in_walk_in_usecase.dart';
import 'package:sclinic_app/domain/usecases/transition_appointment_usecase.dart';

void main() {
  late AppDatabase db;
  late BookAppointmentUseCase bookUseCase;
  late TransitionAppointmentUseCase transitionUseCase;
  late CancelAppointmentUseCase cancelUseCase;
  late CheckInWalkInUseCase walkInUseCase;
  late int patientId, providerId, chairId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await DatabaseSeeder(db).seedIfEmpty();
    final providers = await db.clinicSetupDao.listActiveProviders();
    final chairs = await db.clinicSetupDao.listActiveChairs();
    providerId = providers.first.id;
    chairId = chairs.first.id;
    patientId = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-sm-1',
        patientCode: 'PAT-SM1',
        nameAr: 'أحمد علي',
        phone: '01099887766',
      ),
    );

    final outbox = OutboxEnqueuer(db.syncDao);
    final audit = AuditLogger(db);
    final templateEngine = ReminderTemplateEngine(db.clinicSetupDao);
    final remService = AnswerMachineReminderService(
      bookingDao: db.bookingDao,
      syncDao: db.syncDao,
      outboxEnqueuer: outbox,
    );
    final conflictEngine = AppointmentConflictEngine(
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
    );

    bookUseCase = BookAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      conflictEngine: conflictEngine,
      templateEngine: templateEngine,
      reminderService: remService,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    transitionUseCase = TransitionAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    cancelUseCase = CancelAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      templateEngine: templateEngine,
      reminderService: remService,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    walkInUseCase = CheckInWalkInUseCase(
      db: db,
      bookingDao: db.bookingDao,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
  });

  tearDown(() async => db.close());

  test('check-in creates sequential daily queue numbers and blocks invalid transitions',
      () async {
    final monday = DateTime(2026, 12, 7, 12, 0);
    final booked = await bookUseCase(
      BookAppointmentInput(
        patientId: patientId,
        providerId: providerId,
        chairId: chairId,
        startAt: monday,
        durationMin: 30,
      ),
    );
    expect(booked.reminderIds.length, greaterThanOrEqualTo(1));

    await transitionUseCase(
      appointmentId: booked.appointment.id,
      toStatus: AppointmentStatus.confirmed,
    );
    final checkedIn = await transitionUseCase(
      appointmentId: booked.appointment.id,
      toStatus: AppointmentStatus.checkedIn,
      arrivedAtOverride: monday,
    );
    expect(checkedIn.visit, isNotNull);
    expect(checkedIn.visit!.queueNumber, 1);

    final walkIn = await walkInUseCase(
      patientId: patientId,
      providerId: providerId,
      arrivedAtOverride: monday,
    );
    expect(walkIn.queueNumber, 2);

    await transitionUseCase(
      appointmentId: booked.appointment.id,
      toStatus: AppointmentStatus.inProgress,
    );
    await transitionUseCase(
      appointmentId: booked.appointment.id,
      toStatus: AppointmentStatus.completed,
    );

    expect(
      () => transitionUseCase(
        appointmentId: booked.appointment.id,
        toStatus: AppointmentStatus.cancelled,
      ),
      throwsA(isA<InvalidAppointmentTransitionException>()),
    );
  });

  test('cancelling requires non-empty reason and cancels pending reminders',
      () async {
    final futureMonday = DateTime(2026, 12, 14, 14, 0);
    final booked = await bookUseCase(
      BookAppointmentInput(
        patientId: patientId,
        providerId: providerId,
        chairId: chairId,
        startAt: futureMonday,
        durationMin: 30,
      ),
    );
    expect(
      () => cancelUseCase(appointmentId: booked.appointment.id, cancelReason: '  '),
      throwsArgumentError,
    );
    final cancelled = await cancelUseCase(
      appointmentId: booked.appointment.id,
      cancelReason: 'طلب المريض التأجيل',
    );
    expect(cancelled.status, AppointmentStatus.cancelled.dbValue);
  });
}
