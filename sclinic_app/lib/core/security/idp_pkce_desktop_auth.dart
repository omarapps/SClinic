import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'license_api_client.dart';

class IdpPkceAuthCodeResult {
  const IdpPkceAuthCodeResult({
    required this.code,
    required this.codeVerifier,
    required this.redirectUri,
  });

  final String code;
  final String codeVerifier;
  final String redirectUri;
}

class IdpPkcePair {
  const IdpPkcePair({
    required this.codeVerifier,
    required this.codeChallenge,
    required this.state,
  });

  final String codeVerifier;
  final String codeChallenge;
  final String state;
}

typedef BrowserLauncher = Future<void> Function(Uri uri);

/// Handles desktop OAuth2 Authorization Code + PKCE login directly against
/// `SuezatIdP` (`https://auth.suezat.com/oauth/authorize`) via a local
/// loopback callback listener on `127.0.0.1:48321..48323`.
class IdpPkceDesktopAuth {
  IdpPkceDesktopAuth({
    BrowserLauncher? browserLauncher,
    List<int>? candidatePorts,
  })  : _browserLauncher = browserLauncher ?? _defaultBrowserLauncher,
        _candidatePorts = candidatePorts ?? defaultPorts;

  static const List<int> defaultPorts = [48321, 48322, 48323];

  final BrowserLauncher _browserLauncher;
  final List<int> _candidatePorts;

  HttpServer? _activeServer;
  Completer<IdpPkceAuthCodeResult>? _activeCompleter;

  static IdpPkcePair generatePkcePair() {
    final rng = Random.secure();
    final verifierBytes = List<int>.generate(48, (_) => rng.nextInt(256));
    final stateBytes = List<int>.generate(24, (_) => rng.nextInt(256));

    final codeVerifier = _base64UrlNoPad(verifierBytes);
    final challengeDigest = sha256.convert(utf8.encode(codeVerifier)).bytes;
    final codeChallenge = _base64UrlNoPad(challengeDigest);
    final state = _base64UrlNoPad(stateBytes);

    return IdpPkcePair(
      codeVerifier: codeVerifier,
      codeChallenge: codeChallenge,
      state: state,
    );
  }

  Future<IdpPkceAuthCodeResult> authenticate({
    required String authorizeUrl,
    required String clientId,
    required String scope,
    bool promptRegister = false,
    void Function(Uri authorizeUri)? onAuthorizeUriReady,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    await cancel(silent: true);

    HttpServer? server;
    int? boundPort;
    for (final port in _candidatePorts) {
      try {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
        boundPort = port;
        break;
      } on SocketException {
        continue;
      }
    }

    if (server == null || boundPort == null) {
      throw const LicenseApiException(
        'تعذر فتح منفذ محلي (48321-48323) لاستقبال رد تسجيل الدخول من SuezatIdP.',
      );
    }

    final redirectUri = 'http://127.0.0.1:$boundPort/callback';
    final pair = generatePkcePair();
    final completer = Completer<IdpPkceAuthCodeResult>();
    _activeServer = server;
    _activeCompleter = completer;

    final queryParams = <String, String>{
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': scope,
      'state': pair.state,
      'code_challenge': pair.codeChallenge,
      'code_challenge_method': 'S256',
      if (promptRegister) 'prompt': 'register',
    };

    final authUri = Uri.parse(authorizeUrl).replace(queryParameters: queryParams);
    onAuthorizeUriReady?.call(authUri);

    server.listen(
      (HttpRequest request) async {
        if (request.uri.path != '/callback') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }

        final params = request.uri.queryParameters;
        final error = params['error'];
        final errorDesc = params['error_description'];
        final code = params['code'];
        final state = params['state'];

        if (error != null && error.isNotEmpty) {
          await _writeHtmlResponse(
            request.response,
            HttpStatus.badRequest,
            title: 'تعذر إتمام تسجيل الدخول',
            message: errorDesc?.isNotEmpty == true ? errorDesc! : error,
            isError: true,
          );
          if (!completer.isCompleted) {
            completer.completeError(
              LicenseApiException(errorDesc ?? 'تم رفض طلب تسجيل الدخول: $error'),
            );
          }
          await _cleanupServer();
          return;
        }

        if (code == null || code.isEmpty || state != pair.state) {
          await _writeHtmlResponse(
            request.response,
            HttpStatus.badRequest,
            title: 'استجابة غير صالحة',
            message: 'رمز التحقق غير مكتمل أو لا يطابق جلسة تسجيل الدخول.',
            isError: true,
          );
          if (!completer.isCompleted) {
            completer.completeError(
              const LicenseApiException('فشل التحقق من استجابة SuezatIdP (OAuth state mismatch).'),
            );
          }
          await _cleanupServer();
          return;
        }

        await _writeHtmlResponse(
          request.response,
          HttpStatus.ok,
          title: 'تم تسجيل الدخول بنجاح',
          message: 'تم ربط حساب SuezatIdP — يمكنك الآن إغلاق هذه الصفحة والعودة إلى برنامج SClinic.',
          isError: false,
        );
        if (!completer.isCompleted) {
          completer.complete(
            IdpPkceAuthCodeResult(
              code: code,
              codeVerifier: pair.codeVerifier,
              redirectUri: redirectUri,
            ),
          );
        }
        await _cleanupServer();
      },
      onError: (Object err) async {
        if (!completer.isCompleted) {
          completer.completeError(LicenseApiException('خطأ في استقبال رد المتصفح: $err'));
        }
        await _cleanupServer();
      },
    );

    try {
      await _browserLauncher(authUri);
    } catch (e) {
      await _cleanupServer();
      throw LicenseApiException('تعذر فتح المتصفح لصفحة SuezatIdP: $e');
    }

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () async {
          await _cleanupServer();
          throw const LicenseApiException(
            'انتهت مهلة انتظار تسجيل الدخول عبر المتصفح (5 دقائق).',
          );
        },
      );
    } finally {
      await _cleanupServer();
    }
  }

  Future<void> cancel({bool silent = false}) async {
    final completer = _activeCompleter;
    await _cleanupServer();
    if (!silent && completer != null && !completer.isCompleted) {
      completer.completeError(
        const LicenseApiException('تم إلغاء تسجيل الدخول عبر SuezatIdP.'),
      );
    }
  }

  Future<void> _cleanupServer() async {
    final srv = _activeServer;
    _activeServer = null;
    _activeCompleter = null;
    if (srv != null) {
      try {
        await srv.close(force: true);
      } catch (_) {
        // Ignore cleanup errors
      }
    }
  }

  static Future<void> _defaultBrowserLauncher(Uri uri) async {
    if (Platform.isWindows) {
      try {
        await Process.start('rundll32', ['url.dll,FileProtocolHandler', uri.toString()]);
      } catch (_) {
        await Process.start('explorer.exe', [uri.toString()]);
      }
    } else if (Platform.isMacOS) {
      await Process.start('open', [uri.toString()]);
    } else {
      await Process.start('xdg-open', [uri.toString()]);
    }
  }

  static Future<void> _writeHtmlResponse(
    HttpResponse response,
    int statusCode, {
    required String title,
    required String message,
    required bool isError,
  }) async {
    final accent = isError ? '#DC2626' : '#059669';
    final html = '''
<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <title>SuezatIdP — SClinic</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; background: #0f172a; color: #0f172a; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; }
    .card { background: #fff; border-radius: 16px; padding: 32px; max-width: 440px; text-align: center; box-shadow: 0 20px 50px rgba(0,0,0,.35); }
    h1 { color: $accent; font-size: 20px; margin: 0 0 12px; }
    p { color: #475569; font-size: 14px; line-height: 1.7; margin: 0; }
  </style>
</head>
<body>
  <div class="card">
    <h1>$title</h1>
    <p>$message</p>
  </div>
</body>
</html>
''';
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.html;
    response.write(html);
    await response.close();
  }

  static String _base64UrlNoPad(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');
}

