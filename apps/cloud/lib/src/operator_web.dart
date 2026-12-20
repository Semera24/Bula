/// The Guangut operators' admin pages (`/admin`, W2): subscription payments
/// (approve, reject, check again), activation codes, plans and the company
/// telebirr receiver, and account deletion requests.
///
/// Server-rendered HTML, no scripts. Every form carries a token derived
/// from the session (on top of SameSite=Strict cookies). Viewers can look
/// but not change, and see the receiver number masked.
library;

import 'dart:io';

import 'package:postgres/postgres.dart';

import 'db.dart';
import 'http_util.dart';
import 'passwords.dart';
import 'sign_in.dart';
import 'subscriptions.dart';
import 'telebirr.dart';

const operatorCookie = 'bula_op';

String csrfFor(String sessionToken) =>
    hashToken('csrf|$sessionToken').substring(0, 32);

class _Op {
  const _Op(this.id, this.name, this.role, this.token);
  final String id;
  final String name;
  final String role;
  final String token;
  bool get admin => role == 'admin';
  String get csrf => csrfFor(token);
}

const _css = '''
*{box-sizing:border-box}body{margin:0;font:15px/1.5 system-ui,"Segoe UI",Roboto,"Noto Sans Ethiopic",sans-serif;color:#14212B;background:#F4F7FA}
header{background:#0B5FA5;color:#fff;padding:10px 16px;display:flex;gap:14px;align-items:center;flex-wrap:wrap}
header a{color:#fff;text-decoration:none}header a.on{border-bottom:3px solid #FFC20E}header .sp{flex:1}
main{padding:16px;max-width:1200px;margin:0 auto}
.card{background:#fff;border:1px solid #DCE3EA;border-radius:12px;padding:16px;margin:0 0 14px}
table{border-collapse:collapse;width:100%;background:#fff}td,th{padding:7px 8px;border-bottom:1px solid #DCE3EA;text-align:left;vertical-align:top}
input,select,textarea{font:inherit;padding:6px 8px;border:1px solid #B9C6D2;border-radius:8px}
button{font:600 14px system-ui,sans-serif;border:0;border-radius:8px;padding:7px 12px;background:#FFC20E;cursor:pointer}
button.no{background:#F3D2D2}button.plain{background:#E7EDF3}
form.inline{display:inline-flex;gap:6px;align-items:center;margin:2px 6px 2px 0}
.err{background:#FDECEC;border:1px solid #F3B5B5;color:#8A1C1C;border-radius:8px;padding:8px 10px;margin:0 0 12px}
.ok{background:#E6F5EC;border:1px solid #A8D9BB;border-radius:8px;padding:8px 10px;margin:0 0 12px}
.code{font:700 24px ui-monospace,Consolas,monospace}.mut{color:#5A6B78;font-size:13px}
.tabs a{margin-right:12px}
''';

String _page(String title, String body, {_Op? op, String active = ''}) {
  String nav(String href, String label, String key) =>
      '<a href="$href"${active == key ? ' class="on"' : ''}>$label</a>';
  final header = op == null
      ? '<header><b>Bula operators</b></header>'
      : '<header><b>Bula operators</b>'
            '${nav('/admin/payments', 'Payments', 'payments')}'
            '${nav('/admin/codes', 'Codes', 'codes')}'
            '${nav('/admin/settings', 'Plans & receiver', 'settings')}'
            '${nav('/admin/deletions', 'Delete requests', 'deletions')}'
            '<span class="sp"></span><span>${esc(op.name)} (${esc(op.role)})</span>'
            '<form class="inline" method="post" action="/admin/logout">'
            '<input type="hidden" name="csrf" value="${op.csrf}">'
            '<button class="plain">Sign out</button></form></header>';
  return '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<meta name="robots" content="noindex">'
      '<title>${esc(title)} · Bula operators</title><style>$_css</style></head>'
      '<body>$header<main>$body</main></body></html>';
}

String _when(Object? t) => t is DateTime
    ? t
          .toUtc()
          .add(const Duration(hours: 3))
          .toIso8601String()
          .substring(0, 16)
          .replaceFirst('T', ' ')
    : '';

String _money(Object? s) => s is int ? formatSantim(s) : '';

class OperatorWeb {
  OperatorWeb({
    required this.pool,
    required this.subs,
    required this.clock,
    required this.secureCookies,
    this.trustProxy = false,
  }) : signIn = SignIn(pool, operatorAccounts, clock),
       _limit = RateLimiter(20, const Duration(minutes: 10), clock);

  final Pool<Object?> pool;
  final Subscriptions subs;
  final DateTime Function() clock;
  final bool secureCookies;
  final bool trustProxy;
  final SignIn signIn;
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
    Map<String, String> form = const {};
    if (post) {
      form = await readForm(req, 16 * 1024);
      if (!constantTimeEquals(
        (form['csrf'] ?? '').codeUnits,
        op.csrf.codeUnits,
      )) {
        throw const HttpError(403, 'The form expired. Reload the page.');
      }
      if (path == '/admin/logout') {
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
        default:
          throw const HttpError(404, 'Not found.');
      }
    } on ArgumentError catch (e) {
      final back = switch (seg.length > 1 ? seg[1] : '') {
        'codes' => '/admin/codes',
        'settings' || 'plans' => '/admin/settings',
        _ => '/admin/payments',
      };
      await sendHtml(
        req.response,
        400,
        _page(
          'Not saved',
          '<div class="err">${esc(e.message)}</div><a href="$back">Back</a>',
          op: op,
        ),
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
      r'SELECT display_name, role FROM operator_account WHERE id = $1',
      [id],
    )).single;
    return _Op(id, a['display_name']! as String, a['role']! as String, token!);
  }

  // ---------- sign in ----------

  Future<void> _loginPage(
    HttpRequest req, {
    String? error,
    int status = 200,
  }) => sendHtml(
    req.response,
    status,
    _page(
      'Sign in',
      '<div class="card" style="max-width:380px">'
          '${error == null ? '' : '<div class="err" role="alert">${esc(error)}</div>'}'
          '<form method="post" action="/admin/login">'
          '<p><label>Login<br><input name="login" autocomplete="username" required></label></p>'
          '<p><label>Password<br><input name="password" type="password" autocomplete="current-password" required></label></p>'
          '<button>Sign in</button></form></div>',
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
        error:
            'Wrong login or password. After $maxFailedLogins wrong tries the account waits 15 minutes.',
        status: 401,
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
    await redirect(req.response, '/admin/payments');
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
        '<a href="/admin/payments?status=$s"${s == status ? ' style="font-weight:700"' : ''}>'
            '${s[0].toUpperCase()}${s.substring(1)} (${counts[s] ?? 0})</a>',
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
      return '<form class="inline" method="post" action="/admin/payments/$id/approve">$h'
          '<select name="plan" required>$planOptions</select><button>Approve</button></form>'
          '<form class="inline" method="post" action="/admin/payments/$id/reject">$h'
          '<input name="reason" placeholder="Why (payer sees it)" maxlength="300" required>'
          '<button class="no">Reject</button></form>'
          '<form class="inline" method="post" action="/admin/payments/$id/recheck">$h'
          '<button class="plain">Check receipt again</button></form>';
    }

    final table = list.isEmpty
        ? '<p class="mut">Nothing here.</p>'
        : '<table><tr><th>Sent</th><th>Transaction</th><th>Amount</th><th>Paid at</th>'
              '<th>Plan</th><th>Why / who</th><th></th></tr>'
              '${[for (final p in list) '<tr><td>${_when(p['created_at'])}<div class="mut">${p['tries']} checks</div></td>'
                    '<td><code>${esc(p['txn'])}</code></td><td>${_money(p['amount_santim'])}</td>'
                    '<td>${_when(p['paid_at'])}</td><td>${esc(p['plan_id'] ?? '')}${p['months'] == null ? '' : ' (${p['months']} mo)'}</td>'
                    '<td>${esc(p['reason'] ?? '')}<div class="mut">${esc(p['decided_by'] ?? '')}'
                    '${p['used_by_tenant'] == null ? '' : ' · code used by ${esc(p['used_by_tenant'])}'}</div></td>'
                    '<td>${actions(p)}</td></tr>'].join()}</table>';
    await sendHtml(
      req.response,
      200,
      _page(
        'Payments',
        '<div class="card"><div class="tabs">$tabs</div></div>'
            '<div class="card">$table</div>'
            '<p class="mut">Times are Addis Ababa time. A waiting payment is checked '
            'again every 5 minutes and flagged after 24 hours.</p>',
        op: op,
        active: 'payments',
      ),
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
        ? '<form method="post" action="/admin/codes">$h'
              '<label>Months <input name="months" type="number" min="1" max="24" value="1" required></label> '
              '<label>Note <input name="note" maxlength="200" placeholder="e.g. paid cash at the office"></label> '
              '<button>Make a code</button></form>'
        : '';
    final shown = made == null
        ? ''
        : '<div class="ok">Give this code to the café now. It is shown only once:'
              '<div class="code">${esc(made)}</div></div>';
    final table =
        '<table><tr><th>Ref</th><th>Months</th><th>From</th><th>Made</th><th>Used</th><th></th></tr>'
        '${[for (final c in list) '<tr><td><code>${esc(c['ref'])}</code></td><td>${c['months']}</td>'
              '<td>${esc(c['source'])}${c['note'] == null ? '' : '<div class="mut">${esc(c['note'])}</div>'}</td>'
              '<td>${_when(c['created_at'])}<div class="mut">${esc(c['created_by'])}</div></td>'
              '<td>${c['used_at'] == null ? (c['cancelled_at'] == null ? '—' : 'cancelled') : '${_when(c['used_at'])} · ${esc(c['used_by_tenant'])}'}</td>'
              '<td>${op.admin && c['used_at'] == null && c['cancelled_at'] == null && c['source'] == 'operator' ? '<form class="inline" method="post" action="/admin/codes/${esc(c['ref'])}/cancel">$h<button class="no">Cancel</button></form>' : ''}</td></tr>'].join()}</table>';
    await sendHtml(
      req.response,
      200,
      _page(
        'Codes',
        '$shown<div class="card">$makeForm</div><div class="card">$table</div>',
        op: op,
        active: 'codes',
      ),
    );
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
        ? '<div class="ok">Saved.</div>'
        : '';
    final receiver = op.admin
        ? '<form method="post" action="/admin/settings">$h'
              '<p><label>Receiver name, exactly as on the telebirr receipt<br>'
              '<input name="receiver_name" size="40" maxlength="120" value="${esc(s.receiverName)}" required></label></p>'
              '<p><label>Receiver telebirr number<br><input name="receiver_number" value="${esc(number)}" required></label></p>'
              '<p><label>Accept receipts up to <input name="max_age_days" type="number" min="1" max="30" value="${s.maxAgeDays}"> days old</label></p>'
              '<button>Save</button></form>'
        : '<p>${esc(s.receiverName)} · ${esc(number)} · ${s.maxAgeDays} days</p>';
    final planRows = [
      for (final p in plans)
        '<tr><td>${esc(p.id)}</td><td>${p.months}</td><td>${formatSantim(p.amountSantim)}</td>'
            '<td>${activeIds.contains(p.id) ? 'active' : 'retired'}</td>'
            '<td>${op.admin && activeIds.contains(p.id) ? '<form class="inline" method="post" action="/admin/plans/${esc(p.id)}/retire">$h<button class="no">Retire</button></form>' : ''}</td></tr>',
    ].join();
    final addPlan = op.admin
        ? '<form method="post" action="/admin/plans">$h'
              '<input name="id" placeholder="id, e.g. m1" pattern="[a-z0-9-]{1,32}" required> '
              '<input name="months" type="number" min="1" max="24" placeholder="months" required> '
              '<input name="price" placeholder="price in birr, e.g. 300" required> '
              '<button>Add or update plan</button></form>'
              '<p class="mut">Each active plan needs its own price: the paid amount tells which plan was bought.</p>'
        : '';
    await sendHtml(
      req.response,
      200,
      _page(
        'Plans & receiver',
        '$saved<div class="card"><h2>Company telebirr receiver</h2>$receiver'
            '<p class="mut">The /pay page stays closed until this is set. It is stored only here, never in the code.</p></div>'
            '<div class="card"><h2>Plans</h2><table><tr><th>Id</th><th>Months</th><th>Price (birr)</th><th></th><th></th></tr>$planRows</table>$addPlan</div>',
        op: op,
        active: 'settings',
      ),
    );
  }

  // ---------- deletion requests ----------

  Future<void> _deletions(HttpRequest req, _Op op) async {
    final list = await subs.deletionRequests();
    final h = '<input type="hidden" name="csrf" value="${op.csrf}">';
    final table = list.isEmpty
        ? '<p class="mut">No requests.</p>'
        : '<table><tr><th>Asked</th><th>Contact</th><th>Café</th><th>Why</th><th>Status</th><th></th></tr>'
              '${[for (final d in list) '<tr><td>${_when(d['created_at'])}</td><td>${esc(d['contact'])}</td><td>${esc(d['cafe'] ?? '')}</td>'
                    '<td>${esc(d['reason'] ?? '')}</td><td>${esc(d['status'])}${d['done_by'] == null ? '' : '<div class="mut">${esc(d['done_by'])} ${_when(d['done_at'])}</div>'}</td>'
                    '<td>${op.admin && d['status'] == 'new' ? '<form class="inline" method="post" action="/admin/deletions/${d['id']}/done">$h<button>Done: data deleted</button></form><form class="inline" method="post" action="/admin/deletions/${d['id']}/dismiss">$h<button class="plain">Dismiss</button></form>' : ''}</td></tr>'].join()}</table>';
    await sendHtml(
      req.response,
      200,
      _page(
        'Delete requests',
        '<div class="card">$table<p class="mut">Answer within 30 days. Delete the person\'s account and personal data; keep the café\'s books for the legal period (D-35). '
            'After "Done" or "Dismiss" the contact is masked, and the request is removed after 90 days.</p></div>',
        op: op,
        active: 'deletions',
      ),
    );
  }
}
