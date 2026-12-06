import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class EdgeDeviceHardwareInfo {
  const EdgeDeviceHardwareInfo({
    required this.fingerprint,
    required this.hostname,
    this.serial,
  });

  final String fingerprint;
  final String hostname;
  final String? serial;
}

class EdgeDeviceIdentity {
  EdgeDeviceIdentity({
    DeviceInfoPlugin? deviceInfo,
    Future<SharedPreferences> Function()? prefsProvider,
    Future<EdgeDeviceHardwareInfo> Function()? collectorOverride,
  })  : _deviceInfo = deviceInfo ?? DeviceInfoPlugin(),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _collectorOverride = collectorOverride;

  final DeviceInfoPlugin _deviceInfo;
  final Future<SharedPreferences> Function() _prefsProvider;
  final Future<EdgeDeviceHardwareInfo> Function()? _collectorOverride;

  static const _installIdKey = 'sbs_edge_install_uuid';

  Future<EdgeDeviceHardwareInfo> collect() async {
    if (_collectorOverride != null) {
      return _collectorOverride();
    }
    final prefs = await _prefsProvider();
    var installId = prefs.getString(_installIdKey);
    if (installId == null || installId.isEmpty) {
      installId = const Uuid().v4();
      await prefs.setString(_installIdKey, installId);
    }

    String hostname = 'edge-terminal';
    String? serial;
    String rawIdentity = installId;

    if (!kIsWeb) {
      try {
        hostname = Platform.localHostname;
      } catch (_) {}

      try {
        if (Platform.isWindows) {
          final info = await _deviceInfo.windowsInfo;
          hostname = info.computerName.isNotEmpty ? info.computerName : hostname;
          serial = info.deviceId.isNotEmpty ? info.deviceId : null;
          rawIdentity = '${info.computerName}|${info.deviceId}|$installId';
        } else if (Platform.isAndroid) {
          final info = await _deviceInfo.androidInfo;
          hostname = info.model;
          serial = info.id;
          rawIdentity = '${info.brand}|${info.model}|${info.id}|$installId';
        } else if (Platform.isIOS) {
          final info = await _deviceInfo.iosInfo;
          hostname = info.name;
          serial = info.identifierForVendor;
          rawIdentity = '${info.name}|${info.identifierForVendor}|$installId';
        } else if (Platform.isLinux) {
          final info = await _deviceInfo.linuxInfo;
          hostname = info.prettyName;
          serial = info.machineId;
          rawIdentity = '${info.machineId}|$installId';
        } else if (Platform.isMacOS) {
          final info = await _deviceInfo.macOsInfo;
          hostname = info.computerName;
          serial = info.systemGUID;
          rawIdentity = '${info.systemGUID}|$installId';
        }
      } catch (_) {}
    }

    final fingerprint = sha256.convert(utf8.encode(rawIdentity)).toString();
    return EdgeDeviceHardwareInfo(
      fingerprint: fingerprint,
      hostname: hostname,
      serial: serial,
    );
  }
}

