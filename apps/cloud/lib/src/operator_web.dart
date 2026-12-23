/// The Guangut operators' admin pages (`/admin`, W2): subscription payments
/// (approve, reject, check again), activation codes, cafés, plans and the
/// company telebirr receiver, account deletion requests, the operator team
/// and a search over all of it.
///
/// Server-rendered HTML in the shared frame (web_ui.dart): every page works
/// without JavaScript (D-36); `/assets/bula.js` only adds shortcuts (D-37).
/// Every form carries a token derived from the session (on top of
/// SameSite=Strict cookies). Viewers can look but not change, and see the
/// receiver number masked.
library;

import 'dart:io';

import 'package:postgres/postgres.dart';

import 'account_pages.dart';
import 'accounts.dart';
import 'db.dart';
import 'http_util.dart';
import 'passwords.dart';
import 'sign_in.dart';
import 'subscriptions.dart';
import 'telebirr.dart';
import 'web_ui.dart';

const operatorCookie = 'bula_op';

String csrfFor(String sessionToken) =>
    hashToken('csrf|$sessionToken').substring(0, 32);

class _Op {
  const _Op(this.id, this.name, this.role, this.token, this.mustChange);
  final String id;
  final String name;
  final String role;
  final String token;
  final bool mustChange;
  bool get admin => role == 'admin';
  String get csrf => csrfFor(token);
}

String _money(Object? s) => s is int ? formatSantim(s) : '';
String _dt(Object? t) => t is DateTime ? fmtDateTime(t) : '';

const _statusWords = {
  'flagged': 'Needs a person',
  'waiting': 'Checking',
  'verified': 'Paid',
  'rejected': 'Rejected',
};

class OperatorWeb {
  OperatorWeb({
    required this.pool,
    required this.subs,
    required this.clock,
    required this.secureCookies,
    this.trustProxy = false,
    int iterations = passwordIterations,
  }) : signIn = SignIn(pool, operatorAccounts, clock),
       accounts = Accounts(
         pool,
         operatorAccounts,
         roles: const ['admin', 'viewer'],
         iterations: iterations,
       ),
       _limit = RateLimiter(20, const Duration(minutes: 10), clock);

  final Pool<Object?> pool;
  final Subscriptions subs;
  final DateTime Function() clock;
  final bool secureCookies;
  final bool trustProxy;
  final SignIn signIn;
  final Accounts accounts;
  final RateLimiter _limit;

  Future<bool> handle(HttpRequest req) async {
    final path = req.uri.path;
    if (path != '/admin' && !path.startsWith('/admin/')) return false;
    req.response.headers.set('X-Robots-Tag', 'noindex');
    final get = req.method == 'GET';
    final post = req.method == 'POST';
    if (path == '/admin/login') {
      if (get) return _loginPage(req).then((_) => true);
      if (post) return _login(req).then((_) => true);
    }
    final op = await _operator(req);
    if (op == null) {
      await redirect(req.response, '/admin/login');
      return true;
    }
    const firstAllowed = {'/admin/account', '/admin/logout', '/admin/theme'};
    if (op.mustChange && !firstAllowed.contains(path)) {
      if (post) throw const HttpError(403, 'Choose your own password first.');
      await redirect(req.response, '/admin/account');
      return true;
    }
    Map<String, String> form = const {};
    if (post) {
      form = await readForm(req, 16 * 1024);
      if (!constantTimeEquals(
        (form['csrf'] ?? '').codeUnits,
        op.csrf.codeUnits,
      )) {
        throw const HttpError(403, 'The form expired. Reload the page.');
      }
      switch (path) {
        case '/admin/logout':
          await signIn.end(op.token);
          req.response.cookies.add(
            sessionCookie(
              operatorCookie,
              '',
              secure: secureCookies,
              path: '/admin',
              maxAge: Duration.zero,
            ),
          );
          await redirect(req.response, '/admin/login');
          return true;
        case '/admin/theme':
          setTheme(req, form['theme'], secure: secureCookies);
          await redirect(req.response, safeBack(form['back'], '/admin'));
          return true;
        case '/admin/account':
          await _account(req, op, form: form);
          return true;
      }
      if (!op.admin) {
        throw const HttpError(403, 'Viewers cannot change anything.');
      }
    }
    final seg = path.split('/').where((s) => s.isNotEmpty).toList();
    try {
      switch ((req.method, seg)) {
        case ('GET', ['admin']):
          await redirect(req.response, '/admin/payments');
        case ('GET', ['admin', 'payments']):
          await _payments(req, op);
        case ('POST', ['admin', 'payments', final id, final action]):
          await _paymentAction(req, op, int.parse(id), action, form);
        case ('GET', ['admin', 'codes']):
          await _codes(req, op);
        case ('POST', ['admin', 'codes']):
          final months = int.tryParse(form['months'] ?? '') ?? 0;
          final code = await subs.makeCode(
            months,
            by: op.name,
            note: form['note'],
          );
          await _codes(req, op, made: code);
        case ('POST', ['admin', 'codes', final ref, 'cancel']):
          await subs.cancelCode(ref);
          await redirect(req.response, '/admin/codes');
        case ('GET', ['admin', 'cafes']):
          await _cafes(req, op);
        case ('GET', ['admin', 'settings']):
          await _settings(req, op);
        case ('POST', ['admin', 'settings']):
          await subs.setSettings(
            receiverName: form['receiver_name'] ?? '',
            receiverNumber: form['receiver_number'] ?? '',
            maxAgeDays: int.tryParse(form['max_age_days'] ?? '') ?? 0,
            by: op.name,
          );
          await redirect(req.response, '/admin/settings?saved=1');
        case ('POST', ['admin', 'settings', 'service']):
          await subs.setServiceSettings(
            trialDays: int.tryParse(form['trial_days'] ?? '') ?? -1,
            remindDays: int.tryParse(form['remind_days'] ?? '') ?? 0,
            by: op.name,
          );
          await redirect(req.response, '/admin/settings?saved=1');
        case ('POST', ['admin', 'plans']):
          await subs.setPlan(
            (form['id'] ?? '').trim(),
            int.tryParse(form['months'] ?? '') ?? 0,
            amountToSantim('${(form['price'] ?? '').trim()} birr') ?? 0,
          );
          await redirect(req.response, '/admin/settings?saved=1');
        case ('POST', ['admin', 'plans', final id, 'retire']):
          await subs.retirePlan(id);
          await redirect(req.response, '/admin/settings');
        case ('GET', ['admin', 'deletions']):
          await _deletions(req, op);
        case ('POST', ['admin', 'deletions', final id, final action])
            when action == 'done' || action == 'dismiss':
          await subs.closeDeletion(
            int.parse(id),
            done: action == 'done',
            by: op.name,
          );
          await redirect(req.response, '/admin/deletions');
        case ('GET', ['admin', 'team']):
          await _team(req, op);
        case ('POST', ['admin', 'team']):
          await _team(req, op, form: form);
        case ('GET', ['admin', 'account']):
          await _account(req, op);
        case ('GET', ['admin', 'search']):
          await _search(req, op);
        default:
          throw const HttpError(404, 'Not found.');
      }
    } on ArgumentError catch (e) {
      final back = switch (seg.length > 1 ? seg[1] : '') {
        'codes' => 'codes',
        'settings' || 'plans' => 'settings',
        _ => 'payments',
      };
      await _send(
        req,
        op,
        active: back,
        title: 'Not saved',
        status: 400,
        body:
            '${msg('err', '${e.message}')}<a class="btn plain" href="/admin/$back">Back</a>',
      );
    } on FormatException {
      throw const HttpError(400, 'Bad request.');
    }
    return true;
  }

  Future<_Op?> _operator(HttpRequest req) async {
    final token = cookieValue(req, operatorCookie);
    final id = await signIn.accountFor(token);
    if (id == null) return null;
    final a = (await rows(
      pool,
      'SELECT display_name, role, must_change_password FROM operator_account '
      r'WHERE id = $1',
      [id],
    )).single;
    return _Op(
      id,
      a['display_name']! as String,
      a['role']! as String,
      token!,
      a['must_change_password'] == true,
    );
  }

  // ---------- frame ----------

  static const _nav = [
    NavGroup('Subscriptions', [
      NavItem('payments', '/admin/payments', 'Payments', 'payments'),
      NavItem('codes', '/admin/codes', 'Codes', 'codes'),
      NavItem('cafes', '/admin/cafes', 'Cafés', 'cafes'),
    ]),
    NavGroup('Settings', [
      NavItem('settings', '/admin/settings', 'Plans & receiver', 'settings'),
      NavItem('deletions', '/admin/deletions', 'Delete requests', 'deletions'),
      NavItem('team', '/admin/team', 'Team', 'team'),
    ]),
  ];

  static const _titles = {
    'payments': 'Payments',
    'codes': 'Codes',
    'cafes': 'Cafés',
    'settings': 'Plans & receiver',
    'deletions': 'Delete requests',
    'team': 'Team',
    'account': 'My account',
    'search': 'Search',
  };

  Future<void> _send(
    HttpRequest req,
    _Op op, {
    required String active,
    required String body,
    String? title,
    int status = 200,
    String searchQuery = '',
  }) {
    final s = req.uri.toString();
    return sendPage(
      req.response,
      status,
      frame(
        lang: 'en',
        theme: themeOf(req),
        title: title ?? _titles[active] ?? 'Bula',
        area: '/admin',
        areaName: 'Operators',
        nav: _nav,
        active: active,
        body: body,
        userName: op.name,
        userRole: op.admin ? 'Admin' : 'Viewer (look only)',
        csrf: op.csrf,
        searchAction: '/admin/search',
        searchQuery: searchQuery,
        here: s.length > 400 ? req.uri.path : s,
        words: const FrameWords(
          searchHint: 'Search cafés, owners, transactions, codes…',
        ),
      ),
    );
  }

  // ---------- sign in ----------

  Future<void> _loginPage(
    HttpRequest req, {
    String? error,
    int status = 200,
    String login = '',
  }) => sendPage(
    req.response,
    status,
    loginPage(
      lang: 'en',
      theme: themeOf(req),
      title: 'Operator sign-in',
      subtitle: 'Bula subscriptions, codes and cafés.',
      action: '/admin/login',
      loginLabel: 'Email or phone',
      passwordLabel: 'Password',
      button: 'Sign in',
      error: error,
      login: login,
    ),
  );

  Future<void> _login(HttpRequest req) async {
    if (!_limit.allow(clientAddress(req, trustProxy: trustProxy))) {
      return _loginPage(
        req,
        error: 'Too many tries from here. Wait 10 minutes.',
        status: 429,
      );
    }
    final f = await readForm(req, 4096);
    final r = await signIn.attempt(f['login'] ?? '', f['password'] ?? '');
    if (r == null) {
      return _loginPage(
        req,
        error: loginRefused,
        status: 401,
        login: (f['login'] ?? '').trim(),
      );
    }
    req.response.cookies.add(
      sessionCookie(
        operatorCookie,
        r.token,
        secure: secureCookies,
        path: '/admin',
        maxAge: sessionLifetime,
      ),
    );
    await redirect(
      req.response,
      r.mustChange ? '/admin/account' : '/admin/payments',
    );
  }

  // ---------- payments ----------

  Future<void> _payments(HttpRequest req, _Op op) async {
    const statuses = ['flagged', 'waiting', 'verified', 'rejected'];
    final status = statuses.contains(req.uri.queryParameters['status'])
        ? req.uri.queryParameters['status']!
        : 'flagged';
    final counts = await subs.counts();
    final plans = await subs.plans();
    final list = await subs.payments(status);
    final tabs = [
      for (final s in statuses)
        '<a class="btn ${s == status ? 'blue' : 'plain'}" href="/admin/payments?status=$s"'
            '${s == status ? ' aria-current="page"' : ''}>'
            '${_statusWords[s]} <span class="tag">${counts[s] ?? 0}</span></a>',
    ].join();
    final planOptions = [
      for (final p in plans)
        '<option value="${esc(p.id)}">${p.months} mo · ${formatSantim(p.amountSantim)} birr</option>',
    ].join();
    String actions(Map<String, Object?> p) {
      if (!op.admin ||
          !(p['status'] == 'waiting' || p['status'] == 'flagged')) {
        return '';
      }
      final id = p['id'];
      final h = '<input type="hidden" name="csrf" value="${op.csrf}">';
      return '<div style="display:flex;flex-direction:column;gap:6px">'
          '<form class="inline" method="post" action="/admin/payments/$id/approve">$h'
          '<select name="plan" required aria-label="Plan">$planOptions</select>'
          '<button>Approve</button></form>'
          '<form class="inline" method="post" action="/admin/payments/$id/reject" '
          'data-confirm="Reject this payment? The payer sees the reason.">$h'
          '<input name="reason" placeholder="Why (payer sees it)" maxlength="300" required>'
          '<button class="danger">Reject</button></form>'
          '<form class="inline" method="post" action="/admin/payments/$id/recheck">$h'
          '<button class="plain">Check receipt again</button></form></div>';
    }

    final canAct = op.admin && (status == 'waiting' || status == 'flagged');
    final cols = [
      const Col('sent', 'Sent'),
      const Col('txn', 'Transaction'),
      const Col('amount', 'Amount', numeric: true),
      const Col('paid', 'Paid at'),
      const Col('plan', 'Plan'),
      const Col('why', 'Why / who'),
      if (canAct) const Col('act', '', sortable: false),
    ];
    final rows = [
      for (final p in list)
        Row(
          [
            '${_dt(p['created_at'])}<div class="mut">${p['tries']} ${p['tries'] == 1 ? 'check' : 'checks'}</div>',
            '<code>${esc(p['txn'])}</code>',
            _money(p['amount_santim']),
            _dt(p['paid_at']),
            '${esc(p['plan_id'] ?? '')}${p['months'] == null ? '' : ' (${p['months']} mo)'}',
            '${esc(p['reason'] ?? '')}<div class="mut">${esc(p['decided_by'] ?? '')}'
                '${p['used_by_tenant'] == null ? '' : ' · code used by ${esc(p['used_by_tenant'])}'}</div>',
            if (canAct) actions(p),
          ],
          {
            'sent': p['created_at'],
            'txn': p['txn'],
            'amount': p['amount_santim'],
            'paid': p['paid_at'],
            'plan': p['months'],
            'why': p['reason'],
          },
        ),
    ];
    await _send(
      req,
      op,
      active: 'payments',
      body:
          '<div class="daybar">$tabs</div>'
          '<div class="card">${dataTable(uri: req.uri, cols: cols, rows: rows, defaultSort: 'sent', defaultDesc: true, empty: 'Nothing here.', id: 'payments')}</div>'
          '<p class="mut">Times are Addis Ababa time. A waiting payment is checked '
          'again every 5 minutes and flagged after 24 hours.</p>',
    );
  }

  Future<void> _paymentAction(
    HttpRequest req,
    _Op op,
    int id,
    String action,
    Map<String, String> form,
  ) async {
    switch (action) {
      case 'approve':
        await subs.approve(id, form['plan'] ?? '', by: op.name);
      case 'reject':
        await subs.reject(id, form['reason'] ?? '', by: op.name);
      case 'recheck':
        await subs.recheck(id);
      default:
        throw const HttpError(404, 'Not found.');
    }
    await redirect(req.response, '/admin/payments?status=flagged');
  }

  // ---------- codes ----------

  Future<void> _codes(HttpRequest req, _Op op, {String? made}) async {
    final list = await subs.codes();
    final h = '<input type="hidden" name="csrf" value="${op.csrf}">';
    final makeForm = op.admin
        ? '<div class="card"><h2>Make a code</h2>'
              '<form method="post" action="/admin/codes">$h<div class="formgrid">'
              '<div><label for="c-months">Months</label><input id="c-months" name="months" '
              'type="number" min="1" max="24" value="1" required style="width:100%"></div>'
              '<div><label for="c-note">Note</label><input id="c-note" name="note" maxlength="200" '
              'placeholder="e.g. paid cash at the office" style="width:100%"></div></div>'
              '<p><button class="blue">${icon('codes', size: 18)}Make a code</button></p></form></div>'
        : '';
    final shown = made == null
        ? ''
        : '<div class="msg ok" role="status">Give this code to the café now. It is shown only once:'
              '<div style="display:flex;gap:10px;align-items:center;margin-top:6px">'
              '<span class="secret" id="newcode">${esc(made)}</span>'
              '<button type="button" class="plain" data-copy="newcode" hidden>Copy</button></div></div>';
    String used(Map<String, Object?> c) => c['used_at'] == null
        ? (c['cancelled_at'] == null
              ? '<span class="tag new">Not used</span>'
              : '<span class="tag cancelled">Cancelled</span>')
        : '<span class="tag done">Used</span> <span class="mut">${_dt(c['used_at'])} · ${esc(c['used_by_tenant'])}</span>';
    final cols = [
      const Col('ref', 'Ref'),
      const Col('months', 'Months', numeric: true),
      const Col('source', 'From'),
      const Col('made', 'Made'),
      const Col('used', 'Used'),
      if (op.admin) const Col('act', '', sortable: false),
    ];
    final rows = [
      for (final c in list)
        Row(
          [
            '<code>${esc(c['ref'])}</code>',
            '${c['months']}',
            '${esc(c['source'])}${c['note'] == null ? '' : '<div class="mut">${esc(c['note'])}</div>'}',
            '${_dt(c['created_at'])}<div class="mut">${esc(c['created_by'])}</div>',
            used(c),
            if (op.admin)
              c['used_at'] == null &&
                      c['cancelled_at'] == null &&
                      c['source'] == 'operator'
                  ? '<form class="inline" method="post" action="/admin/codes/${esc(c['ref'])}/cancel" '
                        'data-confirm="Cancel this code? It can no longer be used.">$h'
                        '<button class="danger">Cancel</button></form>'
                  : '',
          ],
          {
            'ref': c['ref'],
            'months': c['months'],
            'source': c['source'],
            'made': c['created_at'],
            'used': c['used_at'] == null
                ? (c['cancelled_at'] == null ? 0 : 2)
                : 1,
          },
        ),
    ];
    await _send(
      req,
      op,
      active: 'codes',
      body:
          '$shown$makeForm<div class="card"><h2>Codes</h2>'
          '${dataTable(uri: req.uri, cols: cols, rows: rows, defaultSort: 'made', defaultDesc: true, empty: 'No codes yet.', id: 'codes')}</div>',
    );
  }

  // ---------- cafés ----------

  Future<void> _cafes(HttpRequest req, _Op op) async {
    final list = await rows(
      pool,
      'SELECT t.id, t.name, t.status, t.created_at, s.paid_until, '
      's.paid_once, '
      "(SELECT string_agg(a.display_name, ', ' ORDER BY a.display_name) "
      "FROM web_account a WHERE a.tenant_id = t.id AND a.role = 'owner') "
      'AS owners, (SELECT count(*)::int FROM web_account a '
      'WHERE a.tenant_id = t.id) AS accounts '
      'FROM tenant t LEFT JOIN tenant_subscription s ON s.tenant_id = t.id '
      'ORDER BY t.name',
    );
    final last = <String, DateTime?>{};
    for (final t in list) {
      final id = t['id']! as String;
      last[id] = await inTenant(pool, id, (tx) async {
        final r = await rows(
          tx,
          'SELECT max(committed_at) AS at FROM sync_event',
        );
        return r.single['at'] as DateTime?;
      });
    }
    final settings = await subs.settings();
    final now = clock();
    Service svc(Map<String, Object?> t) => Service.at(
      now: now,
      until: (t['paid_until'] as DateTime?)?.toUtc(),
      paidOnce: t['paid_once'] == true,
      remindDays: settings.remindDays,
    );
    String paid(Map<String, Object?> t) {
      final v = svc(t);
      final (cls, word) = switch (v.state) {
        ServiceState.none => ('off', 'No service'),
        ServiceState.ended => ('off', 'Ended'),
        ServiceState.trial => (v.remind ? 'pending' : 'active', 'Trial'),
        ServiceState.active => (v.remind ? 'pending' : 'active', 'Paid'),
      };
      final until = v.until;
      return '<span class="tag $cls">$word</span>'
          '${until == null ? '' : ' ${fmtDate(until)}'}'
          '${v.state == ServiceState.trial || v.state == ServiceState.active ? '<div class="mut">${_daysLeft(v.daysLeft)}</div>' : ''}';
    }

    const cols = [
      Col('name', 'Café'),
      Col('status', 'Status'),
      Col('paid', 'Service until'),
      Col('owners', 'Owners'),
      Col('accounts', 'Accounts', numeric: true),
      Col('sync', 'Last sync'),
      Col('since', 'Since'),
    ];
    final table = [
      for (final t in list)
        Row(
          [
            '<b>${esc(t['name'])}</b><div class="mut"><code>${esc(t['id'])}</code></div>',
            '<span class="tag ${t['status'] == 'active'
                ? 'active'
                : t['status'] == 'trial'
                ? 'pending'
                : 'off'}">${esc(t['status'])}</span>',
            paid(t),
            esc(t['owners'] ?? ''),
            '${t['accounts']}',
            last[t['id']] == null
                ? '<span class="mut">Never</span>'
                : fmtDateTime(last[t['id']]!),
            _dt(t['created_at']).split(',').first,
          ],
          {
            'name': t['name'],
            'status': t['status'],
            'paid': t['paid_until'],
            'owners': t['owners'],
            'accounts': t['accounts'],
            'sync': last[t['id']],
            'since': t['created_at'],
          },
        ),
    ];
    await _send(
      req,
      op,
      active: 'cafes',
      body:
          '${await _endingSoonCard(req, settings, now)}'
          '<div class="card">${dataTable(uri: req.uri, cols: cols, rows: table, defaultSort: 'name', empty: 'No cafés yet.', id: 'cafes')}'
          '<p class="mut">Cafés and their first owner account are added with the '
          '<code>admin</code> command on the server (docs/DEPLOY.md). Owners add '
          'their own managers on /owner/team.</p></div>',
    );
  }

  static String _daysLeft(int n) => n == 1 ? '1 day left' : '$n days left';

  /// Cafés whose service ends within the reminder days or ended in the
  /// last week: the ones to call about renewing.
  Future<String> _endingSoonCard(
    HttpRequest req,
    Settings settings,
    DateTime now,
  ) async {
    final list = await subs.endingSoon(known: settings);
    const cols = [
      Col('name', 'Café'),
      Col('state', 'Service'),
      Col('until', 'Ends'),
      Col('owners', 'Owner sign-in'),
    ];
    final table = [
      for (final t in list)
        () {
          final v = Service.at(
            now: now,
            until: (t['paid_until'] as DateTime?)?.toUtc(),
            paidOnce: t['paid_once'] == true,
            remindDays: settings.remindDays,
          );
          final word = switch (v.state) {
            ServiceState.ended => '<span class="tag off">Ended</span>',
            ServiceState.trial =>
              '<span class="tag pending">Trial</span> ${_daysLeft(v.daysLeft)}',
            _ =>
              '<span class="tag pending">Paid</span> ${_daysLeft(v.daysLeft)}',
          };
          return Row(
            [
              '<b>${esc(t['name'])}</b><div class="mut"><code>${esc(t['id'])}</code></div>',
              word,
              fmtDate(v.until!),
              esc(t['owners'] ?? ''),
            ],
            {
              'name': t['name'],
              'state': v.state.index,
              'until': t['paid_until'],
              'owners': t['owners'],
            },
          );
        }(),
    ];
    return '<div class="card"><h2>Ending soon or just ended</h2>'
        '${dataTable(uri: req.uri, cols: cols, rows: table, defaultSort: 'until', empty: 'No café ends in the next ${settings.remindDays} days.', id: 'ending', filter: false)}'
        '<p class="mut">Services ending in the next ${settings.remindDays} days, and those that ended in the last $endedListDays days. '
        'Owners see the same reminder on their pages. Nothing is switched off when a service ends: the café keeps its records.</p></div>';
  }

  // ---------- settings ----------

  Future<void> _settings(HttpRequest req, _Op op) async {
    final s = await subs.settings();
    final plans = await subs.plans(activeOnly: false);
    final activeIds = {for (final p in await subs.plans()) p.id};
    final h = '<input type="hidden" name="csrf" value="${op.csrf}">';
    final number = op.admin
        ? (s.receiverNumber ?? '')
        : maskNumber(s.receiverNumber);
    final saved = req.uri.queryParameters['saved'] == '1'
        ? msg('ok', 'Saved.')
        : '';
    final receiver = op.admin
        ? '<form method="post" action="/admin/settings">$h<div class="formgrid">'
              '<div><label for="r-name">Receiver name, exactly as on the telebirr receipt</label>'
              '<input id="r-name" name="receiver_name" maxlength="120" value="${esc(s.receiverName)}" required style="width:100%"></div>'
              '<div><label for="r-number">Receiver telebirr number</label>'
              '<input id="r-number" name="receiver_number" value="${esc(number)}" required style="width:100%"></div>'
              '<div><label for="r-age">Accept receipts up to (days old)</label>'
              '<input id="r-age" name="max_age_days" type="number" min="1" max="30" value="${s.maxAgeDays}" style="width:100%"></div>'
              '</div><p><button class="blue">Save</button></p></form>'
        : '<p>${esc(s.receiverName)} · ${esc(number)} · ${s.maxAgeDays} days</p>';
    const serviceNote =
        '<p class="mut">The trial applies to cafés added from now on; cafés already added keep theirs. '
        'A code paid during the trial adds its months after the trial ends. '
        'When a service ends, owners see a reminder; nothing is switched off and records stay readable.</p>';
    final service = op.admin
        ? '<form method="post" action="/admin/settings/service">$h<div class="formgrid">'
              '<div><label for="s-trial">Free trial for a new café (days, 0 = none)</label>'
              '<input id="s-trial" name="trial_days" type="number" min="0" max="60" value="${s.trialDays}" required style="width:100%"></div>'
              '<div><label for="s-remind">Remind owners before the end (days)</label>'
              '<input id="s-remind" name="remind_days" type="number" min="1" max="30" value="${s.remindDays}" required style="width:100%"></div>'
              '</div><p><button class="blue">Save</button></p></form>$serviceNote'
        : '<p>Trial ${s.trialDays} days · reminders from ${s.remindDays} days before the end</p>$serviceNote';
    final cols = [
      const Col('id', 'Id'),
      const Col('months', 'Months', numeric: true),
      const Col('price', 'Price (birr)', numeric: true),
      const Col('status', 'Status'),
      if (op.admin) const Col('act', '', sortable: false),
    ];
    final planRows = [
      for (final p in plans)
        Row(
          [
            '<code>${esc(p.id)}</code>',
            '${p.months}',
            formatSantim(p.amountSantim),
            activeIds.contains(p.id)
                ? '<span class="tag active">Active</span>'
                : '<span class="tag off">Retired</span>',
            if (op.admin)
              activeIds.contains(p.id)
                  ? '<form class="inline" method="post" action="/admin/plans/${esc(p.id)}/retire" '
                        'data-confirm="Retire this plan? The pay page stops offering it.">$h'
                        '<button class="danger">Retire</button></form>'
                  : '',
          ],
          {
            'id': p.id,
            'months': p.months,
            'price': p.amountSantim,
            'status': activeIds.contains(p.id) ? 0 : 1,
          },
        ),
    ];
    final addPlan = op.admin
        ? '<form method="post" action="/admin/plans">$h<div class="formgrid">'
              '<div><label for="p-id">Id</label><input id="p-id" name="id" placeholder="e.g. m1" pattern="[a-z0-9-]{1,32}" required style="width:100%"></div>'
              '<div><label for="p-months">Months</label><input id="p-months" name="months" type="number" min="1" max="24" required style="width:100%"></div>'
              '<div><label for="p-price">Price in birr</label><input id="p-price" name="price" placeholder="e.g. 300" required style="width:100%"></div>'
              '</div><p><button class="blue">Add or update plan</button></p></form>'
              '<p class="mut">Each active plan needs its own price: the paid amount tells which plan was bought.</p>'
        : '';
    await _send(
      req,
      op,
      active: 'settings',
      body:
          '$saved<div class="card"><h2>Company telebirr receiver</h2>$receiver'
          '<p class="mut">The /pay page stays closed until this is set. It is stored only here, never in the code.</p></div>'
          '<div class="card"><h2>Free trial and reminders</h2>$service</div>'
          '<div class="card"><h2>Plans</h2>'
          '${dataTable(uri: req.uri, cols: cols, rows: planRows, defaultSort: 'months', empty: 'No plans yet.', id: 'plans', filter: false)}'
          '$addPlan</div>',
    );
  }

  // ---------- deletion requests ----------

  Future<void> _deletions(HttpRequest req, _Op op) async {
    final list = await subs.deletionRequests();
    final h = '<input type="hidden" name="csrf" value="${op.csrf}">';
    final cols = [
      const Col('asked', 'Asked'),
      const Col('contact', 'Contact'),
      const Col('cafe', 'Café'),
      const Col('why', 'Why'),
      const Col('status', 'Status'),
      if (op.admin) const Col('act', '', sortable: false),
    ];
    final table = [
      for (final d in list)
        Row(
          [
            _dt(d['created_at']),
            esc(d['contact']),
            esc(d['cafe'] ?? ''),
            esc(d['reason'] ?? ''),
            '<span class="tag ${esc(d['status'])}">${esc(d['status'])}</span>'
                '${d['done_by'] == null ? '' : '<div class="mut">${esc(d['done_by'])} · ${_dt(d['done_at'])}</div>'}',
            if (op.admin)
              d['status'] == 'new'
                  ? '<div style="display:flex;gap:6px;flex-wrap:wrap">'
                        '<form class="inline" method="post" action="/admin/deletions/${d['id']}/done" '
                        'data-confirm="Mark as done? Only after the person\'s account and personal data were deleted.">$h'
                        '<button>Done: data deleted</button></form>'
                        '<form class="inline" method="post" action="/admin/deletions/${d['id']}/dismiss">$h'
                        '<button class="plain">Dismiss</button></form></div>'
                  : '',
          ],
          {
            'asked': d['created_at'],
            'contact': d['contact'],
            'cafe': d['cafe'],
            'why': d['reason'],
            'status': d['status'] == 'new' ? 0 : 1,
          },
        ),
    ];
    await _send(
      req,
      op,
      active: 'deletions',
      body:
          '<div class="card">${dataTable(uri: req.uri, cols: cols, rows: table, defaultSort: 'status', empty: 'No requests.', id: 'deletions')}'
          '<p class="mut">Answer within 30 days. Delete the person\'s account and personal data; keep the café\'s books for the legal period (D-35). '
          'After "Done" or "Dismiss" the contact is masked, and the request is removed after 90 days.</p></div>',
    );
  }

  // ---------- team and account ----------

  static const _roles = [
    RoleInfo(
      'admin',
      'Admin',
      'Approves and rejects payments, makes and cancels codes, sets plans '
          'and the receiver, handles delete requests, manages the team.',
    ),
    RoleInfo(
      'viewer',
      'Viewer',
      'Sees everything but changes nothing; the receiver number is masked.',
    ),
  ];

  Future<void> _team(
    HttpRequest req,
    _Op op, {
    Map<String, String>? form,
  }) async {
    final result = form == null
        ? null
        : await teamAction(
            accounts,
            form,
            lang: 'en',
            meId: op.id,
            by: op.name,
          );
    await _send(
      req,
      op,
      active: 'team',
      status: result?.status == 201 ? 200 : (result?.status ?? 200),
      body: teamBody(
        uri: req.uri,
        lang: 'en',
        action: '/admin/team',
        csrf: op.csrf,
        list: await accounts.list(),
        meId: op.id,
        roles: _roles,
        canManage: op.admin,
        result: result,
      ),
    );
  }

  Future<void> _account(
    HttpRequest req,
    _Op op, {
    Map<String, String>? form,
  }) async {
    final result = form == null
        ? null
        : await accountAction(
            accounts,
            form,
            lang: 'en',
            meId: op.id,
            session: op.token,
          );
    final me = (await accounts.get(op.id))!;
    await _send(
      req,
      op,
      active: 'account',
      status: result?.status ?? 200,
      body: accountBody(
        lang: 'en',
        action: '/admin/account',
        csrf: op.csrf,
        me: me,
        roleLabel: me.role == 'admin' ? 'Admin' : 'Viewer',
        result: result,
      ),
    );
  }

  // ---------- search ----------

  Future<void> _search(HttpRequest req, _Op op) async {
    final raw = (req.uri.queryParameters['q'] ?? '').trim();
    final q = raw.length > 80 ? raw.substring(0, 80) : raw;
    final b = StringBuffer();
    if (q.length < 2) {
      b.write(
        '<div class="card empty">Type at least 2 letters or digits.</div>',
      );
      return _send(req, op, active: 'search', body: '$b');
    }
    final like = likeAnywhere(q);
    final groups = <(String, String, List<String>)>[];

    final pages = [
      for (final g in _nav)
        for (final i in g.items)
          if (i.label.toLowerCase().contains(q.toLowerCase()))
            '<a href="${i.href}">${highlight(i.label, q)}</a>',
    ];
    if (pages.isNotEmpty) groups.add(('Pages', 'dashboard', pages));

    final cafes = await rows(
      pool,
      'SELECT id, name, status FROM tenant WHERE name ILIKE \$1 OR id ILIKE \$1 '
      'ORDER BY name LIMIT 20',
      [like],
    );
    if (cafes.isNotEmpty) {
      groups.add((
        'Cafés',
        'cafes',
        [
          for (final c in cafes)
            '<a href="/admin/cafes">${highlight('${c['name']}', q)}</a> '
                '<span class="mut"><code>${highlight('${c['id']}', q)}</code> · ${esc(c['status'])}</span>',
        ],
      ));
    }
    final owners = await rows(
      pool,
      'SELECT a.display_name, a.login, a.role, t.name AS cafe FROM web_account a '
      'JOIN tenant t ON t.id = a.tenant_id '
      r'WHERE a.display_name ILIKE $1 OR a.login ILIKE $1 '
      'ORDER BY a.display_name LIMIT 20',
      [like],
    );
    if (owners.isNotEmpty) {
      groups.add((
        'Café accounts',
        'user',
        [
          for (final a in owners)
            '<a href="/admin/cafes">${highlight('${a['display_name']}', q)}</a> '
                '<span class="mut">${highlight('${a['login']}', q)} · ${esc(a['role'])} · ${esc(a['cafe'])}</span>',
        ],
      ));
    }
    final pays = await rows(
      pool,
      'SELECT txn, status, amount_santim, created_at FROM sub_payment '
      r'WHERE txn ILIKE $1 ORDER BY created_at DESC LIMIT 20',
      [like],
    );
    if (pays.isNotEmpty) {
      groups.add((
        'Subscription payments',
        'payments',
        [
          for (final p in pays)
            '<a href="/admin/payments?status=${p['status']}"><code>${highlight('${p['txn']}', q)}</code></a> '
                '<span class="mut">${_statusWords[p['status']] ?? ''} · '
                '${p['amount_santim'] == null ? '' : '${_money(p['amount_santim'])} birr · '}'
                '${_dt(p['created_at'])}</span>',
        ],
      ));
    }
    final codes = await rows(
      pool,
      "SELECT left(code_hash, 8) AS ref, months, note, used_by_tenant, "
      'cancelled_at, used_at FROM activation_code '
      r"WHERE left(code_hash, 8) ILIKE $1 OR note ILIKE $1 "
      r'OR used_by_tenant ILIKE $1 ORDER BY created_at DESC LIMIT 20',
      [like],
    );
    if (codes.isNotEmpty) {
      groups.add((
        'Codes',
        'codes',
        [
          for (final c in codes)
            '<a href="/admin/codes"><code>${highlight('${c['ref']}', q)}</code></a> '
                '<span class="mut">${c['months']} mo'
                '${c['note'] == null ? '' : ' · ${highlight('${c['note']}', q)}'}'
                '${c['used_by_tenant'] == null ? '' : ' · used by ${highlight('${c['used_by_tenant']}', q)}'}'
                '${c['cancelled_at'] == null ? '' : ' · cancelled'}</span>',
        ],
      ));
    }
    final dels = await rows(
      pool,
      'SELECT contact, cafe, status, created_at FROM deletion_request '
      r'WHERE contact ILIKE $1 OR cafe ILIKE $1 ORDER BY created_at DESC LIMIT 20',
      [like],
    );
    if (dels.isNotEmpty) {
      groups.add((
        'Delete requests',
        'deletions',
        [
          for (final d in dels)
            '<a href="/admin/deletions">${highlight('${d['contact']}', q)}</a> '
                '<span class="mut">${d['cafe'] == null ? '' : '${highlight('${d['cafe']}', q)} · '}'
                '${esc(d['status'])} · ${_dt(d['created_at'])}</span>',
        ],
      ));
    }
    final team = (await accounts.list()).where(
      (a) =>
          a.name.toLowerCase().contains(q.toLowerCase()) ||
          a.login.contains(q.toLowerCase()),
    );
    if (team.isNotEmpty) {
      groups.add((
        'Operators',
        'team',
        [
          for (final a in team)
            '<a href="/admin/team">${highlight(a.name, q)}</a> '
                '<span class="mut">${highlight(a.login, q)} · ${esc(a.role)}</span>',
        ],
      ));
    }
    final total = groups.fold<int>(0, (n, g) => n + g.$3.length);
    b.write(
      '<p class="mut">$total ${total == 1 ? 'result' : 'results'} for “${esc(q)}”</p>',
    );
    if (groups.isEmpty) {
      b.write(
        '<div class="card empty">Nothing found. Try a café name, an owner\'s '
        'login, a transaction number or a code ref.</div>',
      );
    }
    b.write('<div class="hits">');
    for (final (label, ic, items) in groups) {
      b.write(
        '<div class="card"><h3>${icon(ic, size: 18)}${esc(label)} '
        '<span class="mut">(${items.length})</span></h3><ul>'
        '${[for (final i in items) '<li>$i</li>'].join()}</ul></div>',
      );
    }
    b.write('</div>');
    await _send(
      req,
      op,
      active: 'search',
      title: 'Search: $q',
      searchQuery: q,
      body: '$b',
    );
  }
}
