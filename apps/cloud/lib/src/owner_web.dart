/// The café owner's web dashboard (`/owner`, W3): today's sales, payments,
/// approvals, staff and menu from the cloud copy, read-only; the team of
/// people who may sign in here; the subscription; a search over all of it.
///
/// Server-rendered HTML in the shared frame (web_ui.dart): every page works
/// without JavaScript (D-36); `/assets/bula.js` only adds shortcuts (D-37).
/// The JSON at `/api/me/report` carries the same report for a later app.
/// English and Amharic (`lang=am`); the Amharic is a draft for a native
/// speaker to check.
///
/// Who sees what: the owner sees everything and manages the team. A
/// manager sees the money pages only when the owner delegated "view
/// financial reports" to them on the hub; otherwise staff and menu.
/// Approvals are made on the hub.
library;

import 'dart:io';

import 'package:hub_core/hub_core.dart' hide Col;
import 'package:postgres/postgres.dart';

import 'account_pages.dart';
import 'accounts.dart';
import 'db.dart';
import 'http_util.dart';
import 'operator_web.dart' show csrfFor;
import 'owner_report.dart';
import 'passwords.dart';
import 'sign_in.dart';
import 'subscriptions.dart';
import 'telebirr.dart' show amountToSantim;
import 'web_ui.dart';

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
    this.mustChange = false,
  });
  final String id;
  final String name;
  final String role;
  final String tenantId;
  final String cafe;

  /// May see sales and payments.
  final bool money;
  final String token;

  /// Must choose a new password before anything else.
  final bool mustChange;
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
    'a.must_change_password, t.name AS cafe '
    'FROM web_account a JOIN tenant t ON t.id = a.tenant_id '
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
    mustChange: a['must_change_password'] == true,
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
  'menu': ('Menu', 'ምናሌ'),
  'team': ('Team', 'ቡድን'),
  'account': ('My account', 'የእኔ መለያ'),
  'search': ('Search', 'ፈልግ'),
  'subscription': ('Subscription', 'ደንበኝነት'),
  'gOverview': ('Overview', 'አጠቃላይ'),
  'gMoney': ('Money', 'ገንዘብ'),
  'gCafe': ('Café', 'ካፌ'),
  'gAccount': ('Account', 'መለያ'),
  'ownerArea': ('Owner dashboard', 'የባለቤት ዳሽቦርድ'),
  'searchHint': (
    'Search staff, payments, orders, tables, menu…',
    'ሠራተኛ፣ ክፍያ፣ ትዕዛዝ፣ ጠረጴዛ፣ ምናሌ ይፈልጉ…',
  ),
  'profile': ('Profile', 'መገለጫ'),
  'changePassword': ('Change password', 'የይለፍ ቃል ቀይር'),
  'appearance': ('Appearance', 'ገጽታ'),
  'light': ('Light', 'ብሩህ'),
  'dark': ('Dark', 'ጨለማ'),
  'system': ('Device', 'መሣሪያ'),
  'signOut': ('Sign out', 'ውጣ'),
  'signIn': ('Sign in', 'ግባ'),
  'signInTitle': ('Café owner sign-in', 'የካፌ ባለቤት መግቢያ'),
  'signInSub': (
    'Sales, payments, staff and your subscription, from anywhere.',
    'ሽያጭ፣ ክፍያ፣ ሠራተኞች እና ደንበኝነትዎ፣ ከየትም ቦታ።',
  ),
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
  'ownerWhat': (
    'Everything: sales, payments, staff, menu, the team and the '
        'subscription.',
    'ሁሉንም፦ ሽያጭ፣ ክፍያ፣ ሠራተኞች፣ ምናሌ፣ ቡድኑን እና ደንበኝነቱን።',
  ),
  'managerWhat': (
    'Staff and menu. Sales and payments only when the owner allows "view '
        'financial reports" for their staff member on the hub.',
    'ሠራተኞችና ምናሌ። ሽያጭና ክፍያ ባለቤቱ በሃቡ ላይ "የገንዘብ ሪፖርቶችን ማየት" '
        'ሲፈቅድላቸው ብቻ።',
  ),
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
  'ownerOnlyTeam': (
    'Only the café owner can manage the team.',
    'ቡድኑን ማስተዳደር የሚችለው የካፌው ባለቤት ብቻ ነው።',
  ),
  'paidUntil': ('Paid until', 'የተከፈለው እስከ'),
  'trialUntil': ('Free trial until', 'ነጻ ሙከራ እስከ'),
  'endedOn': ('Service ended on', 'አገልግሎቱ ያበቃው'),
  'renew': ('Renew', 'ያድሱ'),
  'ownerRenews': (
    'Only the café owner can renew.',
    'ማደስ የሚችለው የካፌው ባለቤት ብቻ ነው።',
  ),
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
  'item': ('Item', 'ዕቃ'),
  'category': ('Category', 'ምድብ'),
  'price': ('Price', 'ዋጋ'),
  'available': ('Available', 'አለ'),
  'soldOut': ('Not available', 'የለም'),
  'menuHelp': (
    'Change the menu on the café hub; it shows here after the next sync.',
    'ምናሌውን በካፌው ሃብ ላይ ይቀይሩ፤ ከሚቀጥለው ማመሳሰል በኋላ እዚህ ይታያል።',
  ),
  'total': ('Total', 'ድምር'),
  'searchShort': (
    'Type at least 2 letters or digits.',
    'ቢያንስ 2 ፊደላት ወይም ቁጥሮች ይጻፉ።',
  ),
  'result': ('result for', 'ውጤት ለ'),
  'results': ('results for', 'ውጤቶች ለ'),
  'nothingFound': (
    'Nothing found. Try a name, a transaction number, an amount or an '
        'order number.',
    'ምንም አልተገኘም። ስም፣ የግብይት ቁጥር፣ መጠን ወይም የትዕዛዝ ቁጥር ይሞክሩ።',
  ),
  'pages': ('Pages', 'ገጾች'),
  'tables': ('Tables', 'ጠረጴዛዎች'),
  'order': ('Order', 'ትዕዛዝ'),
  'seats': ('seats', 'መቀመጫዎች'),
};

String _t(String key, String lang) {
  final v = _strings[key];
  if (v == null) return accountWord(key, lang);
  return lang == 'am' && v.$2.isNotEmpty ? v.$2 : v.$1;
}

/// `path?params` with `lang=am` kept.
String _link(
  String path,
  String lang, [
  Map<String, String> params = const {},
]) {
  final p = {...params, if (lang == 'am') 'lang': 'am'};
  return p.isEmpty ? path : Uri(path: path, queryParameters: p).toString();
}

class OwnerWeb {
  OwnerWeb({
    required this.pool,
    required this.web,
    required this.subs,
    required this.clock,
    required this.secureCookies,
    this.trustProxy = false,
    int iterations = passwordIterations,
  }) : accounts = Accounts(
         pool,
         webAccounts,
         roles: const ['owner', 'manager'],
         iterations: iterations,
       ),
       _loginLimit = RateLimiter(20, const Duration(minutes: 10), clock),
       _codeLimit = RateLimiter(10, const Duration(minutes: 10), clock);

  final Pool<Object?> pool;
  final SignIn web;
  final Subscriptions subs;
  final DateTime Function() clock;
  final bool secureCookies;
  final bool trustProxy;
  final Accounts accounts;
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
      await redirect(req.response, _link('/owner/login', lang));
      return true;
    }
    final user = await webUser(pool, id, token!);
    // A new or reset account chooses its own password first.
    const firstAllowed = {'/owner/account', '/owner/logout', '/owner/theme'};
    if (user.mustChange && !firstAllowed.contains(path)) {
      if (post) throw const HttpError(403, 'Choose your own password first.');
      await redirect(req.response, _link('/owner/account', lang));
      return true;
    }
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
        case '/owner/theme':
          setTheme(req, form['theme'], secure: secureCookies);
          await redirect(req.response, safeBack(form['back'], '/owner'));
          return true;
        case '/owner/subscription':
          await _subscription(req, user, lang, code: form['code'] ?? '');
          return true;
        case '/owner/team':
          await _team(req, user, lang, form: form);
          return true;
        case '/owner/account':
          await _account(req, user, lang, form: form);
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
      case '/owner/menu':
        await _menu(req, user, lang);
      case '/owner/team':
        await _team(req, user, lang);
      case '/owner/account':
        await _account(req, user, lang);
      case '/owner/search':
        await _search(req, user, lang);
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

  // ---------- frame ----------

  List<NavGroup> _nav(WebUser user, String lang) {
    NavItem item(String key, String path, String ic) =>
        NavItem(key, _link(path, lang), _t(key, lang), ic);
    return [
      NavGroup(_t('gOverview', lang), [item('today', '/owner', 'dashboard')]),
      if (user.money)
        NavGroup(_t('gMoney', lang), [
          item('payments', '/owner/payments', 'payments'),
          item('approvals', '/owner/approvals', 'approvals'),
        ]),
      NavGroup(_t('gCafe', lang), [
        item('staff', '/owner/staff', 'staff'),
        item('menu', '/owner/menu', 'menu'),
      ]),
      NavGroup(_t('gAccount', lang), [
        if (user.owner) item('team', '/owner/team', 'team'),
        item('subscription', '/owner/subscription', 'subscription'),
      ]),
    ];
  }

  /// "3 days" / "3 ቀናት".
  static String _days(int n, String lang) => lang == 'am'
      ? '$n ${n == 1 ? 'ቀን' : 'ቀናት'}'
      : '$n ${n == 1 ? 'day' : 'days'}';

  /// The renewal reminder for the café's service, or '' when none is due.
  /// Expiry only shows this: records stay readable (owner, 2026-12-23).
  String _serviceBanner(Service v, WebUser user, String lang, String active) {
    if (!v.remind) return '';
    final am = lang == 'am';
    final until = v.until == null ? '' : fmtDate(v.until!);
    final n = _days(v.daysLeft, lang);
    final left = am ? (v.daysLeft == 1 ? '$n ቀርቷል' : '$n ቀርተዋል') : '$n left';
    final text = switch (v.state) {
      ServiceState.trial =>
        am
            ? 'ነጻ ሙከራ፦ $left (እስከ $until)። ከዚያ በኋላ ቡላን ለመጠቀም የማግበሪያ ኮድ ያስገቡ።'
            : 'Free trial: $left (until $until). Enter an activation code to keep using Bula after that.',
      ServiceState.active =>
        am
            ? 'የቡላ አገልግሎትዎ $until ላይ ያበቃል ($left)። እንዲቀጥል ያድሱ።'
            : 'Your Bula service ends on $until ($left). Renew to keep it running.',
      ServiceState.ended =>
        am
            ? 'የቡላ አገልግሎትዎ $until ላይ አብቅቷል። መዝገቦችዎ እዚህ ይቆያሉ፤ ማየትም ይችላሉ። ለመቀጠል ያድሱ።'
            : 'Your Bula service ended on $until. Your records stay here and you can still read them. Renew to continue.',
      ServiceState.none =>
        am ? 'ካፌዎ እስካሁን የቡላ አገልግሎት ጊዜ የለውም። የማግበሪያ ኮድ ያስገቡ።' : 'Your café has no Bula service period yet. Enter an activation code.',
    };
    final who = user.owner ? '' : ' ${_t('ownerRenews', lang)}';
    final link = active == 'subscription' || !user.owner
        ? ''
        : ' <a href="${esc(_link('/owner/subscription', lang))}"><b>${esc(_t('renew', lang))}</b></a>';
    final kind = v.state == ServiceState.ended || v.state == ServiceState.none
        ? 'err'
        : 'warn';
    return '<div class="msg $kind" role="status" id="service-reminder">'
        '${esc('$text$who')}$link</div>';
  }

  Future<void> _send(
    HttpRequest req,
    WebUser user,
    String lang, {
    required String active,
    required String body,
    String? title,
    int status = 200,
    String searchQuery = '',
  }) async {
    final banner = _serviceBanner(
      await subs.service(user.tenantId),
      user,
      lang,
      active,
    );
    final other = lang == 'am' ? 'en' : 'am';
    final params = {...req.uri.queryParameters}..remove('lang');
    final switchTo = Uri(
      path: req.uri.path,
      queryParameters: {...params, if (other == 'am') 'lang': 'am'},
    ).toString();
    String here() {
      final s = req.uri.toString();
      return s.length > 400 ? req.uri.path : s;
    }

    await sendPage(
      req.response,
      status,
      frame(
        lang: lang,
        theme: themeOf(req),
        title: title ?? _t(active, lang),
        area: '/owner',
        areaName: user.cafe,
        nav: _nav(user, lang),
        active: active,
        body: '$banner$body',
        userName: user.name,
        userRole: _t(user.role, lang),
        csrf: user.csrf,
        searchAction: '/owner/search',
        searchQuery: searchQuery,
        here: here(),
        langSwitch:
            '<a href="${esc(switchTo)}" lang="$other">${icon('globe', size: 18)}'
            '${other == 'am' ? 'አማርኛ' : 'English'}</a>',
        words: FrameWords(
          search: _t('search', lang),
          searchHint: _t('searchHint', lang),
          profile: _t('profile', lang),
          password: _t('changePassword', lang),
          appearance: _t('appearance', lang),
          light: _t('light', lang),
          dark: _t('dark', lang),
          system: _t('system', lang),
          signOut: _t('signOut', lang),
          menu: _t('menu', lang),
        ),
      ),
    );
  }

  // ---------- sign-in ----------

  Future<void> _loginPage(
    HttpRequest req,
    String lang, {
    String? error,
    int status = 200,
    String login = '',
  }) => sendPage(
    req.response,
    status,
    loginPage(
      lang: lang,
      theme: themeOf(req),
      title: _t('signInTitle', lang),
      subtitle: _t('signInSub', lang),
      action: _link('/owner/login', lang),
      loginLabel: _t('login', lang),
      passwordLabel: _t('password', lang),
      button: _t('signIn', lang),
      error: error,
      login: login,
      extra:
          '<p class="mut" style="text-align:center;margin:14px 0 0">'
          '<a href="${esc(lang == 'am' ? '/owner/login' : '/owner/login?lang=am')}">'
          '${lang == 'am' ? 'English' : 'አማርኛ'}</a> · '
          '<a href="${esc(_link('/pay', lang))}">${esc(_t('payNow', lang))}</a></p>',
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
      return _loginPage(
        req,
        lang,
        error: loginRefused,
        status: 401,
        login: login,
      );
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
    await redirect(
      req.response,
      _link(r.mustChange ? '/owner/account' : '/owner', lang),
    );
  }

  // ---------- day pages ----------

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
    final path = tab == 'today' ? '/owner' : '/owner/$tab';
    if (branch == null) {
      return _send(
        req,
        user,
        lang,
        active: tab,
        body: '<div class="card empty">${esc(_t('neverSynced', lang))}</div>',
      );
    }
    if (tab != 'staff' && !user.money) {
      return _send(
        req,
        user,
        lang,
        active: tab,
        status: 403,
        body: msg('err', _t('noMoney', lang)),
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
    final body = StringBuffer();

    // Day and branch picker, plus how fresh the data is.
    String dayLink(int delta) {
      final m = _dayPattern.firstMatch(day.date)!;
      final d = DateTime.utc(
        int.parse(m[1]!),
        int.parse(m[2]!),
        int.parse(m[3]!) + delta,
      ).toIso8601String().substring(0, 10);
      return _link(path, lang, {
        'day': d,
        if (q['branch'] != null) 'branch': branch.id,
      });
    }

    if (tab != 'staff') {
      body.write(
        '<div class="daybar"><a class="btn plain" href="${esc(dayLink(-1))}">'
        '${esc(_t('prev', lang))}</a>'
        '<form class="inline" method="get" action="$path">'
        '<input type="date" name="day" value="${day.date}" '
        'aria-label="${esc(_t('time', lang))}">',
      );
      if (branches.length > 1) {
        body.write(
          '<select name="branch" aria-label="${esc(_t('branch', lang))}">',
        );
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
        '${isToday ? '' : '<a class="btn plain" href="${esc(dayLink(1))}">${esc(_t('next', lang))}</a>'}'
        '<b>${esc(isToday ? _t('today', lang) : fmtDate(day.from))}</b></div>',
      );
    }
    body.write(
      '<p class="mut">${last == null ? esc(_t('neverSynced', lang)) : '${esc(_t('lastUpdate', lang))}: ${fmtDateTime(last)}'}'
      '${branches.length > 1 ? ' · ${esc(branch.name)}' : ''}</p>',
    );
    switch (tab) {
      case 'today':
        _today(body, report, lang, isToday);
      case 'payments':
        _payments(body, report, lang, req.uri);
      case 'approvals':
        _approvals(body, report, lang, req.uri);
      case 'staff':
        _staff(body, report, lang, req.uri);
    }
    await _send(req, user, lang, active: tab, body: '$body');
  }

  void _today(StringBuffer b, DayReport r, String lang, bool isToday) {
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
      for (final a in waiting) {
        b.write(
          '<p>${fmtDateTime(a.at)} · ${esc(a.table)} · ${esc(_t(a.kind, lang))} · '
          '${birr(a.amountSantim)} · ${esc(a.reason)} <span class="mut">${esc(a.requestedBy)}</span></p>',
        );
      }
      b.write('<p class="mut">${esc(_t('readOnly', lang))}</p></div>');
    }
  }

  void _payments(StringBuffer b, DayReport r, String lang, Uri uri) {
    final cols = [
      Col('time', _t('time', lang)),
      Col('table', _t('table', lang)),
      Col('method', _t('method', lang)),
      Col('amount', _t('amount', lang), numeric: true),
      Col('tip', _t('tip', lang), numeric: true),
      Col('ref', _t('reference', lang)),
      Col('by', _t('receivedBy', lang)),
      Col('status', _t('status', lang)),
    ];
    final rows = [
      for (final p in r.payments)
        Row(
          [
            '${fmtTime(p.at)}${p.enteredLate ? ' <span class="mut">${esc(_t('late', lang))}</span>' : ''}',
            esc(p.table),
            esc(_t(p.method, lang)),
            '<span${p.voided ? ' class="void"' : ''}>${birr(p.amountSantim)}</span>',
            birr(p.tipSantim),
            p.reference == null ? '' : '<code>${esc(p.reference)}</code>',
            esc(p.receivedBy),
            p.voided
                ? '<span class="tag voided">${esc(_t('isVoided', lang))}</span>'
                      '${p.voidReason == null ? '' : ' <span class="mut">${esc(p.voidReason!)}</span>'}'
                : '<span class="tag ok">${esc(_t('recorded', lang))}</span>',
          ],
          {
            'time': p.at,
            'table': p.table,
            'method': _t(p.method, lang),
            'amount': p.amountSantim,
            'tip': p.tipSantim,
            'ref': p.reference,
            'by': p.receivedBy,
            'status': p.voided ? 1 : 0,
          },
        ),
    ];
    b.write(
      '<div class="card">${dataTable(uri: uri, cols: cols, rows: rows, defaultSort: 'time', empty: _t('none', lang), id: 'payments', footer: rows.isEmpty ? '' : '<tfoot><tr><th colspan="3">${esc(_t('sales', lang))}</th>'
                '<th class="n">${birr(r.salesSantim)}</th><th class="n">${birr(r.tipsSantim)}</th>'
                '<th colspan="3"></th></tr></tfoot>')}</div>',
    );
  }

  void _approvals(StringBuffer b, DayReport r, String lang, Uri uri) {
    final cols = [
      Col('time', _t('time', lang)),
      Col('table', _t('table', lang)),
      Col('kind', _t('kind', lang)),
      Col('amount', _t('amount', lang), numeric: true),
      Col('reason', _t('reason', lang)),
      Col('asked', _t('askedBy', lang)),
      Col('status', _t('status', lang)),
    ];
    final rows = [
      for (final a in r.adjustments)
        Row(
          [
            fmtDateTime(a.at),
            esc(a.table),
            esc(_t(a.kind, lang)),
            birr(a.amountSantim),
            esc(a.reason),
            esc(a.requestedBy),
            '<span class="tag ${esc(a.status)}">${esc(_t(a.status, lang))}</span>'
                '${a.decidedBy == null ? '' : ' <span class="mut">${esc(a.decidedBy!)}</span>'}',
          ],
          {
            'time': a.at,
            'table': a.table,
            'kind': _t(a.kind, lang),
            'amount': a.amountSantim,
            'reason': a.reason,
            'asked': a.requestedBy,
            'status': _t(a.status, lang),
          },
        ),
    ];
    b.write(
      '<div class="card">${dataTable(uri: uri, cols: cols, rows: rows, defaultSort: 'time', defaultDesc: true, empty: _t('noneWaiting', lang), id: 'approvals')}'
      '<p class="mut">${esc(_t('readOnly', lang))}</p></div>',
    );
  }

  void _staff(StringBuffer b, DayReport r, String lang, Uri uri) {
    final cols = [
      Col('name', _t('name', lang)),
      Col('roles', _t('roles', lang)),
      Col('status', _t('status', lang)),
    ];
    final rows = [
      for (final s in r.staff)
        Row(
          [
            '<b>${esc(s.name)}</b>',
            [
              for (final x in s.roles)
                '<span class="tag">${esc(_t(x, lang))}</span>',
            ].join(' '),
            '<span class="tag ${s.active ? 'active' : 'off'}">'
                '${esc(_t(s.active ? 'active' : 'inactive', lang))}</span>',
          ],
          {
            'name': s.name,
            'roles': s.roles.map((x) => _t(x, lang)).join(', '),
            'status': s.active ? 0 : 1,
          },
        ),
    ];
    b.write(
      '<div class="card">${dataTable(uri: uri, cols: cols, rows: rows, defaultSort: 'name', empty: _t('none', lang), id: 'staff')}</div>',
    );
  }

  // ---------- menu ----------

  Future<void> _menu(HttpRequest req, WebUser user, String lang) async {
    final q = req.uri.queryParameters;
    final branches = await branchesOf(pool, user.tenantId);
    final branch =
        branches.where((b) => b.id == q['branch']).firstOrNull ??
        branches.firstOrNull;
    if (branch == null) {
      return _send(
        req,
        user,
        lang,
        active: 'menu',
        body: '<div class="card empty">${esc(_t('neverSynced', lang))}</div>',
      );
    }
    final items = await inTenant(
      pool,
      user.tenantId,
      (tx) => rows(
        tx,
        'SELECT i.name_en, i.name_am, i.price_santim, i.available, '
        'c.name_en AS cat_en, c.name_am AS cat_am, c.sort AS cat_sort, i.sort '
        'FROM menu_item i LEFT JOIN menu_category c '
        'ON c.tenant_id = i.tenant_id AND c.id = i.category_id '
        r'WHERE i.branch_id = $1 ORDER BY c.sort, i.sort, i.name_en',
        [branch.id],
      ),
    );
    String named(Object? en, Object? am) =>
        lang == 'am' && '${am ?? ''}'.isNotEmpty ? '$am' : '${en ?? ''}';
    final cols = [
      Col('item', _t('item', lang)),
      Col('cat', _t('category', lang)),
      Col('price', _t('price', lang), numeric: true),
      Col('status', _t('status', lang)),
    ];
    final list = [
      for (final i in items)
        Row(
          [
            '<b>${esc(named(i['name_en'], i['name_am']))}</b>'
                '<div class="mut">${esc(lang == 'am' ? i['name_en'] : i['name_am'])}</div>',
            esc(named(i['cat_en'], i['cat_am'])),
            birr(i['price_santim']! as int),
            i['available'] == true
                ? '<span class="tag active">${esc(_t('available', lang))}</span>'
                : '<span class="tag off">${esc(_t('soldOut', lang))}</span>',
          ],
          {
            'item': named(i['name_en'], i['name_am']),
            'cat': named(i['cat_en'], i['cat_am']),
            'price': i['price_santim'],
            'status': i['available'] == true ? 0 : 1,
          },
        ),
    ];
    final b = StringBuffer();
    if (branches.length > 1) {
      b.write(
        '<form class="daybar" method="get" action="/owner/menu">'
        '<select name="branch" aria-label="${esc(_t('branch', lang))}">'
        '${[for (final x in branches) '<option value="${esc(x.id)}"${x.id == branch.id ? ' selected' : ''}>${esc(x.name)}</option>'].join()}'
        '</select>${lang == 'am' ? '<input type="hidden" name="lang" value="am">' : ''}'
        '<button class="plain">${esc(_t('show', lang))}</button></form>',
      );
    }
    b.write(
      '<div class="card">${dataTable(uri: req.uri, cols: cols, rows: list, empty: _t('none', lang), id: 'menu', pageSize: 50)}'
      '<p class="mut">${esc(_t('menuHelp', lang))}</p></div>',
    );
    await _send(req, user, lang, active: 'menu', body: '$b');
  }

  // ---------- team and account ----------

  List<RoleInfo> _roles(String lang) => [
    RoleInfo('owner', _t('owner', lang), _t('ownerWhat', lang)),
    RoleInfo('manager', _t('manager', lang), _t('managerWhat', lang)),
  ];

  Future<void> _team(
    HttpRequest req,
    WebUser user,
    String lang, {
    Map<String, String>? form,
  }) async {
    if (!user.owner) {
      return _send(
        req,
        user,
        lang,
        active: 'team',
        status: 403,
        body: msg('err', _t('ownerOnlyTeam', lang)),
      );
    }
    final result = form == null
        ? null
        : await teamAction(
            accounts,
            form,
            lang: lang,
            meId: user.id,
            by: user.name,
            tenantId: user.tenantId,
          );
    final staff = await inTenant(
      pool,
      user.tenantId,
      (tx) => rows(
        tx,
        'SELECT id, name FROM staff_member WHERE active ORDER BY name',
      ),
    );
    await _send(
      req,
      user,
      lang,
      active: 'team',
      status: result?.status == 201 ? 200 : (result?.status ?? 200),
      body: teamBody(
        uri: req.uri,
        lang: lang,
        action: _link('/owner/team', lang),
        csrf: user.csrf,
        list: await accounts.list(tenantId: user.tenantId),
        meId: user.id,
        roles: _roles(lang),
        canManage: true,
        staff: [
          for (final s in staff) (s['id']! as String, s['name']! as String),
        ],
        result: result,
      ),
    );
  }

  Future<void> _account(
    HttpRequest req,
    WebUser user,
    String lang, {
    Map<String, String>? form,
  }) async {
    final result = form == null
        ? null
        : await accountAction(
            accounts,
            form,
            lang: lang,
            meId: user.id,
            session: user.token,
            tenantId: user.tenantId,
          );
    final me = (await accounts.get(user.id, tenantId: user.tenantId))!;
    await _send(
      req,
      user,
      lang,
      active: 'account',
      status: result?.status ?? 200,
      body: accountBody(
        lang: lang,
        action: _link('/owner/account', lang),
        csrf: user.csrf,
        me: me,
        roleLabel: _t(me.role, lang),
        result: result,
      ),
    );
  }

  // ---------- search ----------

  Future<void> _search(HttpRequest req, WebUser user, String lang) async {
    final raw = (req.uri.queryParameters['q'] ?? '').trim();
    final q = raw.length > 80 ? raw.substring(0, 80) : raw;
    final b = StringBuffer();
    if (q.length < 2) {
      b.write('<div class="card empty">${esc(_t('searchShort', lang))}</div>');
      return _send(req, user, lang, active: 'search', body: '$b');
    }
    final like = likeAnywhere(q);
    final santim = amountToSantim('$q birr');
    final number = int.tryParse(q);
    final groups = <(String, String, List<String>)>[];

    // Pages whose name matches.
    final pages = [
      for (final g in _nav(user, lang))
        for (final i in g.items)
          if (i.label.toLowerCase().contains(q.toLowerCase()))
            '<a href="${esc(i.href)}">${highlight(i.label, q)}</a>',
    ];
    if (pages.isNotEmpty) groups.add((_t('pages', lang), 'dashboard', pages));

    await inTenant(pool, user.tenantId, (tx) async {
      final staff = await rows(
        tx,
        'SELECT name, active FROM staff_member WHERE name ILIKE \$1 '
        'ORDER BY name LIMIT 20',
        [like],
      );
      if (staff.isNotEmpty) {
        groups.add((
          _t('staff', lang),
          'staff',
          [
            for (final s in staff)
              '<a href="${esc(_link('/owner/staff', lang))}">${highlight('${s['name']}', q)}</a> '
                  '<span class="tag ${s['active'] == true ? 'active' : 'off'}">'
                  '${esc(_t(s['active'] == true ? 'active' : 'inactive', lang))}</span>',
          ],
        ));
      }
      if (user.money) {
        final pays = await rows(
          tx,
          'SELECT p.method, p.amount_santim, p.reference, p.received_at, '
          'p.status, p.branch_id, d.label FROM payment p '
          'JOIN visit v ON v.tenant_id = p.tenant_id AND v.id = p.visit_id '
          'JOIN dining_table d ON d.tenant_id = v.tenant_id AND d.id = v.table_id '
          r'WHERE p.reference ILIKE $1 OR p.amount_santim = $2::bigint '
          'ORDER BY p.received_at DESC LIMIT 20',
          [like, santim],
        );
        if (pays.isNotEmpty) {
          groups.add((
            _t('payments', lang),
            'payments',
            [
              for (final p in pays)
                '<a href="${esc(_link('/owner/payments', lang, {'day': addisDate(p['received_at']! as DateTime), 'branch': '${p['branch_id']}'}))}">'
                    '${birr(p['amount_santim']! as int)} ${esc(_t('birr', lang))} · '
                    '${esc(_t('${p['method']}', lang))}'
                    '${p['reference'] == null ? '' : ' · <code>${highlight('${p['reference']}', q)}</code>'}</a> '
                    '<span class="mut">${fmtDateTime(p['received_at']! as DateTime)} · '
                    '${esc(p['label'])}${p['status'] == 'voided' ? ' · ${esc(_t('isVoided', lang))}' : ''}</span>',
            ],
          ));
        }
        if (number != null && number > 0) {
          final orders = await rows(
            tx,
            'SELECT o.number, o.placed_at, o.status, o.total_santim, '
            'o.branch_id FROM customer_order o WHERE o.number = \$1::bigint '
            'ORDER BY o.placed_at DESC LIMIT 20',
            [number],
          );
          if (orders.isNotEmpty) {
            groups.add((
              _t('orders', lang),
              'menu',
              [
                for (final o in orders)
                  '<a href="${esc(_link('/owner', lang, {'day': addisDate(o['placed_at']! as DateTime), 'branch': '${o['branch_id']}'}))}">'
                      '${esc(_t('order', lang))} #${o['number']}</a> '
                      '<span class="mut">${fmtDateTime(o['placed_at']! as DateTime)} · '
                      '${birr(o['total_santim']! as int)} ${esc(_t('birr', lang))} · ${esc(o['status'])}</span>',
              ],
            ));
          }
        }
      }
      final tables = await rows(
        tx,
        'SELECT label, area, seats FROM dining_table '
        r'WHERE label ILIKE $1 OR area ILIKE $1 ORDER BY label LIMIT 20',
        [like],
      );
      if (tables.isNotEmpty) {
        groups.add((
          _t('tables', lang),
          'tables',
          [
            for (final t in tables)
              '<a href="${esc(_link('/owner', lang))}">${highlight('${t['label']}', q)}</a> '
                  '<span class="mut">${highlight('${t['area']}', q)} · ${t['seats']} ${esc(_t('seats', lang))}</span>',
          ],
        ));
      }
      final menu = await rows(
        tx,
        'SELECT name_en, name_am, price_santim, branch_id FROM menu_item '
        r'WHERE name_en ILIKE $1 OR name_am ILIKE $1 ORDER BY name_en LIMIT 20',
        [like],
      );
      if (menu.isNotEmpty) {
        groups.add((
          _t('menu', lang),
          'menu',
          [
            for (final m in menu)
              '<a href="${esc(_link('/owner/menu', lang, {'branch': '${m['branch_id']}'}))}">'
                  '${highlight('${m['name_en']}', q)}</a> '
                  '<span class="mut">${highlight('${m['name_am']}', q)} · '
                  '${birr(m['price_santim']! as int)} ${esc(_t('birr', lang))}</span>',
          ],
        ));
      }
    });
    if (user.owner) {
      final team = (await accounts.list(tenantId: user.tenantId)).where(
        (a) =>
            a.name.toLowerCase().contains(q.toLowerCase()) ||
            a.login.contains(q.toLowerCase()),
      );
      if (team.isNotEmpty) {
        groups.add((
          _t('team', lang),
          'team',
          [
            for (final a in team)
              '<a href="${esc(_link('/owner/team', lang))}">${highlight(a.name, q)}</a> '
                  '<span class="mut">${highlight(a.login, q)} · ${esc(_t(a.role, lang))}</span>',
          ],
        ));
      }
    }
    final total = groups.fold<int>(0, (n, g) => n + g.$3.length);
    b.write(
      '<p class="mut">$total ${esc(_t(total == 1 ? 'result' : 'results', lang))} “${esc(q)}”</p>',
    );
    if (groups.isEmpty) {
      b.write('<div class="card empty">${esc(_t('nothingFound', lang))}</div>');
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
      user,
      lang,
      active: 'search',
      title: '${_t('search', lang)}: $q',
      searchQuery: q,
      body: '$b',
    );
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
          message = '${_t('codeAdded', lang)} ${fmtDate(until)}.';
        }
      }
    }
    final v = await subs.service(user.tenantId);
    final until = v.until;
    final b = StringBuffer();
    if (message != null) b.write(msg('ok', message));
    if (error != null) b.write(msg('err', error));
    final label = switch (v.state) {
      ServiceState.trial => _t('trialUntil', lang),
      ServiceState.ended => _t('endedOn', lang),
      _ => _t('paidUntil', lang),
    };
    b.write(
      '<div class="kpis"><div class="kpi${v.remind ? ' warn' : ''}">'
      '<span>${esc(label)}</span>'
      '<b>${until == null ? esc(_t('notPaid', lang)) : fmtDate(until)}</b>'
      '${v.daysLeft > 0 ? '<span class="mut">${esc(_days(v.daysLeft, lang))}</span>' : ''}'
      '</div></div>',
    );
    if (user.owner) {
      b.write(
        '<div class="card"><h3>${esc(_t('enterCode', lang))}</h3>'
        '<form class="inline" method="post" action="${esc(_link('/owner/subscription', lang))}">'
        '<input type="hidden" name="csrf" value="${user.csrf}">'
        '<input name="code" placeholder="BU-XXXX-XXXX-XXXX" maxlength="40" '
        'autocomplete="off" required aria-label="${esc(_t('enterCode', lang))}">'
        '<button class="blue">${esc(_t('add', lang))}</button></form>'
        '<p class="mut">${esc(_t('codeHelp', lang))} '
        '<a href="${esc(_link('/pay', lang))}">${esc(_t('payNow', lang))}</a></p></div>',
      );
    }
    await _send(
      req,
      user,
      lang,
      active: 'subscription',
      status: status,
      body: '$b',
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
