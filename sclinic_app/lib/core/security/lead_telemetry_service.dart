// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'hardware_fingerprint_service.dart';
import 'license_api_client.dart';

class TrialLeadProfile {
  const TrialLeadProfile({
    required this.organizationName,
    required this.email,
    required this.phone,
    required this.expectedDevices,
    required this.synced,
    this.lastAttemptUtc,
  });

  final String organizationName;
  final String email;
  final String phone;
  final int expectedDevices;
  final bool synced;
  final DateTime? lastAttemptUtc;

  Map<String, dynamic> toJson() => {
        'organization_name': organizationName,
        'email': email,
        'phone': phone,
        'expected_devices': expectedDevices,
        'synced': synced,
        'last_attempt_utc': lastAttemptUtc?.toIso8601String(),
      };

  static TrialLeadProfile? fromJson(Map<String, dynamic> map) {
    final org = map['organization_name']?.toString().trim() ?? '';
    final email = map['email']?.toString().trim() ?? '';
    final phone = map['phone']?.toString().trim() ?? '';
    if (org.isEmpty) return null;
    return TrialLeadProfile(
      organizationName: org,
      email: email,
      phone: phone,
      expectedDevices: (map['expected_devices'] as num?)?.toInt() ?? 1,
      synced: map['synced'] == true,
      lastAttemptUtc: map['last_attempt_utc'] != null
          ? DateTime.tryParse(map['last_attempt_utc'].toString())?.toUtc()
          : null,
    );
  }
}

/// Captures trial onboarding contact details (`organization_name`, `email`,
/// `phone`, `expected_devices`) locally and syncs them silently in the background
/// to `https://activation.suezat.com/central/v1/licensing/sclinic/leads`
/// for marketing follow-up. Automatically retries at boot if previously offline.
class LeadTelemetryService {
  LeadTelemetryService({
    required String dataDirPath,
    required LicenseApiClient apiClient,
    required HardwareFingerprintService fingerprintService,
    String defaultServerBaseUrl = 'https://activation.suezat.com',
    String appVersion = '1.0.0',
  })  : _dataDirPath = dataDirPath,
        _apiClient = apiClient,
        _fingerprintService = fingerprintService,
        _defaultServerBaseUrl = defaultServerBaseUrl,
        _appVersion = appVersion;

  static const String _fileName = 'trial_profile.json';

  final String _dataDirPath;
  final LicenseApiClient _apiClient;
  final HardwareFingerprintService _fingerprintService;
  final String _defaultServerBaseUrl;
  final String _appVersion;

  File get _profileFile => File(p.join(_dataDirPath, _fileName));

  Future<TrialLeadProfile?> readProfile() async {
    try {
      if (!await _profileFile.exists()) return null;
      final raw = await _profileFile.readAsString();
      if (raw.trim().isEmpty) return null;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return TrialLeadProfile.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasProfile() async => (await readProfile()) != null;

  Future<void> saveProfileLocally(TrialLeadProfile profile) async {
    try {
      if (!await _profileFile.parent.exists()) {
        await _profileFile.parent.create(recursive: true);
      }
      await _profileFile.writeAsString(jsonEncode(profile.toJson()));
    } catch (_) {
      // Non-fatal in restricted sandboxes.
    }
  }

  /// Saves the profile immediately so trial starts offline without waiting, then
  /// fires a silent background HTTP request to `activation.suezat.com`.
  Future<void> saveAndSyncInBackground({
    required String organizationName,
    required String email,
    required String phone,
    required int expectedDevices,
    String? serverBaseUrl,
  }) async {
    final profile = TrialLeadProfile(
      organizationName: organizationName.trim(),
      email: email.trim(),
      phone: phone.trim(),
      expectedDevices: expectedDevices < 1 ? 1 : expectedDevices,
      synced: false,
      lastAttemptUtc: DateTime.now().toUtc(),
    );
    await saveProfileLocally(profile);
    unawaited(_syncProfile(profile, serverBaseUrl: serverBaseUrl));
  }

  /// Called silently at app startup so offline trials get synced once internet returns.
  void retryPendingSyncInBackground({String? serverBaseUrl}) {
    unawaited(() async {
      final profile = await readProfile();
      if (profile == null || profile.synced) return;
      if (profile.email.isEmpty || profile.phone.isEmpty) return;
      await _syncProfile(profile, serverBaseUrl: serverBaseUrl);
    }());
  }

  Future<void> _syncProfile(
    TrialLeadProfile profile, {
    String? serverBaseUrl,
  }) async {
    try {
      final hw = await _fingerprintService.collect();
      final baseUrl = (serverBaseUrl != null && serverBaseUrl.trim().isNotEmpty)
          ? serverBaseUrl.trim()
          : _defaultServerBaseUrl;

      await _apiClient.submitLead(
        serverBaseUrl: baseUrl,
        organizationName: profile.organizationName,
        email: profile.email,
        phone: profile.phone,
        expectedDevices: profile.expectedDevices,
        hwMbUuid: hw.components[HardwareSlot.mbUuid],
        hwFingerprint: hw.primaryFingerprint,
        appVersion: _appVersion,
      );

      await saveProfileLocally(
        TrialLeadProfile(
          organizationName: profile.organizationName,
          email: profile.email,
          phone: profile.phone,
          expectedDevices: profile.expectedDevices,
          synced: true,
          lastAttemptUtc: DateTime.now().toUtc(),
        ),
      );
    } catch (_) {
      // Stay completely silent — will retry automatically on next app boot.
    }
  }
}

