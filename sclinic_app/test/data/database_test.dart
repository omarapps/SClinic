import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('AppDatabase initializes all 34 tables cleanly', () async {
    expect(db.allTables.length, 34);
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
        .get();
    final names = rows.map((r) => r.read<String>('name')).toSet();
    for (final t in db.allTables) {
      expect(names.contains(t.actualTableName), isTrue,
          reason: 'Missing table ${t.actualTableName}');
    }
  });

  test('DatabaseSeeder seeds clinic defaults idempotently', () async {
    final seeder = DatabaseSeeder(db);
    await seeder.seedIfEmpty();
    await seeder.seedIfEmpty();

    final users = await db.select(db.users).get();
    final chairs = await db.select(db.chairs).get();
    final providers = await db.select(db.providers).get();
    final schedules = await db.select(db.providerSchedules).get();
    final services = await db.select(db.services).get();
    final cashboxes = await db.select(db.cashboxes).get();
    final settings = await db.select(db.clinicSettings).get();

    expect(users.length, 2);
    expect(chairs.length, 2);
    expect(providers.length, 1);
    expect(schedules.length, 6);
    expect(services.length, 40);
    expect(cashboxes.length, 2);
    expect(settings.length, greaterThanOrEqualTo(8));
    for (final s in services) {
      expect(s.defaultFeeMinor % 100, 0);
    }
  });
}
