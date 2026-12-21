/// The café owner's web dashboard (`/owner`, W3): today's sales, payments,
/// approvals and staff from the cloud copy, read-only; plus the
/// subscription (paid until, enter an activation code).
///
/// Server-rendered HTML, no scripts, so it is light on a phone's data.
/// The JSON at `/api/me/report` carries the same report for a later app.
/// English and Amharic (`lang=am`); the Amharic is a draft for a native
/// speaker to check.
///
/// Who sees what: the owner sees everything. A manager sees the money pages
/// only when the owner delegated "view financial reports" to them on the
/// hub; otherwise only the staff list. Approvals are made on the hub.
library;

import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import 'db.dart';
import 'http_util.dart';
import 'operator_web.dart' show csrfFor;
import 'owner_report.dart';
import 'passwords.dart';
import 'sign_in.dart';
import 'subscriptions.dart';

/// The signed-in owner or manager.
class WebUser {
  const WebUser({
    required this.id,
    required this.name,
    required this.role,
    required this.tenantId,
    required this.cafe,
    required this.money,
    required this.token,
  });
  final String id;
  final String name;
  final String role;
  final String tenantId;
  final String cafe;

  /// May see sales and payments.
  final bool money;
  final String token;
  bool get owner => role == 'owner';
  String get csrf => csrfFor(token);
}

/// Loads [accountId]'s account and what it may see.
Future<WebUser> webUser(
  Pool<Object?> pool,
  String accountId,
  String token,
) async {
  final a = (await rows(
    pool,
    'SELECT a.id, a.display_name, a.role, a.tenant_id, a.staff_id, '
    't.name AS cafe FROM web_account a JOIN tenant t ON t.id = a.tenant_id '
    r'WHERE a.id = $1',
    [accountId],
  )).single;
  final tenantId = a['tenant_id']! as String;
  var money = a['role'] == 'owner';
  final staffId = a['staff_id'] as String?;
  if (!money && staffId != null) {
    money = await inTenant(pool, tenantId, (tx) async {
      final r = await rows(
        tx,
        'SELECT 1 FROM staff_delegation WHERE staff_id = \$1 AND '
        "perm = 'viewFinancialReports' AND granted",
        [staffId],
      );
      return r.isNotEmpty;
    });
  }
  return WebUser(
    id: accountId,
    name: a['display_name']! as String,
    role: a['role']! as String,
    tenantId: tenantId,
    cafe: a['cafe']! as String,
    money: money,
    token: token,
  );
}

/// Amounts as `1,234.50`.
String birr(int santim) {
  final neg = santim < 0;
  final s = santim.abs();
  final whole = (s ~/ 100).toString();
  final out = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  return '${neg ? '-' : ''}$out.${(s % 100).toString().padLeft(2, '0')}';
}

final _dayPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// The day asked for (`YYYY-MM-DD`, Addis time), or today.
({String date, DateTime from, DateTime to}) dayFrom(
  String? asked,
  DateTime now,
) {
  final m = _dayPattern.firstMatch(asked ?? '');
  if (m != null) {
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final t = DateTime.utc(y, mo, d);
    if (t.year == y && t.month == mo && t.day == d && y >= 2020 && y < 2100) {
      final r = addisDay(y, mo, d);
      return (date: m[0]!, from: r.from, to: r.to);
    }
  }
  final today = addisDate(now);
  final p = _dayPattern.firstMatch(today)!;
  final r = addisDay(int.parse(p[1]!), int.parse(p[2]!), int.parse(p[3]!));
  return (date: today, from: r.from, to: r.to);
}

const _strings = <String, (String, String)>{
  'dashboard': ('Dashboard', 'ዳሽቦርድ'),
  'today': ('Today', 'ዛሬ'),
  'payments': ('Payments', 'ክፍያዎች'),
  'approvals': ('Approvals', 'ፈቃዶች'),
  'staff': ('Staff', 'ሠራተኞች'),
  'subscription': ('Subscription', 'ደንበኝነት'),
  'signOut': ('Sign out', 'ውጣ'),
  'signIn': ('Sign in', 'ግባ'),
  'signInTitle': ('Café owner sign-in', 'የካፌ ባለቤት መግቢያ'),
  'login': ('Email or phone', 'ኢሜይል ወይም ስልክ'),
  'password': ('Password', 'የይለፍ ቃል'),
  'sales': ('Sales', 'ሽያጭ'),
  'orders': ('Orders', 'ትዕዛዞች'),
  'avgOrder': ('Average order', 'አማካይ ትዕዛዝ'),
  'tips': ('Tips', 'ጉርሻ'),
  'openTables': ('Open tables now', 'አሁን ክፍት ጠረጴዛዎች'),
  'kitchenQueue': ('In the kitchen now', 'አሁን ወጥ ቤት ያሉ'),
  'waiting': ('Waiting for approval', 'ፈቃድ የሚጠብቁ'),
  'paymentMix': ('Payment mix', 'የክፍያ ዓይነቶች'),
  'topItems': ('Most sold', 'በብዛት የተሸጡ'),
  'notes': ('Other numbers', 'ሌሎች ቁጥሮች'),
  'cancelled': ('Orders cancelled', 'የተሰረዙ ትዕዛዞች'),
  'discounts': ('Discounts and voids approved', 'የጸደቁ ቅናሾች እና ስረዛዎች'),
  'voided': ('Payments voided', 'የተሰረዙ ክፍያዎች'),
  'birr': ('birr', 'ብር'),
  'time': ('Time', 'ሰዓት'),
  'table': ('Table', 'ጠረጴዛ'),
  'method': ('Method', 'ዓይነት'),
  'amount': ('Amount', 'መጠን'),
  'tip': ('Tip', 'ጉርሻ'),
  'reference': ('Transaction', 'የግብይት ቁጥር'),
  'receivedBy': ('Received by', 'የተቀበለው'),
  'status': ('Status', 'ሁኔታ'),
  'kind': ('Kind', 'ዓይነት'),
  'reason': ('Reason', 'ምክንያት'),
  'askedBy': ('Asked by', 'የጠየቀው'),
  'decidedBy': ('Decided by', 'የወሰነው'),
  'name': ('Name', 'ስም'),
  'roles': ('Roles', 'ሚናዎች'),
  'active': ('Active', 'ንቁ'),
  'inactive': ('Not active', 'ንቁ ያልሆነ'),
  'none': ('Nothing yet.', 'እስካሁን የለም።'),
  'noneWaiting': ('Nothing is waiting.', 'የሚጠብቅ የለም።'),
  'recorded': ('Recorded', 'ተመዝግቧል'),
  'isVoided': ('Voided', 'ተሰርዟል'),
  'late': ('entered late', 'ዘግይቶ የገባ'),
  'pending': ('Waiting', 'በመጠበቅ ላይ'),
  'approved': ('Approved', 'ጸድቋል'),
  'rejected': ('Turned down', 'ውድቅ ሆኗል'),
  'discount': ('Discount', 'ቅናሽ'),
  'line_void': ('Item removed', 'የተሰረዘ ዕቃ'),
  'cash': ('Cash', 'ጥሬ ገንዘብ'),
  'telebirr': ('telebirr', 'ቴሌብር'),
  'cbe_birr': ('CBE Birr', 'ሲቢኢ ብር'),
  'bank_transfer': ('Bank transfer', 'የባንክ ዝውውር'),
  'owner': ('Owner', 'ባለቤት'),
  'manager': ('Manager', 'ሥራ አስኪያጅ'),
  'waiter': ('Waiter', 'አስተናጋጅ'),
  'cashier': ('Cashier', 'ገንዘብ ተቀባይ'),
  'kitchen': ('Kitchen', 'ወጥ ቤት'),
  'storekeeper': ('Storekeeper', 'ዕቃ ቤት'),
  'accountant': ('Accountant', 'ሒሳብ ሠራተኛ'),
  'lastUpdate': ('Last update from the café', 'ከካፌው የመጨረሻ መረጃ'),
  'neverSynced': (
    'The café hub has not sent anything yet.',
    'የካፌው ሃብ እስካሁን ምንም አልላከም።',
  ),
  'readOnly': (
    'Approve or turn down on the café hub. This page only shows them.',
    'በካፌው ሃብ ላይ ያጽድቁ ወይም ውድቅ ያድርጉ። ይህ ገጽ ብቻ ያሳያል።',
  ),
  'noMoney': (
    'Your role cannot see sales and payments. Ask the owner to allow '
        '"view financial reports" for you.',
    'ሚናዎ ሽያጭና ክፍያዎችን ማየት አይችልም። ባለቤቱ "የገንዘብ ሪፖርቶችን ማየት" እንዲፈቅድልዎ ይጠይቁ።',
  ),
  'paidUntil': ('Paid until', 'የተከፈለው እስከ'),
  'notPaid': ('No paid period yet.', 'እስካሁን የተከፈለ ጊዜ የለም።'),
  'enterCode': ('Enter an activation code', 'የማግበሪያ ኮድ ያስገቡ'),
  'codeHelp': (
    'You get a code after paying on the Bula pay page, or from Bula staff.',
    'ኮዱን በቡላ የክፍያ ገጽ ከከፈሉ በኋላ ወይም ከቡላ ሠራተኞች ያገኛሉ።',
  ),
  'add': ('Add', 'ጨምር'),
  'codeAdded': ('Code added. Paid until', 'ኮዱ ተጨምሯል። የተከፈለው እስከ'),
  'payNow': ('Pay for Bula', 'ለቡላ ይክፈሉ'),
  'ownerOnly': (
    'Only the café owner can add a code.',
    'ኮድ ማስገባት የሚችለው የካፌው ባለቤት ብቻ ነው።',
  ),
  'prev': ('← Day before', '← ያለፈው ቀን'),
  'next': ('Next day →', 'የሚቀጥለው ቀን →'),
  'branch': ('Branch', 'ቅርንጫፍ'),
  'show': ('Show', 'አሳይ'),
};

String _t(String key, String lang) {
  final v = _strings[key];
  if (v == null) return key;
  return lang == 'am' && v.$2.isNotEmpty ? v.$2 : v.$1;
}

const _css = '''
*{box-sizing:border-box}body{margin:0;font:15px/1.5 system-ui,"Segoe UI",Roboto,"Noto Sans Ethiopic",sans-serif;color:#14212B;background:#F4F7FA}
header{background:linear-gradient(90deg,#0B5FA5,#1F7BC8);color:#fff;padding:10px 16px;display:flex;gap:14px;align-items:center;flex-wrap:wrap}
header a{color:#fff;text-decoration:none}header a.on{border-bottom:3px solid #FFC20E}header .sp{flex:1}
header .lang{border:1px solid rgba(255,255,255,.6);border-radius:16px;padding:1px 10px;font-size:14px}
main{padding:16px;max-width:1100px;margin:0 auto}
.card{background:#fff;border:1px solid #DCE3EA;border-radius:12px;padding:16px;margin:0 0 14px}
.kpis{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:12px;margin:0 0 14px}
.kpi{background:#fff;border:1px solid #DCE3EA;border-radius:12px;padding:12px 14px}
.kpi b{display:block;font-size:22px}.kpi span{color:#5A6B78;font-size:13px}
.kpi.warn{border-color:#F2B705;background:#FFF8E1}
.grid2{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:14px}
table{border-collapse:collapse;width:100%}td,th{padding:7px 8px;border-bottom:1px solid #DCE3EA;text-align:left;vertical-align:top}
td.n,th.n{text-align:right;white-space:nowrap}
.bar{height:8px;background:#E7EDF3;border-radius:4px}.bar i{display:block;height:8px;background:#0B5FA5;border-radius:4px}
input,select{font:inherit;padding:6px 8px;border:1px solid #B9C6D2;border-radius:8px}
button{font:600 14px system-ui,sans-serif;border:0;border-radius:8px;padding:7px 12px;background:#FFC20E;cursor:pointer}
button.plain{background:#E7EDF3}
form.inline{display:inline-flex;gap:6px;align-items:center;flex-wrap:wrap;margin:0}
.bar2{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:0 0 12px}
.err{background:#FDECEC;border:1px solid #F3B5B5;color:#8A1C1C;border-radius:8px;padding:8px 10px;margin:0 0 12px}
.ok{background:#E6F5EC;border:1px solid #A8D9BB;border-radius:8px;padding:8px 10px;margin:0 0 12px}
.mut{color:#5A6B78;font-size:13px}.void{color:#8A1C1C;text-decoration:line-through}
.tag{display:inline-block;border-radius:10px;padding:0 8px;font-size:13px;background:#E7EDF3}
.tag.pending{background:#FFF1C2}.tag.approved{background:#DDF3E6}.tag.rejected{background:#F7DCDC}
.login{max-width:380px;margin:40px auto}.login label{display:block;margin:10px 0 4px}.login input{width:100%}
''';

class OwnerWeb {
  OwnerWeb({
    required this.pool,
    required this.web,
    required this.subs,
    required this.clock,
    required this.secureCookies,
    this.trustProxy = false,
  }) : _loginLimit = RateLimiter(20, const Duration(minutes: 10), clock),
       _codeLimit = RateLimiter(10, const Duration(minutes: 10), clock);

  final Pool<Object?> pool;
  final SignIn web;
  final Subscriptions subs;
  final DateTime Function() clock;
  final bool secureCookies;
  final bool trustProxy;
  final RateLimiter _loginLimit;
  final RateLimiter _codeLimit;

  /// Shared with the JSON sign-in so both count the same tries.
  RateLimiter get loginLimit => _loginLimit;
  RateLimiter get codeLimit => _codeLimit;

  Future<bool> handle(HttpRequest req) async {
    final path = req.uri.path;
    if (path != '/owner' && !path.startsWith('/owner/')) return false;
    // `no-referrer` (the server default) makes browsers send `Origin: null`
    // with these pages' own forms, which [_sameOrigin] refuses. Same-origin
    // still sends nothing to other sites.
    req.response.headers
      ..set('X-Robots-Tag', 'noindex')
      ..set('Referrer-Policy', 'same-origin');
    final q = req.uri.queryParameters;
    final lang = q['lang'] == 'am' ? 'am' : 'en';
    final get = req.method == 'GET';
    final post = req.method == 'POST';
    if (post) _sameOrigin(req);
    if (path == '/owner/login') {
      if (get) return _loginPage(req, lang).then((_) => true);
      if (post) return _login(req, lang).then((_) => true);
      throw const HttpError(405, 'Method not allowed.');
    }
    final token = cookieValue(req, sessionCookieName);
    final id = await web.accountFor(token);
    if (id == null) {
      await redirect(
        req.response,
        '/owner/login${lang == 'am' ? '?lang=am' : ''}',
      );
      return true;
    }
    final user = await webUser(pool, id, token!);
    if (post) {
      final form = await readForm(req, 8 * 1024);
      if (!constantTimeEquals(
        (form['csrf'] ?? '').codeUnits,
        user.csrf.codeUnits,
      )) {
        throw const HttpError(403, 'The form expired. Reload the page.');
      }
      switch (path) {
        case '/owner/logout':
          await web.end(user.token);
          req.response.cookies.add(
            sessionCookie(
              sessionCookieName,
              '',
              secure: secureCookies,
              path: '/',
              maxAge: Duration.zero,
            ),
          );
          await redirect(req.response, '/owner/login');
          return true;
        case '/owner/subscription':
          await _subscription(req, user, lang, code: form['code'] ?? '');
          return true;
      }
      throw const HttpError(404, 'Not found.');
    }
    if (!get) throw const HttpError(405, 'Method not allowed.');
    switch (path) {
      case '/owner' || '/owner/':
        await _dashboard(req, user, lang, 'today');
      case '/owner/payments':
        await _dashboard(req, user, lang, 'payments');
      case '/owner/approvals':
        await _dashboard(req, user, lang, 'approvals');
      case '/owner/staff':
        await _dashboard(req, user, lang, 'staff');
      case '/owner/subscription':
        await _subscription(req, user, lang);
      default:
        throw const HttpError(404, 'Not found.');
    }
    return true;
  }

  /// Refuses a form posted from another site (on top of SameSite=Strict
  /// cookies and the form token): browsers send `Origin` with every POST.
  static void _sameOrigin(HttpRequest req) {
    final origin = req.headers.value('origin');
    if (origin == null) return;
    final host = req.headers.value(HttpHeaders.hostHeader);
    final o = Uri.tryParse(origin);
    if (o == null || host == null || o.authority != host) {
      throw const HttpError(403, 'This form must be sent from Bula.');
    }
  }

  // ---------- sign-in ----------

  Future<void> _loginPage(
    HttpRequest req,
    String lang, {
    String? error,
    int status = 200,
  }) => sendHtml(
    req.response,
    status,
    _page(
      lang,
      _t('signInTitle', lang),
      path: '/owner/login',
      body:
          '<div class="card login"><h2>${esc(_t('signInTitle', lang))}</h2>'
          '${error == null ? '' : '<div class="err">${esc(error)}</div>'}'
          '<form method="post" action="/owner/login${lang == 'am' ? '?lang=am' : ''}">'
          '<label for="login">${esc(_t('login', lang))}</label>'
          '<input id="login" name="login" autocomplete="username" required maxlength="200">'
          '<label for="password">${esc(_t('password', lang))}</label>'
          '<input id="password" name="password" type="password" '
          'autocomplete="current-password" required maxlength="200">'
          '<p><button>${esc(_t('signIn', lang))}</button></p></form></div>',
    ),
  );

  Future<void> _login(HttpRequest req, String lang) async {
    if (!_loginLimit.allow(clientAddress(req, trustProxy: trustProxy))) {
      return _loginPage(
        req,
        lang,
        error: 'Too many sign-in tries from here. Wait 10 minutes.',
        status: 429,
      );
    }
    final form = await readForm(req, 4 * 1024);
    final login = (form['login'] ?? '').trim();
    final password = form['password'] ?? '';
    if (login.isEmpty || password.isEmpty || login.length > 200) {
      return _loginPage(req, lang, error: loginRefused, status: 400);
    }
    final r = await web.attempt(login, password);
    if (r == null) {
      return _loginPage(req, lang, error: loginRefused, status: 401);
    }
    req.response.cookies.add(
      sessionCookie(
        sessionCookieName,
        r.token,
        secure: secureCookies,
        path: '/',
        maxAge: sessionLifetime,
      ),
    );
    await redirect(req.response, '/owner${lang == 'am' ? '?lang=am' : ''}');
  }

  // ---------- pages ----------

  String _page(
    String lang,
    String title, {
    required String body,
    required String path,
    WebUser? user,
    String active = '',
    Map<String, String> keep = const {},
  }) {
    String link(String p, [Map<String, String> extra = const {}]) {
      final params = {...keep, ...extra, if (lang == 'am') 'lang': 'am'};
      return params.isEmpty
          ? p
          : Uri(path: p, queryParameters: params).toString();
    }

    String nav(String p, String key) =>
        '<a href="${esc(link(p))}"${active == key ? ' class="on"' : ''}>'
        '${esc(_t(key, lang))}</a>';
    final other = lang == 'am' ? 'en' : 'am';
    final switchLang = Uri(
      path: path,
      queryParameters: {...keep, if (other == 'am') 'lang': 'am'},
    ).toString();
    final header = StringBuffer('<header><b>Bula</b>');
    if (user != null) {
      header
        ..write('<span>${esc(user.cafe)}</span>')
        ..write(nav('/owner', 'today'))
        ..write(nav('/owner/payments', 'payments'))
        ..write(nav('/owner/approvals', 'approvals'))
        ..write(nav('/owner/staff', 'staff'))
        ..write(nav('/owner/subscription', 'subscription'));
    }
    header.write('<span class="sp"></span>');
    header.write(
      '<a class="lang" href="${esc(switchLang)}">'
      '${other == 'am' ? 'አማርኛ' : 'English'}</a>',
    );
    if (user != null) {
      header.write(
        '<span>${esc(user.name)}</span>'
        '<form class="inline" method="post" action="/owner/logout">'
        '<input type="hidden" name="csrf" value="${user.csrf}">'
        '<button class="plain">${esc(_t('signOut', lang))}</button></form>',
      );
    }
    header.write('</header>');
    return '<!DOCTYPE html><html lang="$lang"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<meta name="robots" content="noindex">'
        '<title>${esc(title)} · Bula</title><style>$_css</style></head>'
        '<body>$header<main>$body</main></body></html>';
  }

  String _when(DateTime t, {bool date = false}) {
    final s = t.toUtc().add(addisOffset).toIso8601String();
    return date
        ? s.substring(0, 16).replaceFirst('T', ' ')
        : s.substring(11, 16);
  }

  Future<void> _dashboard(
    HttpRequest req,
    WebUser user,
    String lang,
    String tab,
  ) async {
    final q = req.uri.queryParameters;
    final day = dayFrom(q['day'], clock());
    final branches = await branchesOf(pool, user.tenantId);
    final branch =
        branches.where((b) => b.id == q['branch']).firstOrNull ??
        branches.firstOrNull;
    final keep = {
      if (q['day'] != null) 'day': day.date,
      if (q['branch'] != null && branch != null) 'branch': branch.id,
    };
    final title = _t(tab, lang);
    final path = tab == 'today' ? '/owner' : '/owner/$tab';
    if (branch == null) {
      return sendHtml(
        req.response,
        200,
        _page(
          lang,
          title,
          path: path,
          user: user,
          active: tab,
          body: '<div class="card">${esc(_t('neverSynced', lang))}</div>',
        ),
      );
    }
    final body = StringBuffer();
    if (tab != 'staff' && !user.money) {
      body.write('<div class="err">${esc(_t('noMoney', lang))}</div>');
      return sendHtml(
        req.response,
        403,
        _page(lang, title, path: path, user: user, active: tab, body: '$body'),
      );
    }
    final report = await cloudDayReport(
      pool,
      tenantId: user.tenantId,
      branchId: branch.id,
      from: day.from,
      to: day.to,
    );
    final last = await lastUpdate(pool, user.tenantId, branch.id);
    final isToday = day.date == addisDate(clock());

    // Day and branch picker, plus how fresh the data is.
    String dayLink(int delta) {
      final m = _dayPattern.firstMatch(day.date)!;
      final d = DateTime.utc(
        int.parse(m[1]!),
        int.parse(m[2]!),
        int.parse(m[3]!) + delta,
      ).toIso8601String().substring(0, 10);
      final params = {
        'day': d,
        if (keep['branch'] != null) 'branch': keep['branch']!,
        if (lang == 'am') 'lang': 'am',
      };
      return Uri(path: path, queryParameters: params).toString();
    }

    if (tab != 'staff') {
      body.write(
        '<div class="bar2"><a href="${esc(dayLink(-1))}">'
        '${esc(_t('prev', lang))}</a>'
        '<form class="inline" method="get" action="$path">'
        '<input type="date" name="day" value="${day.date}">',
      );
      if (branches.length > 1) {
        body.write('<select name="branch" aria-label="${_t('branch', lang)}">');
        for (final b in branches) {
          body.write(
            '<option value="${esc(b.id)}"${b.id == branch.id ? ' selected' : ''}>'
            '${esc(b.name)}</option>',
          );
        }
        body.write('</select>');
      }
      if (lang == 'am') {
        body.write('<input type="hidden" name="lang" value="am">');
      }
      body.write(
        '<button class="plain">${esc(_t('show', lang))}</button></form>'
        '${isToday ? '' : '<a href="${esc(dayLink(1))}">${esc(_t('next', lang))}</a>'}'
        '<b>${esc(isToday ? _t('today', lang) : day.date)}</b></div>',
      );
    }
    body.write(
      '<p class="mut">${last == null ? esc(_t('neverSynced', lang)) : '${esc(_t('lastUpdate', lang))}: ${_when(last, date: true)}'}'
      '${branches.length > 1 ? ' · ${esc(branch.name)}' : ''}</p>',
    );
    switch (tab) {
      case 'today':
        _today(body, report, lang, isToday, keep);
      case 'payments':
        _payments(body, report, lang);
      case 'approvals':
        _approvals(body, report, lang);
      case 'staff':
        _staff(body, report, lang);
    }
    await sendHtml(
      req.response,
      200,
      _page(
        lang,
        title,
        path: path,
        user: user,
        active: tab,
        keep: keep,
        body: '$body',
      ),
    );
  }

  void _today(
    StringBuffer b,
    DayReport r,
    String lang,
    bool isToday,
    Map<String, String> keep,
  ) {
    String kpi(String key, String value, {bool warn = false}) =>
        '<div class="kpi${warn ? ' warn' : ''}"><span>${esc(_t(key, lang))}</span>'
        '<b>${esc(value)}</b></div>';
    final money = _t('birr', lang);
    b.write('<div class="kpis">');
    b.write(kpi('sales', '${birr(r.salesSantim)} $money'));
    b.write(kpi('orders', '${r.orderCount}'));
    b.write(kpi('avgOrder', '${birr(r.averageOrderSantim)} $money'));
    b.write(kpi('tips', '${birr(r.tipsSantim)} $money'));
    if (isToday) {
      b.write(kpi('openTables', '${r.openTables}'));
      b.write(kpi('kitchenQueue', '${r.kitchenQueue}'));
    }
    b.write(
      kpi('waiting', '${r.pendingApprovals}', warn: r.pendingApprovals > 0),
    );
    b.write('</div><div class="grid2">');

    b.write('<div class="card"><h3>${esc(_t('paymentMix', lang))}</h3>');
    if (r.byMethod.isEmpty) {
      b.write('<p class="mut">${esc(_t('none', lang))}</p>');
    } else {
      b.write('<table>');
      for (final e in r.byMethod.entries) {
        final pct = r.salesSantim == 0 ? 0 : e.value * 100 ~/ r.salesSantim;
        b.write(
          '<tr><td>${esc(_t(e.key, lang))}<div class="bar"><i style="width:$pct%"></i></div></td>'
          '<td class="n">${birr(e.value)}</td><td class="n">$pct%</td></tr>',
        );
      }
      b.write('</table>');
    }
    b.write('</div>');

    b.write('<div class="card"><h3>${esc(_t('topItems', lang))}</h3>');
    if (r.topItems.isEmpty) {
      b.write('<p class="mut">${esc(_t('none', lang))}</p>');
    } else {
      b.write('<table>');
      for (final i in r.topItems) {
        final name = lang == 'am' && i.nameAm.isNotEmpty ? i.nameAm : i.nameEn;
        b.write(
          '<tr><td>${esc(name)}</td><td class="n">× ${i.qty}</td>'
          '<td class="n">${birr(i.santim)}</td></tr>',
        );
      }
      b.write('</table>');
    }
    b.write('</div>');

    b.write('<div class="card"><h3>${esc(_t('notes', lang))}</h3><table>');
    b.write(
      '<tr><td>${esc(_t('cancelled', lang))}</td><td class="n">${r.cancelledOrders}</td></tr>'
      '<tr><td>${esc(_t('discounts', lang))}</td><td class="n">${birr(r.discountSantim)}</td></tr>'
      '<tr><td>${esc(_t('voided', lang))}</td><td class="n">${r.voidedPayments} · ${birr(r.voidedSantim)}</td></tr>',
    );
    b.write('</table></div></div>');

    final waiting = r.adjustments.where((a) => a.status == 'pending').toList();
    if (waiting.isNotEmpty) {
      b.write('<div class="card"><h3>${esc(_t('waiting', lang))}</h3>');
      _adjustmentTable(b, waiting, lang);
      b.write('<p class="mut">${esc(_t('readOnly', lang))}</p></div>');
    }
  }

  void _payments(StringBuffer b, DayReport r, String lang) {
    b.write('<div class="card">');
    if (r.payments.isEmpty) {
      b.write('<p class="mut">${esc(_t('none', lang))}</p></div>');
      return;
    }
    b.write(
      '<table><tr><th>${esc(_t('time', lang))}</th><th>${esc(_t('table', lang))}</th>'
      '<th>${esc(_t('method', lang))}</th><th class="n">${esc(_t('amount', lang))}</th>'
      '<th class="n">${esc(_t('tip', lang))}</th><th>${esc(_t('reference', lang))}</th>'
      '<th>${esc(_t('receivedBy', lang))}</th><th>${esc(_t('status', lang))}</th></tr>',
    );
    for (final p in r.payments) {
      final cls = p.voided ? ' class="void"' : '';
      b.write(
        '<tr><td>${_when(p.at)}${p.enteredLate ? ' <span class="mut">${esc(_t('late', lang))}</span>' : ''}</td>'
        '<td>${esc(p.table)}</td><td>${esc(_t(p.method, lang))}</td>'
        '<td class="n"><span$cls>${birr(p.amountSantim)}</span></td>'
        '<td class="n">${birr(p.tipSantim)}</td>'
        '<td>${esc(p.reference ?? '')}</td><td>${esc(p.receivedBy)}</td>'
        '<td>${p.voided ? '${esc(_t('isVoided', lang))}${p.voidReason == null ? '' : ': ${esc(p.voidReason!)}'}' : esc(_t('recorded', lang))}</td></tr>',
      );
    }
    b.write(
      '<tr><th colspan="3">${esc(_t('sales', lang))}</th>'
      '<th class="n">${birr(r.salesSantim)}</th><th class="n">${birr(r.tipsSantim)}</th>'
      '<th colspan="3"></th></tr></table></div>',
    );
  }

  void _adjustmentTable(
    StringBuffer b,
    List<ReportAdjustment> list,
    String lang,
  ) {
    b.write(
      '<table><tr><th>${esc(_t('time', lang))}</th><th>${esc(_t('table', lang))}</th>'
      '<th>${esc(_t('kind', lang))}</th><th class="n">${esc(_t('amount', lang))}</th>'
      '<th>${esc(_t('reason', lang))}</th><th>${esc(_t('askedBy', lang))}</th>'
      '<th>${esc(_t('status', lang))}</th></tr>',
    );
    for (final a in list) {
      b.write(
        '<tr><td>${_when(a.at, date: true)}</td><td>${esc(a.table)}</td>'
        '<td>${esc(_t(a.kind, lang))}</td><td class="n">${birr(a.amountSantim)}</td>'
        '<td>${esc(a.reason)}</td><td>${esc(a.requestedBy)}</td>'
        '<td><span class="tag ${esc(a.status)}">${esc(_t(a.status, lang))}</span>'
        '${a.decidedBy == null ? '' : ' <span class="mut">${esc(a.decidedBy!)}</span>'}</td></tr>',
      );
    }
    b.write('</table>');
  }

  void _approvals(StringBuffer b, DayReport r, String lang) {
    b.write('<div class="card">');
    if (r.adjustments.isEmpty) {
      b.write('<p class="mut">${esc(_t('noneWaiting', lang))}</p>');
    } else {
      _adjustmentTable(b, r.adjustments, lang);
    }
    b.write('<p class="mut">${esc(_t('readOnly', lang))}</p></div>');
  }

  void _staff(StringBuffer b, DayReport r, String lang) {
    b.write('<div class="card">');
    if (r.staff.isEmpty) {
      b.write('<p class="mut">${esc(_t('none', lang))}</p></div>');
      return;
    }
    b.write(
      '<table><tr><th>${esc(_t('name', lang))}</th><th>${esc(_t('roles', lang))}</th>'
      '<th>${esc(_t('status', lang))}</th></tr>',
    );
    for (final s in r.staff) {
      b.write(
        '<tr><td>${esc(s.name)}</td>'
        '<td>${esc(s.roles.map((x) => _t(x, lang)).join(', '))}</td>'
        '<td>${esc(_t(s.active ? 'active' : 'inactive', lang))}</td></tr>',
      );
    }
    b.write('</table></div>');
  }

  // ---------- subscription ----------

  Future<void> _subscription(
    HttpRequest req,
    WebUser user,
    String lang, {
    String? code,
  }) async {
    String? message, error;
    var status = 200;
    if (code != null) {
      if (!user.owner) {
        error = _t('ownerOnly', lang);
        status = 403;
      } else if (!_codeLimit.allow('acc:${user.id}')) {
        error = 'Too many tries. Wait 10 minutes.';
        status = 429;
      } else {
        final until = await subs.redeem(user.tenantId, user.id, code);
        if (until == null) {
          error = codeRefused;
          status = 400;
        } else {
          message = '${_t('codeAdded', lang)} ${addisDate(until)}.';
        }
      }
    }
    final until = await subs.paidUntil(user.tenantId);
    final b = StringBuffer('<div class="card">');
    if (message != null) b.write('<div class="ok">${esc(message)}</div>');
    if (error != null) b.write('<div class="err">${esc(error)}</div>');
    b.write(
      '<p>${esc(_t('paidUntil', lang))}: <b>'
      '${until == null ? esc(_t('notPaid', lang)) : addisDate(until)}</b></p>',
    );
    if (user.owner) {
      b.write(
        '<h3>${esc(_t('enterCode', lang))}</h3>'
        '<form class="inline" method="post" action="/owner/subscription${lang == 'am' ? '?lang=am' : ''}">'
        '<input type="hidden" name="csrf" value="${user.csrf}">'
        '<input name="code" placeholder="BU-XXXX-XXXX-XXXX" maxlength="40" '
        'autocomplete="off" required aria-label="${esc(_t('enterCode', lang))}">'
        '<button>${esc(_t('add', lang))}</button></form>'
        '<p class="mut">${esc(_t('codeHelp', lang))} '
        '<a href="/pay${lang == 'am' ? '?lang=am' : ''}">${esc(_t('payNow', lang))}</a></p>',
      );
    }
    b.write('</div>');
    await sendHtml(
      req.response,
      status,
      _page(
        lang,
        _t('subscription', lang),
        path: '/owner/subscription',
        user: user,
        active: 'subscription',
        body: '$b',
      ),
    );
  }
}

/// When the café's hub last sent an event for [branchId], or null.
Future<DateTime?> lastUpdate(
  Pool<Object?> pool,
  String tenantId,
  String branchId,
) => inTenant(pool, tenantId, (tx) async {
  final r = await rows(
    tx,
    r'SELECT max(committed_at) AS at FROM sync_event WHERE branch_id = $1',
    [branchId],
  );
  return r.single['at'] as DateTime?;
});
