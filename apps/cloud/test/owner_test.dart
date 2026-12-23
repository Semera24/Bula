// W3: the owner's dashboard from the cloud copy equals the hub's own day
// report, day by day; who may see what; the pages and their forms. Made-up
// café (hub_core's test café), local PostgreSQL only.
import 'dart:convert';
import 'dart:io';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../../../packages/hub_core/test/support/cafe.dart';
import '../../../packages/hub_core/test/support/psql.dart';

const testDb = 'bula_cloud_owner_test';
const pw = 'made-up-passw0rd';

class Res {
  Res(this.status, this.text, this.headers, this.cookies);
  final int status;
  final String text;
  final HttpHeaders headers;
  final List<Cookie> cookies;
  Map<String, Object?> get json =>
      (jsonDecode(text) as Map).cast<String, Object?>();
  String? get location => headers.value(HttpHeaders.locationHeader);
}

void main() {
  final env = PgEnv.load();
  if (env == null) {
    test('PostgreSQL', () {}, skip: 'no .env.postgres-dev or psql');
    return;
  }

  late Connection owner;
  late Pool<Object?> pool;
  late CloudServer server;
  late Directory dir;
  late Cafe cafe;
  // 20 Dec, 10:00 Addis.
  final now = DateTime.utc(2026, 12, 20, 7);
  final client = HttpClient();

  setUpAll(() async {
    Future<void> admin(String sql) => env.run(database: 'postgres', sql: sql);
    await admin('DROP DATABASE IF EXISTS $testDb WITH (FORCE)');
    await admin('CREATE DATABASE $testDb');
    final user = env.values['BULA_API_USER']!;
    final apiPw = env.values['BULA_API_PASSWORD']!.replaceAll("'", "''");
    await admin(
      "DO \$\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = "
      "'$user') THEN CREATE ROLE $user LOGIN NOSUPERUSER NOBYPASSRLS; "
      "END IF; END \$\$",
    );
    await admin("ALTER ROLE $user PASSWORD '$apiPw'");
    final base = CloudConfig.fromEnv({...env.values, 'PGDATABASE': testDb});
    final config = CloudConfig(
      host: '127.0.0.1',
      port: 0,
      dbHost: base.dbHost,
      dbPort: base.dbPort,
      database: testDb,
      api: base.api,
      owner: base.owner,
      secureCookies: false,
    );
    owner = await Connection.open(
      config.endpoint(config.owner!),
      settings: config.connectionSettings,
    );
    await migrate(owner, apiRole: config.api.user);
    await createCafe(
      owner,
      tenantId: tenant,
      name: 'Café A',
      branchId: branch,
      branchName: 'Main',
      trialDays: 0,
    );
    await createCafe(
      owner,
      tenantId: 'tenant-b',
      name: 'Café B',
      branchId: 'branch-b',
      branchName: 'Main',
      trialDays: 0,
    );
    final hubToken = await addHub(
      owner,
      tenantId: tenant,
      branchId: branch,
      hubId: 'hub-a',
    );
    for (final (t, login, role, staff) in [
      (tenant, 'owner@example.test', 'owner', 'owner'),
      (tenant, 'manager@example.test', 'manager', 'mgr'),
      ('tenant-b', 'owner-b@example.test', 'owner', null),
    ]) {
      await addWebAccount(
        owner,
        tenantId: t,
        login: login,
        displayName: 'Made-up $role',
        password: pw,
        role: role,
        staffId: staff,
        iterations: 1000,
      );
    }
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

    // The made-up café runs two days on its hub, then uploads everything.
    dir = Directory.systemTemp.createTempSync('bula_owner_');
    cafe = Cafe(dir, sqlite: true)..setUp();
    runCafeFlow(cafe);
    runTwoDayFlow(cafe);
    final store = cafe.hub.store as SqliteHubStore;
    while (true) {
      final events = store.unsyncedEvents(limit: 50);
      if (events.isEmpty) break;
      final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:${server.port}/api/hub/sync'),
      );
      req.headers
        ..set('Authorization', 'Bearer $hubToken')
        ..contentType = ContentType.json;
      req.add(
        utf8.encode(
          jsonEncode({
            'writer_generation': 1,
            'events': [for (final e in events) e.toJson()],
          }),
        ),
      );
      final res = await req.close();
      final body = jsonDecode(await utf8.decodeStream(res)) as Map;
      expect(body['status'], 'accepted', reason: '$body');
      store.markSynced(body['received_seq']! as int);
    }
  });

  tearDownAll(() async {
    client.close(force: true);
    await cafe.hub.close();
    dir.deleteSync(recursive: true);
    await server.close();
    await pool.close();
    await owner.close();
  });

  Future<Res> call(
    String method,
    String path, {
    Map<String, String>? form,
    List<Cookie> cookies = const [],
    String? origin,
  }) async {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    req.followRedirects = false;
    req.cookies.addAll(cookies);
    if (origin != null) req.headers.set('Origin', origin);
    if (form != null) {
      req.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      req.add(
        utf8.encode(
          form.entries
              .map(
                (e) =>
                    '${Uri.encodeQueryComponent(e.key)}='
                    '${Uri.encodeQueryComponent(e.value)}',
              )
              .join('&'),
        ),
      );
    }
    final res = await req.close();
    return Res(
      res.statusCode,
      await utf8.decodeStream(res),
      res.headers,
      res.cookies,
    );
  }

  String self() => 'http://127.0.0.1:${server.port}';

  Future<Cookie> signIn(String login) async {
    final r = await call(
      'POST',
      '/owner/login',
      form: {'login': login, 'password': pw},
      origin: self(),
    );
    expect(r.status, 303, reason: r.text);
    expect(r.location, '/owner');
    final c = r.cookies.singleWhere((c) => c.name == sessionCookieName);
    expect(c.httpOnly, isTrue);
    return Cookie(sessionCookieName, c.value);
  }

  String csrfOf(String html) =>
      RegExp(r'name="csrf" value="([0-9a-f]+)"').firstMatch(html)![1]!;

  Map<String, Object?> hubReport(int d) {
    final r = addisDay(2026, 12, d);
    return dayReport(cafe.hub.domainView, r.from, r.to).toJson();
  }

  test('the cloud report equals the hub report, day by day', () async {
    final me = await signIn('owner@example.test');
    for (final d in [18, 19, 20, 21]) {
      final day = '2026-12-$d';
      final r = await call('GET', '/api/me/report?day=$day', cookies: [me]);
      expect(r.status, 200, reason: r.text);
      final cloud = r.json;
      expect(cloud['day'], day);
      expect(cloud['branch'], {'id': branch, 'name': 'Main'});
      expect(cloud['last_update'], isNotNull);
      for (final k in ['day', 'branch', 'branches', 'last_update']) {
        cloud.remove(k);
      }
      expect(cloud, hubReport(d), reason: day);
    }
    // Spot check that the days are not empty by accident.
    expect(hubReport(19)['sales_santim'], 17733);
    expect(hubReport(20)['sales_santim'], 2000);
    expect(hubReport(20)['kitchen_queue'], 2);
    // No day given: today in Addis (20 Dec at 10:00).
    final today = await call('GET', '/api/me/report', cookies: [me]);
    expect(today.json['day'], '2026-12-20');
    expect(
      (await call('GET', '/api/me/report?branch=nope', cookies: [me])).status,
      404,
    );
  });

  test('another café sees none of café A', () async {
    final b = await signIn('owner-b@example.test');
    final r = await call('GET', '/api/me/report?day=2026-12-19', cookies: [b]);
    expect(r.status, 200);
    expect(r.json['sales_santim'], 0);
    expect(r.json['staff'], isEmpty);
    expect(r.json['last_update'], isNull);
    expect(
      (await call('GET', '/api/me/report?branch=$branch', cookies: [b])).status,
      404,
    );
    final page = await call('GET', '/owner?day=2026-12-19', cookies: [b]);
    expect(page.text, isNot(contains('Meron')));
    expect(page.text, contains('has not sent anything yet'));
  });

  test('dashboard pages show the hub numbers', () async {
    expect((await call('GET', '/owner')).location, '/owner/login');
    final me = await signIn('owner@example.test');
    final dash = await call('GET', '/owner?day=2026-12-19', cookies: [me]);
    expect(dash.status, 200);
    expect(dash.headers.value('content-security-policy'), appCsp);
    // Else browsers post this page's forms with `Origin: null` (refused).
    expect(dash.headers.value('referrer-policy'), 'same-origin');
    // Only Bula's own optional script (D-37), nothing inline.
    expect(
      dash.text,
      contains('<script src="/assets/bula.js" defer></script>'),
    );
    expect(dash.text, isNot(contains('<script>')));
    expect(RegExp('<script').allMatches(dash.text), hasLength(1));
    expect(dash.text, contains('177.33 birr'));
    expect(dash.text, contains('Buna'));
    expect(dash.text, contains('order came late'));
    expect(dash.text, contains('Last update from the café'));
    final today = await call('GET', '/owner', cookies: [me]);
    expect(today.text, contains('Open tables now'));
    expect(today.text, contains('20.00 birr'));

    final pays = await call(
      'GET',
      '/owner/payments?day=2026-12-19',
      cookies: [me],
    );
    expect(pays.text, contains('TX998877'));
    expect(pays.text, contains('Meron Girma'));
    expect(pays.text, contains('wrong table'));
    final appr = await call(
      'GET',
      '/owner/approvals?day=2026-12-20',
      cookies: [me],
    );
    expect(appr.text, contains('regular guest'));
    expect(appr.text, contains('Approved'));
    final staff = await call('GET', '/owner/staff', cookies: [me]);
    expect(staff.text, contains('Tigist Bekele'));
    final am = await call(
      'GET',
      '/owner?lang=am&day=2026-12-19',
      cookies: [me],
    );
    expect(am.text, contains('lang="am"'));
    expect(am.text, contains('ሽያጭ'));
    expect(am.text, contains('ቡና'));
    // A bad day falls back to today.
    final bad = await call('GET', '/owner?day=2026-02-30', cookies: [me]);
    expect(bad.status, 200);
  });

  test('a manager without "view financial reports" sees only staff', () async {
    final m = await signIn('manager@example.test');
    expect((await call('GET', '/owner', cookies: [m])).status, 403);
    expect((await call('GET', '/owner/payments', cookies: [m])).status, 403);
    expect((await call('GET', '/api/me/report', cookies: [m])).status, 403);
    final staff = await call('GET', '/owner/staff', cookies: [m]);
    expect(staff.status, 200);
    expect(staff.text, contains('Dawit Tesfaye'));
    final sub = await call('GET', '/owner/subscription', cookies: [m]);
    expect(sub.text, isNot(contains('name="code"')));
    final post = await call(
      'POST',
      '/owner/subscription',
      form: {'csrf': csrfOf(sub.text), 'code': 'BU-AAAA-BBBB-CCCC'},
      cookies: [m],
    );
    expect(post.status, 403);
  });

  test(
    'forms: token and same origin required; code through the page',
    () async {
      final me = await signIn('owner@example.test');
      final page = await call('GET', '/owner/subscription', cookies: [me]);
      expect(page.text, contains('No paid period yet'));
      final csrf = csrfOf(page.text);
      final noToken = await call(
        'POST',
        '/owner/subscription',
        form: {'code': 'x'},
        cookies: [me],
      );
      expect(noToken.status, 403);
      final elsewhere = await call(
        'POST',
        '/owner/subscription',
        form: {'csrf': csrf, 'code': 'x'},
        cookies: [me],
        origin: 'https://evil.example',
      );
      expect(elsewhere.status, 403);
      final crossLogin = await call(
        'POST',
        '/owner/login',
        form: {'login': 'owner@example.test', 'password': pw},
        origin: 'https://evil.example',
      );
      expect(crossLogin.status, 403);
      final nullOrigin = await call(
        'POST',
        '/owner/login',
        form: {'login': 'owner@example.test', 'password': pw},
        origin: 'null',
      );
      expect(nullOrigin.status, 403);
      expect(crossLogin.cookies, isEmpty);

      final wrong = await call(
        'POST',
        '/owner/subscription',
        form: {'csrf': csrf, 'code': 'BU-AAAA-BBBB-CCCC'},
        cookies: [me],
      );
      expect(wrong.status, 400);
      expect(wrong.text, contains(esc(codeRefused)));

      final code = await server.subs.makeCode(1, by: 'test');
      final ok = await call(
        'POST',
        '/owner/subscription',
        form: {'csrf': csrf, 'code': code},
        cookies: [me],
        origin: self(),
      );
      expect(ok.status, 200, reason: ok.text);
      expect(ok.text, contains('Code added'));
      expect(ok.text, contains('20 Jan 2027'));

      final out = await call(
        'POST',
        '/owner/logout',
        form: {'csrf': csrf},
        cookies: [me],
      );
      expect(out.status, 303);
      expect(
        (await call('GET', '/owner', cookies: [me])).location,
        '/owner/login',
      );
    },
  );

  test('wrong password: same answer, no cookie', () async {
    final r = await call(
      'POST',
      '/owner/login',
      form: {'login': 'owner@example.test', 'password': 'not-the-password'},
    );
    expect(r.status, 401);
    expect(r.cookies, isEmpty);
    expect(r.text, contains('Wrong login or password'));
  });

  String secretOn(String html) =>
      RegExp(r'id="newpw">([^<]+)<').firstMatch(html)![1]!;

  Future<String> accountId(String login) async =>
      (await owner.execute(
            Sql.named('SELECT id FROM web_account WHERE login = @l'),
            parameters: {'l': login},
          )).single.single!
          as String;

  test('team: the owner adds a manager, who must choose a password', () async {
    final me = await signIn('owner@example.test');
    final page = await call('GET', '/owner/team', cookies: [me]);
    expect(page.status, 200);
    expect(page.text, contains('Made-up manager'));
    expect(page.text, contains('What each role can do'));
    final csrf = csrfOf(page.text);
    Future<Res> team(Map<String, String> form) => call(
      'POST',
      '/owner/team',
      form: {'csrf': csrf, ...form},
      cookies: [me],
      origin: self(),
    );

    final added = await team({
      'do': 'add',
      'name': 'Made-up Helper',
      'login': ' Helper@Example.test ',
      'role': 'manager',
    });
    expect(added.status, 200, reason: added.text);
    final temp = secretOn(added.text);
    expect(temp, matches(RegExp(r'^[2-9a-z]{4}-[2-9a-z]{4}-[2-9a-z]{4}$')));
    expect(added.text, contains('helper@example.test'));
    // Shown once: the list does not carry it.
    expect(
      (await call('GET', '/owner/team', cookies: [me])).text,
      isNot(contains(temp)),
    );

    final dup = await team({
      'do': 'add',
      'name': 'Someone',
      'login': 'owner-b@example.test',
      'role': 'manager',
    });
    expect(dup.status, 409);
    expect(dup.text, contains('already used'));

    // First sign-in: only the account page until a new password is chosen.
    final first = await call(
      'POST',
      '/owner/login',
      form: {'login': 'helper@example.test', 'password': temp},
      origin: self(),
    );
    expect(first.status, 303);
    expect(first.location, '/owner/account');
    final h = Cookie(
      sessionCookieName,
      first.cookies.singleWhere((c) => c.name == sessionCookieName).value,
    );
    expect(
      (await call('GET', '/owner/staff', cookies: [h])).location,
      '/owner/account',
    );
    final acc = await call('GET', '/owner/account', cookies: [h]);
    expect(acc.text, contains('Choose your own password'));
    final hcsrf = csrfOf(acc.text);
    expect(
      (await call(
        'POST',
        '/owner/team',
        form: {'csrf': hcsrf, 'do': 'add'},
        cookies: [h],
      )).status,
      403,
    );
    expect(
      (await call('GET', '/api/me', cookies: [h])).json['must_change_password'],
      isTrue,
    );
    Future<Res> setPw(String current, String next, String repeat) => call(
      'POST',
      '/owner/account',
      form: {
        'csrf': hcsrf,
        'do': 'password',
        'current': current,
        'next': next,
        'repeat': repeat,
      },
      cookies: [h],
    );
    expect(
      (await setPw(temp, 'made-up-new-pass-1', 'other')).text,
      contains('not the same'),
    );
    expect(
      (await setPw('wrong', 'made-up-new-pass-1', 'made-up-new-pass-1')).status,
      400,
    );
    final changed = await setPw(
      temp,
      'made-up-new-pass-1',
      'made-up-new-pass-1',
    );
    expect(changed.status, 200, reason: changed.text);
    expect(changed.text, contains('Password changed'));
    expect((await call('GET', '/owner/staff', cookies: [h])).status, 200);
    // A manager does not manage the team.
    expect((await call('GET', '/owner/team', cookies: [h])).status, 403);

    // Reset: a new temporary password; the person's sessions end.
    final id = await accountId('helper@example.test');
    final reset = await team({'do': 'reset', 'id': id});
    expect(reset.status, 200);
    final temp2 = secretOn(reset.text);
    expect(temp2, isNot(temp));
    expect(
      (await call('GET', '/owner/staff', cookies: [h])).location,
      '/owner/login',
    );

    // Turned off: cannot sign in, even with the right password.
    expect((await team({'do': 'off', 'id': id})).text, contains('turned off'));
    expect(
      (await call(
        'POST',
        '/owner/login',
        form: {'login': 'helper@example.test', 'password': temp2},
      )).status,
      401,
    );
    expect((await team({'do': 'on', 'id': id})).text, contains('turned on'));
    expect((await team({'do': 'role', 'id': id, 'role': 'boss'})).status, 400);
    expect((await team({'do': 'role', 'id': id, 'role': 'owner'})).status, 200);

    // Nobody changes or deletes their own account here.
    final mine = await accountId('owner@example.test');
    final self_ = await team({'do': 'delete', 'id': mine});
    expect(self_.status, 400);
    expect(self_.text, contains('your own account'));

    final gone = await team({'do': 'delete', 'id': id});
    expect(gone.text, contains('Account deleted'));
    expect(
      (await owner.execute(
        "SELECT count(*) FROM web_account WHERE login = 'helper@example.test'",
      )).single.single,
      0,
    );
  });

  test('team: one café cannot see or change another café\'s accounts', () async {
    final me = await signIn('owner@example.test');
    final page = await call('GET', '/owner/team', cookies: [me]);
    expect(page.text, isNot(contains('owner-b@example.test')));
    final other = await accountId('owner-b@example.test');
    for (final act in ['off', 'reset', 'delete', 'role']) {
      final r = await call(
        'POST',
        '/owner/team',
        form: {
          'csrf': csrfOf(page.text),
          'do': act,
          'id': other,
          'role': 'manager',
        },
        cookies: [me],
      );
      expect(r.status, 404, reason: act);
    }
    // Row-level security, below the pages: café A's transaction changes no
    // row of café B, even when asked by login.
    final n = await inTenant(pool, tenant, (tx) async {
      final r = await tx.execute(
        "UPDATE web_account SET display_name = 'x' "
        "WHERE login = 'owner-b@example.test'",
      );
      return r.affectedRows;
    });
    expect(n, 0);
    await expectLater(
      inTenant(
        pool,
        tenant,
        (tx) => tx.execute(
          "INSERT INTO web_account (id, tenant_id, login, display_name, role, "
          "password_hash) VALUES ('acc-x', 'tenant-b', 'x@example.test', 'X', "
          "'owner', 'pbkdf2-sha256\$1\$a\$b')",
        ),
      ),
      throwsA(isA<ServerException>()),
    );
    expect(
      (await owner.execute(
        "SELECT disabled FROM web_account WHERE login = 'owner-b@example.test'",
      )).single.single,
      isFalse,
    );
  });

  test('search finds payments, staff, tables and menu, by role', () async {
    final me = await signIn('owner@example.test');
    Future<String> find(String q, Cookie c) async {
      final r = await call(
        'GET',
        '/owner/search?q=${Uri.encodeQueryComponent(q)}',
        cookies: [c],
      );
      expect(r.status, 200, reason: r.text);
      return r.text;
    }

    final pay = await find('tx9988', me);
    expect(pay, contains('<mark>TX9988</mark>77'));
    expect(pay, contains('/owner/payments?day=2026-12-19'));
    expect(await find('tigist', me), contains('<mark>Tigist</mark> Bekele'));
    expect(await find('Buna', me), contains('<mark>Buna</mark>'));
    expect(await find('T1', me), contains('<mark>T1</mark>'));
    expect(await find('made-up', me), contains('owner@example.test'));
    expect(await find('pay', me), contains('<mark>Pay</mark>ments'));
    expect(await find('x', me), contains('at least 2'));
    // LIKE wildcards are plain text.
    expect(await find('%%', me), contains('Nothing found'));
    expect(await find('__', me), contains('Nothing found'));

    final m = await signIn('manager@example.test');
    final hidden = await find('TX998877', m);
    expect(hidden, isNot(contains('/owner/payments?day=')));
    expect(hidden, isNot(contains('owner@example.test')));
    expect(await find('tigist', m), contains('<mark>Tigist</mark>'));
  });

  test('sorting, appearance, menu page and the script', () async {
    final me = await signIn('owner@example.test');
    final asc = (await call('GET', '/owner/staff', cookies: [me])).text;
    expect(asc.indexOf('Abebe'), lessThan(asc.indexOf('Tigist')));
    final desc = (await call(
      'GET',
      '/owner/staff?sort=name&dir=desc',
      cookies: [me],
    )).text;
    expect(desc.indexOf('Tigist'), lessThan(desc.indexOf('Abebe')));
    expect(desc, contains('aria-sort="descending"'));

    final menu = await call('GET', '/owner/menu', cookies: [me]);
    expect(menu.status, 200);
    expect(menu.text, contains('Buna'));

    final page = await call('GET', '/owner/staff', cookies: [me]);
    Future<Res> theme(String value, String back) => call(
      'POST',
      '/owner/theme',
      form: {'csrf': csrfOf(page.text), 'theme': value, 'back': back},
      cookies: [me],
    );
    final dark = await theme('dark', '/owner/staff?sort=name');
    expect(dark.status, 303);
    expect(dark.location, '/owner/staff?sort=name');
    final c = dark.cookies.singleWhere((c) => c.name == themeCookie);
    expect(c.value, 'dark');
    expect(
      (await call(
        'GET',
        '/owner/staff',
        cookies: [me, Cookie(themeCookie, 'dark')],
      )).text,
      contains('data-theme="dark"'),
    );
    expect((await theme('dark', 'https://evil.example/')).location, '/owner');
    expect((await theme('dark', '//evil.example/owner')).location, '/owner');
    expect((await theme('dark', '/admin/team')).location, '/owner');
    expect(
      (await theme(
        'weird',
        '/owner',
      )).cookies.singleWhere((c) => c.name == themeCookie).value,
      'system',
    );

    final js = await call('GET', '/assets/bula.js');
    expect(js.status, 200);
    expect(js.headers.contentType?.mimeType, 'text/javascript');
    expect(js.text, contains('data-toggle-password'));
    expect((await call('POST', '/assets/bula.js')).status, 405);
    expect(
      (await call(
        'GET',
        '/api/me',
        cookies: [me],
      )).json['must_change_password'],
      isFalse,
    );
  });
}
