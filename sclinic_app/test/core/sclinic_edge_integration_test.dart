import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sbs_edge_sync/sbs_edge_sync.dart';
import 'package:sclinic_app/core/edge/sclinic_edge_outbox_store.dart';
import 'package:sclinic_app/core/edge/sclinic_edge_sync_adapter.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';

class _MockEdgeHttpAdapter implements HttpClientAdapter {
  _MockEdgeHttpAdapter(this.handler);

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

ResponseBody _jsonResponse(Map<String, dynamic> body, [int status = 200]) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SClinic Edge integration covers bootstrap (11 scopes + tombstones), conflicts, syncUp, AnswerMachine ACK, void, and 403 revocation', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      await DatabaseSeeder(db).seedIfEmpty();

      var simulateRevoked = false;
      final voidedPaths = <String>[];
      var lastSyncUpEvents = <dynamic>[];

      final dio = Dio(BaseOptions(baseUrl: 'https://business.suezat.com'))
        ..httpClientAdapter = _MockEdgeHttpAdapter((options) async {
          if (simulateRevoked && options.path.contains('/edge/')) {
            return _jsonResponse(
              {
                'code': 'TERMINAL_REVOKED',
                'message': 'Terminal has been revoked',
              },
              403,
            );
          }

          if (options.path.endsWith('/api/v1/edge/devices/enroll-code')) {
            return _jsonResponse({
              'data': {
                'token': 'edge_tok_test_123',
                'terminal_uuid': 'term-scl-1',
                'terminal_name': 'SClinic Reception 1',
                'app_type': 'sclinic',
                'tenant_id': 'tenant-1',
                'tenant_name': 'SClinic Demo Dental',
                'branch_id': 7,
                'branch_name': 'فرع التجمع',
                'default_cashbox_id': 11,
              },
            });
          }

          if (options.path.endsWith('/api/v1/edge/heartbeat')) {
            return _jsonResponse({'data': {'ok': true}});
          }

          if (options.path.endsWith('/api/v1/edge/bootstrap')) {
            return _jsonResponse({
              'data': {
                'server_time': '2026-12-03T10:00:00Z',
              'branch': {'id': 7, 'name': 'فرع التجمع'},
              'warehouse_id': 4,
              'default_cashbox_id': 11,
              'chairs': [
                {
                  'id': 501,
                  'uuid': 'edge-chair-501',
                  'code': 'CHR-R1',
                  'name_ar': 'كرسي 1 سحابي',
                  'kind': 'dental_chair',
                },
              ],
              'providers': [
                {
                  'id': 601,
                  'remote_party_id': 9001,
                  'uuid': 'edge-prov-601',
                  'code': 'DR-R1',
                  'name_ar': 'د. سارة سحابي',
                  'specialty': 'orthodontics',
                  'consultation_fee_minor': 35000,
                },
              ],
              'services': [
                {
                  'id': 701,
                  'uuid': 'edge-srv-701',
                  'code': 'ORTHO-R1',
                  'name_ar': 'تقويم معدني',
                  'specialty': 'orthodontics',
                  'category': 'orthodontics',
                  'default_duration_min': 45,
                  'default_fee_minor': 1200000,
                  'requires_consent': true,
                },
              ],
              'deleted_services_ids': [799],
              'settings': {'clinic_name_ar': 'عيادة سويزات التجمع'},
              'cashboxes': [
                {'remote_cashbox_id': 11, 'code': 'CB-11', 'name': 'خزينة التجمع'},
              ],
              'expense_accounts': [
                {'id': 41, 'code': 'LAB', 'name': 'معامل أسنان'},
              ],
              'consumables': [
                {
                  'remote_product_id': 801,
                  'sku': 'GLV-1',
                  'barcode': 'BAR-801',
                  'name_ar': 'قفازات طبية',
                  'sale_price_minor': 2500,
                  'cost_price_minor': 1500,
                  'stock_on_hand': 40,
                },
              ],
              'answer_machine': {
                'enabled': true,
                'channel_id': 'wa-clinic-7',
                'channel_kind': 'whatsapp',
                'dispatch_mode': 'edge_outbox',
              },
              'patients': [
                {
                  'id': 901,
                  'uuid': 'pat-conflict-1',
                  'patient_code': 'PAT-901',
                  'name_ar': 'مريض سحابي محدث',
                  'phone': '01090009001',
                  'gender': 'male',
                },
                {
                  'id': 902,
                  'uuid': 'edge-pat-902',
                  'patient_code': 'PAT-902',
                  'name_ar': 'مريض سحابي جديد',
                  'phone': '01090009002',
                  'gender': 'female',
                },
              ],
              'appointments': [
                {
                  'id': 1001,
                  'uuid': 'edge-appt-1001',
                  'remote_patient_id': 902,
                  'remote_provider_id': 601,
                  'start_at': '2026-12-04T11:00:00Z',
                  'duration_min': 30,
                  'status': 'scheduled',
                  'source': 'online',
                },
              ],
              },
            });
          }

          if (options.path.endsWith('/api/v1/edge/sync/up')) {
            final body = Map<String, dynamic>.from(options.data as Map);
            lastSyncUpEvents = (body['events'] as List?) ?? const [];
            return _jsonResponse({
              'data': {
                'events': {
                  'pat-outbox-1': {'status': 'posted', 'remote_id': 9901},
                  'pay-dup-1': {'status': 'duplicate'},
                  'pay-rej-1': {
                    'status': 'rejected',
                    'error_code': 'FISCAL_PERIOD_CLOSED',
                    'error': 'Fiscal period closed',
                  },
                  'rem-outbox-1': {
                    'status': 'posted',
                    'dispatch_id': 'am-disp-1',
                    'channel_id': 'wa-1',
                  },
                },
                'shifts': {},
              },
            });
          }

          if (options.path.contains('/api/v1/edge/events/') &&
              options.path.endsWith('/void')) {
            voidedPaths.add(options.path);
            return _jsonResponse({'data': {'status': 'posted'}});
          }

          return _jsonResponse({'error': 'Unhandled: ${options.path}'}, 404);
        });

      const config = EdgeAppConfig(
        appType: 'sclinic',
        displayNameAr: 'إس-كلينيك',
        displayNameEn: 'S-Clinic',
        defaultBootstrapScopes: SclinicEdgeSyncAdapter.allBootstrapScopes,
        supportedEventTypes: ['clinic.patient_upsert', 'clinic.reminder_dispatch'],
      );

      final apiClient = EdgeApiClient(
        baseUrl: 'https://business.suezat.com',
        dio: dio,
      );
      final bindingService = EdgeCloudBindingService(
        config: config,
        apiClient: apiClient,
        secureStorage: InMemoryEdgeSecureStorage(),
        deviceIdentity: EdgeDeviceIdentity(
          collectorOverride: () async => const EdgeDeviceHardwareInfo(
            fingerprint: 'sclinic-test-fp-1',
            hostname: 'SCLINIC-TEST-PC',
            serial: 'SN-TEST-1',
          ),
        ),
        onBindingChanged: (s) async {
          await db.syncDao.setSyncState('is_linked', s.isLinked ? 'true' : 'false');
          await db.syncDao.setSyncState('terminal_revoked', s.isRevoked ? 'true' : 'false');
        },
      );
      final outboxStore = SclinicEdgeOutboxStore(db.syncDao);
      final adapter = SclinicEdgeSyncAdapter(db: db, syncDao: db.syncDao);
      final engine = EdgeSyncEngine(
        config: config,
        bindingService: bindingService,
        apiClient: apiClient,
        outboxStore: outboxStore,
        adapter: adapter,
      );

      // Enroll with pairing code
      await bindingService.enrollWithPairingCode(
        baseUrl: 'https://business.suezat.com',
        pairingCode: 'PAIR-1234',
      );
      expect(await db.syncDao.isCloudLinked(), isTrue);

      // Seed local dirty patient with same UUID as inbound patient -> triggers conflict needsReview
      await db.into(db.patients).insert(
            PatientsCompanion.insert(
              uuid: 'pat-conflict-1',
              patientCode: 'PAT-LOCAL-C1',
              nameAr: 'مريض محلي معدل',
              phone: '01011112222',
            ),
          );

      // Seed local service with remoteId 799 -> deleted_services_ids tombstone should deactivate it
      await db.syncDao.upsertSyncedService(
        remoteId: 799,
        uuid: 'srv-799',
        code: 'OLD-799',
        nameAr: 'خدمة محذوفة',
        specialty: 'general_dentistry',
        category: 'restorative',
        defaultDurationMin: 30,
        defaultFeeMinor: 10000,
      );

      // Seed local patient + reminder + outbox rows (posted, dup, rejected, reminder_dispatch, void)
      final outPatId = await db.into(db.patients).insert(
            PatientsCompanion.insert(
              uuid: 'pat-outbox-1',
              patientCode: 'PAT-OUT-1',
              nameAr: 'مريض للتزامن',
              phone: '01055556666',
            ),
          );
      final provs = await db.clinicSetupDao.listAllProviders();
      final apptId = await db.into(db.appointments).insert(
            AppointmentsCompanion.insert(
              uuid: 'appt-rem-1',
              patientId: outPatId,
              providerId: provs.first.id,
              startAt: DateTime.utc(2026, 12, 4, 12),
              endAt: DateTime.utc(2026, 12, 4, 12, 30),
              durationMin: 30,
            ),
          );
      await db.into(db.appointmentReminders).insert(
            AppointmentRemindersCompanion.insert(
              uuid: 'rem-outbox-1',
              appointmentId: Value(apptId),
              patientId: outPatId,
              templateCode: 'clinic_appt_24h',
              recipient: '+201055556666',
              messageText: 'تذكير بالموعد',
              scheduledAt: DateTime.utc(2026, 12, 3, 12),
            ),
          );

      await db.syncDao.enqueueOutbox(
        entityType: 'clinic.patient_upsert',
        entityUuid: 'pat-outbox-1',
        payload: {
          'client_uuid': 'pat-outbox-1',
          'event_type': 'clinic.patient_upsert',
          'occurred_at': '2026-12-03T09:00:00Z',
        },
      );
      await db.syncDao.enqueueOutbox(
        entityType: 'clinic.payment',
        entityUuid: 'pay-dup-1',
        payload: {
          'client_uuid': 'pay-dup-1',
          'event_type': 'clinic.payment',
          'occurred_at': '2026-12-03T09:01:00Z',
        },
      );
      await db.syncDao.enqueueOutbox(
        entityType: 'clinic.payment',
        entityUuid: 'pay-rej-1',
        payload: {
          'client_uuid': 'pay-rej-1',
          'event_type': 'clinic.payment',
          'occurred_at': '2026-12-03T09:02:00Z',
        },
      );
      await db.syncDao.enqueueOutbox(
        entityType: 'clinic.reminder_dispatch',
        entityUuid: 'rem-outbox-1',
        payload: {
          'client_uuid': 'rem-outbox-1',
          'event_type': 'clinic.reminder_dispatch',
          'reminder_uuid': 'rem-outbox-1',
          'occurred_at': '2026-12-03T09:03:00Z',
        },
      );
      await db.syncDao.enqueueOutbox(
        entityType: 'transaction_void',
        entityUuid: 'orig-tx-uuid-1',
        payload: {
          'original_client_uuid': 'orig-tx-uuid-1',
          'void_client_uuid': 'void-tx-uuid-1',
          'reason': 'إلغاء تجربة',
          'occurred_at': '2026-12-03T09:04:00Z',
        },
      );

      final report = await engine.syncNow(forceBootstrap: true);
      expect(report.bootstrapPulled, isTrue);
      expect(report.pushedEvents, equals(3)); // posted patient + reminder + void
      expect(report.duplicates, equals(1));
      expect(report.rejected, equals(1));
      expect(lastSyncUpEvents.length, equals(4));
      expect(voidedPaths, equals(['/api/v1/edge/events/orig-tx-uuid-1/void']));

      // Verify remote_id reconciled back on patient
      final syncedPat = await db.syncDao.findPatientByUuidOrRemoteId(
        uuid: 'pat-outbox-1',
      );
      expect(syncedPat?.remoteId, equals(9901));

      // Verify AnswerMachine ACK updated AppointmentReminders
      final rem = await (db.select(db.appointmentReminders)
            ..where((r) => r.uuid.equals('rem-outbox-1')))
          .getSingle();
      expect(rem.status, equals('dispatched'));
      expect(rem.dispatchId, equals('am-disp-1'));
      expect(rem.channelId, equals('wa-1'));

      // Verify rejected item landed in failed outbox queue
      final failed = await db.syncDao.getFailedOutboxItems();
      expect(failed.length, equals(1));
      expect(failed.first.lastError, contains('FISCAL_PERIOD_CLOSED'));

      // Verify answer_machine bootstrap config stored
      final amJson = await db.syncDao.getSyncState('answer_machine_config_json');
      expect(amJson, contains('wa-clinic-7'));

      // Verify tombstone deactivated service 799
      final oldSrv = await db.syncDao.findServiceByUuidOrRemoteId(remoteId: 799);
      expect(oldSrv?.isActive, isFalse);

      // Verify inbound patient & appointment inserted and conflict patient flagged needsReview
      final conflicts = await db.syncDao.listConflictPatients();
      expect(conflicts.map((c) => c.uuid), contains('pat-conflict-1'));
      final inboundAppt = await (db.select(db.appointments)
            ..where((a) => a.uuid.equals('edge-appt-1001')))
          .getSingleOrNull();
      expect(inboundAppt, isNotNull);

      // Verify 403 TERMINAL_REVOKED revokes terminal
      simulateRevoked = true;
      final revReport = await engine.syncNow(forceBootstrap: true);
      expect(revReport.revoked, isTrue);
      expect(bindingService.isRevoked, isTrue);
      expect(await db.syncDao.isCloudLinked(), isFalse);
    } finally {
      await db.close();
    }
  });
}
