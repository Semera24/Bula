import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'authz.dart';
import 'command.dart';
import 'hub.dart';
import 'lan_client.dart';
import 'pairing.dart';

/// HTTPS (or plain HTTP in tests) + WebSocket server in front of a [Hub].
///
/// Routes:
///   GET  /v1/health             no auth; hub id, generation, seq, boot count,
///                               ready (false until the self-check passed)
///   POST /v1/commands           Bearer device token; body = command envelope
///   GET  /v1/stats              Bearer
///   GET  /v1/stream?after_seq=N Bearer; WebSocket of role-filtered events
///   POST /v1/join               a new phone joins with a code-bound proof
///                               (no token yet), or a paired phone (Bearer)
///                               adds a person with a code (pairing.dart)
class LanServer {
  LanServer._(this.hub, this._server, this.joins, this._pin, this._about);

  final Hub hub;
  final HttpServer _server;

  /// Codes the owner made; null: no phone can join through this server.
  final JoinCodes? joins;

  /// This server's certificate pin (SHA-256 of its DER), with TLS.
  final String? _pin;

  /// Extra facts a joining phone is told (the café's name and area).
  final Map<String, String> Function()? _about;
  final Set<WebSocket> _sockets = {};

  int get port => _server.port;

  /// True once the self-check passed and the boot was recorded.
  bool get ready => hub.ready;

  /// Binds, then proves the listener answers by fetching `/v1/health` over the
  /// real socket (TLS checked against [selfCheckPin] when [tls] is given), and
  /// only then records the boot. Until that point `/v1/health` says
  /// `ready:false` and every authenticated route answers 503 `not_ready`.
  /// If binding or the self-check fails nothing is recorded and the error is
  /// rethrown (finding F-7).
  static Future<LanServer> start(
    Hub hub, {
    Object address = '0.0.0.0',
    int port = 8443,
    SecurityContext? tls,
    String? selfCheckPin,
    Duration selfCheckLimit = const Duration(seconds: 10),
    JoinCodes? joins,
    Map<String, String> Function()? about,
  }) async {
    if (tls != null && selfCheckPin == null) {
      throw ArgumentError('selfCheckPin is required with tls');
    }
    final server = tls == null
        ? await HttpServer.bind(address, port, shared: false)
        : await HttpServer.bindSecure(address, port, tls);
    server.autoCompress = false;
    final lan = LanServer._(
      hub,
      server,
      joins,
      tls == null ? null : selfCheckPin,
      about,
    );
    server.listen((req) => unawaited(lan._handle(req)), onError: (Object _) {});
    try {
      await lan._selfCheck(address, tls != null, selfCheckPin, selfCheckLimit);
      hub.recordBoot();
    } catch (_) {
      await server.close(force: true);
      rethrow;
    }
    return lan;
  }

  Future<void> _selfCheck(
    Object address,
    bool secure,
    String? pin,
    Duration limit,
  ) async {
    final host = _selfCheckHost(address);
    final client = secure
        ? pinnedHttpClient(pin!, connectionTimeout: const Duration(seconds: 2))
        : (HttpClient()..connectionTimeout = const Duration(seconds: 2));
    final uri = Uri(
      scheme: secure ? 'https' : 'http',
      host: host,
      port: port,
      path: '/v1/health',
    );
    final watch = Stopwatch()..start();
    Object? last;
    try {
      while (watch.elapsed < limit) {
        try {
          final req = await client.getUrl(uri);
          final res = await req.close().timeout(const Duration(seconds: 2));
          final body = jsonDecode(await utf8.decodeStream(res));
          if (res.statusCode == 200 &&
              body is Map<String, Object?> &&
              body['hub_id'] == hub.hubId) {
            return;
          }
          last = 'unexpected health reply ${res.statusCode}';
        } on Object catch (e) {
          last = e;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } finally {
      client.close(force: true);
    }
    throw StateError('hub self-check failed: $last');
  }

  static String _selfCheckHost(Object address) {
    final a = address is InternetAddress
        ? address
        : InternetAddress.tryParse('$address');
    if (a == null) return '$address';
    if (a == InternetAddress.anyIPv4) return '127.0.0.1';
    if (a == InternetAddress.anyIPv6) return '::1';
    return a.address;
  }

  DeviceRecord? _auth(HttpRequest req) {
    final h = req.headers.value(HttpHeaders.authorizationHeader);
    if (h == null || !h.startsWith('Bearer ')) return null;
    return hub.deviceForToken(h.substring(7));
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/v1/health') {
        return await _json(req, 200, {
          'ok': true,
          'hub_id': hub.hubId,
          'writer_generation': hub.writerGeneration,
          'seq': hub.seq,
          'boot_count': hub.bootCount,
          'started_at': hub.startedAt.toIso8601String(),
          'ready': hub.ready,
        });
      }
      if (!hub.ready) {
        return await _json(req, 503, {'status': 'not_ready'});
      }
      if (req.method == 'POST' && path == '/v1/join') {
        return await _join(req);
      }
      final device = _auth(req);
      if (device == null) {
        return await _json(req, 401, {'status': 'unauthenticated'});
      }
      if (device.revoked) {
        return await _json(req, 403, {
          'status': CommandStatus.deviceRevoked.name,
        });
      }
      if (req.method == 'POST' && path == '/v1/commands') {
        final body = await utf8.decodeStream(req);
        final CommandEnvelope cmd;
        try {
          cmd = CommandEnvelope.fromJson(jsonDecode(body));
        } on FormatException catch (e) {
          return await _json(req, 400, {
            'status': 'invalid',
            'message': e.message,
          });
        }
        final result = hub.handle(cmd, authDevice: device);
        return await _json(req, result.httpStatus, result.toJson());
      }
      if (req.method == 'GET' && path == '/v1/snapshot') {
        return await _json(req, 200, hub.snapshotFor(device.role));
      }
      if (req.method == 'GET' && path == '/v1/stats') {
        return await _json(req, 200, hub.stats());
      }
      if (path == '/v1/stream' && WebSocketTransformer.isUpgradeRequest(req)) {
        final after = int.tryParse(req.uri.queryParameters['after_seq'] ?? '');
        return await _stream(req, device, after ?? hub.seq);
      }
      return await _json(req, 404, {'status': 'not_found'});
    } catch (e) {
      try {
        await _json(req, 500, {'status': 'error'});
      } catch (_) {}
    }
  }

  static final _random = Random.secure();

  static String _randomId(int bytes) => [
    for (var i = 0; i < bytes; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  Future<Map<String, Object?>?> _smallBody(HttpRequest req) async {
    final chunks = <int>[];
    await for (final c in req) {
      chunks.addAll(c);
      if (chunks.length > 4096) return null;
    }
    try {
      final j = jsonDecode(utf8.decode(chunks));
      return j is Map<String, Object?> ? j : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _join(HttpRequest req) async {
    final joins = this.joins;
    if (joins == null) return _json(req, 404, {'status': 'not_found'});
    final body = await _smallBody(req);
    if (body == null) return _json(req, 400, {'status': 'invalid'});
    Map<String, Object?> who(JoinCode c) => {
      'staff_id': c.staffId,
      'staff_name': hub.actor(c.staffId)?.name ?? c.staffId,
    };
    // A paired phone adds another person: the code goes over the pinned
    // connection it already trusts.
    if (req.headers.value(HttpHeaders.authorizationHeader) != null) {
      final device = _auth(req);
      if (device == null) {
        return _json(req, 401, {'status': 'unauthenticated'});
      }
      if (device.revoked) {
        return _json(req, 403, {'status': CommandStatus.deviceRevoked.name});
      }
      final code = body['code'];
      final c = code is String ? joins.redeem(code) : null;
      if (c == null) return _json(req, 403, {'status': 'wrong_code'});
      return _json(req, 200, who(c));
    }
    // A new phone: needs TLS, so the proof can name this certificate.
    final pin = _pin;
    final nonce = body['nonce'], proof = body['proof'];
    if (pin == null || nonce is! String || proof is! String) {
      return _json(req, 400, {'status': 'invalid'});
    }
    final c = joins.redeemProof(proof, pin, nonce);
    if (c == null) return _json(req, 403, {'status': 'wrong_code'});
    final label = body['label'];
    final token = base64Url.encode([
      for (var i = 0; i < 32; i++) _random.nextInt(256),
    ]);
    final device = DeviceRecord(
      id: 'device-${_randomId(6)}',
      label: label is String && label.trim().isNotEmpty
          ? label.trim().substring(0, min(40, label.trim().length))
          : 'Staff phone',
      tenantId: hub.tenantId,
      branchId: hub.branchId,
      role: c.deviceRole,
      tokenHash: Hub.hashToken(token),
    );
    hub.pairDevice(device);
    return _json(req, 200, {
      'device_id': device.id,
      'token': token,
      'hub_id': hub.hubId,
      'tenant_id': hub.tenantId,
      'branch_id': hub.branchId,
      ...who(c),
      ...?_about?.call(),
      'proof': hubJoinProof(c.code, pin, nonce),
    });
  }

  Future<void> _stream(HttpRequest req, DeviceRecord device, int after) async {
    final ws = await WebSocketTransformer.upgrade(req);
    ws.pingInterval = const Duration(seconds: 5);
    _sockets.add(ws);
    final backlog = hub.eventsAfter(after);
    if (backlog == null) {
      ws.add(jsonEncode({'kind': 'resnapshot', 'seq': hub.seq}));
    } else {
      for (final e in backlog) {
        final scoped = scopeEventFor(e, deviceRole: device.role);
        if (scoped != null) {
          ws.add(jsonEncode({'kind': 'event', ...scoped.toJson()}));
        }
      }
    }
    final sub = hub.events.listen((e) {
      if (device.revoked) {
        unawaited(ws.close(4003, 'device revoked'));
        return;
      }
      // Device-scoped only: streams authenticate devices, not staff actors,
      // so per-actor scoping waits for staff sessions (BULA-105).
      final scoped = scopeEventFor(e, deviceRole: device.role);
      if (scoped == null) return;
      ws.add(jsonEncode({'kind': 'event', ...scoped.toJson()}));
    });
    // Read (and drop) what the device sends, so its close frame is seen
    // at once; without a listener a hang-up waited for the ping timeout.
    await ws.drain<void>().catchError((Object _) {});
    await sub.cancel();
    _sockets.remove(ws);
  }

  Future<void> _json(HttpRequest req, int status, Object body) async {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await req.response.close();
  }

  Future<void> close() async {
    for (final s in _sockets.toList()) {
      await s.close();
    }
    await _server.close(force: true);
  }
}
