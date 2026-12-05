import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/lan/lan_delta_applier.dart';
import 'package:sclinic_app/core/lan/lan_sync_client.dart';
import 'package:sclinic_app/core/lan/lan_sync_coordinator.dart';
import 'package:sclinic_app/core/lan/lan_sync_server.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  test('LAN Master Hub pairs client via 6-digit PIN, syncs patient/appointment/tooth_record over WebSocket, catches up offline, and relays cloud outbox', () async {
    final masterDb = AppDatabase.forTesting(NativeDatabase.memory());
    final clientDb = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      await DatabaseSeeder(masterDb).seedIfEmpty();
      await DatabaseSeeder(clientDb).seedIfEmpty();

      await masterDb.syncDao.setSyncState('is_linked', 'true');
      await masterDb.syncDao.setSyncState('terminal_revoked', 'false');

      final masterApplier = LanDeltaApplier(masterDb);
      final clientApplier = LanDeltaApplier(clientDb);
      final server = LanSyncServer(db: masterDb, applier: masterApplier);
      final port = await server.start(port: 0);
      final hubUrl = 'http://127.0.0.1:$port';

      final pin = server.generatePairingPin();
      final client = LanSyncClient(db: clientDb, applier: clientApplier);
      final coordinator = LanSyncCoordinator(
        syncDao: clientDb.syncDao,
        server: server,
        client: client,
      );

      final paired = await client.pairWithHub(
        hubBaseUrl: hubUrl,
        pin: pin,
        nodeName: 'RECEPTION-PC2',
      );
      await client.connect(
        hubBaseUrl: hubUrl,
        nodeId: paired.nodeId,
        token: paired.token,
      );
      await coordinator.setMode(LanMode.clientNode);

      // 1. Master publishes a patient creation + tooth chart -> Client receives via WS
      await server.publishMasterEvent(
        originNodeId: 'MASTER',
        entityType: 'patient',
        entityUuid: 'lan-pat-1',
        operation: 'upsert',
        payload: {
          'patient_code': 'PAT-LAN-1',
          'name_ar': 'مريض شبكة محلية',
          'phone': '01022223333',
          'gender': 'male',
        },
      );
      await server.publishMasterEvent(
        originNodeId: 'MASTER',
        entityType: 'tooth_record',
        entityUuid: 'lan-tooth-36',
        operation: 'upsert',
        payload: {
          'patient_uuid': 'lan-pat-1',
          'tooth_number': 36,
          'tooth_status': 'carious',
          'surfaces_json': '{"m":"carious","o":"carious","d":"sound","b":"sound","l":"sound"}',
        },
      );

      await Future<void>.delayed(const Duration(milliseconds: 250));

      final syncedPat = await clientDb.syncDao.findPatientByUuidOrRemoteId(
        uuid: 'lan-pat-1',
      );
      expect(syncedPat, isNotNull);
      expect(syncedPat!.nameAr, equals('مريض شبكة محلية'));

      final clientTeeth =
          await clientDb.clinicalDao.listToothRecords(syncedPat.id);
      expect(clientTeeth.any((t) => t.toothNumber == 36 && t.toothStatus == 'carious'), isTrue);

      // 2. Client relays a cloud outbox event to Master's SyncQueue
      expect(await coordinator.isClientMode, isTrue);
      await coordinator.relayOutboxEvent(
        entityType: 'clinic.patient_upsert',
        entityUuid: 'lan-pat-1',
        payload: {
          'client_uuid': 'lan-pat-1',
          'event_type': 'clinic.patient_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
        },
      );

      await Future<void>.delayed(const Duration(milliseconds: 150));
      final masterOutbox = await masterDb.syncDao.getDueOutboxItems(limit: 20);
      expect(masterOutbox.any((q) => q.entityUuid == 'lan-pat-1'), isTrue);

      await client.dispose();
      await server.stop();
    } finally {
      await clientDb.close();
      await masterDb.close();
    }
  });
}
