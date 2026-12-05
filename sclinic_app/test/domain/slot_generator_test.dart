import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/services/slot_generator_service.dart';

void main() {
  late AppDatabase db;
  late SlotGeneratorService service;
  late int providerId;
  late int chairId;
  late int patientId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = SlotGeneratorService(
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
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
        uuid: 'pat1',
        patientCode: 'PAT-1',
        nameAr: 'مريض 1',
        phone: '01012345678',
      ),
    );
    // Monday 10:00 - 12:00 (120 mins)
    await db.clinicSetupDao.insertSchedule(
      ProviderSchedulesCompanion.insert(
        uuid: 's1',
        providerId: providerId,
        chairId: Value(chairId),
        dayOfWeek: DateTime.monday,
        startTimeMinutes: 10 * 60,
        endTimeMinutes: 12 * 60,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('generates 30-min slots at 15-min granularity and excludes booked windows',
      () async {
    final monday = DateTime(2026, 12, 7); // Monday
    expect(monday.weekday, DateTime.monday);

    // Book 10:30 - 11:00
    await db.bookingDao.insertAppointment(
      AppointmentsCompanion.insert(
        uuid: 'a1',
        patientId: patientId,
        providerId: providerId,
        chairId: Value(chairId),
        startAt: DateTime(2026, 12, 7, 10, 30),
        endAt: DateTime(2026, 12, 7, 11, 0),
        durationMin: 30,
      ),
    );

    final slots = await service.generateForDay(
      date: monday,
      providerId: providerId,
      durationMin: 30,
      granularityMin: 15,
    );
    // Window 10:00-12:00: 10:00-10:30, 11:00-11:30, 11:15-11:45, 11:30-12:00
    expect(
      slots.map((s) => '${s.startAt.hour}:${s.startAt.minute.toString().padLeft(2, '0')}').toList(),
      ['10:00', '11:00', '11:15', '11:30'],
    );
  });

  test('closed schedule exception yields zero slots', () async {
    final monday = DateTime(2026, 12, 7);
    await db.clinicSetupDao.insertScheduleException(
      ScheduleExceptionsCompanion.insert(
        uuid: 'e1',
        providerId: Value(providerId),
        exceptionDate: monday,
        isClosed: const Value(true),
        reason: const Value('إجازة'),
      ),
    );
    final slots = await service.generateForDay(
      date: monday,
      providerId: providerId,
    );
    expect(slots, isEmpty);
  });

  test('findEarliestSlot advances to next open day', () async {
    final sunday = DateTime(2026, 12, 6, 9, 0); // Sunday (no schedule)
    final earliest = await service.findEarliestSlot(
      fromDateTime: sunday,
      providerId: providerId,
    );
    expect(earliest, isNotNull);
    expect(earliest!.startAt, DateTime(2026, 12, 7, 10, 0));
  });
}
