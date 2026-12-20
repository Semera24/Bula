/// The Bula cloud HTTP API (W1).
///
/// - `GET  /health`: the database answers and has the expected schema.
/// - `POST /api/hub/sync`: a café hub uploads its events (Bearer token).
/// - `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/me`:
///   owner web sign-in with a session cookie.
///
/// Plain `dart:io`: no web framework. Bodies are JSON only and size-capped.
/// Logs carry method, path, status and time: never bodies, tokens,
/// passwords or client addresses.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import 'config.dart';
import 'db.dart';
import 'passwords.dart';

/// Sign-in limits.
const maxFailedLogins = 5;
const lockDuration = Duration(minutes: 15);
const sessionLifetime = Duration(hours: 12);
const sessionCookie = 'bula_session';

/// Upload limits per sync request.
const maxSyncBytes = 4 * 1024 * 1024;
const maxSyncEvents = 1000;
const maxJsonBytes = 16 * 1024;

/// Same message for an unknown login, a wrong password, a disabled or a
/// locked account, so the reply does not tell which logins exist.
const loginRefused =
    'Wrong login or password. After $maxFailedLogins wrong tries the '
    'account waits ${15} minutes.';

typedef Log = void Function(String line);

class CloudServer {
  CloudServer({
    required this.pool,
    required this.config,
    Log? log,
    DateTime Function()? clock,
  }) : _log = log ?? ((_) {}),
       _clock = clock ?? DateTime.now;

  /// Connections as the API role (row-level security applies).
  final Pool<Object?> pool;
  final CloudConfig config;
  final Log _log;
  final DateTime Function() _clock;
  HttpServer? _server;

  /// Per client address: recent sign-in attempts, to slow down guessing
  /// across many logins. In memory only; reset on restart.
  final _attempts = <String, List<DateTime>>{};
  static const _attemptsPerWindow = 20;
  static const _attemptWindow = Duration(minutes: 10);

  int get port => _server!.port;

  Future<void> start() async {
    warmUpPasswords();
    _server = await HttpServer.bind(config.host, config.port);
    _server!
      ..autoCompress = true
      ..idleTimeout = const Duration(seconds: 30);
    unawaited(_server!.forEach(_handle));
  }

  Future<void> close() async => _server?.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final sw = Stopwatch()..start();
    final res = req.response;
    res.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('X-Frame-Options', 'DENY')
      ..set('Cache-Control', 'no-store');
    try {
      await _route(req);
    } on _HttpError catch (e) {
      await _json(res, e.status, {'error': e.message});
    } catch (e, st) {
      _log('error ${req.method} ${req.uri.path}: ${e.runtimeType}');
      _log(st.toString().split('\n').take(6).join('\n'));
      await _json(res, 500, {'error': 'Something went wrong on the server.'});
    } finally {
      _log(
        '${req.method} ${req.uri.path} ${res.statusCode} '
        '${sw.elapsedMilliseconds}ms',
      );
    }
  }

  Future<void> _route(HttpRequest req) async {
    final m = req.method;
    switch (req.uri.path) {
      case '/health' when m == 'GET':
        return _health(req);
      case '/api/hub/sync' when m == 'POST':
        return _sync(req);
      case '/api/auth/login' when m == 'POST':
        return _login(req);
      case '/api/auth/logout' when m == 'POST':
        return _logout(req);
      case '/api/me' when m == 'GET':
        return _me(req);
      case '/health' || '/api/hub/sync' || '/api/auth/login':
      case '/api/auth/logout' || '/api/me':
        throw const _HttpError(405, 'Method not allowed.');
      default:
        throw const _HttpError(404, 'Not found.');
    }
  }

  // ---------- health ----------

  Future<void> _health(HttpRequest req) async {
    var ok = false;
    try {
      final r = await rows(pool, 'SELECT domain_version FROM schema_version');
      ok = r.single['domain_version'] == domainSchemaVersion;
    } catch (_) {
      ok = false;
    }
    await _json(req.response, ok ? 200 : 503, {
      'status': ok ? 'ok' : 'unavailable',
    });
  }

  // ---------- hub sync ----------

  Future<void> _sync(HttpRequest req) async {
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!auth.startsWith('Bearer ') || auth.length > 200) {
      throw const _HttpError(401, 'Hub token missing.');
    }
    final cred = (await rows(
      pool,
      'SELECT hub_id, tenant_id, branch_id, revoked FROM hub_credential '
      r'WHERE token_hash = $1',
      [hashToken(auth.substring(7).trim())],
    )).firstOrNull;
    if (cred == null || cred['revoked'] == true) {
      throw const _HttpError(401, 'Hub token not accepted.');
    }
    final body = await _readJson(req, maxSyncBytes);
    final gen = body['writer_generation'];
    final list = body['events'];
    if (gen is! int || gen < 1 || list is! List<Object?>) {
      throw const _HttpError(400, 'Expected writer_generation and events.');
    }
    if (list.length > maxSyncEvents) {
      throw const _HttpError(413, 'At most $maxSyncEvents events per request.');
    }
    final List<HubEvent> events;
    try {
      events = [
        for (final e in list)
          HubEvent.fromJson((e! as Map).cast<String, Object?>()),
      ];
    } on Object {
      throw const _HttpError(400, 'An event is not in the expected form.');
    }
    final tenantId = cred['tenant_id']! as String;
    final IngestResult result;
    try {
      result = await CloudIngest(TenantSyncDb(pool, tenantId)).ingest(
        tenantId: tenantId,
        branchId: cred['branch_id']! as String,
        hubId: cred['hub_id']! as String,
        writerGeneration: gen,
        events: events,
      );
    } on ServerException catch (e) {
      // The database refused a row (a CHECK or foreign key): the batch is
      // rolled back. Tell the hub which kind, not the row's content.
      _log('sync refused by database: ${e.code} ${e.constraintName ?? ''}');
      throw const _HttpError(
        422,
        'The database refused this batch; it was not stored.',
      );
    } on StateError catch (e) {
      _log('sync refused: ${e.message}');
      throw const _HttpError(
        422,
        'An event does not follow the one before it; nothing was stored.',
      );
    }
    await _json(req.response, 200, {
      'status': result.status.name,
      'received_seq': result.receivedSeq,
      if (result.message.isNotEmpty) 'message': result.message,
    });
  }

  // ---------- web sign-in ----------

  Future<void> _login(HttpRequest req) async {
    _requireJson(req);
    final ip = req.connectionInfo?.remoteAddress.address ?? '?';
    if (!_allowAttempt(ip)) {
      throw const _HttpError(
        429,
        'Too many sign-in tries from here. Wait 10 minutes.',
      );
    }
    final body = await _readJson(req, maxJsonBytes);
    final login = (body['login'] as String? ?? '').trim().toLowerCase();
    final password = body['password'] as String? ?? '';
    if (login.isEmpty || password.isEmpty || login.length > 200) {
      throw const _HttpError(400, 'Enter your login and password.');
    }
    final now = _clock().toUtc();
    final acc = (await rows(
      pool,
      'SELECT id, password_hash, failed_logins, locked_until, disabled '
      r'FROM web_account WHERE login = $1',
      [login],
    )).firstOrNull;
    if (acc == null) {
      await verifyPasswordAsync(password, dummyPasswordHash); // same time
      throw const _HttpError(401, loginRefused);
    }
    final locked = acc['locked_until'] as DateTime?;
    if (acc['disabled'] == true || (locked != null && locked.isAfter(now))) {
      await verifyPasswordAsync(password, dummyPasswordHash);
      throw const _HttpError(401, loginRefused);
    }
    final id = acc['id']! as String;
    if (!await verifyPasswordAsync(password, acc['password_hash']! as String)) {
      final failed = (acc['failed_logins']! as int) + 1;
      await pool.execute(
        r'UPDATE web_account SET failed_logins = $2, locked_until = $3 '
        r'WHERE id = $1',
        parameters: [
          id,
          failed >= maxFailedLogins ? 0 : failed,
          if (failed >= maxFailedLogins) now.add(lockDuration) else null,
        ],
      );
      throw const _HttpError(401, loginRefused);
    }
    final token = newToken();
    await pool.runTx((tx) async {
      await tx.execute(
        'UPDATE web_account SET failed_logins = 0, locked_until = NULL '
        r'WHERE id = $1',
        parameters: [id],
      );
      await tx.execute(
        'INSERT INTO web_session (token_hash, account_id, created_at, '
        r'expires_at) VALUES ($1, $2, $3, $4)',
        parameters: [hashToken(token), id, now, now.add(sessionLifetime)],
      );
      // Expired sessions of this account are no longer needed.
      await tx.execute(
        r'DELETE FROM web_session WHERE account_id = $1 AND expires_at < $2',
        parameters: [id, now],
      );
    });
    req.response.cookies.add(
      Cookie(sessionCookie, token)
        ..httpOnly = true
        ..secure = config.secureCookies
        ..sameSite = SameSite.strict
        ..path = '/'
        ..maxAge = sessionLifetime.inSeconds,
    );
    await _json(req.response, 200, await _account(id));
  }

  Future<void> _logout(HttpRequest req) async {
    _requireJson(req);
    final token = _cookie(req);
    if (token != null) {
      await pool.execute(
        r'DELETE FROM web_session WHERE token_hash = $1',
        parameters: [hashToken(token)],
      );
    }
    req.response.cookies.add(
      Cookie(sessionCookie, '')
        ..httpOnly = true
        ..secure = config.secureCookies
        ..sameSite = SameSite.strict
        ..path = '/'
        ..maxAge = 0,
    );
    await _json(req.response, 200, {'status': 'signed_out'});
  }

  Future<void> _me(HttpRequest req) async {
    final id = await _sessionAccount(req);
    await _json(req.response, 200, await _account(id));
  }

  /// The signed-in account's id, or 401.
  Future<String> _sessionAccount(HttpRequest req) async {
    final token = _cookie(req);
    if (token == null) throw const _HttpError(401, 'Please sign in.');
    final s = (await rows(
      pool,
      'SELECT s.account_id FROM web_session s JOIN web_account a ON '
      r'a.id = s.account_id WHERE s.token_hash = $1 AND s.expires_at > $2 '
      'AND NOT a.disabled',
      [hashToken(token), _clock().toUtc()],
    )).firstOrNull;
    if (s == null) throw const _HttpError(401, 'Please sign in.');
    return s['account_id']! as String;
  }

  Future<Map<String, Object?>> _account(String id) async {
    final a = (await rows(
      pool,
      'SELECT a.id, a.display_name, a.role, a.tenant_id, t.name AS cafe '
      r'FROM web_account a JOIN tenant t ON t.id = a.tenant_id WHERE a.id = $1',
      [id],
    )).single;
    return {
      'id': a['id'],
      'name': a['display_name'],
      'role': a['role'],
      'tenant_id': a['tenant_id'],
      'cafe': a['cafe'],
    };
  }

  String? _cookie(HttpRequest req) {
    for (final c in req.cookies) {
      if (c.name == sessionCookie && c.value.isNotEmpty) return c.value;
    }
    return null;
  }

  bool _allowAttempt(String ip) {
    final now = _clock();
    final list = _attempts.putIfAbsent(ip, () => [])
      ..removeWhere((t) => now.difference(t) > _attemptWindow);
    if (_attempts.length > 10000) {
      _attempts.removeWhere((_, v) => v.isEmpty);
    }
    if (list.length >= _attemptsPerWindow) return false;
    list.add(now);
    return true;
  }

  // ---------- helpers ----------

  /// Browsers cannot send a cross-site JSON POST without asking first
  /// (CORS), so requiring JSON also stops form-based request forgery.
  void _requireJson(HttpRequest req) {
    final type = req.headers.contentType?.mimeType;
    if (type != 'application/json') {
      throw const _HttpError(415, 'Send JSON.');
    }
  }

  Future<Map<String, Object?>> _readJson(HttpRequest req, int limit) async {
    _requireJson(req);
    final declared = req.contentLength;
    if (declared > limit) throw const _HttpError(413, 'Request too large.');
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in req) {
      bytes.add(chunk);
      if (bytes.length > limit) {
        throw const _HttpError(413, 'Request too large.');
      }
    }
    try {
      final v = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (v is Map<String, Object?>) return v;
    } on FormatException {
      // fall through
    }
    throw const _HttpError(400, 'The body is not a JSON object.');
  }

  Future<void> _json(HttpResponse res, int status, Object body) async {
    res
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await res.close();
  }
}

class _HttpError implements Exception {
  const _HttpError(this.status, this.message);
  final int status;
  final String message;
}
