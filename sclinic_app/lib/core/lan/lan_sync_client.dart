// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../data/local/database.dart';
import '../security/hardware_fingerprint_service.dart';
import 'lan_delta_applier.dart';

/// Embedded LAN Peer Client (`WebSocket /lan/v1/ws` + cursor catch-up
/// `GET /lan/v1/events?after_seq=...`) (`SCL-T32`).
class LanSyncClient {
  LanSyncClient({
    required AppDatabase db,
    required LanDeltaApplier applier,
    HardwareFingerprintService? fingerprintService,
    Dio? dio,
  })  : _db = db,
        _applier = applier,
        _fingerprintService = fingerprintService,
        _dio = dio ?? Dio();

  final AppDatabase _db;
  final LanDeltaApplier _applier;
  final HardwareFingerprintService? _fingerprintService;
  final Dio _dio;

  WebSocket? _ws;
  StreamSubscription<dynamic>? _wsSub;
  String? _hubBaseUrl;
  String? _nodeId;
  String? _token;
  String? _hmacSecret;

  final StreamController<Map<String, dynamic>> _appliedEventsController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onEventApplied =>
      _appliedEventsController.stream;

  bool get isConnected => _ws != null;
  String? get nodeId => _nodeId;

  Future<({String nodeId, String token})> pairWithHub({
    required String hubBaseUrl,
    required String pin,
    required String nodeName,
  }) async {
    final normalized = _normalizeBaseUrl(hubBaseUrl);
    final hwFp = _fingerprintService != null
        ? (await _fingerprintService.collect()).primaryFingerprint
        : null;
    final res = await _dio.post<dynamic>(
      '$normalized/lan/v1/pair',
      data: {
        'pin': pin,
        'node_name': nodeName,
        'hw_fingerprint': ?hwFp,
      },
    );
    final data = Map<String, dynamic>.from(res.data as Map);
    final nodeId = data['lan_node_id'].toString();
    final token = data['lan_node_token'].toString();
    _hubBaseUrl = normalized;
    _nodeId = nodeId;
    _token = token;
    _hmacSecret = data['hmac_secret']?.toString();
    return (nodeId: nodeId, token: token);
  }

  Future<void> connect({
    required String hubBaseUrl,
    required String nodeId,
    required String token,
    String? hmacSecret,
  }) async {
    _hubBaseUrl = _normalizeBaseUrl(hubBaseUrl);
    _nodeId = nodeId;
    _token = token;
    if (hmacSecret != null && hmacSecret.isNotEmpty) {
      _hmacSecret = hmacSecret;
    }

    final wsUrl = _hubBaseUrl!
        .replaceFirst('http://', 'ws://')
        .replaceFirst('https://', 'wss://');
    _ws = await WebSocket.connect(
      '$wsUrl/lan/v1/ws',
      headers: {'Authorization': 'Bearer $token'},
    );
    _wsSub = _ws!.listen((raw) async {
      try {
        final event =
            Map<String, dynamic>.from(jsonDecode(raw.toString()) as Map);
        final applied = await _applier.applyEvent(event);
        if (applied) {
          _appliedEventsController.add(event);
        }
      } catch (_) {}
    });

    await catchUpFromCursor();
  }

  Future<int> catchUpFromCursor() async {
    if (_hubBaseUrl == null || _token == null) return 0;
    final lastSeqStr = await _db.syncDao.getSyncState('lan_last_seq');
    final afterSeq = int.tryParse(lastSeqStr ?? '0') ?? 0;

    final res = await _dio.get<dynamic>(
      '$_hubBaseUrl/lan/v1/events',
      queryParameters: {'after_seq': afterSeq},
      options: Options(headers: {'Authorization': 'Bearer $_token'}),
    );
    final data = Map<String, dynamic>.from(res.data as Map);
    final events = (data['events'] as List?) ?? const [];

    var appliedCount = 0;
    for (final raw in events) {
      final event = Map<String, dynamic>.from(raw as Map);
      final applied = await _applier.applyEvent(event);
      if (applied) {
        appliedCount++;
        _appliedEventsController.add(event);
      }
    }
    return appliedCount;
  }

  Future<int?> pushEvent(Map<String, dynamic> event) async {
    if (_hubBaseUrl == null || _token == null) return null;
    final encodedBody = jsonEncode(event);
    final headers = <String, dynamic>{
      'Authorization': 'Bearer $_token',
      'Content-Type': 'application/json',
    };
    if (_hmacSecret != null && _hmacSecret!.isNotEmpty) {
      headers['X-Lan-Signature'] = Hmac(sha256, utf8.encode(_hmacSecret!))
          .convert(utf8.encode(encodedBody))
          .toString();
    }
    final res = await _dio.post<dynamic>(
      '$_hubBaseUrl/lan/v1/events',
      data: encodedBody,
      options: Options(headers: headers),
    );
    final data = Map<String, dynamic>.from(res.data as Map);
    return (data['master_seq_id'] as num?)?.toInt();
  }

  Future<void> disconnect() async {
    await _wsSub?.cancel();
    _wsSub = null;
    await _ws?.close();
    _ws = null;
  }

  Future<void> dispose() async {
    await disconnect();
    await _appliedEventsController.close();
  }

  String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}
