/// Public web pages (W2): home, privacy policy, account deletion (a Google
/// Play requirement), and the subscription pay page with its status link.
///
/// English and Amharic (`?lang=am`). The Amharic text is a first draft by
/// the developer and must be checked by a native speaker before launch.
/// No scripts, no outside resources; see [htmlCsp].
library;

import 'dart:io';

import 'http_util.dart';
import 'subscriptions.dart';
import 'telebirr.dart';

const contactEmail = 'guanguttechplus@gmail.com';

const _s = <String, (String, String)>{
  'tagline': (
    'Orders, kitchen and payments for Ethiopian cafés and restaurants.',
    'ለኢትዮጵያ ካፌዎችና ምግብ ቤቶች ትዕዛዝ፣ ወጥ ቤትና ክፍያ።',
  ),
  'pay': ('Pay', 'ክፍያ'),
  'privacy': ('Privacy', 'ግላዊነት'),
  'delete': ('Delete account', 'መለያዬን ሰርዝ'),
  'payTitle': ('Pay for Bula', 'ለቡላ ይክፈሉ'),
  'notOpen': (
    'Payments are not open yet. Please contact us.',
    'ክፍያ ገና አልተከፈተም። እባክዎ ያግኙን።',
  ),
  'step1': (
    '1. Send the price of a plan by telebirr to:',
    '1. የአንዱን ዕቅድ ዋጋ በቴሌብር ወደዚህ ይላኩ፦',
  ),
  'months': ('months', 'ወር'),
  'month': ('month', 'ወር'),
  'birr': ('birr', 'ብር'),
  'openTelebirr': ('Open telebirr (*127#)', 'ቴሌብር ክፈት (*127#)'),
  'step2': (
    '2. Paste the telebirr SMS, the receipt link or the transaction number:',
    '2. የቴሌብር መልዕክቱን፣ የደረሰኝ ሊንኩን ወይም የግብይት ቁጥሩን ይለጥፉ፦',
  ),
  'check': ('Check my payment', 'ክፍያዬን አረጋግጥ'),
  'weKeep': (
    'We keep only the transaction number. Your SMS and balance are not '
        'saved.',
    'የግብይት ቁጥሩን ብቻ እናስቀምጣለን። መልዕክትዎና ቀሪ ሂሳብዎ አይቀመጡም።',
  ),
  'noTxn': (
    'We could not find a transaction number. Paste the whole SMS or type '
        'the number (like DLK0AB12CD).',
    'የግብይት ቁጥር አላገኘንም። ሙሉ መልዕክቱን ይለጥፉ ወይም ቁጥሩን ይጻፉ።',
  ),
  'alreadyUsed': (
    'This payment was already used. If you lost your code, contact us.',
    'ይህ ክፍያ ቀድሞ ጥቅም ላይ ውሏል። ኮድዎ ከጠፋ ያግኙን።',
  ),
  'alreadySubmitted': (
    'This payment was already sent. Open the link you got then, or contact '
        'us.',
    'ይህ ክፍያ ቀድሞ ተልኳል። ያኔ ያገኙትን ሊንክ ይክፈቱ ወይም ያግኙን።',
  ),
  'tooMany': (
    'Too many tries from here. Wait 10 minutes.',
    'ብዙ ሙከራ ተደርጓል። 10 ደቂቃ ይጠብቁ።',
  ),
  'keepLink': (
    'Keep this page’s link: it is the only way back to your code.',
    'የዚህን ገጽ ሊንክ ያስቀምጡ፤ ወደ ኮድዎ የሚመልስዎ እሱ ብቻ ነው።',
  ),
  'paid': ('Paid ✓', 'ተከፍሏል ✓'),
  'yourCode': ('Your activation code', 'የማግበሪያ ኮድዎ'),
  'useCode': (
    'Enter it in Bula: Settings → Subscription (web dashboard or app). '
        'You may give it to another café.',
    'በቡላ ውስጥ ያስገቡት፦ ቅንብሮች → ምዝገባ። ለሌላ ካፌም መስጠት ይችላሉ።',
  ),
  'codeUsed': ('This code was already used.', 'ይህ ኮድ ጥቅም ላይ ውሏል።'),
  'waiting': ('Checking your payment…', 'ክፍያዎን እያረጋገጥን ነው…'),
  'waitingText': (
    'The telebirr receipt is not readable yet. We check again every 5 '
        'minutes. Open this page later.',
    'የቴሌብር ደረሰኙ ገና አልተነበበም። በየ5 ደቂቃው እንደገና እናያለን። ይህን ገጽ በኋላ ይክፈቱ።',
  ),
  'flagged': ('A person will check it', 'ሰው ያረጋግጠዋል'),
  'flaggedText': (
    'We could not confirm this payment by ourselves. Our team will look at '
        'it within one working day.',
    'ይህን ክፍያ በራሳችን ማረጋገጥ አልቻልንም። ቡድናችን በአንድ የሥራ ቀን ውስጥ ያየዋል።',
  ),
  'rejected': ('Not accepted', 'ተቀባይነት አላገኘም'),
  'badLink': ('This link is not valid.', 'ይህ ሊንክ ትክክል አይደለም።'),
  'deleteTitle': ('Delete your Bula account', 'የቡላ መለያዎን ይሰርዙ'),
  'deleteIntro': (
    'Café owners and staff can ask us to delete their Bula account and '
        'personal data. We answer within 30 days.',
    'የካፌ ባለቤቶችና ሠራተኞች የቡላ መለያቸውንና የግል መረጃቸውን እንድንሰርዝ መጠየቅ ይችላሉ። '
        'በ30 ቀን ውስጥ እንመልሳለን።',
  ),
  'deleteWhat': (
    'Deleted: your sign-in, name, phone number or email, and your café '
        'settings. Kept: the sales, payment and expense records the law requires '
        'a business to keep, for that period only. We tell you what we keep and '
        'why.',
    'የሚሰረዘው፦ መግቢያዎ፣ ስምዎ፣ ስልክ ወይም ኢሜይልዎና የካፌ ቅንብሮችዎ። የሚቀመጠው፦ ሕጉ '
        'እንዲቀመጥ የሚያዝዘው የሽያጭ፣ የክፍያና የወጪ መዝገብ፣ ለዚያ ጊዜ ብቻ።',
  ),
  'contact': ('Your phone number or email', 'ስልክ ቁጥርዎ ወይም ኢሜይልዎ'),
  'cafe': ('Café name (if you have one)', 'የካፌው ስም (ካለ)'),
  'reason': ('Why (optional)', 'ምክንያት (ካለ)'),
  'send': ('Send request', 'ጥያቄውን ላክ'),
  'deleteSent': (
    'Request received. We will contact you within 30 days.',
    'ጥያቄዎ ደርሶናል። በ30 ቀን ውስጥ እናገኝዎታለን።',
  ),
  'needContact': (
    'Enter your phone number or email.',
    'ስልክ ቁጥርዎን ወይም ኢሜይልዎን ያስገቡ።',
  ),
  'byGuangut': ('Bula by Guangut Software', 'ቡላ በጓንጉት ሶፍትዌር'),
  'amNote': ('', 'የአማርኛው ጽሑፍ ረቂቅ ነው፤ ሙሉው ፖሊሲ በእንግሊዝኛ ነው።'),
};

String _t(String key, String lang) {
  final v = _s[key]!;
  return lang == 'am' && v.$2.isNotEmpty ? v.$2 : v.$1;
}

String langOf(HttpRequest req) =>
    req.uri.queryParameters['lang'] == 'am' ? 'am' : 'en';

const _css = '''
:root{--blue:#0B5FA5;--blue2:#1273BF;--yellow:#FFC20E;--ink:#14212B;--mut:#5A6B78;--line:#DCE3EA}
*{box-sizing:border-box}body{margin:0;font:16px/1.55 system-ui,-apple-system,"Segoe UI",Roboto,"Noto Sans Ethiopic",sans-serif;color:var(--ink);background:#F4F7FA}
header{background:linear-gradient(90deg,#0A4F8F,var(--blue2));color:#fff;padding:14px 20px;display:flex;align-items:center;gap:12px}
header a{color:#fff;text-decoration:none}header .brand{font-weight:700;font-size:20px}header .sp{flex:1}
header .lang{border:1px solid rgba(255,255,255,.6);border-radius:16px;padding:2px 10px;font-size:14px}
main{max-width:720px;margin:0 auto;padding:24px 20px}
.card{background:#fff;border:1px solid var(--line);border-radius:14px;padding:20px;margin:0 0 16px}
h1{font-size:24px;margin:0 0 12px}h2{font-size:18px;margin:20px 0 8px}
.num{font:600 22px/1.3 ui-monospace,Consolas,monospace;letter-spacing:.5px}
.code{font:700 26px/1.3 ui-monospace,Consolas,monospace;background:#FFF6D6;border:2px dashed var(--yellow);border-radius:10px;padding:12px;text-align:center}
table{border-collapse:collapse;width:100%}td,th{padding:8px;border-bottom:1px solid var(--line);text-align:left}
textarea,input[type=text],input[type=email]{width:100%;font:inherit;padding:10px;border:1px solid #B9C6D2;border-radius:10px}
button,.btn{display:inline-block;background:var(--yellow);color:var(--ink);font:600 16px system-ui,sans-serif;border:0;border-radius:10px;padding:11px 18px;margin-top:12px;text-decoration:none;cursor:pointer}
.err{background:#FDECEC;border:1px solid #F3B5B5;color:#8A1C1C;border-radius:10px;padding:10px 12px;margin:0 0 12px}
.ok{color:#0F6B3A}.mut{color:var(--mut);font-size:14px}
footer{max-width:720px;margin:0 auto;padding:8px 20px 40px;color:var(--mut);font-size:14px}footer a{color:var(--blue)}
''';

String page({
  required String lang,
  required String title,
  required String body,
  required String path,
}) {
  final other = lang == 'am' ? 'en' : 'am';
  final q = other == 'am' ? '?lang=am' : '';
  String link(String p, String key) =>
      '<a href="${esc(p)}${lang == 'am' ? '?lang=am' : ''}">${esc(_t(key, lang))}</a>';
  return '''<!DOCTYPE html>
<html lang="$lang"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>${esc(title)} · Bula</title><style>$_css</style></head>
<body><header><a class="brand" href="/${lang == 'am' ? '?lang=am' : ''}">Bula</a>
<span class="sp"></span><a class="lang" href="${esc(path)}$q">${other == 'am' ? 'አማርኛ' : 'English'}</a></header>
<main>$body</main>
<footer>${link('/pay', 'pay')} · ${link('/privacy', 'privacy')} · ${link('/delete-account', 'delete')}<br>
${esc(_t('byGuangut', lang))} · <a href="mailto:$contactEmail">$contactEmail</a></footer>
</body></html>''';
}

class PublicPages {
  PublicPages({
    required this.subs,
    required this.clock,
    this.trustProxy = false,
  }) : _payLimit = RateLimiter(10, const Duration(minutes: 10), clock),
       _deleteLimit = RateLimiter(5, const Duration(minutes: 10), clock);
  final Subscriptions subs;
  final DateTime Function() clock;
  final bool trustProxy;
  final RateLimiter _payLimit;
  final RateLimiter _deleteLimit;

  /// Handles the request if it is a public page; false otherwise.
  Future<bool> handle(HttpRequest req) async {
    final path = req.uri.path;
    final get = req.method == 'GET' || req.method == 'HEAD';
    final post = req.method == 'POST';
    if (path == '/' && get) return _home(req).then((_) => true);
    if (path == '/privacy' && get) return _privacy(req).then((_) => true);
    if (path == '/delete-account' && get) {
      return _deleteForm(req).then((_) => true);
    }
    if (path == '/delete-account' && post) {
      return _deletePost(req).then((_) => true);
    }
    if (path == '/pay' && get) return _payForm(req).then((_) => true);
    if (path == '/pay' && post) return _payPost(req).then((_) => true);
    if (path.startsWith('/pay/s/') && get) {
      return _status(req, path.substring(7)).then((_) => true);
    }
    return false;
  }

  Future<void> _home(HttpRequest req) {
    final l = langOf(req);
    return sendHtml(
      req.response,
      200,
      page(
        lang: l,
        title: 'Bula',
        path: '/',
        body:
            '<div class="card"><h1>Bula</h1><p>${esc(_t('tagline', l))}</p>'
            '<a class="btn" href="/pay${l == 'am' ? '?lang=am' : ''}">'
            '${esc(_t('payTitle', l))}</a></div>',
      ),
    );
  }

  // ---------- pay ----------

  Future<void> _payForm(
    HttpRequest req, {
    String? error,
    int status = 200,
  }) async {
    final l = langOf(req);
    final s = await subs.settings();
    if (!s.open) {
      return sendHtml(
        req.response,
        503,
        page(
          lang: l,
          title: _t('payTitle', l),
          path: '/pay',
          body:
              '<div class="card"><h1>${esc(_t('payTitle', l))}</h1>'
              '<p>${esc(_t('notOpen', l))}</p></div>',
        ),
      );
    }
    final plans = await subs.plans();
    final rowsHtml = [
      for (final p in plans)
        '<tr><td>${p.months} ${esc(_t(p.months == 1 ? 'month' : 'months', l))}'
            '</td><td><b>${esc(formatSantim(p.amountSantim))}</b> '
            '${esc(_t('birr', l))}</td></tr>',
    ].join();
    final body =
        '''
<div class="card"><h1>${esc(_t('payTitle', l))}</h1>
${error == null ? '' : '<div class="err" role="alert">${esc(error)}</div>'}
<p>${esc(_t('step1', l))}</p>
<p class="num">${esc(s.receiverNumber)}</p><p>${esc(s.receiverName)}</p>
<table>$rowsHtml</table>
<a class="btn" href="tel:*127%23">${esc(_t('openTelebirr', l))}</a>
<h2>${esc(_t('step2', l))}</h2>
<form method="post" action="/pay${l == 'am' ? '?lang=am' : ''}">
<textarea name="pasted" rows="5" maxlength="4000" required autocomplete="off"></textarea>
<button type="submit">${esc(_t('check', l))}</button></form>
<p class="mut">${esc(_t('weKeep', l))}</p></div>''';
    return sendHtml(
      req.response,
      status,
      page(lang: l, title: _t('payTitle', l), path: '/pay', body: body),
    );
  }

  Future<void> _payPost(HttpRequest req) async {
    final l = langOf(req);
    if (!_payLimit.allow(clientAddress(req, trustProxy: trustProxy))) {
      return _payForm(req, error: _t('tooMany', l), status: 429);
    }
    final form = await readForm(req, 16 * 1024);
    final r = await subs.submit(form['pasted'] ?? '');
    form.clear(); // the pasted SMS goes no further
    final token = r.claimToken;
    if (token != null) {
      return redirect(
        req.response,
        '/pay/s/$token${l == 'am' ? '?lang=am' : ''}',
      );
    }
    final (msg, code) = switch (r.error!) {
      SubmitError.noTxn => (_t('noTxn', l), 400),
      SubmitError.notOpen => (_t('notOpen', l), 503),
      SubmitError.alreadyUsed => (_t('alreadyUsed', l), 409),
      SubmitError.alreadySubmitted => (_t('alreadySubmitted', l), 409),
    };
    return _payForm(req, error: msg, status: code);
  }

  Future<void> _status(HttpRequest req, String token) async {
    final l = langOf(req);
    final v = RegExp(r'^[A-Za-z0-9_-]{20,100}$').hasMatch(token)
        ? await subs.byClaim(token)
        : null;
    String card(String inner) => '<div class="card">$inner</div>';
    final String body;
    if (v == null) {
      body = card('<h1>${esc(_t('badLink', l))}</h1>');
    } else {
      body = switch (v.status) {
        'verified' => card(
          '<h1 class="ok">${esc(_t('paid', l))}</h1>'
          '<p>${v.months} ${esc(_t(v.months == 1 ? 'month' : 'months', l))}'
          '${v.amountSantim == null ? '' : ' · ${esc(formatSantim(v.amountSantim!))} ${esc(_t('birr', l))}'}</p>'
          '<h2>${esc(_t('yourCode', l))}</h2>'
          '<p class="code" id="code">${esc(v.code)}</p>'
          '<p>${esc(_t(v.codeUsed ? 'codeUsed' : 'useCode', l))}</p>'
          '<p class="mut">${esc(_t('keepLink', l))}</p>',
        ),
        'waiting' => card(
          '<h1>${esc(_t('waiting', l))}</h1><p>${esc(_t('waitingText', l))}</p>'
          '<p class="mut">${esc(_t('keepLink', l))}</p>',
        ),
        'flagged' => card(
          '<h1>${esc(_t('flagged', l))}</h1><p>${esc(_t('flaggedText', l))}</p>'
          '<p class="mut">${esc(_t('keepLink', l))}</p>',
        ),
        _ => card(
          '<h1>${esc(_t('rejected', l))}</h1><p>${esc(v.reason)}</p>'
          '<p><a href="mailto:$contactEmail">$contactEmail</a></p>',
        ),
      };
    }
    return sendHtml(
      req.response,
      v == null ? 404 : 200,
      page(
        lang: l,
        title: _t('payTitle', l),
        path: '/pay/s/$token',
        body: body,
      ),
    );
  }

  // ---------- account deletion ----------

  Future<void> _deleteForm(
    HttpRequest req, {
    String? error,
    int status = 200,
    bool sent = false,
  }) {
    final l = langOf(req);
    final body = sent
        ? '<div class="card"><h1>${esc(_t('deleteTitle', l))}</h1>'
              '<p class="ok">${esc(_t('deleteSent', l))}</p></div>'
        : '''
<div class="card"><h1>${esc(_t('deleteTitle', l))}</h1>
${error == null ? '' : '<div class="err" role="alert">${esc(error)}</div>'}
<p>${esc(_t('deleteIntro', l))}</p><p>${esc(_t('deleteWhat', l))}</p>
<form method="post" action="/delete-account${l == 'am' ? '?lang=am' : ''}">
<p><label>${esc(_t('contact', l))}<br><input type="text" name="contact" maxlength="200" required autocomplete="tel"></label></p>
<p><label>${esc(_t('cafe', l))}<br><input type="text" name="cafe" maxlength="200"></label></p>
<p><label>${esc(_t('reason', l))}<br><textarea name="reason" rows="3" maxlength="500"></textarea></label></p>
<button type="submit">${esc(_t('send', l))}</button></form></div>''';
    return sendHtml(
      req.response,
      status,
      page(
        lang: l,
        title: _t('deleteTitle', l),
        path: '/delete-account',
        body: body,
      ),
    );
  }

  Future<void> _deletePost(HttpRequest req) async {
    final l = langOf(req);
    if (!_deleteLimit.allow(clientAddress(req, trustProxy: trustProxy))) {
      return _deleteForm(req, error: _t('tooMany', l), status: 429);
    }
    final f = await readForm(req, 8 * 1024);
    final contact = (f['contact'] ?? '').trim();
    if (contact.isEmpty || contact.length > 200) {
      return _deleteForm(req, error: _t('needContact', l), status: 400);
    }
    await subs.requestDeletion(
      contact: contact,
      cafe: f['cafe'],
      reason: f['reason'],
    );
    return _deleteForm(req, sent: true);
  }

  // ---------- privacy policy ----------

  Future<void> _privacy(HttpRequest req) {
    final l = langOf(req);
    final am = l == 'am'
        ? '<div class="card"><p>${esc(_t('amNote', l))}</p><p>ቡላ የካፌዎችን ትዕዛዝ፣ ክፍያና '
              'ሂሳብ ይመዘግባል። የደንበኞች መለያ አንጠይቅም። የክፍያ መልዕክቶች በካፌው ስልክ ላይ ብቻ '
              'ይነበባሉ፤ ሙሉ መልዕክት አይቀመጥም። መረጃ አንሸጥም። መለያዎን ለማሰረዝ '
              '<a href="/delete-account?lang=am">እዚህ</a> ይጠይቁ።</p></div>'
        : '';
    const en = '''
<div class="card"><h1>Privacy policy</h1>
<p class="mut">Bula, by Guangut Software. Last updated 21 December 2026.</p>
<h2>What Bula is</h2>
<p>Bula helps cafés and restaurants take orders, run the kitchen and record payments and expenses. The café's own phones keep the café's records and work without internet. When internet is available, a copy is sent to our server so the owner can see the café on the web.</p>
<h2>What we collect</h2>
<ul>
<li><b>Café staff:</b> name, role, the phone used, and a PIN check value kept only on the café's phone (never sent to our server).</li>
<li><b>Café owners and managers:</b> name, phone number or email, and a password stored only as a protected hash.</li>
<li><b>Café records:</b> menu, tables, orders, payments, tips and expenses, with the amounts, times and the staff member who entered them.</li>
<li><b>Guests:</b> no account is needed. An order may carry a note typed by the guest or the waiter.</li>
<li><b>Payment messages:</b> on the café's payment phone, Bula reads only the payment SMS from known providers, records the amount, time and reference, and never stores the full message. Other messages are ignored and never stored or sent.</li>
<li><b>Paying for Bula:</b> on our pay page we keep only the telebirr transaction number, the amount and the date; never your SMS, your name from the receipt or your balance.</li>
</ul>
<h2>Why</h2>
<p>To run the café's service, show the owner their café, check subscription payments, and keep the service safe. We do not sell data and do not use it for advertising.</p>
<h2>Where it is kept</h2>
<p>On the café's phones and on our server, run by Guangut Software in a data centre in the European Union. Connections to our server are encrypted.</p>
<h2>How long</h2>
<p>Sales, payment and expense records are kept for the period the law requires a business to keep its books. Working data such as logs is deleted after 90 days.</p>
<h2>Your choices</h2>
<p>You can ask us to see, correct or delete your data. To delete your account, use the <a href="/delete-account">account deletion page</a>. Uninstalling the app removes its data from that phone.</p>
<h2>Contact</h2>
<p>Guangut Software · <a href="mailto:guanguttechplus@gmail.com">guanguttechplus@gmail.com</a></p>
</div>''';
    return sendHtml(
      req.response,
      200,
      page(lang: l, title: _t('privacy', l), path: '/privacy', body: '$am$en'),
    );
  }
}
