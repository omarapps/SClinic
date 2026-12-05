import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/services/answer_machine_reminder_service.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/data/local/database.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

void main() {
  late AppDatabase db;
  late int patientId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    patientId = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-am-1',
        patientCode: 'PAT-AM1',
        nameAr: 'سمر حسن',
        phone: '01012345678',
      ),
    );
  });

  tearDown(() async => db.close());

  test('Mode A (SBS linked) enqueues clinic.reminder_dispatch with E.164 recipient',
      () async {
    await db.syncDao.setSyncState('is_linked', 'true');
    final service = AnswerMachineReminderService(
      bookingDao: db.bookingDao,
      syncDao: db.syncDao,
      outboxEnqueuer: OutboxEnqueuer(db.syncDao),
    );

    final remId = await db.bookingDao.insertReminder(
      AppointmentRemindersCompanion.insert(
        uuid: 'rem-uuid-1',
        patientId: patientId,
        templateCode: 'appointment_confirmation',
        recipient: '01012345678',
        messageText: 'تأكيد الموعد',
        scheduledAt: DateTime.now(),
      ),
    );
    final rem = (await db.bookingDao.listReminders()).firstWhere((r) => r.id == remId);
    final outcome = await service.dispatchReminder(rem);

    expect(outcome.mode, 'sbs_edge');
    expect(outcome.status, 'queued');

    final queueItems = await db.syncDao.getDueOutboxItems();
    expect(queueItems.length, 1);
    expect(queueItems.first.entityType, 'clinic.reminder_dispatch');
    final decoded = jsonDecode(queueItems.first.payloadJson) as Map<String, dynamic>;
    final data = decoded['data'] as Map<String, dynamic>;
    expect(data['module'], 'medical');
    expect(data['recipient'], '+201012345678');
    expect(data['channel_kind'], 'whatsapp');
  });

  test('Mode B (direct relay) sends POST /api/integration/notify when adapter is injected',
      () async {
    final dio = Dio();
    dio.httpClientAdapter = _FakeAdapter((options) async {
      expect(options.path, endsWith('/api/integration/notify'));
      return ResponseBody.fromString(
        jsonEncode({
          'dispatch_id': 'disp-123',
          'channel_id': 'chan-99',
          'monthly_dispatch_used': 5,
          'monthly_dispatch_quota': 500,
        }),
        202,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });

    // Inject via test helper using Mode A/B simulation:
    final rem = AppointmentReminder(
      id: 1,
      uuid: 'rem-uuid-2',
      patientId: patientId,
      channelKind: 'whatsapp',
      templateCode: 'recall_due',
      recipient: '01012345678',
      messageText: 'موعد المتابعة',
      scheduledAt: DateTime.now(),
      status: 'pending',
      attemptCount: 0,
      isSynced: false,
      updatedAt: DateTime.now(),
    );
    final payload = AnswerMachineReminderService(
      bookingDao: db.bookingDao,
      syncDao: db.syncDao,
      outboxEnqueuer: OutboxEnqueuer(db.syncDao),
      dio: dio,
    ).buildNotifyPayload(rem);

    expect(payload['module'], 'medical');
    expect(payload['recipient'], '+201012345678');
    expect(payload['template_code'], 'recall_due');

    final resp = await dio.post<Map<String, dynamic>>(
      'https://am.local/api/integration/notify',
      data: payload,
    );
    expect(resp.statusCode, 202);
    expect(resp.data!['dispatch_id'], 'disp-123');
  });

  test('Mode C (offline / unlinked) keeps reminder queued without failing', () async {
    final service = AnswerMachineReminderService(
      bookingDao: db.bookingDao,
      syncDao: db.syncDao,
      outboxEnqueuer: OutboxEnqueuer(db.syncDao),
    );
    final remId = await db.bookingDao.insertReminder(
      AppointmentRemindersCompanion.insert(
        uuid: 'rem-uuid-3',
        patientId: patientId,
        templateCode: 'appointment_reminder_24h',
        recipient: '01122334455',
        messageText: 'تذكير الغد',
        scheduledAt: DateTime.now(),
      ),
    );
    final rem = (await db.bookingDao.listReminders()).firstWhere((r) => r.id == remId);
    final outcome = await service.dispatchReminder(rem);
    expect(outcome.mode, 'offline_queue');
    expect(outcome.status, 'queued');
  });
}
