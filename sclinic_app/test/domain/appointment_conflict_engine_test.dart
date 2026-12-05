import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/services/appointment_conflict_engine.dart';

void main() {
  late AppDatabase db;
  late AppointmentConflictEngine engine;
  late int doc1, doc2, chair1, chair2, pat1, pat2;

  final monday = DateTime(2026, 12, 7);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    engine = AppointmentConflictEngine(
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
    );

    chair1 = await db.clinicSetupDao.insertChair(
      ChairsCompanion.insert(uuid: 'c1', code: 'CHR-1', nameAr: 'كرسي 1'),
    );
    chair2 = await db.clinicSetupDao.insertChair(
      ChairsCompanion.insert(uuid: 'c2', code: 'CHR-2', nameAr: 'كرسي 2'),
    );
    doc1 = await db.clinicSetupDao.insertProvider(
      ProvidersCompanion.insert(uuid: 'd1', code: 'DR-1', nameAr: 'د. أحمد'),
    );
    doc2 = await db.clinicSetupDao.insertProvider(
      ProvidersCompanion.insert(uuid: 'd2', code: 'DR-2', nameAr: 'د. منى'),
    );
    pat1 = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'p1',
        patientCode: 'PAT-1',
        nameAr: 'مريض 1',
        phone: '01011111111',
      ),
    );
    pat2 = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'p2',
        patientCode: 'PAT-2',
        nameAr: 'مريض 2',
        phone: '01022222222',
      ),
    );

    for (final d in [doc1, doc2]) {
      await db.clinicSetupDao.insertSchedule(
        ProviderSchedulesCompanion.insert(
          uuid: 'sched-$d',
          providerId: d,
          dayOfWeek: DateTime.monday,
          startTimeMinutes: 10 * 60,
          endTimeMinutes: 18 * 60,
        ),
      );
    }

    await db.bookingDao.insertAppointment(
      AppointmentsCompanion.insert(
        uuid: 'base-appt',
        patientId: pat1,
        providerId: doc1,
        chairId: Value(chair1),
        startAt: DateTime(2026, 12, 7, 11, 0),
        endAt: DateTime(2026, 12, 7, 11, 30),
        durationMin: 30,
      ),
    );
  });

  tearDown(() async => db.close());

  test('detects provider overlap, chair overlap, and patient overlap', () async {
    final provConflicts = await engine.check(
      patientId: pat2,
      providerId: doc1,
      chairId: chair2,
      startAt: DateTime(2026, 12, 7, 11, 15),
      endAt: DateTime(2026, 12, 7, 11, 45),
    );
    expect(provConflicts.map((c) => c.kind), contains(ConflictKind.providerOverlap));

    final chairConflicts = await engine.check(
      patientId: pat2,
      providerId: doc2,
      chairId: chair1,
      startAt: DateTime(2026, 12, 7, 11, 15),
      endAt: DateTime(2026, 12, 7, 11, 45),
    );
    expect(chairConflicts.map((c) => c.kind), contains(ConflictKind.chairOverlap));

    final patConflicts = await engine.check(
      patientId: pat1,
      providerId: doc2,
      chairId: chair2,
      startAt: DateTime(2026, 12, 7, 11, 0),
      endAt: DateTime(2026, 12, 7, 11, 30),
    );
    expect(patConflicts.map((c) => c.kind), contains(ConflictKind.patientOverlap));
  });

  test('adjacent boundary (11:30-12:00) has zero conflicts', () async {
    final conflicts = await engine.check(
      patientId: pat2,
      providerId: doc1,
      chairId: chair1,
      startAt: DateTime(2026, 12, 7, 11, 30),
      endAt: DateTime(2026, 12, 7, 12, 0),
    );
    expect(conflicts, isEmpty);
  });

  test('detects outsideSchedule and providerOffDuty', () async {
    final outside = await engine.check(
      patientId: pat2,
      providerId: doc1,
      chairId: chair1,
      startAt: DateTime(2026, 12, 7, 19, 0),
      endAt: DateTime(2026, 12, 7, 19, 30),
    );
    expect(outside.map((c) => c.kind), contains(ConflictKind.outsideSchedule));

    final offDay = await engine.check(
      patientId: pat2,
      providerId: doc1,
      chairId: chair1,
      startAt: monday.add(const Duration(days: 1, hours: 11)), // Tuesday
      endAt: monday.add(const Duration(days: 1, hours: 11, minutes: 30)),
    );
    expect(offDay.map((c) => c.kind), contains(ConflictKind.providerOffDuty));
  });

  test('cancelled appointment frees slot', () async {
    final base = await db.bookingDao.getAppointmentByUuid('base-appt');
    await db.bookingDao.updateAppointment(
      base!.id,
      const AppointmentsCompanion(status: Value('cancelled')),
    );
    final conflicts = await engine.check(
      patientId: pat2,
      providerId: doc1,
      chairId: chair1,
      startAt: DateTime(2026, 12, 7, 11, 0),
      endAt: DateTime(2026, 12, 7, 11, 30),
    );
    expect(conflicts, isEmpty);
  });

  test('prevents duplicate non-overlapping booking for same patient on same day',
      () async {
    // Same day at completely different hour (14:00) with another doctor/chair -> still blocked
    final sameDayConflicts = await engine.check(
      patientId: pat1,
      providerId: doc2,
      chairId: chair2,
      startAt: DateTime(2026, 12, 7, 14, 0),
      endAt: DateTime(2026, 12, 7, 14, 30),
    );
    expect(
      sameDayConflicts.map((c) => c.kind),
      contains(ConflictKind.patientSameDayDuplicate),
    );

    // Rescheduling the same appointment (excludeAppointmentId) to another hour today is allowed
    final base = await db.bookingDao.getAppointmentByUuid('base-appt');
    final rescheduleConflicts = await engine.check(
      patientId: pat1,
      providerId: doc2,
      chairId: chair2,
      startAt: DateTime(2026, 12, 7, 14, 0),
      endAt: DateTime(2026, 12, 7, 14, 30),
      excludeAppointmentId: base!.id,
    );
    expect(rescheduleConflicts, isEmpty);

    // Booking on another calendar day (next Monday) is allowed
    final nextWeekConflicts = await engine.check(
      patientId: pat1,
      providerId: doc2,
      chairId: chair2,
      startAt: DateTime(2026, 12, 14, 14, 0),
      endAt: DateTime(2026, 12, 14, 14, 30),
    );
    expect(nextWeekConflicts, isEmpty);
  });
}
