/// The signed-in web pages' frame, shared by the café owner's dashboard
/// (`/owner`) and the operators' admin (`/admin`): a full-height blue
/// sidebar in Guangut colours (D-30) with groups and icons, a top bar with
/// the global search, the account menu (profile, password, appearance,
/// sign out), light / dark / system themes, and on phones a slide-out menu.
/// Plus tables that sort by any column and come in pages.
///
/// Everything works without JavaScript (D-36). `/assets/bula.js` (D-37)
/// only adds: Ctrl+K or / to search, show / hide password, a filter box
/// for the table on screen, and "are you sure?" before deleting.
library;

import 'dart:io';

import 'http_util.dart';

/// Page policy with Bula's own script (same site only, nothing inline).
const appCsp =
    "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; "
    "img-src 'self' data:; form-action 'self'; frame-ancestors 'none'; "
    "base-uri 'none'; connect-src 'none'";

const themeCookie = 'bula_theme';

/// `light`, `dark` or `system` (the device decides).
String themeOf(HttpRequest req) => switch (cookieValue(req, themeCookie)) {
  'light' => 'light',
  'dark' => 'dark',
  _ => 'system',
};

/// Saves the appearance choice in a cookie (a year; not a secret).
void setTheme(HttpRequest req, String? theme, {required bool secure}) {
  final t = switch (theme) {
    'light' || 'dark' => theme!,
    _ => 'system',
  };
  req.response.cookies.add(
    sessionCookie(
      themeCookie,
      t,
      secure: secure,
      path: '/',
      maxAge: const Duration(days: 365),
    ),
  );
}

Future<void> sendPage(HttpResponse res, int status, String html) async {
  res
    ..statusCode = status
    ..headers.contentType = ContentType.html
    ..headers.set('Content-Security-Policy', appCsp)
    ..write(html);
  await res.close();
}

// ---------- dates (Addis time) ----------

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

DateTime _addis(DateTime t) => t.toUtc().add(const Duration(hours: 3));

/// `21 Dec 2026`.
String fmtDate(DateTime t) {
  final a = _addis(t);
  return '${a.day} ${_months[a.month - 1]} ${a.year}';
}

/// `21 Dec 2026, 14:05`.
String fmtDateTime(DateTime t) {
  final a = _addis(t);
  return '${fmtDate(t)}, ${a.hour.toString().padLeft(2, '0')}:'
      '${a.minute.toString().padLeft(2, '0')}';
}

/// `14:05`.
String fmtTime(DateTime t) {
  final a = _addis(t);
  return '${a.hour.toString().padLeft(2, '0')}:'
      '${a.minute.toString().padLeft(2, '0')}';
}

// ---------- icons (24px line icons, inline SVG) ----------

const _iconPaths = <String, String>{
  'dashboard': 'M4 13h6V4H4zm0 7h6v-5H4zm10 0h6v-9h-6zm0-16v5h6V4z',
  'payments': 'M3 6h18v12H3zM3 10h18M7 15h3',
  'approvals': 'M9 12l2 2 4-4M12 3l7 3v6c0 4.5-3 8-7 9-4-1-7-4.5-7-9V6z',
  'staff': 'M16 11a4 4 0 1 0-8 0M4 20c.8-3.5 4-5 8-5s7.2 1.5 8 5M12 7a3 3 0 1 0 0-.01',
  'team': 'M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zm8 0a2.5 2.5 0 1 0 0-5M3 20c.6-3 3-4.5 6-4.5s5.4 1.5 6 4.5m2-4.5c2 .2 3.5 1.5 4 4',
  'menu': 'M4 5h16M4 12h16M4 19h10',
  'subscription': 'M4 7h16v12H4zM8 3v4m8-4v4M4 11h16',
  'codes': 'M15 7a4 4 0 1 1-3.9 5H8v3H5v-3H3v-3h8.1A4 4 0 0 1 15 7z',
  'settings': 'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zm7.4-3a7.4 7.4 0 0 0-.1-1.3l2-1.6-2-3.4-2.4 1a7 7 0 0 0-2.2-1.3L14.3 3h-4l-.4 2.4a7 7 0 0 0-2.2 1.3l-2.4-1-2 3.4 2 1.6a7.4 7.4 0 0 0 0 2.6l-2 1.6 2 3.4 2.4-1a7 7 0 0 0 2.2 1.3l.4 2.4h4l.4-2.4a7 7 0 0 0 2.2-1.3l2.4 1 2-3.4-2-1.6c.1-.4.1-.9.1-1.3z',
  'deletions': 'M4 7h16M10 11v6m4-6v6M6 7l1 13h10l1-13M9 7V4h6v3',
  'cafes': 'M4 10h13v5a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5zm13 1h1.5a2.5 2.5 0 0 1 0 5H17M8 3v3m4-3v3',
  'search': 'M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zm9 2-4.3-4.3',
  'user': 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zm-8 9c.8-4 4-6 8-6s7.2 2 8 6',
  'key': 'M15 7a4 4 0 1 1-3.9 5H8v3H5v-3H3v-3h8.1A4 4 0 0 1 15 7z',
  'theme': 'M12 3a9 9 0 1 0 9 9 7 7 0 0 1-9-9z',
  'logout': 'M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10',
  'burger': 'M4 6h16M4 12h16M4 18h16',
  'tables': 'M3 10h18M5 10v9m14-9v9M8 6h8l2 4H6z',
  'globe': 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM3 12h18M12 3c2.5 3 2.5 15 0 18M12 3c-2.5 3-2.5 15 0 18',
  'pay': 'M12 3v18M17 7H9.5a3 3 0 0 0 0 6h5a3 3 0 0 1 0 6H6',
};

String icon(String name, {int size = 20}) {
  final d = _iconPaths[name] ?? _iconPaths['dashboard']!;
  return '<svg class="ic" width="$size" height="$size" viewBox="0 0 24 24" '
      'aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.8" '
      'stroke-linecap="round" stroke-linejoin="round"><path d="$d"/></svg>';
}

// ---------- the frame ----------

class NavItem {
  const NavItem(this.key, this.href, this.label, this.icon);
  final String key;
  final String href;
  final String label;
  final String icon;
}

class NavGroup {
  const NavGroup(this.label, this.items);
  final String label;
  final List<NavItem> items;
}

/// Words of the frame itself (the caller translates them).
class FrameWords {
  const FrameWords({
    this.search = 'Search',
    this.searchHint = 'Search everything',
    this.profile = 'Profile',
    this.password = 'Change password',
    this.appearance = 'Appearance',
    this.light = 'Light',
    this.dark = 'Dark',
    this.system = 'System',
    this.signOut = 'Sign out',
    this.menu = 'Menu',
  });
  final String search;
  final String searchHint;
  final String profile;
  final String password;
  final String appearance;
  final String light;
  final String dark;
  final String system;
  final String signOut;
  final String menu;
}

const _css = '''
:root{--brand:#0B5FA5;--brand2:#1273BF;--brand-dk:#0A4F8F;--accent:#FFC20E;--accent-ink:#8A6100;
--bg:#F4F8FC;--card:#fff;--ink:#0E2238;--muted:#5A6B7D;--line:#DCE5EE;--tint:#E4EFFA;
--ok:#1E8E5A;--ok-bg:#E3F4EA;--warn-bg:#FFF6D6;--bad:#C0362F;--bad-bg:#FBE6E4;--input:#fff;--shadow:0 1px 2px rgba(14,34,56,.06)}
:root[data-theme=dark]{--bg:#0D1722;--card:#15212E;--ink:#E7EEF5;--muted:#9AABBB;--line:#26374A;--tint:#1B3047;
--ok-bg:#16352A;--warn-bg:#3A3015;--bad-bg:#3D1F1E;--input:#0F1B27;--accent-ink:#FFD45C;--shadow:none}
@media (prefers-color-scheme:dark){:root[data-theme=system]{--bg:#0D1722;--card:#15212E;--ink:#E7EEF5;--muted:#9AABBB;--line:#26374A;--tint:#1B3047;
--ok-bg:#16352A;--warn-bg:#3A3015;--bad-bg:#3D1F1E;--input:#0F1B27;--accent-ink:#FFD45C;--shadow:none}}
*{box-sizing:border-box}html,body{margin:0}
body{font:15px/1.5 system-ui,"Segoe UI",Roboto,"Noto Sans Ethiopic",Nyala,sans-serif;color:var(--ink);background:var(--bg)}
a{color:var(--brand2)}:root[data-theme=dark] main a:not(.btn){color:#7FB8EA}
@media (prefers-color-scheme:dark){:root[data-theme=system] main a:not(.btn){color:#7FB8EA}}
.ic{flex:none;vertical-align:middle}
#nav-toggle{position:absolute;opacity:0;pointer-events:none}
.side{position:fixed;inset:0 auto 0 0;width:256px;display:flex;flex-direction:column;
background:linear-gradient(180deg,var(--brand-dk),var(--brand) 55%,var(--brand2));color:#fff;z-index:30}
.side .brand{display:flex;align-items:center;gap:10px;padding:16px 18px;font:700 19px system-ui,sans-serif;color:#fff;text-decoration:none}
.side .brand i{display:grid;place-items:center;width:34px;height:34px;border-radius:10px;background:var(--accent);color:#0E2238;font-style:normal}
.side .brand small{display:block;font:500 12px system-ui,sans-serif;opacity:.8}
.side nav{flex:1;overflow-y:auto;overscroll-behavior:contain;padding:4px 10px 12px;scrollbar-width:thin;scrollbar-color:rgba(255,255,255,.3) transparent}
.side h6{margin:14px 10px 4px;font:600 11px system-ui,sans-serif;letter-spacing:.08em;text-transform:uppercase;opacity:.65}
.side nav a{display:flex;align-items:center;gap:11px;padding:8px 10px;border-radius:9px;color:#fff;text-decoration:none;opacity:.88}
.side nav a:hover{background:rgba(255,255,255,.1);opacity:1}
.side nav a.on{background:rgba(255,255,255,.16);opacity:1;font-weight:600;box-shadow:inset 3px 0 0 var(--accent)}
.side nav a.on .ic{color:var(--accent)}
.side .me{border-top:1px solid rgba(255,255,255,.18);padding:10px}
.side details summary{list-style:none;display:flex;align-items:center;gap:10px;padding:8px;border-radius:9px;cursor:pointer}
.side details summary::-webkit-details-marker{display:none}
.side details summary:hover{background:rgba(255,255,255,.1)}
.av{display:grid;place-items:center;width:34px;height:34px;border-radius:50%;background:var(--accent);color:#0E2238;font-weight:700;flex:none}
.side .who{min-width:0}.side .who b,.side .who span{display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.side .who span{font-size:12px;opacity:.75}
.side .pop{margin:6px 0 0;padding:6px;border-radius:10px;background:rgba(0,0,0,.18)}
.side .pop a,.side .pop button{display:flex;width:100%;align-items:center;gap:10px;padding:7px 8px;border:0;border-radius:8px;background:none;color:#fff;font:inherit;text-align:left;cursor:pointer;text-decoration:none}
.side .pop a:hover,.side .pop button:hover{background:rgba(255,255,255,.12)}
.side .pop form{margin:0}
.themes{display:flex;gap:4px;padding:4px 8px 6px}
.themes button{flex:1;justify-content:center;padding:4px!important;font-size:12px;border:1px solid rgba(255,255,255,.3)!important}
.themes button.on{background:rgba(255,255,255,.22)!important}
.wrap{margin-left:256px;min-height:100vh;display:flex;flex-direction:column}
.top{position:sticky;top:0;z-index:20;display:flex;align-items:center;gap:12px;padding:10px 24px;background:var(--card);border-bottom:1px solid var(--line)}
.top h1{margin:0;font:600 18px system-ui,sans-serif;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.top .sp{flex:1}
.burger{display:none;cursor:pointer;padding:6px;border-radius:8px}
.search{display:flex;align-items:center;gap:8px;width:min(420px,46vw);padding:6px 10px;border:1px solid var(--line);border-radius:10px;background:var(--input);color:var(--muted)}
.search input{flex:1;min-width:0;border:0;outline:0;background:none;color:var(--ink);font:inherit}
.search kbd{font:12px ui-monospace,Consolas,monospace;border:1px solid var(--line);border-radius:5px;padding:0 5px;color:var(--muted)}
main{padding:22px 24px 40px;width:100%;max-width:1240px}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:18px;margin:0 0 16px;box-shadow:var(--shadow)}
.card h2,.card h3{margin:0 0 12px;font-size:16px}
.kpis{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:14px;margin:0 0 16px}
.kpi{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:14px 16px;box-shadow:var(--shadow)}
.kpi b{display:block;font-size:22px;margin-top:2px}.kpi span{color:var(--muted);font-size:13px}
.kpi.warn{border-color:#F2B705;background:var(--warn-bg)}
.grid2{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:16px}
.tablebar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:0 0 10px}
.tablebar .sp{flex:1}
.tw{overflow-x:auto}
table{border-collapse:collapse;width:100%}
th,td{padding:9px 10px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}
th{font-size:12px;font-weight:600;color:var(--muted);text-transform:uppercase;letter-spacing:.03em;white-space:nowrap}
th a{color:inherit;text-decoration:none}th a:hover{color:var(--ink)}
th a .arr{opacity:.35}th a.on .arr{opacity:1;color:var(--brand2)}
tbody tr:hover{background:var(--tint)}
td.n,th.n{text-align:right;white-space:nowrap}
.pager{display:flex;gap:6px;align-items:center;justify-content:space-between;flex-wrap:wrap;margin-top:12px;color:var(--muted);font-size:13px}
.pager nav{display:flex;gap:4px}
.pager a,.pager span.cur{min-width:32px;padding:4px 9px;border:1px solid var(--line);border-radius:8px;text-align:center;text-decoration:none;color:var(--ink)}
.pager span.cur{background:var(--brand);border-color:var(--brand);color:#fff}
.pager .dis{opacity:.4;pointer-events:none}
.bar{height:8px;background:var(--tint);border-radius:4px}.bar i{display:block;height:8px;background:var(--brand2);border-radius:4px}
input,select,textarea{font:inherit;padding:8px 10px;border:1px solid var(--line);border-radius:9px;background:var(--input);color:var(--ink)}
input:focus,select:focus,textarea:focus{outline:2px solid var(--brand2);outline-offset:-1px}
label{display:block;margin:10px 0 4px;font-weight:600;font-size:14px}
.btn,button{display:inline-flex;align-items:center;gap:6px;font:600 14px system-ui,sans-serif;border:0;border-radius:9px;padding:8px 14px;background:var(--accent);color:#0E2238;cursor:pointer;text-decoration:none}
.btn.plain,button.plain{background:var(--tint);color:var(--ink)}
.btn.blue,button.blue{background:var(--brand);color:#fff}
.btn.danger,button.danger{background:var(--bad-bg);color:var(--bad)}
button:disabled{opacity:.5;cursor:default}
form.inline{display:inline-flex;gap:6px;align-items:center;flex-wrap:wrap;margin:0}
.formgrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:0 16px}
.msg{border-radius:10px;padding:10px 12px;margin:0 0 14px;border:1px solid}
.msg.ok{background:var(--ok-bg);border-color:#A8D9BB}.msg.err{background:var(--bad-bg);border-color:#F3B5B5;color:var(--bad)}
.msg.warn{background:var(--warn-bg);border-color:#F2D27A}
.secret{font:700 20px ui-monospace,Consolas,monospace;letter-spacing:.04em}
.mut{color:var(--muted);font-size:13px}.void{color:var(--bad);text-decoration:line-through}
.tag{display:inline-block;border-radius:20px;padding:1px 9px;font-size:12px;font-weight:600;background:var(--tint)}
.tag.ok,.tag.approved,.tag.verified,.tag.active,.tag.done{background:var(--ok-bg);color:var(--ok)}
.tag.pending,.tag.waiting,.tag.new,.tag.flagged{background:var(--warn-bg);color:var(--accent-ink)}
.tag.rejected,.tag.off,.tag.cancelled,.tag.voided{background:var(--bad-bg);color:var(--bad)}
.daybar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:0 0 14px}
.pw{display:flex;gap:6px}.pw input{flex:1}
.pw button{display:none}.js .pw button{display:inline-flex}
.empty{padding:26px;text-align:center;color:var(--muted)}
.hits h3{display:flex;align-items:center;gap:8px}
.hits ul{list-style:none;margin:0;padding:0}.hits li{padding:8px 4px;border-bottom:1px solid var(--line)}
.hits li:last-child{border:0}.hits mark{background:var(--warn-bg);color:inherit;border-radius:3px}
.rowmenu summary{list-style:none;padding:5px 12px;font-size:13px}.rowmenu summary::-webkit-details-marker{display:none}
.rowmenu summary::after{content:" ▾"}
.rowmenu .menu{display:flex;flex-direction:column;gap:6px;margin-top:6px;padding:8px;border:1px solid var(--line);border-radius:10px;background:var(--bg);min-width:170px}
.rowmenu .menu button{width:100%;justify-content:flex-start}
.rowmenu .menu form.inline{display:flex;flex-direction:column;align-items:stretch;gap:4px}
td.nw{white-space:nowrap}
.roles{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}
.scrim{display:none}
@media (max-width:900px){
 .side{transform:translateX(-100%);transition:transform .2s;box-shadow:0 0 40px rgba(0,0,0,.3)}
 #nav-toggle:checked~.side{transform:none}
 #nav-toggle:checked~.scrim{display:block;position:fixed;inset:0;background:rgba(0,0,0,.35);z-index:25}
 .wrap{margin-left:0}.burger{display:inline-flex}
 .top{padding:8px 12px;flex-wrap:wrap;row-gap:8px}.top h1{flex:1;font-size:17px}.top .sp{display:none}
 .search{order:3;width:100%;flex:none}.search kbd{display:none}
 main{padding:14px 12px 30px}
}
.login{min-height:100vh;display:grid;place-items:center;padding:20px;background:linear-gradient(160deg,var(--brand-dk),var(--brand) 60%,var(--brand2))}
.login .card{width:min(400px,100%);padding:26px}
.login .brand{display:flex;align-items:center;gap:10px;margin:0 0 16px;font:700 20px system-ui,sans-serif}
.login .brand i{display:grid;place-items:center;width:38px;height:38px;border-radius:11px;background:var(--accent);color:#0E2238;font-style:normal}
.login input{width:100%}.login button[type=submit]{width:100%;justify-content:center;margin-top:16px;padding:10px}
''';

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  final s = parts.take(2).map((p) => p.isEmpty ? '' : p[0]).join();
  return s.isEmpty ? '?' : s.toUpperCase();
}

/// A whole signed-in page.
String frame({
  required String lang,
  required String theme,
  required String title,
  required String area,
  required String areaName,
  required List<NavGroup> nav,
  required String active,
  required String body,
  required String userName,
  required String userRole,
  required String csrf,
  required String searchAction,
  String searchQuery = '',
  FrameWords words = const FrameWords(),
  String langSwitch = '',
  String here = '',
}) {
  final side = StringBuffer()
    ..write(
      '<a class="brand" href="$area"><i>B</i><span>Bula'
      '<small>${esc(areaName)}</small></span></a><nav aria-label="Main">',
    );
  for (final g in nav) {
    if (g.items.isEmpty) continue;
    if (g.label.isNotEmpty) side.write('<h6>${esc(g.label)}</h6>');
    for (final i in g.items) {
      side.write(
        '<a href="${esc(i.href)}"${i.key == active ? ' class="on" aria-current="page"' : ''}>'
        '${icon(i.icon)}<span>${esc(i.label)}</span></a>',
      );
    }
  }
  side.write('</nav>');
  String themeButton(String value, String label) =>
      '<button name="theme" value="$value"${theme == value ? ' class="on"' : ''}>'
      '${esc(label)}</button>';
  side.write(
    '<div class="me"><details><summary><span class="av">${esc(_initials(userName))}</span>'
    '<span class="who"><b>${esc(userName)}</b><span>${esc(userRole)}</span></span></summary>'
    '<div class="pop">'
    '<a href="$area/account">${icon('user', size: 18)}${esc(words.profile)}</a>'
    '<a href="$area/account#password">${icon('key', size: 18)}${esc(words.password)}</a>'
    '<form method="post" action="$area/theme"><input type="hidden" name="csrf" value="$csrf">'
    '<input type="hidden" name="back" value="${esc(here.isEmpty ? area : here)}">'
    '<div class="mut" style="padding:6px 8px 0;color:#fff;opacity:.75">${icon('theme', size: 16)} ${esc(words.appearance)}</div>'
    '<div class="themes">${themeButton('light', words.light)}${themeButton('dark', words.dark)}'
    '${themeButton('system', words.system)}</div></form>'
    '$langSwitch'
    '<form method="post" action="$area/logout"><input type="hidden" name="csrf" value="$csrf">'
    '<button>${icon('logout', size: 18)}${esc(words.signOut)}</button></form>'
    '</div></details></div>',
  );
  return '<!DOCTYPE html><html lang="$lang" data-theme="$theme"><head>'
      '<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
      '<meta name="robots" content="noindex"><meta name="color-scheme" content="light dark">'
      '<title>${esc(title)} · Bula</title><style>$_css</style>'
      '<script src="/assets/bula.js" defer></script></head><body>'
      '<input type="checkbox" id="nav-toggle" aria-hidden="true" tabindex="-1">'
      '<aside class="side">$side</aside><label class="scrim" for="nav-toggle"></label>'
      '<div class="wrap"><header class="top">'
      '<label class="burger" for="nav-toggle" title="${esc(words.menu)}">${icon('burger')}</label>'
      '<h1>${esc(title)}</h1><span class="sp"></span>'
      '<form class="search" role="search" method="get" action="$searchAction">'
      '${icon('search', size: 18)}<input type="search" name="q" value="${esc(searchQuery)}" '
      'placeholder="${esc(words.searchHint)}" aria-label="${esc(words.search)}" '
      'autocomplete="off" data-hotkey="search"><kbd>Ctrl K</kbd>'
      '${lang == 'am' ? '<input type="hidden" name="lang" value="am">' : ''}</form>'
      '</header><main>$body</main></div></body></html>';
}

/// The sign-in page (no sidebar).
String loginPage({
  required String lang,
  required String theme,
  required String title,
  required String subtitle,
  required String action,
  required String loginLabel,
  required String passwordLabel,
  required String button,
  String? error,
  String login = '',
  String extra = '',
}) =>
    '<!DOCTYPE html><html lang="$lang" data-theme="$theme"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width, initial-scale=1">'
    '<meta name="robots" content="noindex"><meta name="color-scheme" content="light dark">'
    '<title>${esc(title)} · Bula</title><style>$_css</style>'
    '<script src="/assets/bula.js" defer></script></head><body>'
    '<div class="login"><div class="card">'
    '<div class="brand"><i>B</i><span>Bula</span></div>'
    '<h2 style="margin:0 0 4px">${esc(title)}</h2><p class="mut" style="margin:0 0 10px">${esc(subtitle)}</p>'
    '${error == null ? '' : '<div class="msg err" role="alert">${esc(error)}</div>'}'
    '<form method="post" action="${esc(action)}">'
    '<label for="login">${esc(loginLabel)}</label>'
    '<input id="login" name="login" value="${esc(login)}" autocomplete="username" required maxlength="200" autofocus>'
    '<label for="password">${esc(passwordLabel)}</label>'
    '${passwordInput('password', 'current-password')}'
    '<button type="submit" class="blue">${esc(button)}</button></form>$extra</div></div></body></html>';

/// A password field with a show / hide button (the button needs the script).
String passwordInput(String name, String autocomplete, {String? id}) =>
    '<div class="pw"><input id="${id ?? name}" name="$name" type="password" '
    'autocomplete="$autocomplete" required maxlength="200">'
    '<button type="button" class="plain" data-toggle-password="${id ?? name}" '
    'aria-label="Show password">Show</button></div>';

String msg(String kind, String text) =>
    '<div class="msg $kind" role="${kind == 'err' ? 'alert' : 'status'}">${esc(text)}</div>';

// ---------- tables: sort and pages ----------

class Col {
  const Col(this.key, this.label, {this.numeric = false, this.sortable = true});
  final String key;
  final String label;
  final bool numeric;
  final bool sortable;
}

class Row {
  Row(this.cells, this.sortValues, {this.cls = ''});

  /// HTML of each cell, in column order.
  final List<String> cells;

  /// What each column sorts by (num, String, DateTime or null).
  final Map<String, Object?> sortValues;
  final String cls;
}

int _cmp(Object? a, Object? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  if (a is num && b is num) return a.compareTo(b);
  if (a is DateTime && b is DateTime) return a.compareTo(b);
  if (a is bool && b is bool) return a == b ? 0 : (a ? -1 : 1);
  return '$a'.toLowerCase().compareTo('$b'.toLowerCase());
}

/// A table that sorts by any sortable column (`?sort=<key>&dir=asc|desc`)
/// and shows [pageSize] rows per page (`?page=n`), keeping the page's other
/// query parameters. [prefix] tells two tables on one page apart.
String dataTable({
  required Uri uri,
  required List<Col> cols,
  required List<Row> rows,
  String defaultSort = '',
  bool defaultDesc = false,
  int pageSize = 25,
  String prefix = '',
  String empty = 'Nothing yet.',
  String footer = '',
  String id = 'tbl',
  bool filter = true,
}) {
  final q = uri.queryParameters;
  final sortKey = q['${prefix}sort'];
  final col = cols.where((c) => c.sortable && c.key == sortKey).firstOrNull;
  final key = col?.key ?? defaultSort;
  final desc = col == null ? defaultDesc : q['${prefix}dir'] == 'desc';
  final sorted = [...rows];
  if (key.isNotEmpty) {
    sorted.sort((a, b) {
      final c = _cmp(a.sortValues[key], b.sortValues[key]);
      return desc ? -c : c;
    });
  }
  final pages = sorted.isEmpty ? 1 : (sorted.length + pageSize - 1) ~/ pageSize;
  final page = (int.tryParse(q['${prefix}page'] ?? '') ?? 1).clamp(1, pages);
  final shown = sorted.skip((page - 1) * pageSize).take(pageSize).toList();

  String link(Map<String, String> change) {
    final p = {...q, ...change};
    p.removeWhere((k, v) => v.isEmpty);
    return Uri(
      path: uri.path,
      queryParameters: p.isEmpty ? null : p,
    ).toString();
  }

  final b = StringBuffer();
  if (filter && rows.length > 8) {
    b.write(
      '<div class="tablebar"><input type="search" placeholder="Filter this page" '
      'aria-label="Filter the rows on this page" data-filter="$id" hidden>'
      '<span class="sp"></span><span class="mut">${rows.length} rows</span></div>',
    );
  }
  b.write('<div class="tw"><table id="$id"><thead><tr>');
  for (final c in cols) {
    final cls = c.numeric ? ' class="n"' : '';
    if (!c.sortable) {
      b.write('<th$cls>${esc(c.label)}</th>');
      continue;
    }
    final on = c.key == key;
    final nextDesc = on ? !desc : c.numeric;
    final arrow = on ? (desc ? '↓' : '↑') : '↕';
    b.write(
      '<th$cls${on ? ' aria-sort="${desc ? 'descending' : 'ascending'}"' : ''}>'
      '<a${on ? ' class="on"' : ''} href="${esc(link({'${prefix}sort': c.key, '${prefix}dir': nextDesc ? 'desc' : 'asc', '${prefix}page': ''}))}">'
      '${esc(c.label)} <span class="arr">$arrow</span></a></th>',
    );
  }
  b.write('</tr></thead><tbody>');
  if (shown.isEmpty) {
    b.write(
      '<tr><td colspan="${cols.length}" class="empty">${esc(empty)}</td></tr>',
    );
  }
  for (final r in shown) {
    b.write('<tr${r.cls.isEmpty ? '' : ' class="${r.cls}"'}>');
    for (var i = 0; i < cols.length; i++) {
      b.write('<td${cols[i].numeric ? ' class="n"' : ''}>${r.cells[i]}</td>');
    }
    b.write('</tr>');
  }
  b.write('</tbody>$footer</table></div>');
  if (pages > 1) {
    final from = (page - 1) * pageSize + 1;
    final to = from + shown.length - 1;
    b.write(
      '<div class="pager"><span>Showing $from–$to of ${sorted.length}</span><nav aria-label="Pages">',
    );
    String pageLink(int p, String label, {bool disabled = false}) => disabled
        ? '<span class="dis">$label</span>'
        : '<a href="${esc(link({'${prefix}page': p == 1 ? '' : '$p'}))}">$label</a>';
    b.write(pageLink(page - 1, '‹ Prev', disabled: page == 1));
    final show = <int>{1, pages, page - 1, page, page + 1}
      ..removeWhere((p) => p < 1 || p > pages);
    final list = show.toList()..sort();
    var last = 0;
    for (final p in list) {
      if (p - last > 1) b.write('<span class="dis">…</span>');
      b.write(
        p == page
            ? '<span class="cur" aria-current="page">$p</span>'
            : pageLink(p, '$p'),
      );
      last = p;
    }
    b.write(pageLink(page + 1, 'Next ›', disabled: page == pages));
    b.write('</nav></div>');
  }
  return '$b';
}

/// A `LIKE` / `ILIKE` pattern that finds [q] anywhere, with `%`, `_` and
/// `\\` in [q] taken literally.
String likeAnywhere(String q) =>
    '%${q.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%';

/// Where to go back to after a form: [back] when it is a page of [area]
/// on this site, else [area].
String safeBack(String? back, String area) {
  if (back == null || back.length > 500) return area;
  final u = Uri.tryParse(back);
  if (u == null || u.hasScheme || u.hasAuthority) return area;
  if (u.path != area && !u.path.startsWith('$area/')) return area;
  if (back.startsWith('//') || back.contains('\\')) return area;
  return back;
}

/// [text] with each place [q] occurs marked (case ignored), escaped.
String highlight(String text, String q) {
  if (q.isEmpty) return esc(text);
  final lower = text.toLowerCase();
  final needle = q.toLowerCase();
  final b = StringBuffer();
  var i = 0;
  while (true) {
    final j = lower.indexOf(needle, i);
    if (j < 0) break;
    b
      ..write(esc(text.substring(i, j)))
      ..write('<mark>${esc(text.substring(j, j + needle.length))}</mark>');
    i = j + needle.length;
  }
  b.write(esc(text.substring(i)));
  return '$b';
}

// ---------- the script (D-37) ----------

/// `/assets/bula.js`. Optional: every page works without it.
const bulaJs = r'''
(function () {
  'use strict';
  document.documentElement.classList.add('js');
  document.addEventListener('keydown', function (e) {
    var s = document.querySelector('[data-hotkey=search]');
    if (!s) return;
    var typing = /INPUT|TEXTAREA|SELECT/.test((e.target || {}).tagName || '');
    if ((e.key === 'k' || e.key === 'K') && (e.ctrlKey || e.metaKey)) {
      e.preventDefault(); s.focus(); s.select();
    } else if (e.key === '/' && !typing) {
      e.preventDefault(); s.focus();
    } else if (e.key === 'Escape' && e.target === s) {
      s.blur();
    }
  });
  document.addEventListener('click', function (e) {
    var b = e.target.closest && e.target.closest('[data-toggle-password]');
    if (b) {
      var i = document.getElementById(b.getAttribute('data-toggle-password'));
      if (!i) return;
      var show = i.type === 'password';
      i.type = show ? 'text' : 'password';
      b.textContent = show ? 'Hide' : 'Show';
      b.setAttribute('aria-label', show ? 'Hide password' : 'Show password');
    }
  });
  document.addEventListener('submit', function (e) {
    var f = e.target;
    var q = f.getAttribute && f.getAttribute('data-confirm');
    if (q && !window.confirm(q)) e.preventDefault();
  }, true);
  document.querySelectorAll('[data-filter]').forEach(function (inp) {
    var t = document.getElementById(inp.getAttribute('data-filter'));
    if (!t) return;
    inp.hidden = false;
    inp.addEventListener('input', function () {
      var v = inp.value.trim().toLowerCase();
      t.querySelectorAll('tbody tr').forEach(function (r) {
        r.style.display = !v || r.textContent.toLowerCase().indexOf(v) >= 0 ? '' : 'none';
      });
    });
  });
  document.querySelectorAll('[data-copy]').forEach(function (b) {
    b.hidden = false;
    b.addEventListener('click', function () {
      var el = document.getElementById(b.getAttribute('data-copy'));
      if (el && navigator.clipboard) {
        navigator.clipboard.writeText(el.textContent.trim());
        b.textContent = 'Copied';
      }
    });
  });
})();
''';
