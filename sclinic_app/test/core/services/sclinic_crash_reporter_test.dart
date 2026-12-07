import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/services/sclinic_crash_reporter.dart';

class _CapturedRequest {
  _CapturedRequest(this.path, this.headers, this.body);
  final String path;
  final Map<String, dynamic> headers;
  final Map<String, dynamic> body;
}

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter({this.shouldThrow = false});

  final bool shouldThrow;
  final List<_CapturedRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (shouldThrow) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'Simulated offline failure',
      );
    }

    requests.add(
      _CapturedRequest(
        options.path,
        Map<String, dynamic>.from(options.headers),
        Map<String, dynamic>.from(options.data as Map),
      ),
    );

    final bytes = utf8.encode(jsonEncode({'status': 'recorded'}));
    return ResponseBody.fromBytes(
      bytes,
      201,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('SClinicCrashReporter sends X-App-Id sclinic and scrubs secrets', () async {
    final adapter = _FakeHttpClientAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://auth.suezat.test'))
      ..httpClientAdapter = adapter;

    final reporter = SClinicCrashReporter(
      appVersion: '1.0.0',
      appBuild: 1,
      deviceId: 'SCL-PC-01',
      readAccessToken: () async => 'secret-bearer-jwt',
      customDio: dio,
    );

    await reporter.recordError(
      StateError('Vault error'),
      StackTrace.current,
      isFatal: true,
      route: 'op:sqlcipher_unlock',
      context: {
        'operation': 'sqlcipher_unlock',
        'dek': 'deadbeef',
        'recovery_key': 'REC-123',
        'clinic': 'Main',
      },
    );

    expect(adapter.requests, hasLength(1));
    final req = adapter.requests.single;
    expect(req.path, '/api/mobile/crash-reports');
    expect(req.headers['X-App-Id'], 'sclinic');
    expect(req.headers['X-Device-Id'], 'SCL-PC-01');
    expect(req.headers['Authorization'], 'Bearer secret-bearer-jwt');
    expect(req.body['is_fatal'], isTrue);
    final ctx = req.body['context'] as Map<String, dynamic>;
    expect(ctx['operation'], 'sqlcipher_unlock');
    expect(ctx['clinic'], 'Main');
    expect(ctx['dek'], '<redacted>');
    expect(ctx['recovery_key'], '<redacted>');
  });

  test('SClinicCrashReporter deduplicates within window and caps at 10', () async {
    final adapter = _FakeHttpClientAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://auth.suezat.test'))
      ..httpClientAdapter = adapter;

    final reporter = SClinicCrashReporter(customDio: dio);

    await reporter.recordError(ArgumentError('Same error'), null, route: 'r1');
    await reporter.recordError(ArgumentError('Same error'), null, route: 'r1');
    expect(adapter.requests, hasLength(1));

    for (var i = 0; i < 15; i++) {
      await reporter.recordError(ArgumentError('Err #$i'), null, route: 'r$i');
    }
    expect(adapter.requests, hasLength(SClinicCrashReporter.maxReportsPerSession));
  });

  test('SClinicCrashReporter swallows network failures silently', () async {
    final adapter = _FakeHttpClientAdapter(shouldThrow: true);
    final dio = Dio(BaseOptions(baseUrl: 'https://auth.suezat.test'))
      ..httpClientAdapter = adapter;

    final reporter = SClinicCrashReporter(customDio: dio);
    await reporter.recordError(Exception('Offline crash'), null);
    expect(adapter.requests, isEmpty);
  });
}
