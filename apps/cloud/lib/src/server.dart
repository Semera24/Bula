/// The Bula cloud HTTP server.
///
/// JSON API:
/// - `GET  /health`: the database answers and has the expected schema.
/// - `POST /api/hub/sync`: a café hub uploads its events (Bearer token).
/// - `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/me`,
///   `POST /api/me/activate`: café owner sign-in, subscription codes.
/// - `GET /api/me/report`: the owner's day report (W3).
///
/// Web pages: public (`/`, `/pay`, `/privacy`, `/delete-account`), the
/// café owner's dashboard (`/owner`) and the Guangut operators' admin
/// (`/admin`). See public_pages.dart, owner_web.dart and operator_web.dart.
/// `GET /assets/bula.js`: the signed-in pages' optional script (D-37).
///
/// Plain `dart:io`: no web framework. Bodies are size-capped. Logs carry
/// method, path, status and time: never bodies, tokens, passwords or
/// client addresses (a pay status link's token is cut from the path).
library;

import 'dart:async';
import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import 'config.dart';
import 'db.dart';
import 'http_util.dart';
import 'operator_web.dart';
import 'owner_report.dart';
import 'owner_web.dart';
import 'passwords.dart';
import 'public_pages.dart';
import 'sign_in.dart';
import 'subscriptions.dart';
import 'telebirr.dart';
import 'web_ui.dart' show bulaJs;

export 'sign_in.dart'
    show
        codeRefused,
        lockDuration,
        loginRefused,
        maxFailedLogins,
        sessionCookieName,
        sessionLifetime;

/// Upload limits per sync request.
const maxSyncBytes = 4 * 1024 * 1024;
const maxSyncEvents = 1000;
const maxJsonBytes = 16 * 1024;

typedef Log = void Function(String line);

class CloudServer {
  CloudServer({
    required this.pool,
    required this.config,
    ReceiptFetcher? fetchReceipt,
    Log? log,
    DateTime Function()? clock,
    this.runJobs = true,
  }) : _log = log ?? ((_) {}),
       _clock = clock ?? DateTime.now {
    subs = Subscriptions(
      pool: pool,
      fetch: fetchReceipt ?? httpReceiptFetcher(),
      clock: _clock,
    );
    web = SignIn(pool, webAccounts, _clock);
    publicPages = PublicPages(
      subs: subs,
      clock: _clock,
      trustProxy: config.trustProxy,
    );
    operatorWeb = OperatorWeb(
      pool: pool,
      subs: subs,
      clock: _clock,
      secureCookies: config.secureCookies,
      trustProxy: config.trustProxy,
    );
    ownerWeb = OwnerWeb(
      pool: pool,
      web: web,
      subs: subs,
      clock: _clock,
      secureCookies: config.secureCookies,
      trustProxy: config.trustProxy,
    );
    // One count of tries for the JSON API and the owner pages.
    _loginLimit = ownerWeb.loginLimit;
    _codeLimit = ownerWeb.codeLimit;
  }

  /// Connections as the API role (row-level security applies).
  final Pool<Object?> pool;
  final CloudConfig config;

  /// Background jobs (receipt re-checks, pruning). Off in tests, which
  /// call them directly.
  final bool runJobs;
  final Log _log;
  final DateTime Function() _clock;
  late final Subscriptions subs;
  late final SignIn web;
  late final PublicPages publicPages;
  late final OperatorWeb operatorWeb;
  late final OwnerWeb ownerWeb;
  late final RateLimiter _loginLimit;
  late final RateLimiter _codeLimit;
  HttpServer? _server;
  final _timers = <Timer>[];

  int get port => _server!.port;

  Future<void> start() async {
    warmUpPasswords();
    _server = await HttpServer.bind(config.host, config.port);
    _server!
      ..autoCompress = true
      ..idleTimeout = const Duration(seconds: 30);
    unawaited(_server!.forEach(_handle));
    if (runJobs) {
      _timers
        ..add(
          Timer.periodic(
            recheckEvery,
            (_) => _job('recheck', subs.recheckWaiting),
          ),
        )
        ..add(
          Timer.periodic(
            const Duration(hours: 24),
            (_) => _job('prune', pruneDaily),
          ),
        );
      unawaited(_job('prune', pruneDaily));
    }
  }

  Future<void> close() async {
    for (final t in _timers) {
      t.cancel();
    }
    await _server?.close(force: true);
  }

  Future<void> _job(String name, Future<Object?> Function() run) async {
    try {
      await run();
    } catch (e) {
      _log('job $name failed: ${e.runtimeType}');
    }
  }

  /// Expired sessions and handled deletion requests older than 90 days.
  Future<void> pruneDaily() async {
    await web.prune();
    await operatorWeb.signIn.prune();
    final n = await subs.pruneDeletions();
    if (n > 0) _log('pruned $n handled deletion requests');
  }

  static String _logPath(String path) =>
      path.startsWith('/pay/s/') ? '/pay/s/…' : path;

  Future<void> _handle(HttpRequest req) async {
    final sw = Stopwatch()..start();
    final res = req.response;
    res.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('X-Frame-Options', 'DENY')
      ..set('Cache-Control', 'no-store');
    final api = req.uri.path.startsWith('/api/') || req.uri.path == '/health';
    try {
      if (!await _route(req)) throw const HttpError(404, 'Not found.');
    } on HttpError catch (e) {
      await _error(res, api, e.status, e.message);
    } catch (e, st) {
      _log('error ${req.method} ${_logPath(req.uri.path)}: ${e.runtimeType}');
      _log(st.toString().split('\n').take(6).join('\n'));
      await _error(res, api, 500, 'Something went wrong on the server.');
    } finally {
      _log(
        '${req.method} ${_logPath(req.uri.path)} ${res.statusCode} '
        '${sw.elapsedMilliseconds}ms',
      );
    }
  }

  Future<void> _error(HttpResponse res, bool api, int status, String msg) {
    if (api) return sendJson(res, status, {'error': msg});
    return sendHtml(
      res,
      status,
      '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Bula</title>'
      '</head><body style="font:16px system-ui,sans-serif;padding:24px">'
      '<p>${esc(msg)}</p><p><a href="/">Bula</a></p></body></html>',
    );
  }

  Future<bool> _route(HttpRequest req) async {
    final m = req.method;
    switch (req.uri.path) {
      case '/health' when m == 'GET':
        await _health(req);
      case '/api/hub/sync' when m == 'POST':
        await _sync(req);
      case '/api/auth/login' when m == 'POST':
        await _login(req);
      case '/api/auth/logout' when m == 'POST':
        await _logout(req);
      case '/api/me' when m == 'GET':
        await _me(req);
      case '/api/me/activate' when m == 'POST':
        await _activate(req);
      case '/api/me/report' when m == 'GET':
        await _report(req);
      case '/assets/bula.js' when m == 'GET':
        // Same for everyone, so it may be kept a day (D-37).
        req.response
          ..headers.contentType = ContentType(
            'text',
            'javascript',
            charset: 'utf-8',
          )
          ..headers.set('Cache-Control', 'public, max-age=86400')
          ..write(bulaJs);
        await req.response.close();
      case '/health' ||
          '/api/hub/sync' ||
          '/api/auth/login' ||
          '/api/auth/logout' ||
          '/api/me' ||
          '/api/me/activate' ||
          '/api/me/report' ||
          '/assets/bula.js':
        throw const HttpError(405, 'Method not allowed.');
      default:
        if (await operatorWeb.handle(req)) return true;
        if (await ownerWeb.handle(req)) return true;
        return publicPages.handle(req);
    }
    return true;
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
    await sendJson(req.response, ok ? 200 : 503, {
      'status': ok ? 'ok' : 'unavailable',
    });
  }

  // ---------- hub sync ----------

  Future<void> _sync(HttpRequest req) async {
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!auth.startsWith('Bearer ') || auth.length > 200) {
      throw const HttpError(401, 'Hub token missing.');
    }
    final cred = (await rows(
      pool,
      'SELECT hub_id, tenant_id, branch_id, revoked FROM hub_credential '
      r'WHERE token_hash = $1',
      [hashToken(auth.substring(7).trim())],
    )).firstOrNull;
    if (cred == null || cred['revoked'] == true) {
      throw const HttpError(401, 'Hub token not accepted.');
    }
    // Hubs send gzip (about 6 times smaller on the café's link).
    final body = await readJson(req, maxSyncBytes, allowGzip: true);
    final gen = body['writer_generation'];
    final list = body['events'];
    if (gen is! int || gen < 1 || list is! List<Object?>) {
      throw const HttpError(400, 'Expected writer_generation and events.');
    }
    if (list.length > maxSyncEvents) {
      throw const HttpError(413, 'At most $maxSyncEvents events per request.');
    }
    final List<HubEvent> events;
    try {
      events = [
        for (final e in list)
          HubEvent.fromJson((e! as Map).cast<String, Object?>()),
      ];
    } on Object {
      throw const HttpError(400, 'An event is not in the expected form.');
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
      throw const HttpError(
        422,
        'The database refused this batch; it was not stored.',
      );
    } on StateError catch (e) {
      _log('sync refused: ${e.message}');
      throw const HttpError(
        422,
        'An event does not follow the one before it; nothing was stored.',
      );
    }
    await sendJson(req.response, 200, {
      'status': result.status.name,
      'received_seq': result.receivedSeq,
      if (result.message.isNotEmpty) 'message': result.message,
    });
  }

  // ---------- café owner sign-in ----------

  Future<void> _login(HttpRequest req) async {
    requireJson(req);
    if (!_loginLimit.allow(clientAddress(req, trustProxy: config.trustProxy))) {
      throw const HttpError(
        429,
        'Too many sign-in tries from here. Wait 10 minutes.',
      );
    }
    final body = await readJson(req, maxJsonBytes);
    final login = (body['login'] as String? ?? '').trim();
    final password = body['password'] as String? ?? '';
    if (login.isEmpty || password.isEmpty || login.length > 200) {
      throw const HttpError(400, 'Enter your login and password.');
    }
    final r = await web.attempt(login, password);
    if (r == null) throw const HttpError(401, loginRefused);
    req.response.cookies.add(
      sessionCookie(
        sessionCookieName,
        r.token,
        secure: config.secureCookies,
        path: '/',
        maxAge: sessionLifetime,
      ),
    );
    await sendJson(req.response, 200, await _account(r.accountId));
  }

  Future<void> _logout(HttpRequest req) async {
    requireJson(req);
    final token = cookieValue(req, sessionCookieName);
    if (token != null) await web.end(token);
    req.response.cookies.add(
      sessionCookie(
        sessionCookieName,
        '',
        secure: config.secureCookies,
        path: '/',
        maxAge: Duration.zero,
      ),
    );
    await sendJson(req.response, 200, {'status': 'signed_out'});
  }

  Future<String> _signedIn(HttpRequest req) async {
    final id = await web.accountFor(cookieValue(req, sessionCookieName));
    if (id == null) throw const HttpError(401, 'Please sign in.');
    return id;
  }

  Future<void> _me(HttpRequest req) async {
    final id = await _signedIn(req);
    await sendJson(req.response, 200, await _account(id));
  }

  /// A café owner enters an activation code (web now, the app later).
  Future<void> _activate(HttpRequest req) async {
    requireJson(req);
    final id = await _signedIn(req);
    if (!_codeLimit.allow('acc:$id')) {
      throw const HttpError(429, 'Too many tries. Wait 10 minutes.');
    }
    final body = await readJson(req, maxJsonBytes);
    final a = await _account(id);
    if (a['role'] != 'owner') {
      throw const HttpError(403, 'Only the café owner can add a code.');
    }
    final until = await subs.redeem(
      a['tenant_id']! as String,
      id,
      body['code'] as String? ?? '',
    );
    if (until == null) throw const HttpError(400, codeRefused);
    await sendJson(req.response, 200, {
      ...a,
      'paid_until': until.toIso8601String(),
    });
  }

  /// The owner's day report as JSON (`?day=YYYY-MM-DD&branch=<id>`), the
  /// same numbers as the `/owner` pages.
  Future<void> _report(HttpRequest req) async {
    final token = cookieValue(req, sessionCookieName);
    final id = await _signedIn(req);
    final user = await webUser(pool, id, token!);
    if (!user.money) {
      throw const HttpError(403, 'Your role cannot see sales and payments.');
    }
    final q = req.uri.queryParameters;
    final day = dayFrom(q['day'], _clock());
    final branches = await branchesOf(pool, user.tenantId);
    final branch = q['branch'] == null
        ? branches.firstOrNull
        : branches.where((b) => b.id == q['branch']).firstOrNull;
    if (branch == null) throw const HttpError(404, 'No such branch.');
    final report = await cloudDayReport(
      pool,
      tenantId: user.tenantId,
      branchId: branch.id,
      from: day.from,
      to: day.to,
    );
    final last = await lastUpdate(pool, user.tenantId, branch.id);
    await sendJson(req.response, 200, {
      'day': day.date,
      'branch': {'id': branch.id, 'name': branch.name},
      'branches': [
        for (final b in branches) {'id': b.id, 'name': b.name},
      ],
      'last_update': last?.toUtc().toIso8601String(),
      ...report.toJson(),
    });
  }

  Future<Map<String, Object?>> _account(String id) async {
    final a = (await rows(
      pool,
      'SELECT a.id, a.display_name, a.role, a.tenant_id, '
      'a.must_change_password, t.name AS cafe '
      r'FROM web_account a JOIN tenant t ON t.id = a.tenant_id WHERE a.id = $1',
      [id],
    )).single;
    final service = await subs.service(a['tenant_id']! as String);
    final until = service.until;
    return {
      'id': a['id'],
      'name': a['display_name'],
      'role': a['role'],
      'tenant_id': a['tenant_id'],
      'cafe': a['cafe'],
      'must_change_password': a['must_change_password'] == true,
      'paid_until': until?.toIso8601String(),
      // For the app's renewal banner: state (none, trial, active, ended),
      // until, days_left, remind.
      'service': service.toJson(),
    };
  }
}
