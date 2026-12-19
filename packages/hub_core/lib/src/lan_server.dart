import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'command.dart';
import 'hub.dart';

/// HTTPS (or plain HTTP in tests) + WebSocket server in front of a [Hub].
///
/// Routes:
///   GET  /v1/health             no auth; hub id, generation, seq, boot count
///   POST /v1/commands           Bearer device token; body = command envelope
///   GET  /v1/stats              Bearer
///   GET  /v1/stream?after_seq=N Bearer; WebSocket of role-filtered events
class LanServer {
  LanServer._(this.hub, this._server);

  final Hub hub;
  final HttpServer _server;
  final Set<WebSocket> _sockets = {};

  int get port => _server.port;

  static Future<LanServer> start(
    Hub hub, {
    Object address = '0.0.0.0',
    int port = 8443,
    SecurityContext? tls,
  }) async {
    final server = tls == null
        ? await HttpServer.bind(address, port, shared: false)
        : await HttpServer.bindSecure(address, port, tls);
    server.autoCompress = false;
    final lan = LanServer._(hub, server);
    server.listen((req) => unawaited(lan._handle(req)), onError: (Object _) {});
    return lan;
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
        });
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

  Future<void> _stream(HttpRequest req, DeviceRecord device, int after) async {
    final ws = await WebSocketTransformer.upgrade(req);
    ws.pingInterval = const Duration(seconds: 5);
    _sockets.add(ws);
    final backlog = hub.eventsAfter(after);
    if (backlog == null) {
      ws.add(jsonEncode({'kind': 'resnapshot', 'seq': hub.seq}));
    } else {
      for (final e in backlog) {
        ws.add(
          jsonEncode({'kind': 'event', ...e.forRole(device.role).toJson()}),
        );
      }
    }
    final sub = hub.events.listen((e) {
      if (device.revoked) {
        unawaited(ws.close(4003, 'device revoked'));
        return;
      }
      ws.add(jsonEncode({'kind': 'event', ...e.forRole(device.role).toJson()}));
    });
    await ws.done.catchError((Object _) {});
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
