// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../data/local/database.dart';
import '../security/license_policy_guard.dart';
import 'lan_delta_applier.dart';

/// Embedded LAN Master Hub Server (`dart:io` HTTP + WebSocket `/lan/v1/ws`
/// on port `8585` + UDP discovery beacon on `8586`) (`SCL-T32`).
class LanSyncServer {
  LanSyncServer({
    required AppDatabase db,
    required LanDeltaApplier applier,
    LicensePolicyGuard? licenseGuard,
    Uuid? uuid,
  })  : _db = db,
        _applier = applier,
        _licenseGuard = licenseGuard,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final LanDeltaApplier _applier;
  final LicensePolicyGuard? _licenseGuard;
  final Uuid _uuid;

  HttpServer? _httpServer;
  RawDatagramSocket? _udpSocket;
  Timer? _beaconTimer;

  final List<WebSocket> _wsClients = [];
  final Map<String, ({String nodeId, String hmacSecret})> _pairedTokens = {};
  final Map<String, ({int failures, DateTime windowStart})>
      _pairFailuresByIp = {};

  static const int _maxPairFailuresPerWindow = 5;
  static const Duration _pairFailureWindow = Duration(minutes: 5);

  static bool _constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) return false;
    var diff = 0;
    for (var i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  String? _activePin;
  DateTime? _pinExpiresAt;

  int? get boundPort => _httpServer?.port;
  bool get isRunning => _httpServer != null;
  int get connectedPeerCount => _wsClients.length;
  String? get currentPin => _activePin;

  /// Generates a 6-digit Pairing PIN valid for 10 minutes.
  String generatePairingPin() {
    final rng = Random.secure();
    final pin = (100000 + rng.nextInt(900000)).toString();
    _activePin = pin;
    _pinExpiresAt = DateTime.now().add(const Duration(minutes: 10));
    return pin;
  }

  /// Starts the embedded HTTP + WebSocket server and optional UDP beacon.
  Future<int> start({
    int port = 8585,
    bool enableUdpBeacon = false,
    String centerName = 'S-Clinic Hub',
  }) async {
    if (_httpServer != null) return _httpServer!.port;

    final savedNodes = await (_db.select(_db.lanPairedNodes)
          ..where((n) => n.isRevoked.equals(false)))
        .get();
    _pairedTokens.clear();
    for (final node in savedNodes) {
      _pairedTokens[node.tokenHash] = (
        nodeId: node.nodeId,
        hmacSecret: node.hmacSecret,
      );
    }

    _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _httpServer!.listen(_handleRequest);

    if (enableUdpBeacon) {
      try {
        _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        _udpSocket!.broadcastEnabled = true;
        _beaconTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          final msg = jsonEncode({
            'center_name': centerName,
            'port': _httpServer?.port ?? port,
          });
          _udpSocket?.send(
            utf8.encode(msg),
            InternetAddress('255.255.255.255'),
            8586,
          );
        });
      } catch (_) {}
    }

    return _httpServer!.port;
  }

  Future<void> stop() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    for (final ws in List<WebSocket>.from(_wsClients)) {
      await ws.close();
    }
    _wsClients.clear();
    await _httpServer?.close(force: true);
    _httpServer = null;
  }

  Future<int> publishMasterEvent({
    required String originNodeId,
    required String entityType,
    required String entityUuid,
    required String operation,
    required Map<String, dynamic> payload,
    String? eventUuid,
  }) async {
    final uuid = eventUuid ?? _uuid.v4();
    final seqId = await _db.into(_db.lanSyncEvents).insert(
          LanSyncEventsCompanion.insert(
            eventUuid: uuid,
            originNodeId: originNodeId,
            entityType: entityType,
            entityUuid: entityUuid,
            operation: operation,
            payloadJson: jsonEncode(payload),
            isSyncedToMaster: const Value(true),
          ),
        );

    final broadcastJson = jsonEncode({
      'master_seq_id': seqId,
      'event_uuid': uuid,
      'origin_node_id': originNodeId,
      'entity_type': entityType,
      'entity_uuid': entityUuid,
      'operation': operation,
      'payload': payload,
    });

    for (final ws in List<WebSocket>.from(_wsClients)) {
      try {
        ws.add(broadcastJson);
      } catch (_) {
        _wsClients.remove(ws);
      }
    }

    return seqId;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final path = req.uri.path;

    if (path == '/lan/v1/pair' && req.method == 'POST') {
      await _handlePair(req);
      return;
    }

    if (!_isAuthorized(req)) {
      req.response.statusCode = HttpStatus.unauthorized;
      req.response.write(jsonEncode({'error': 'Unauthorized'}));
      await req.response.close();
      return;
    }

    if (path == '/lan/v1/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      final ws = await WebSocketTransformer.upgrade(req);
      _wsClients.add(ws);
      ws.listen(
        (_) {},
        onDone: () => _wsClients.remove(ws),
        onError: (_) => _wsClients.remove(ws),
      );
      return;
    }

    if (path == '/lan/v1/events' && req.method == 'GET') {
      await _handleGetEvents(req);
      return;
    }

    if (path == '/lan/v1/events' && req.method == 'POST') {
      await _handlePostEvent(req);
      return;
    }

    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  bool _isAuthorized(HttpRequest req) {
    final token = _extractBearerToken(req);
    if (token == null || token.isEmpty) return false;
    final hash = sha256.convert(utf8.encode(token)).toString();
    return _pairedTokens.containsKey(hash);
  }

  String? _extractBearerToken(HttpRequest req) {
    final auth = req.headers.value(HttpHeaders.authorizationHeader);
    if (auth != null && auth.startsWith('Bearer ')) {
      return auth.substring(7).trim();
    }
    return null;
  }

  Future<void> _handlePair(HttpRequest req) async {
    final remoteIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';
    final now = DateTime.now();
    final priorFailure = _pairFailuresByIp[remoteIp];
    if (priorFailure != null) {
      if (now.difference(priorFailure.windowStart) > _pairFailureWindow) {
        _pairFailuresByIp.remove(remoteIp);
      } else if (priorFailure.failures >= _maxPairFailuresPerWindow) {
        req.response.statusCode = HttpStatus.tooManyRequests;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'error': 'Too many failed pairing attempts'}));
        await req.response.close();
        return;
      }
    }

    final bodyStr = await utf8.decoder.bind(req).join();
    final body = Map<String, dynamic>.from(jsonDecode(bodyStr) as Map);
    final pin = body['pin']?.toString() ?? '';
    final nodeName = body['node_name']?.toString() ?? 'CLIENT-NODE';
    final hwFingerprint = body['hw_fingerprint']?.toString() ?? 'UNKNOWN-HW';

    if (_activePin == null ||
        _pinExpiresAt == null ||
        DateTime.now().isAfter(_pinExpiresAt!) ||
        !_constantTimeEquals(pin, _activePin!)) {
      final prev = _pairFailuresByIp[remoteIp];
      if (prev == null ||
          now.difference(prev.windowStart) > _pairFailureWindow) {
        _pairFailuresByIp[remoteIp] = (failures: 1, windowStart: now);
      } else {
        _pairFailuresByIp[remoteIp] = (
          failures: prev.failures + 1,
          windowStart: prev.windowStart,
        );
      }
      req.response.statusCode = HttpStatus.forbidden;
      req.response.write(jsonEncode({'error': 'Invalid or expired PIN'}));
      await req.response.close();
      return;
    }

    _pairFailuresByIp.remove(remoteIp);

    try {
      await _licenseGuard?.assertCanPairLanNode(_pairedTokens.length);
    } on LicenseRestrictedException catch (e) {
      req.response.statusCode = HttpStatus.forbidden;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'error': e.message, 'code': e.status.name}));
      await req.response.close();
      return;
    }

    final nodeId = 'NODE-${nodeName.toUpperCase()}-${_uuid.v4().substring(0, 6)}';
    final token = _uuid.v4();
    final tokenHash = sha256.convert(utf8.encode(token)).toString();
    final hmacSecret = '${_uuid.v4()}${_uuid.v4()}'.replaceAll('-', '');

    await _db.into(_db.lanPairedNodes).insert(
          LanPairedNodesCompanion.insert(
            nodeId: nodeId,
            nodeName: nodeName,
            hwFingerprint: hwFingerprint,
            tokenHash: tokenHash,
            hmacSecret: hmacSecret,
          ),
        );
    _pairedTokens[tokenHash] = (nodeId: nodeId, hmacSecret: hmacSecret);

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType.json;
    req.response.write(
      jsonEncode({
        'lan_node_id': nodeId,
        'lan_node_token': token,
        'hmac_secret': hmacSecret,
      }),
    );
    await req.response.close();
  }

  Future<void> _handleGetEvents(HttpRequest req) async {
    final afterSeq =
        int.tryParse(req.uri.queryParameters['after_seq'] ?? '0') ?? 0;

    final rows = await (_db.select(_db.lanSyncEvents)
          ..where((e) => e.seqId.isBiggerThanValue(afterSeq))
          ..orderBy([(e) => OrderingTerm.asc(e.seqId)]))
        .get();

    final events = rows
        .map(
          (r) => {
            'master_seq_id': r.seqId,
            'event_uuid': r.eventUuid,
            'origin_node_id': r.originNodeId,
            'entity_type': r.entityType,
            'entity_uuid': r.entityUuid,
            'operation': r.operation,
            'payload': jsonDecode(r.payloadJson),
          },
        )
        .toList();

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({'events': events}));
    await req.response.close();
  }

  Future<void> _handlePostEvent(HttpRequest req) async {
    final bodyStr = await utf8.decoder.bind(req).join();
    final token = _extractBearerToken(req);
    final tokenHash =
        token != null ? sha256.convert(utf8.encode(token)).toString() : '';
    final paired = _pairedTokens[tokenHash];
    final sigHeader = req.headers.value('x-lan-signature')?.trim() ?? '';
    if (paired == null || sigHeader.isEmpty) {
      req.response.statusCode = HttpStatus.unauthorized;
      req.response.write(jsonEncode({'error': 'Missing LAN HMAC signature'}));
      await req.response.close();
      return;
    }
    final expectedSig = Hmac(sha256, utf8.encode(paired.hmacSecret))
        .convert(utf8.encode(bodyStr))
        .toString();
    if (!_constantTimeEquals(sigHeader, expectedSig)) {
      req.response.statusCode = HttpStatus.unauthorized;
      req.response.write(jsonEncode({'error': 'Invalid LAN HMAC signature'}));
      await req.response.close();
      return;
    }

    final event = Map<String, dynamic>.from(jsonDecode(bodyStr) as Map);
    final eventUuid = event['event_uuid']?.toString() ?? _uuid.v4();
    final originNodeId = event['origin_node_id']?.toString() ?? 'CLIENT';
    final entityType = event['entity_type']?.toString() ?? '';
    final entityUuid = event['entity_uuid']?.toString() ?? '';
    final operation = event['operation']?.toString() ?? 'upsert';
    final payload = event['payload'] is Map
        ? Map<String, dynamic>.from(event['payload'] as Map)
        : <String, dynamic>{};

    await _applier.applyEvent({
      'event_uuid': eventUuid,
      'origin_node_id': originNodeId,
      'entity_type': entityType,
      'entity_uuid': entityUuid,
      'operation': operation,
      'payload': payload,
    });

    final existing = await (_db.select(_db.lanSyncEvents)
          ..where((e) => e.eventUuid.equals(eventUuid)))
        .getSingle();

    final broadcastJson = jsonEncode({
      'master_seq_id': existing.seqId,
      'event_uuid': eventUuid,
      'origin_node_id': originNodeId,
      'entity_type': entityType,
      'entity_uuid': entityUuid,
      'operation': operation,
      'payload': payload,
    });

    for (final ws in List<WebSocket>.from(_wsClients)) {
      try {
        ws.add(broadcastJson);
      } catch (_) {
        _wsClients.remove(ws);
      }
    }

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({'master_seq_id': existing.seqId}));
    await req.response.close();
  }
}
