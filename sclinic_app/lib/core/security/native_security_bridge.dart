import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sbs_erp_security/sbs_erp_security.dart' as shared;

export 'package:sbs_erp_security/sbs_erp_security.dart'
    show InMemoryNativeSecurityBridge, NativeSecurityBridge;

Future<String?> _pickClinicLicenseFile() async {
  final picked = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['slic', 'json', 'txt'],
  );
  return picked?.path;
}

/// Production native security bridge for SClinic:
/// - On Windows: backed by `security_bridge.cpp` (Win32 DPAPI, Registry, SMBIOS/WMI).
/// - On macOS / Linux / Android: backed by OS Keychain/Keystore (`FlutterSecureStorage`)
///   + AES-256-GCM wrapping and `FilePicker`.
class MethodChannelNativeSecurityBridge
    extends shared.MethodChannelNativeSecurityBridge {
  static const String _wrapStorageEntry = 'sclinic_os_wrap_key_v1';
  static const String _anchorEntryPrefix = 'sclinic_anchor_';
  static const String _channelId = 'com.suezat.sclinic/native_security';
  static const String _deriveLabel = 'sclinic:keychain:v1';

  MethodChannelNativeSecurityBridge([
    MethodChannel? channel,
    FlutterSecureStorage? secureStorage,
  ]) : super(
          channelName: _channelId,
          keychainWrapKey: _wrapStorageEntry,
          anchorKeyPrefix: _anchorEntryPrefix,
          keychainDeriveFallbackLabel: _deriveLabel,
          channel: channel,
          secureStorage: secureStorage,
          nonWindowsFilePicker: _pickClinicLicenseFile,
        );
}
