// The cloud API end to end on a real local PostgreSQL: migrations, hub
// sync over HTTP, tenant isolation, web sign-in and lockout. Skips when
// `.env.postgres-dev` or psql is missing (setup: docs/DATABASE_AND_SYNC.md).
import 'dart:convert';
import 'dart:io';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

// Shared with hub_core's tests: the same made-up café and its day.
import '../../../packages/hub_core/test/support/cafe.dart';
import '../../../packages/hub_core/test/support/psql.dart';

const testDb = 'bula_cloud_test';
const ownerLogin = 'owner@example.test';
const ownerPassword = 'made-up-passw0rd';
const otherLogin = 'other@example.test';

void main() {
  test('PBKDF2-HMAC-SHA256 matches the RFC 7914 test vectors', () {
    String hex(List<int> b) =>
        b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    expect(
      hex(pbkdf2(utf8.encode('password'), utf8.encode('salt'), 1)),
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    );
    expect(
      hex(pbkdf2(utf8.encode('password'), utf8.encode('salt'), 2)),
      'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    );
  });

  test('password hashes: verify, reject, malformed never matches', () {
    final h = hashPassword('a good long one', iterations: 1000);
    expect(h, startsWith(r'pbkdf2-sha256$1000$'));
    expect(verifyPassword('a good long one', h), isTrue);
    expect(verifyPassword('a good long onE', h), isFalse);
    expect(verifyPassword('x', 'plain-text'), isFalse);
    expect(verifyPassword('x', r'pbkdf2-sha256$0$AA$AA'), isFalse);
    expect(passwordProblem('short'), isNotNull);
    expect(passwordProblem('aaaaaaaaaaaa'), isNotNull);
    expect(passwordProblem(' padded password '), isNotNull);
    expect(passwordProblem('long enough pw'), isNull);
    expect(hashToken('t'), hasLength(64));
    expect(newToken(), isNot(newToken()));
  });

  test('config: API login required, safe defaults', () {
    expect(() => CloudConfig.fromEnv({}), throwsA(isA<ConfigError>()));
    final c = CloudConfig.fromEnv({
      'BULA_API_USER': 'api',
      'BULA_API_PASSWORD': 'x',
    });
    expect(c.host, '127.0.0.1');
    expect(c.port, 8080);
    expect(c.secureCookies, isTrue);
    expect(c.owner, isNull);
    expect(
      () => CloudConfig.fromEnv({
        'BULA_API_USER': 'api',
        'BULA_API_PASSWORD': 'x',
        'BULA_DB_SSL': 'maybe',
      }),
      throwsA(isA<ConfigError>()),
    );
  });

  final env = PgEnv.load();
  if (env == null) {
    test('PostgreSQL', () {}, skip: 'no .env.postgres-dev or psql');
    return;
  }

  late CloudConfig config;
  late Connection owner;
  late Pool<Object?> pool;
  late CloudServer server;
  late String hubToken;
  late List<String> firstApplied;
  var now = DateTime.utc(2026, 12, 21, 9);
  final client = HttpClient();

  Future<String> admin(String sql, {String db = testDb}) =>
      env.run(database: db, sql: sql);

  setUpAll(() async {
    await admin('DROP DATABASE IF EXISTS $testDb WITH (FORCE)', db: 'postgres');
    await admin('CREATE DATABASE $testDb', db: 'postgres');
    final user = env.values['BULA_API_USER']!;
    final pw = env.values['BULA_API_PASSWORD']!.replaceAll("'", "''");
    await admin(
      "DO \$\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = "
      "'$user') THEN CREATE ROLE $user LOGIN NOSUPERUSER NOBYPASSRLS; "
      "END IF; END \$\$",
      db: 'postgres',
    );
    await admin("ALTER ROLE $user PASSWORD '$pw'", db: 'postgres');
    config = CloudConfig.fromEnv({
      ...env.values,
      'PGDATABASE': testDb,
      'BULA_PORT': '1', // replaced below: the test binds port 0
      'BULA_SECURE_COOKIES': 'false',
    });
    config = CloudConfig(
      host: '127.0.0.1',
      port: 0,
      dbHost: config.dbHost,
      dbPort: config.dbPort,
      database: testDb,
      api: config.api,
      owner: config.owner,
      secureCookies: false,
    );
    owner = await Connection.open(
      config.endpoint(config.owner!),
      settings: config.connectionSettings,
    );
    firstApplied = await migrate(owner, apiRole: config.api.user);
    await createCafe(
      owner,
      tenantId: tenant,
      name: 'Café A',
      branchId: branch,
      branchName: 'Main',
    );
    await createCafe(
      owner,
      tenantId: 'tenant-b',
      name: 'Café B',
      branchId: 'branch-b',
      branchName: 'Main',
    );
    hubToken = await addHub(
      owner,
      tenantId: tenant,
      branchId: branch,
      hubId: 'hub-a',
    );
    await addWebAccount(
      owner,
      tenantId: tenant,
      login: ownerLogin,
      displayName: 'Selamawit Haile',
      password: ownerPassword,
      iterations: 1000,
    );
    await addWebAccount(
      owner,
      tenantId: 'tenant-b',
      login: otherLogin,
      displayName: 'Other owner',
      password: ownerPassword,
      iterations: 1000,
    );
    pool = Pool<Object?>.withEndpoints([
      config.endpoint(config.api),
    ], settings: config.poolSettings(max: 4));
    server = CloudServer(
      pool: pool,
      config: config,
      clock: () => now,
      runJobs: false,
      fetchReceipt: (_) async => const FetchResult(FetchStatus.unreachable),
    );
    await server.start();
  });

  tearDownAll(() async {
    client.close(force: true);
    await server.close();
    await pool.close();
    await owner.close();
  });

  Future<(int, Map<String, Object?>, HttpClientResponse)> call(
    String method,
    String path, {
    Object? body,
    String? bearer,
    Cookie? cookie,
    String contentType = 'application/json',
  }) async {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    if (bearer != null) req.headers.set('Authorization', 'Bearer $bearer');
    if (cookie != null) req.cookies.add(cookie);
    if (body != null) {
      req.headers.set('Content-Type', contentType);
      req.add(utf8.encode(body is String ? body : jsonEncode(body)));
    }
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    final json =
        text.isEmpty || res.headers.contentType?.mimeType != 'application/json'
        ? <String, Object?>{'html': text}
        : (jsonDecode(text) as Map).cast<String, Object?>();
    return (res.statusCode, json, res);
  }

  test('migrations: all applied once, API role cannot bypass RLS', () async {
    expect(firstApplied, [
      '0001_bula_cloud',
      '0002_staff_rbac',
      '0003_kitchen_bills',
      'cloud_0001_web_auth',
      'cloud_0002_subscriptions',
      'cloud_0003_accounts',
      'cloud_0004_service',
    ]);
    expect(await migrate(owner, apiRole: config.api.user), isEmpty);
    await checkSchema(pool);
    final role = await rows(
      pool,
      'SELECT rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user',
    );
    expect(role.single, {'rolsuper': false, 'rolbypassrls': false});
    // The API role cannot create accounts or hub tokens.
    await expectLater(
      pool.execute(
        "INSERT INTO hub_credential VALUES ('h', '$tenant', '$branch', "
        "'${'0' * 64}', false, now())",
      ),
      throwsA(isA<ServerException>()),
    );
  });

  test('an edited, already applied migration stops the migrator', () async {
    await owner.execute(
      "UPDATE cloud_migration SET sha256 = 'x' WHERE name = '0002_staff_rbac'",
    );
    try {
      await expectLater(
        migrate(owner, apiRole: config.api.user),
        throwsA(isA<MigrationError>()),
      );
    } finally {
      await owner.execute(
        r'UPDATE cloud_migration SET sha256 = $1 WHERE name = $2',
        parameters: [
          allMigrations()
              .firstWhere((m) => m.name == '0002_staff_rbac')
              .sha256Hex,
          '0002_staff_rbac',
        ],
      );
    }
  });

  test('health', () async {
    final (status, body, res) = await call('GET', '/health');
    expect(status, 200);
    expect(body, {'status': 'ok'});
    expect(res.headers.value('x-content-type-options'), 'nosniff');
    expect((await call('POST', '/health', body: {})).$1, 405);
    expect((await call('GET', '/nope')).$1, 404);
  });

  group('hub sync over HTTP', () {
    late Directory dir;
    late Cafe cafe;

    setUp(() async {
      await owner.execute(
        'TRUNCATE sync_event, sync_entity, '
        '${[for (final t in domainTables.reversed) t.name].join(', ')}',
      );
      await owner.execute(
        'UPDATE branch_hub SET received_seq = 0, writer_generation = 1',
      );
      dir = Directory.systemTemp.createTempSync('bula_cloud_');
      cafe = Cafe(dir, sqlite: true)..setUp();
      runCafeFlow(cafe);
    });

    tearDown(() async {
      await cafe.hub.close();
      dir.deleteSync(recursive: true);
    });

    SqliteHubStore store() => cafe.hub.store as SqliteHubStore;

    Future<(int, Map<String, Object?>)> upload(
      List<HubEvent> events, {
      String? token,
      int generation = 1,
    }) async {
      final (s, b, _) = await call(
        'POST',
        '/api/hub/sync',
        bearer: token ?? hubToken,
        body: {
          'writer_generation': generation,
          'events': [for (final e in events) e.toJson()],
        },
      );
      return (s, b);
    }

    test('the cloud ends with exactly the hub rows, table by table', () async {
      var batches = 0;
      while (true) {
        final events = store().unsyncedEvents(limit: 3);
        if (events.isEmpty) break;
        final (s, b) = await upload(events);
        expect(s, 200);
        expect(b['status'], 'accepted', reason: '${b['message']}');
        store().markSynced(b['received_seq']! as int);
        batches++;
      }
      expect(batches, greaterThan(3));
      await cafe.hub.close();
      final hubDb = sqlite3.open(cafe.dbPath);
      for (final t in domainTables) {
        final types = {for (final c in t.allCols) c.name: c.type};
        Object? norm(String col, Object? v) => switch ((types[col], v)) {
          (_, null) => null,
          (ColType.bool, final int i) => i == 1,
          (ColType.ts, final String s) => DateTime.parse(s).toUtc(),
          (ColType.ts, final DateTime d) => d.toUtc(),
          _ => v,
        };
        Map<String, Map<String, Object?>> byId(
          Iterable<Map<String, Object?>> rs,
        ) => {
          for (final r in rs)
            r['id']! as String: {
              for (final e in r.entries) e.key: norm(e.key, e.value),
            },
        };
        final hub = byId([
          for (final r in hubDb.select('SELECT * FROM ${t.name}')) Map.of(r),
        ]);
        final cloud = byId(
          await inTenant(
            pool,
            tenant,
            (tx) => rows(tx, 'SELECT * FROM ${t.name}'),
          ),
        );
        expect(hub, isNotEmpty, reason: t.name);
        expect(cloud, hub, reason: t.name);
      }
      hubDb.close();
      cafe.open(); // for tearDown
    });

    test('resend is a no-op; a gap stores nothing', () async {
      final events = store().unsyncedEvents();
      expect((await upload(events)).$2['status'], 'accepted');
      final again = await upload(events);
      expect(again.$2, {'status': 'accepted', 'received_seq': events.last.seq});
      await owner.execute(
        'TRUNCATE sync_event, sync_entity, '
        '${[for (final t in domainTables.reversed) t.name].join(', ')}',
      );
      await owner.execute('UPDATE branch_hub SET received_seq = 0');
      final gap = await upload(events.skip(2).toList());
      expect(gap.$2['status'], 'gap');
      expect(gap.$2['received_seq'], 0);
      final n = await owner.execute('SELECT count(*) FROM sync_event');
      expect(n.single.single, 0);
    });

    test('tokens: missing, wrong and revoked are refused', () async {
      final events = store().unsyncedEvents(limit: 1);
      final (s1, _, _) = await call(
        'POST',
        '/api/hub/sync',
        body: {'writer_generation': 1, 'events': <Object>[]},
      );
      expect(s1, 401);
      expect((await upload(events, token: newToken())).$1, 401);
      await owner.execute(
        "UPDATE hub_credential SET revoked = true WHERE hub_id = 'hub-a'",
      );
      try {
        expect((await upload(events)).$1, 401);
      } finally {
        await owner.execute(
          "UPDATE hub_credential SET revoked = false WHERE hub_id = 'hub-a'",
        );
      }
    });

    test('bad requests: not JSON, wrong shape, too many events', () async {
      final (s1, _, _) = await call(
        'POST',
        '/api/hub/sync',
        bearer: hubToken,
        body: 'writer_generation=1',
        contentType: 'application/x-www-form-urlencoded',
      );
      expect(s1, 415);
      final (s2, _, _) = await call(
        'POST',
        '/api/hub/sync',
        bearer: hubToken,
        body: {'events': 'none'},
      );
      expect(s2, 400);
      final (s3, _, _) = await call(
        'POST',
        '/api/hub/sync',
        bearer: hubToken,
        body: {
          'writer_generation': 1,
          'events': [
            {'seq': 'one'},
          ],
        },
      );
      expect(s3, 400);
      final one = store().unsyncedEvents(limit: 1).single.toJson();
      final (s4, _, _) = await call(
        'POST',
        '/api/hub/sync',
        bearer: hubToken,
        body: {
          'writer_generation': 1,
          'events': List.filled(maxSyncEvents + 1, one),
        },
      );
      expect(s4, 413);
      // A stale writer generation is refused, nothing stored.
      final (s5, b5) = await upload(
        store().unsyncedEvents(limit: 2),
        generation: 0,
      );
      expect(s5, 400);
      expect(b5['error'], isNotNull);
    });

    test('a forged event (same seq, other content) is a conflict', () async {
      final events = store().unsyncedEvents(limit: 2);
      expect((await upload(events)).$2['status'], 'accepted');
      final e = events.first;
      final forged = HubEvent(
        writerGeneration: e.writerGeneration,
        seq: e.seq,
        type: e.type,
        entityId: e.entityId,
        revision: e.revision,
        data: {...e.data, 'forged': true},
        committedAt: e.committedAt,
      );
      expect((await upload([forged])).$2['status'], 'conflict');
    });

    test('another tenant sees none of café A’s rows', () async {
      expect((await upload(store().unsyncedEvents())).$2['status'], 'accepted');
      for (final t in ['payment', 'visit', 'customer_order', 'sync_event']) {
        final mine = await inTenant(
          pool,
          tenant,
          (tx) => rows(tx, 'SELECT * FROM $t'),
        );
        final theirs = await inTenant(
          pool,
          'tenant-b',
          (tx) => rows(tx, 'SELECT * FROM $t'),
        );
        expect(mine, isNotEmpty, reason: t);
        expect(theirs, isEmpty, reason: t);
      }
      // No tenant set at all: nothing.
      expect(await rows(pool, 'SELECT id FROM payment'), isEmpty);
    });
  });

  group('web sign-in', () {
    setUp(() async {
      now = DateTime.utc(2026, 12, 21, 9);
      await owner.execute(
        'UPDATE web_account SET failed_logins = 0, locked_until = NULL',
      );
    });

    Future<(int, Map<String, Object?>, HttpClientResponse)> login(
      String l,
      String p,
    ) => call('POST', '/api/auth/login', body: {'login': l, 'password': p});

    Cookie? sessionOf(HttpClientResponse r) =>
        r.cookies.where((c) => c.name == sessionCookieName).firstOrNull;

    test('sign in, see my café, sign out', () async {
      final (s, b, res) = await login(' Owner@Example.TEST ', ownerPassword);
      expect(s, 200);
      expect(b['cafe'], 'Café A');
      expect(b['role'], 'owner');
      expect(b['tenant_id'], tenant);
      final c = sessionOf(res)!;
      expect(c.httpOnly, isTrue);
      expect(c.sameSite, SameSite.strict);
      expect(c.maxAge, sessionLifetime.inSeconds);
      final raw = res.headers[HttpHeaders.setCookieHeader]!.join();
      expect(raw.toLowerCase(), isNot(contains('secure'))); // tests only
      final me = await call(
        'GET',
        '/api/me',
        cookie: Cookie(sessionCookieName, c.value),
      );
      expect(me.$1, 200);
      expect(me.$2['name'], 'Selamawit Haile');
      // Only the hash is stored.
      final stored = await owner.execute('SELECT token_hash FROM web_session');
      expect(stored.map((r) => r.single), contains(hashToken(c.value)));
      expect(stored.map((r) => r.single), isNot(contains(c.value)));

      final out = await call(
        'POST',
        '/api/auth/logout',
        body: {},
        cookie: Cookie(sessionCookieName, c.value),
      );
      expect(out.$1, 200);
      final after = await call(
        'GET',
        '/api/me',
        cookie: Cookie(sessionCookieName, c.value),
      );
      expect(after.$1, 401);
    });

    test('unknown login and wrong password get the same answer', () async {
      final a = await login('nobody@example.test', ownerPassword);
      final b = await login(ownerLogin, 'wrong-password-1');
      expect(a.$1, 401);
      expect(b.$1, 401);
      expect(a.$2, b.$2);
      expect(a.$2['error'], loginRefused);
    });

    test('5 wrong tries lock the account for 15 minutes', () async {
      for (var i = 0; i < maxFailedLogins; i++) {
        expect((await login(ownerLogin, 'wrong-password-$i')).$1, 401);
      }
      // Locked: even the right password is refused, with the same message.
      final locked = await login(ownerLogin, ownerPassword);
      expect(locked.$1, 401);
      expect(locked.$2['error'], loginRefused);
      now = now.add(const Duration(minutes: 14));
      expect((await login(ownerLogin, ownerPassword)).$1, 401);
      now = now.add(const Duration(minutes: 2));
      expect((await login(ownerLogin, ownerPassword)).$1, 200);
    });

    test('sessions expire after 12 hours; forged cookies fail', () async {
      final (_, _, res) = await login(ownerLogin, ownerPassword);
      final c = Cookie(sessionCookieName, sessionOf(res)!.value);
      now = now.add(const Duration(hours: 11));
      expect((await call('GET', '/api/me', cookie: c)).$1, 200);
      now = now.add(const Duration(hours: 2));
      expect((await call('GET', '/api/me', cookie: c)).$1, 401);
      expect(
        (await call(
          'GET',
          '/api/me',
          cookie: Cookie(sessionCookieName, newToken()),
        )).$1,
        401,
      );
      expect((await call('GET', '/api/me')).$1, 401);
    });

    test('a disabled account cannot sign in', () async {
      await owner.execute(
        "UPDATE web_account SET disabled = true WHERE login = '$otherLogin'",
      );
      try {
        expect((await login(otherLogin, ownerPassword)).$1, 401);
      } finally {
        await owner.execute(
          "UPDATE web_account SET disabled = false WHERE login = '$otherLogin'",
        );
      }
    });

    test('login must be JSON (no cross-site form posts)', () async {
      final (s, _, _) = await call(
        'POST',
        '/api/auth/login',
        body: 'login=$ownerLogin&password=$ownerPassword',
        contentType: 'application/x-www-form-urlencoded',
      );
      expect(s, 415);
    });
  });
}
