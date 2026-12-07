import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/updates/app_update_models.dart';
import 'package:sclinic_app/core/updates/app_update_service.dart';

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  int downloadCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (options.uri.path.endsWith('.exe')) {
      downloadCount++;
    }
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

String _sha256Bytes(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sclinic_update_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('verifies valid Ed25519 manifest signature, rejects tampered hash before download, and enforces requireSignedManifest', () async {
    final installerBytes = utf8.encode('SCLINIC-SIGNED-BINARY');
    final installerSha = _sha256Bytes(installerBytes);
    const version = '1.0.2';
    const build = 3;
    const downloadUrl =
        'https://downloads.suezat.com/apps/sclinic/windows/v1.0.2+3/SClinic_ERP_Setup_v1.0.2.exe';

    final ed = Ed25519();
    final keyPair = await ed.newKeyPair();
    final pubKey = await keyPair.extractPublicKey();
    final pubB64 = base64Encode(pubKey.bytes);
    final canonical = 'v1|sclinic|windows|$version|$build|$installerSha|$downloadUrl';
    final sig = await ed.sign(utf8.encode(canonical), keyPair: keyPair);
    final sigB64 = base64Encode(sig.bytes);

    final validSignedJson = jsonEncode({
      'product': 'sclinic',
      'platform': 'windows',
      'version': version,
      'build': build,
      'filename': 'SClinic_ERP_Setup_v1.0.2.exe',
      'size_bytes': installerBytes.length,
      'sha256': installerSha,
      'download_url': downloadUrl,
      'signature_key_id': 1,
      'signature_ed25519': sigB64,
    });

    final adapterValid = _FakeHttpAdapter((options) async {
      if (options.uri.path.endsWith('latest.json')) {
        return ResponseBody.fromString(validSignedJson, 200);
      }
      return ResponseBody.fromBytes(installerBytes, 200);
    });
    final serviceValid = AppUpdateService(
      dio: Dio()..httpClientAdapter = adapterValid,
      updatesDirOverride: tempDir,
      currentVersionProvider: () async =>
          const AppVersionInfo(version: '1.0.0', build: 1),
      isWindowsPlatform: () => true,
      signingPublicKeysBase64: {1: pubB64},
      requireSignedManifest: true,
    );
    final res = await serviceValid.checkAndStageInBackground();
    expect(res.stagedUpdate, isNotNull);
    expect(adapterValid.downloadCount, 1);

    final tamperedJson = jsonEncode({
      'product': 'sclinic',
      'platform': 'windows',
      'version': version,
      'build': build,
      'filename': 'SClinic_ERP_Setup_v1.0.2.exe',
      'size_bytes': installerBytes.length,
      'sha256': 'e'.padRight(64, 'e'),
      'download_url': downloadUrl,
      'signature_key_id': 1,
      'signature_ed25519': sigB64,
    });
    final adapterTampered = _FakeHttpAdapter((options) async {
      if (options.uri.path.endsWith('latest.json')) {
        return ResponseBody.fromString(tamperedJson, 200);
      }
      return ResponseBody.fromBytes(installerBytes, 200);
    });
    final serviceTampered = AppUpdateService(
      dio: Dio()..httpClientAdapter = adapterTampered,
      updatesDirOverride: tempDir,
      currentVersionProvider: () async =>
          const AppVersionInfo(version: '1.0.0', build: 1),
      isWindowsPlatform: () => true,
      signingPublicKeysBase64: {1: pubB64},
      requireSignedManifest: true,
    );
    await expectLater(
      serviceTampered.checkAndStageInBackground(),
      throwsA(isA<AppUpdateException>()),
    );
    expect(adapterTampered.downloadCount, 0);

    final unsignedJson = jsonEncode({
      'product': 'sclinic',
      'platform': 'windows',
      'version': '1.0.3',
      'build': 4,
      'filename': 'SClinic_ERP_Setup_v1.0.3.exe',
      'size_bytes': installerBytes.length,
      'sha256': installerSha,
      'download_url': downloadUrl,
    });
    final adapterUnsigned = _FakeHttpAdapter((options) async {
      if (options.uri.path.endsWith('latest.json')) {
        return ResponseBody.fromString(unsignedJson, 200);
      }
      return ResponseBody.fromBytes(installerBytes, 200);
    });
    final serviceStrict = AppUpdateService(
      dio: Dio()..httpClientAdapter = adapterUnsigned,
      updatesDirOverride: tempDir,
      currentVersionProvider: () async =>
          const AppVersionInfo(version: '1.0.0', build: 1),
      isWindowsPlatform: () => true,
      signingPublicKeysBase64: {1: pubB64},
      requireSignedManifest: true,
    );
    await expectLater(
      serviceStrict.checkAndStageInBackground(),
      throwsA(isA<AppUpdateException>()),
    );
    expect(adapterUnsigned.downloadCount, 0);
  });
}
