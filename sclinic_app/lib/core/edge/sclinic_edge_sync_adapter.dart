import 'dart:convert';

import 'package:sbs_edge_sync/sbs_edge_sync.dart';

import '../../data/local/daos/sync_dao.dart';
import '../../data/local/database.dart';

/// Applies incremental SBS Edge `/api/v1/edge/bootstrap` snapshots across all
/// 11 S-Clinic scopes and tombstone deletion arrays inside a single transaction (`SCL-T27`).
class SclinicEdgeSyncAdapter implements EdgeSyncAdapter {
  SclinicEdgeSyncAdapter({
    required this.db,
    required this.syncDao,
    this.onSettingsSynced,
  });

  final AppDatabase db;
  final SyncDao syncDao;
  final Future<void> Function()? onSettingsSynced;

  static const List<String> allBootstrapScopes = [
    'branch',
    'providers',
    'services',
    'chairs',
    'settings',
    'cashboxes',
    'expense_accounts',
    'consumables',
    'answer_machine',
    'patients',
    'appointments',
  ];

  @override
  Future<void> applyBootstrap(Map<String, dynamic> payload) async {
    await db.transaction(() async {
      // 1. Branch
      final branch = payload['branch'];
      if (branch is Map) {
        if (branch['id'] != null) {
          await syncDao.setSyncState('branch_id', branch['id'].toString());
        }
        if (branch['name'] != null) {
          await syncDao.setSyncState('branch_name', branch['name'].toString());
        }
      }

      if (payload['warehouse_id'] != null) {
        await syncDao.setSyncState(
          'warehouse_id',
          payload['warehouse_id'].toString(),
        );
      }

      final defaultCashboxId = (payload['default_cashbox_id'] as num?)?.toInt();
      if (defaultCashboxId != null && defaultCashboxId > 0) {
        await syncDao.setSyncState(
          'default_cashbox_id',
          defaultCashboxId.toString(),
        );
        await syncDao.linkDefaultCashboxIfUnset(defaultCashboxId);
      }

      // 2. Chairs (before providers in case of future defaultChair linking)
      final chairs = payload['chairs'];
      if (chairs is List) {
        for (final raw in chairs.whereType<Map>()) {
          final c = Map<String, dynamic>.from(raw);
          final remoteId = (c['id'] as num?)?.toInt() ??
              (c['remote_id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;
          await syncDao.upsertSyncedChair(
            remoteId: remoteId,
            uuid: (c['uuid'] ?? 'edge-chair-$remoteId').toString(),
            code: (c['code'] ?? 'CHR-$remoteId').toString(),
            nameAr: (c['name_ar'] ?? c['name'] ?? 'كرسي $remoteId').toString(),
            nameEn: c['name_en']?.toString(),
            kind: (c['kind'] ?? 'dental_chair').toString(),
          );
        }
      }

      // 3. Providers
      final providers = payload['providers'];
      if (providers is List) {
        for (final raw in providers.whereType<Map>()) {
          final p = Map<String, dynamic>.from(raw);
          final remoteId = (p['id'] as num?)?.toInt() ??
              (p['remote_id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;
          await syncDao.upsertSyncedProvider(
            remoteId: remoteId,
            remotePartyId: (p['remote_party_id'] as num?)?.toInt(),
            uuid: (p['uuid'] ?? 'edge-provider-$remoteId').toString(),
            code: (p['code'] ?? 'DR-$remoteId').toString(),
            nameAr: (p['name_ar'] ?? p['name'] ?? 'طبيب $remoteId').toString(),
            nameEn: p['name_en']?.toString(),
            specialty: (p['specialty'] ?? 'general_dentistry').toString(),
            consultationFeeMinor:
                (p['consultation_fee_minor'] as num?)?.toInt() ?? 0,
            phone: p['phone']?.toString(),
            colorHex: p['color_hex']?.toString(),
          );
        }
      }

      // 4. Services
      final services = payload['services'];
      if (services is List) {
        for (final raw in services.whereType<Map>()) {
          final s = Map<String, dynamic>.from(raw);
          final remoteId = (s['id'] as num?)?.toInt() ??
              (s['remote_id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;
          await syncDao.upsertSyncedService(
            remoteId: remoteId,
            uuid: (s['uuid'] ?? 'edge-service-$remoteId').toString(),
            code: (s['code'] ?? 'SRV-$remoteId').toString(),
            nameAr: (s['name_ar'] ?? s['name'] ?? 'خدمة $remoteId').toString(),
            nameEn: s['name_en']?.toString(),
            specialty: (s['specialty'] ?? 'general_dentistry').toString(),
            category: (s['category'] ?? 'restorative').toString(),
            defaultDurationMin:
                (s['default_duration_min'] as num?)?.toInt() ?? 30,
            defaultFeeMinor: (s['default_fee_minor'] as num?)?.toInt() ?? 0,
            requiresConsent: s['requires_consent'] == true,
          );
        }
      }

      // 5. Settings
      final settings = payload['settings'];
      if (settings is Map) {
        for (final entry in settings.entries) {
          await syncDao.upsertClinicSetting(
            entry.key.toString(),
            entry.value?.toString() ?? '',
          );
        }
      }

      // 6. Cashboxes
      final cashboxes = payload['cashboxes'];
      if (cashboxes is List) {
        for (final raw in cashboxes.whereType<Map>()) {
          final c = Map<String, dynamic>.from(raw);
          final remoteId = (c['remote_cashbox_id'] as num?)?.toInt() ??
              (c['id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;
          await syncDao.upsertSyncedCashbox(
            remoteCashboxId: remoteId,
            uuid: (c['uuid'] ?? 'edge-cashbox-$remoteId').toString(),
            code: (c['code'] ?? 'CB-$remoteId').toString(),
            name: (c['name'] ?? 'خزينة $remoteId').toString(),
          );
        }
      }

      // 7. Expense Accounts
      final expenseAccounts = payload['expense_accounts'];
      if (expenseAccounts is List) {
        await syncDao.setSyncState(
          'expense_accounts_json',
          jsonEncode(expenseAccounts),
        );
      }

      // 8. Consumables
      final consumables = payload['consumables'];
      if (consumables is List) {
        for (final raw in consumables.whereType<Map>()) {
          final m = Map<String, dynamic>.from(raw);
          final remoteId = (m['remote_product_id'] as num?)?.toInt() ??
              (m['id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;
          await syncDao.upsertSyncedConsumable(
            remoteProductId: remoteId,
            uuid: (m['uuid'] ?? 'edge-consumable-$remoteId').toString(),
            sku: m['sku']?.toString(),
            barcode: (m['barcode'] ?? 'CON-$remoteId').toString(),
            nameAr:
                (m['name_ar'] ?? m['name'] ?? 'مستهلك $remoteId').toString(),
            salePriceMinor: (m['sale_price_minor'] as num?)?.toInt() ?? 0,
            costPriceMinor: (m['cost_price_minor'] as num?)?.toInt() ?? 0,
            stockOnHand: (m['stock_on_hand'] as num?)?.toInt() ?? 0,
          );
        }
      }

      // 9. AnswerMachine config
      final answerMachine = payload['answer_machine'];
      if (answerMachine is Map) {
        await syncDao.setSyncState(
          'answer_machine_config_json',
          jsonEncode(Map<String, dynamic>.from(answerMachine)),
        );
      }

      // 10. Patients (with conflict guard)
      final patients = payload['patients'];
      if (patients is List) {
        for (final raw in patients.whereType<Map>()) {
          final p = Map<String, dynamic>.from(raw);
          final remoteId = (p['id'] as num?)?.toInt() ??
              (p['remote_id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;
          await syncDao.upsertInboundPatient(
            remoteId: remoteId,
            uuid: (p['uuid'] ?? 'edge-patient-$remoteId').toString(),
            patientCode: (p['patient_code'] ?? 'PAT-R$remoteId').toString(),
            nameAr: (p['name_ar'] ?? p['name'] ?? 'مريض $remoteId').toString(),
            nameEn: p['name_en']?.toString(),
            phone: (p['phone'] ?? '').toString(),
            gender: (p['gender'] ?? 'male').toString(),
            source: (p['source'] ?? 'online').toString(),
          );
        }
      }

      // 11. Appointments (resolve local FKs & enforce conflict guard)
      final appointments = payload['appointments'];
      if (appointments is List) {
        for (final raw in appointments.whereType<Map>()) {
          final a = Map<String, dynamic>.from(raw);
          final remoteId = (a['id'] as num?)?.toInt() ??
              (a['remote_id'] as num?)?.toInt();
          if (remoteId == null || remoteId <= 0) continue;

          final patient = await syncDao.findPatientByUuidOrRemoteId(
            uuid: a['patient_uuid']?.toString(),
            remoteId: (a['patient_id'] as num?)?.toInt() ??
                (a['remote_patient_id'] as num?)?.toInt(),
          );
          final provider = await syncDao.findProviderByUuidOrRemoteId(
            uuid: a['provider_uuid']?.toString(),
            remoteId: (a['provider_id'] as num?)?.toInt() ??
                (a['remote_provider_id'] as num?)?.toInt(),
          );
          if (patient == null || provider == null) continue;

          final chair = await syncDao.findChairByUuidOrRemoteId(
            uuid: a['chair_uuid']?.toString(),
            remoteId: (a['chair_id'] as num?)?.toInt(),
          );
          final service = await syncDao.findServiceByUuidOrRemoteId(
            uuid: a['service_uuid']?.toString(),
            remoteId: (a['service_id'] as num?)?.toInt(),
          );

          final startAt =
              DateTime.tryParse((a['start_at'] ?? '').toString())?.toUtc() ??
                  DateTime.now().toUtc();
          final durationMin = (a['duration_min'] as num?)?.toInt() ?? 30;
          final endAt =
              DateTime.tryParse((a['end_at'] ?? '').toString())?.toUtc() ??
                  startAt.add(Duration(minutes: durationMin));

          await syncDao.upsertInboundAppointment(
            remoteId: remoteId,
            uuid: (a['uuid'] ?? 'edge-appt-$remoteId').toString(),
            patientId: patient.id,
            providerId: provider.id,
            chairId: chair?.id,
            serviceId: service?.id,
            startAt: startAt,
            endAt: endAt,
            durationMin: durationMin,
            visitType: (a['visit_type'] ?? 'first_visit').toString(),
            status: (a['status'] ?? 'scheduled').toString(),
            source: (a['source'] ?? 'online').toString(),
            notes: a['notes']?.toString(),
          );
        }
      }

      // 12. Deleted Tombstones (`deleted_<scope>_ids`)
      for (final scope in const [
        'providers',
        'services',
        'chairs',
        'consumables',
        'cashboxes',
      ]) {
        final rawIds = payload['deleted_${scope}_ids'];
        if (rawIds is List && rawIds.isNotEmpty) {
          final ids = rawIds
              .map((e) => (e as num?)?.toInt())
              .whereType<int>()
              .toList();
          await syncDao.deactivateByRemoteIds(scope: scope, remoteIds: ids);
        }
      }
    });
    if (onSettingsSynced != null) {
      await onSettingsSynced!();
    }
  }
}
