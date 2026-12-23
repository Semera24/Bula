// W2 end to end on local PostgreSQL: operator admin, the /pay page with a
// MADE-UP telebirr receipt (no network), activation codes, account
// deletion requests and what the logs may contain.
import 'dart:convert';
import 'dart:io';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../../../packages/hub_core/test/support/psql.dart';

const testDb = 'bula_cloud_pay_test';
const pw = 'made-up-passw0rd';
const ownerLogin = 'owner@example.test';

final fixture = File('test/fixtures/telebirr-receipt.fixture.html')
    .readAsStringSync();

/// The made-up receipt with other values.
String receiptHtml({
  String txn = 'DLK0TEST01',
  String amount = '300 Birr',
  String date = '20-12-2026 10:15:00',
}) => fixture
    .replaceFirst('DLK0TEST01', txn)
    .replaceFirst('<td>300 Birr</td>', '<td>$amount</td>')
    .replaceFirst('20-12-2026 10:15:00', date);

/// A made-up telebirr SMS, balance included (it must never be kept).
String sms(String txn) =>
    'Dear Customer, You have transferred ETB 300.00 to Test Company PLC '
    '(2519****0099) on 20/12/2026 10:15:00. Your transaction number is $txn. '
    'Your current E-Money Account balance is ETB 4,321.98. To download your '
    'payment information please click this link: '
    'https://transactioninfo.ethiotelecom.et/receipt/$txn';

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
  var now = DateTime.utc(2026, 12, 20, 12);
  final receipts = <String, FetchResult>{};
  final logs = <String>[];
  final client = HttpClient();

  setUpAll(() async {
    Future<void> admin(String sql, {String db = 'postgres'}) =>
        env.run(database: db, sql: sql);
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
    for (final (t, name) in [('tenant-a', 'Café A'), ('tenant-b', 'Café B')]) {
      await createCafe(
        owner,
        tenantId: t,
        name: name,
        branchId: 'main',
        branchName: 'Main',
        trialDays: 0,
      );
    }
    // Café C gets the default free trial from the test clock.
    await createCafe(
      owner,
      tenantId: 'tenant-c',
      name: 'Café C',
      branchId: 'main',
      branchName: 'Main',
      now: now,
    );
    await addWebAccount(
      owner,
      tenantId: 'tenant-c',
      login: 'owner-c@example.test',
      displayName: 'Owner C',
      password: pw,
      iterations: 1000,
    );
    await addWebAccount(
      owner,
      tenantId: 'tenant-c',
      login: 'manager-c@example.test',
      displayName: 'Manager C',
      password: pw,
      role: 'manager',
      iterations: 1000,
    );
    await addWebAccount(
      owner,
      tenantId: 'tenant-a',
      login: ownerLogin,
      displayName: 'Owner A',
      password: pw,
      iterations: 1000,
    );
    await addWebAccount(
      owner,
      tenantId: 'tenant-b',
      login: 'owner-b@example.test',
      displayName: 'Owner B',
      password: pw,
      iterations: 1000,
    );
    await addOperator(
      owner,
      login: 'op@example.test',
      displayName: 'Op Admin',
      password: pw,
      iterations: 1000,
    );
    await addOperator(
      owner,
      login: 'viewer@example.test',
      displayName: 'Op Viewer',
      password: pw,
      role: 'viewer',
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
      log: logs.add,
      fetchReceipt: (txn) async =>
          receipts[txn] ?? const FetchResult(FetchStatus.notFound),
    );
    await server.start();
  });

  tearDownAll(() async {
    client.close(force: true);
    await server.close();
    await pool.close();
    await owner.close();
  });

  Future<Res> call(
    String method,
    String path, {
    Map<String, String>? form,
    Object? json,
    List<Cookie> cookies = const [],
  }) async {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    req.followRedirects = false;
    req.cookies.addAll(cookies);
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
    } else if (json != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(json)));
    }
    final res = await req.close();
    return Res(
      res.statusCode,
      await utf8.decodeStream(res),
      res.headers,
      res.cookies,
    );
  }

  /// Signs an operator in; returns the cookie and the form token.
  Future<(Cookie, String)> operator(String login) async {
    final r = await call(
      'POST',
      '/admin/login',
      form: {'login': login, 'password': pw},
    );
    expect(r.status, 303, reason: r.text);
    final c = r.cookies.singleWhere((c) => c.name == operatorCookie);
    expect(c.httpOnly, isTrue);
    expect(c.path, '/admin');
    return (Cookie(operatorCookie, c.value), csrfFor(c.value));
  }

  Future<Cookie> ownerSession([String login = ownerLogin]) async {
    final r = await call(
      'POST',
      '/api/auth/login',
      json: {'login': login, 'password': pw},
    );
    expect(r.status, 200, reason: r.text);
    return Cookie(
      sessionCookieName,
      r.cookies.singleWhere((c) => c.name == sessionCookieName).value,
    );
  }

  /// Pastes [pasted] on /pay; returns the status link path.
  Future<String> pay(String pasted) async {
    final r = await call('POST', '/pay', form: {'pasted': pasted});
    expect(r.status, 303, reason: r.text);
    return r.location!;
  }

  String codeOn(String html) =>
      RegExp(r'BU-[0-9A-Z]{4}-[0-9A-Z]{4}-[0-9A-Z]{4}').firstMatch(html)![0]!;

  test('pay page closed until an operator sets the receiver; forms need '
      'the token; viewers cannot change', () async {
    final closed = await call('GET', '/pay');
    expect(closed.status, 503);
    expect(closed.headers.value('content-security-policy'), htmlCsp);
    expect(
      (await call('POST', '/pay', form: {'pasted': sms('DLK0TEST09')})).status,
      503,
    );

    final away = await call('GET', '/admin/payments');
    expect(away.status, 303);
    expect(away.location, '/admin/login');

    final (c, csrf) = await operator('op@example.test');
    final settings = {
      'receiver_name': 'Test Company PLC',
      'receiver_number': '0911000099',
      'max_age_days': '3',
    };
    final noToken = await call(
      'POST',
      '/admin/settings',
      form: settings,
      cookies: [c],
    );
    expect(noToken.status, 403);
    final saved = await call(
      'POST',
      '/admin/settings',
      form: {...settings, 'csrf': csrf},
      cookies: [c],
    );
    expect(saved.status, 303);
    for (final (id, months, price) in [
      ('m1', '1', '300'),
      ('m3', '3', '850'),
    ]) {
      final r = await call(
        'POST',
        '/admin/plans',
        form: {'id': id, 'months': months, 'price': price, 'csrf': csrf},
        cookies: [c],
      );
      expect(r.status, 303, reason: r.text);
    }
    final dup = await call(
      'POST',
      '/admin/plans',
      form: {'id': 'm1b', 'months': '1', 'price': '300', 'csrf': csrf},
      cookies: [c],
    );
    expect(dup.status, 400, reason: 'two active plans with one price');

    final (v, vcsrf) = await operator('viewer@example.test');
    final seen = await call('GET', '/admin/settings', cookies: [v]);
    expect(seen.text, contains('09••••0099'));
    expect(seen.text, isNot(contains('0911000099')));
    final change = await call(
      'POST',
      '/admin/settings',
      form: {...settings, 'csrf': vcsrf},
      cookies: [v],
    );
    expect(change.status, 403);

    final open = await call('GET', '/pay');
    expect(open.status, 200);
    expect(open.text, contains('0911000099'));
    expect(open.text, contains('300.00'));
    expect(open.text, contains('850.00'));
  });

  test('a good receipt: paid at once, code on the status link, the SMS is '
      'not kept; the code adds a month once', () async {
    receipts['DLK0TEST01'] = FetchResult(
      FetchStatus.ok,
      receipt: parseReceipt(receiptHtml()),
    );
    final link = await pay(sms('DLK0TEST01'));
    expect(link, startsWith('/pay/s/'));
    final page = await call('GET', link);
    expect(page.status, 200);
    expect(page.text, contains('Paid ✓'));
    expect(page.text, isNot(contains('4,321.98')));
    final code = codeOn(page.text);

    final stored = await owner.execute(
      "SELECT row_to_json(p)::text FROM sub_payment p WHERE txn = 'DLK0TEST01'",
    );
    final row = stored.single.single! as String;
    expect(row, isNot(contains('4,321.98')));
    expect(row, isNot(contains('Test Payer')));
    expect(row, isNot(contains(code)));
    expect(row, contains('"status":"verified"'));

    expect(
      (await call('POST', '/pay', form: {'pasted': 'DLK0TEST01'})).status,
      409,
    );

    final me = await ownerSession();
    final typed = code.toLowerCase().replaceAll('-', ' ');
    final used = await call(
      'POST',
      '/api/me/activate',
      json: {'code': typed},
      cookies: [me],
    );
    expect(used.status, 200, reason: used.text);
    expect(used.json['paid_until'], '2027-01-20T12:00:00.000Z');
    final again = await call(
      'POST',
      '/api/me/activate',
      json: {'code': code},
      cookies: [me],
    );
    expect(again.status, 400);
    expect(again.json['error'], codeRefused);
    final other = await ownerSession('owner-b@example.test');
    expect(
      (await call(
        'POST',
        '/api/me/activate',
        json: {'code': code},
        cookies: [other],
      )).status,
      400,
    );
    expect((await call('GET', link)).text, contains('already used'));
    expect(
      (await call('GET', '/api/me', cookies: [me])).json['paid_until'],
      '2027-01-20T12:00:00.000Z',
    );
  });

  test(
    'receipt not readable: waits, checked again, flagged after 24 h',
    () async {
      final link = await pay('DLK0TEST02');
      expect((await call('GET', link)).text, contains('Checking your payment'));
      receipts['DLK0TEST02'] = FetchResult(
        FetchStatus.ok,
        receipt: parseReceipt(
          receiptHtml(txn: 'DLK0TEST02', amount: '850 Birr'),
        ),
      );
      await server.subs.recheckWaiting();
      final page = await call('GET', link);
      expect(page.text, contains('Paid ✓'));
      expect(page.text, contains('3 months'));

      final slow = await pay('DLK0TEST03');
      receipts['DLK0TEST03'] = const FetchResult(
        FetchStatus.unreachable,
        error: 'timeout',
      );
      now = now.add(const Duration(hours: 25));
      try {
        await server.subs.recheckWaiting();
        expect(
          (await call('GET', slow)).text,
          contains('A person will check it'),
        );
      } finally {
        now = now.subtract(const Duration(hours: 25));
      }
    },
  );

  test('a failed check is flagged; an operator approves or rejects', () async {
    receipts['DLK0TEST04'] = FetchResult(
      FetchStatus.ok,
      receipt: parseReceipt(receiptHtml(txn: 'DLK0TEST04', amount: '299 Birr')),
    );
    receipts['DLK0TEST05'] = FetchResult(
      FetchStatus.ok,
      receipt: parseReceipt(
        receiptHtml(txn: 'DLK0TEST05', date: '01-12-2026 10:15:00'),
      ),
    );
    final wrongAmount = await pay('DLK0TEST04');
    final tooOld = await pay('DLK0TEST05');
    expect(
      (await call('GET', wrongAmount)).text,
      contains('A person will check it'),
    );

    final (c, csrf) = await operator('op@example.test');
    final list = await call(
      'GET',
      '/admin/payments?status=flagged',
      cookies: [c],
    );
    expect(list.text, contains('DLK0TEST04'));
    expect(list.text, contains('not the price of any plan'));
    expect(list.text, contains('more than 3 days ago'));
    final ids = {
      for (final r in await owner.execute(
        "SELECT txn, id FROM sub_payment WHERE txn IN ('DLK0TEST04', 'DLK0TEST05')",
      ))
        r[0]! as String: r[1]! as int,
    };
    final ok = await call(
      'POST',
      '/admin/payments/${ids['DLK0TEST04']}/approve',
      form: {'plan': 'm1', 'csrf': csrf},
      cookies: [c],
    );
    expect(ok.status, 303, reason: ok.text);
    expect((await call('GET', wrongAmount)).text, contains('Paid ✓'));
    final twice = await call(
      'POST',
      '/admin/payments/${ids['DLK0TEST04']}/reject',
      form: {'reason': 'x', 'csrf': csrf},
      cookies: [c],
    );
    expect(twice.status, 400, reason: 'already decided');
    final no = await call(
      'POST',
      '/admin/payments/${ids['DLK0TEST05']}/reject',
      form: {'reason': 'Paid in November; please contact us.', 'csrf': csrf},
      cookies: [c],
    );
    expect(no.status, 303);
    final rejected = await call('GET', tooOld);
    expect(rejected.text, contains('Not accepted'));
    expect(rejected.text, contains('Paid in November'));
    expect(
      codeOn('${rejected.text} BU-0000-0000-0000'),
      'BU-0000-0000-0000',
      reason: 'no code on a rejected payment',
    );
  });

  test(
    'operator codes: shown once, redeem once; a cancelled code fails',
    () async {
      final (c, csrf) = await operator('op@example.test');
      final made = await call(
        'POST',
        '/admin/codes',
        form: {'months': '2', 'note': 'cash at the office', 'csrf': csrf},
        cookies: [c],
      );
      expect(made.status, 200);
      final code = codeOn(made.text);
      expect(
        (await call('GET', '/admin/codes', cookies: [c])).text,
        isNot(contains(code)),
      );
      final b = await ownerSession('owner-b@example.test');
      final r = await call(
        'POST',
        '/api/me/activate',
        json: {'code': code},
        cookies: [b],
      );
      expect(r.status, 200);
      expect(r.json['paid_until'], '2027-02-20T12:00:00.000Z');

      final second = codeOn(
        (await call(
          'POST',
          '/admin/codes',
          form: {'months': '1', 'csrf': csrf},
          cookies: [c],
        )).text,
      );
      final ref = codeHash(second).substring(0, 8);
      expect(
        (await call(
          'POST',
          '/admin/codes/$ref/cancel',
          form: {'csrf': csrf},
          cookies: [c],
        )).status,
        303,
      );
      expect(
        (await call(
          'POST',
          '/api/me/activate',
          json: {'code': second},
          cookies: [b],
        )).status,
        400,
      );
    },
  );

  test('account deletion: asked publicly, handled, masked, pruned', () async {
    final form = await call('GET', '/delete-account');
    expect(form.status, 200);
    expect(form.text, contains('within 30 days'));
    final sent = await call(
      'POST',
      '/delete-account',
      form: {'contact': '0911000777', 'cafe': 'Café Test', 'reason': 'closing'},
    );
    expect(sent.status, 200);
    expect(sent.text, contains('Request received'));
    final (c, csrf) = await operator('op@example.test');
    final list = await call('GET', '/admin/deletions', cookies: [c]);
    expect(list.text, contains('0911000777'));
    final id = (await owner.execute(
      "SELECT id FROM deletion_request WHERE cafe = 'Café Test'",
    )).single.single;
    await call(
      'POST',
      '/admin/deletions/$id/done',
      form: {'csrf': csrf},
      cookies: [c],
    );
    final after = await owner.execute(
      'SELECT contact, reason, status FROM deletion_request WHERE id = \$1',
      parameters: [id],
    );
    expect(after.single, ['09••••0777', null, 'done']);
    now = now.add(const Duration(days: 91));
    try {
      await server.pruneDaily();
    } finally {
      now = now.subtract(const Duration(days: 91));
    }
    expect(
      (await owner.execute('SELECT count(*) FROM deletion_request'))
          .single
          .single,
      0,
    );
  });

  test('public pages: privacy, Amharic, no scripts', () async {
    final p = await call('GET', '/privacy');
    expect(p.status, 200);
    expect(p.text, contains('/delete-account'));
    expect(p.text, isNot(contains('<script')));
    final am = await call('GET', '/pay?lang=am');
    expect(am.text, contains('lang="am"'));
    expect(am.text, contains('ለቡላ ይክፈሉ'));
    expect((await call('GET', '/nothing-here')).status, 404);
  });

  test(
    'admin: cafés, team, first password, search; viewers only look',
    () async {
      final (c, csrf) = await operator('op@example.test');
      final cafes = await call('GET', '/admin/cafes', cookies: [c]);
      expect(cafes.status, 200);
      expect(cafes.text, contains('Café A'));
      expect(cafes.text, contains('Owner B'));
      expect(cafes.text, contains('<script src="/assets/bula.js" defer>'));

      final found = await call('GET', '/admin/search?q=owner-b', cookies: [c]);
      expect(found.text, contains('<mark>owner-b</mark>@example.test'));
      expect(found.text, contains('Café B'));
      final cafe = await call('GET', '/admin/search?q=tenant-a', cookies: [c]);
      expect(cafe.text, contains('<mark>tenant-a</mark>'));

      final added = await call(
        'POST',
        '/admin/team',
        form: {
          'csrf': csrf,
          'do': 'add',
          'name': 'Made-up Operator',
          'login': 'new-op@example.test',
          'role': 'viewer',
        },
        cookies: [c],
      );
      expect(added.status, 200, reason: added.text);
      final temp = RegExp(r'id="newpw">([^<]+)<').firstMatch(added.text)![1]!;
      final first = await call(
        'POST',
        '/admin/login',
        form: {'login': 'new-op@example.test', 'password': temp},
      );
      expect(first.location, '/admin/account');
      final n = Cookie(
        operatorCookie,
        first.cookies.singleWhere((x) => x.name == operatorCookie).value,
      );
      expect(
        (await call('GET', '/admin/payments', cookies: [n])).location,
        '/admin/account',
      );
      final changed = await call(
        'POST',
        '/admin/account',
        form: {
          'csrf': csrfFor(n.value),
          'do': 'password',
          'current': temp,
          'next': 'made-up-op-pass-1',
          'repeat': 'made-up-op-pass-1',
        },
        cookies: [n],
      );
      expect(changed.text, contains('Password changed'));
      expect((await call('GET', '/admin/payments', cookies: [n])).status, 200);
      // A viewer sees the team but cannot change it.
      final seen = await call('GET', '/admin/team', cookies: [n]);
      expect(seen.text, contains('Op Admin'));
      expect(seen.text, isNot(contains('Add a person')));
      expect(
        (await call(
          'POST',
          '/admin/team',
          form: {'csrf': csrfFor(n.value), 'do': 'add'},
          cookies: [n],
        )).status,
        403,
      );
      // ...but changes their own name.
      final named = await call(
        'POST',
        '/admin/account',
        form: {
          'csrf': csrfFor(n.value),
          'do': 'profile',
          'name': 'Made-up Op 2',
        },
        cookies: [n],
      );
      expect(named.text, contains('Made-up Op 2'));
      final id =
          (await owner.execute(
                "SELECT id FROM operator_account WHERE login = 'new-op@example.test'",
              )).single.single!
              as String;
      final gone = await call(
        'POST',
        '/admin/team',
        form: {'csrf': csrf, 'do': 'delete', 'id': id},
        cookies: [c],
      );
      expect(gone.text, contains('Account deleted'));
      expect(
        (await call('GET', '/admin/payments', cookies: [n])).location,
        '/admin/login',
      );
    },
  );

  test('free trial: reminders before the end, a code adds after the trial, '
      'an ended service keeps the records readable', () async {
    final start = now;
    addTearDown(() => now = start);
    Future<Map<String, Object?>> service(Cookie c) async =>
        ((await call('GET', '/api/me', cookies: [c])).json['service']! as Map)
            .cast<String, Object?>();
    // Sessions last 12 hours: sign in again after each clock jump.
    var c = await ownerSession('owner-c@example.test');
    final trialEnd = start.add(const Duration(days: 14));

    expect(await service(c), {
      'state': 'trial',
      'until': trialEnd.toIso8601String(),
      'days_left': 14,
      'remind': false,
    });
    var page = await call('GET', '/owner', cookies: [c]);
    expect(page.status, 200);
    expect(page.text, isNot(contains('service-reminder')));
    var (op, csrf) = await operator('op@example.test');
    Future<void> signInAgain() async {
      c = await ownerSession('owner-c@example.test');
      (op, csrf) = await operator('op@example.test');
    }

    expect(
      (await call('GET', '/admin/cafes', cookies: [op])).text,
      contains('No café ends in the next 7 days.'),
    );

    // Day 8: 6 days left, reminders start (7 days before the end).
    now = start.add(const Duration(days: 8));
    await signInAgain();
    expect((await service(c))['days_left'], 6);
    expect((await service(c))['remind'], true);
    page = await call('GET', '/owner', cookies: [c]);
    expect(page.text, contains('Free trial: 6 days left'));
    expect(page.text, contains('href="/owner/subscription"'));
    final am = await call('GET', '/owner?lang=am', cookies: [c]);
    expect(am.text, contains('ነጻ ሙከራ፦ 6 ቀናት ቀርተዋል'));
    // A manager sees it too, without the renew link.
    final m = await ownerSession('manager-c@example.test');
    final mPage = (await call('GET', '/owner', cookies: [m])).text;
    expect(mPage, contains('Only the café owner can renew.'));
    expect(mPage, isNot(contains('<b>Renew</b>')));
    final cafes = (await call('GET', '/admin/cafes', cookies: [op])).text;
    expect(cafes, contains('Ending soon or just ended'));
    expect(cafes, contains('Trial</span> 6 days left'));
    expect(cafes, contains('owner-c@example.test'));

    // Paying on day 8 adds the month after the trial, not from today.
    final made = await call(
      'POST',
      '/admin/codes',
      form: {'months': '1', 'csrf': csrf},
      cookies: [op],
    );
    final r = await call(
      'POST',
      '/api/me/activate',
      json: {'code': codeOn(made.text)},
      cookies: [c],
    );
    expect(r.status, 200, reason: r.text);
    final paidEnd = DateTime.utc(2027, 2, 3, 12);
    expect(r.json['paid_until'], paidEnd.toIso8601String());
    expect((await service(c))['state'], 'active');
    expect((await service(c))['remind'], false);
    page = await call('GET', '/owner', cookies: [c]);
    expect(page.text, isNot(contains('service-reminder')));

    // A day after the end: ended, the dashboard still opens.
    now = paidEnd.add(const Duration(days: 1));
    await signInAgain();
    expect(await service(c), {
      'state': 'ended',
      'until': paidEnd.toIso8601String(),
      'days_left': 0,
      'remind': true,
    });
    page = await call('GET', '/owner', cookies: [c]);
    expect(page.status, 200);
    expect(page.text, contains('Your Bula service ended on'));
    expect(page.text, contains('you can still read them'));
    expect(
      (await call('GET', '/owner/subscription', cookies: [c])).text,
      contains('Service ended on'),
    );
    expect(
      (await call('GET', '/admin/cafes', cookies: [op])).text,
      contains('<span class="tag off">Ended</span>'),
    );
    // Eight days after the end it leaves the "ending soon" list.
    now = paidEnd.add(const Duration(days: 8));
    await signInAgain();
    expect(
      (await call('GET', '/admin/cafes', cookies: [op])).text,
      contains('No café ends in the next 7 days.'),
    );
  });

  test(
    'operators set the trial and reminder days; new cafés use them',
    () async {
      final (op, csrf) = await operator('op@example.test');
      final (viewer, vCsrf) = await operator('viewer@example.test');
      expect(
        (await call(
          'POST',
          '/admin/settings/service',
          form: {'trial_days': '30', 'remind_days': '5', 'csrf': vCsrf},
          cookies: [viewer],
        )).status,
        403,
      );
      final bad = await call(
        'POST',
        '/admin/settings/service',
        form: {'trial_days': '61', 'remind_days': '5', 'csrf': csrf},
        cookies: [op],
      );
      expect(bad.text, contains('Trial days must be between 0 and 60.'));
      final ok = await call(
        'POST',
        '/admin/settings/service',
        form: {'trial_days': '30', 'remind_days': '5', 'csrf': csrf},
        cookies: [op],
      );
      expect(ok.status, 303, reason: ok.text);
      final page = (await call('GET', '/admin/settings', cookies: [op])).text;
      expect(
        page,
        contains('name="trial_days" type="number" min="0" max="60" value="30"'),
      );
      expect(
        page,
        contains('name="remind_days" type="number" min="1" max="30" value="5"'),
      );

      await createCafe(
        owner,
        tenantId: 'tenant-d',
        name: 'Café D',
        branchId: 'main',
        branchName: 'Main',
        now: now,
      );
      final until = (await owner.execute(
        "SELECT paid_until, trial_until, paid_once FROM tenant_subscription "
        "WHERE tenant_id = 'tenant-d'",
      )).single;
      expect(
        (until[0]! as DateTime).toUtc(),
        now.add(const Duration(days: 30)),
      );
      expect(
        (until[1]! as DateTime).toUtc(),
        now.add(const Duration(days: 30)),
      );
      expect(until[2], false);

      // Trial 0: no service row at all.
      await call(
        'POST',
        '/admin/settings/service',
        form: {'trial_days': '0', 'remind_days': '7', 'csrf': csrf},
        cookies: [op],
      );
      await createCafe(
        owner,
        tenantId: 'tenant-e',
        name: 'Café E',
        branchId: 'main',
        branchName: 'Main',
        now: now,
      );
      expect(
        await owner.execute(
          "SELECT 1 FROM tenant_subscription WHERE tenant_id = 'tenant-e'",
        ),
        isEmpty,
      );
    },
  );

  test('logs carry no status-link tokens, codes or pasted text', () {
    final all = logs.join('\n');
    expect(all, isNot(contains('Dear Customer')));
    expect(all, isNot(contains('4,321.98')));
    expect(all, isNot(RegExp(r'/pay/s/[A-Za-z0-9_-]{20}')));
    expect(all, isNot(RegExp(r'BU-[0-9A-Z]{4}-')));
    expect(all, contains('POST /pay 303'));
  });
}
