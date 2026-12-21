/// The team and account pages, shared by the café owner's dashboard
/// (`/owner/team`, `/owner/account`) and the operators' admin
/// (`/admin/team`, `/admin/account`).
///
/// Team: who can sign in, their role, when they last signed in; add a
/// person with a temporary password (shown once), change a role, reset a
/// password, turn an account off or on, delete it. Nobody changes or
/// deletes their own account here, so the café (or Bula) always keeps the
/// person who is managing it.
///
/// Account: change your own name and password. A new or reset account is
/// sent here first and cannot use anything else until it chooses its own
/// password.
library;

import 'accounts.dart';
import 'http_util.dart';
import 'passwords.dart';
import 'web_ui.dart';

const _words = <String, (String, String)>{
  'team': ('Team', 'ቡድን'),
  'account': ('My account', 'የእኔ መለያ'),
  'addPerson': ('Add a person', 'ሰው ጨምር'),
  'addHelp': (
    'They get a temporary password and choose their own at the first sign-in.',
    'ጊዜያዊ የይለፍ ቃል ያገኛሉ፤ በመጀመሪያው መግቢያ የራሳቸውን ይመርጣሉ።',
  ),
  'name': ('Name', 'ስም'),
  'login': ('Email or phone', 'ኢሜይል ወይም ስልክ'),
  'role': ('Role', 'ሚና'),
  'status': ('Status', 'ሁኔታ'),
  'lastLogin': ('Last sign-in', 'የመጨረሻ መግቢያ'),
  'added': ('Added', 'የተጨመረው'),
  'never': ('Never', 'በጭራሽ'),
  'active': ('Active', 'ንቁ'),
  'off': ('Turned off', 'ጠፍቷል'),
  'mustChange': ('Must set password', 'የይለፍ ቃል መቀየር አለበት'),
  'you': ('you', 'እርስዎ'),
  'add': ('Add', 'ጨምር'),
  'save': ('Save', 'አስቀምጥ'),
  'change': ('Change', 'ቀይር'),
  'manage': ('Manage', 'አስተዳድር'),
  'reset': ('Reset password', 'የይለፍ ቃል ዳግም አስጀምር'),
  'turnOff': ('Turn off', 'አጥፋ'),
  'turnOn': ('Turn on', 'አብራ'),
  'delete': ('Delete', 'ሰርዝ'),
  'resetAsk': (
    'Give this person a new temporary password? They are signed out now.',
    'ለዚህ ሰው አዲስ ጊዜያዊ የይለፍ ቃል ይሰጥ? አሁን ይወጣሉ።',
  ),
  'offAsk': (
    'Turn this account off? The person is signed out and cannot sign in.',
    'ይህ መለያ ይጥፋ? ሰውየው ይወጣል፣ መግባትም አይችልም።',
  ),
  'deleteAsk': (
    'Delete this account for good? This cannot be undone.',
    'ይህ መለያ ለዘለቄታው ይሰረዝ? መመለስ አይቻልም።',
  ),
  'made': (
    'Account ready. Give this temporary password to the person now; it is '
        'shown only once:',
    'መለያው ዝግጁ ነው። ይህን ጊዜያዊ የይለፍ ቃል አሁን ለሰውየው ይስጡ፤ አንድ ጊዜ ብቻ ይታያል፦',
  ),
  'newPassword': (
    'New temporary password. Give it to the person now; it is shown only '
        'once:',
    'አዲስ ጊዜያዊ የይለፍ ቃል። አሁን ለሰውየው ይስጡ፤ አንድ ጊዜ ብቻ ይታያል፦',
  ),
  'for': ('for', 'ለ'),
  'copy': ('Copy', 'ቅዳ'),
  'saved': ('Saved.', 'ተቀምጧል።'),
  'turnedOff': ('Account turned off.', 'መለያው ጠፍቷል።'),
  'turnedOn': ('Account turned on.', 'መለያው በርቷል።'),
  'deleted': ('Account deleted.', 'መለያው ተሰርዟል።'),
  'notSelf': (
    'You cannot change or delete your own account here. Ask another person '
        'with the same role.',
    'የራስዎን መለያ እዚህ መቀየር ወይም መሰረዝ አይችሉም። ተመሳሳይ ሚና ያለውን ሌላ ሰው ይጠይቁ።',
  ),
  'roles': ('What each role can do', 'እያንዳንዱ ሚና ምን ማድረግ ይችላል'),
  'linkedStaff': ('Staff member (optional)', 'ሠራተኛ (አማራጭ)'),
  'noStaff': ('Not linked', 'አልተያያዘም'),
  'profile': ('Profile', 'መገለጫ'),
  'password': ('Password', 'የይለፍ ቃል'),
  'current': ('Current password', 'የአሁኑ የይለፍ ቃል'),
  'next': ('New password', 'አዲስ የይለፍ ቃል'),
  'repeat': ('New password again', 'አዲሱን የይለፍ ቃል እንደገና'),
  'pwHelp': (
    'At least $minPasswordLength characters. Other devices are signed out.',
    'ቢያንስ $minPasswordLength ፊደላት። ሌሎች መሣሪያዎች ይወጣሉ።',
  ),
  'pwChanged': ('Password changed.', 'የይለፍ ቃሉ ተቀይሯል።'),
  'noMatch': (
    'The two new passwords are not the same.',
    'ሁለቱ አዲስ የይለፍ ቃሎች አንድ አይደሉም።',
  ),
  'first': (
    'Welcome. Choose your own password before you continue.',
    'እንኳን ደህና መጡ። ከመቀጠልዎ በፊት የራስዎን የይለፍ ቃል ይምረጡ።',
  ),
  'changePw': ('Change password', 'የይለፍ ቃል ቀይር'),
  'since': ('Member since', 'አባል ከ'),
};

/// The word for [key] in [lang] (English when there is no Amharic yet).
String accountWord(String key, String lang) {
  final v = _words[key];
  if (v == null) return key;
  return lang == 'am' && v.$2.isNotEmpty ? v.$2 : v.$1;
}

/// A role the team page offers, with what it may do.
class RoleInfo {
  const RoleInfo(this.key, this.label, this.what);
  final String key;
  final String label;
  final String what;
}

/// What a team form asked for, and what to show after it.
class TeamResult {
  const TeamResult({this.ok, this.err, this.status = 200, this.secret});
  final String? ok;
  final String? err;
  final int status;

  /// A temporary password to show once: (whose login, the password).
  final (String, String)? secret;
}

/// Carries out a team form (`do` = add, role, reset, off, on, delete).
/// Refusals come back as [TeamResult.err], never as a thrown error, so the
/// page shows them in place.
Future<TeamResult> teamAction(
  Accounts accounts,
  Map<String, String> form, {
  required String lang,
  required String meId,
  required String by,
  String? tenantId,
}) async {
  String w(String k) => accountWord(k, lang);
  final action = form['do'] ?? '';
  final id = form['id'] ?? '';
  try {
    if (action == 'add') {
      final r = await accounts.add(
        tenantId: tenantId,
        login: form['login'] ?? '',
        name: form['name'] ?? '',
        role: form['role'] ?? '',
        by: by,
        staffId: form['staff_id'],
      );
      return TeamResult(
        status: 201,
        secret: (normalizeLogin(form['login'] ?? ''), r.password),
      );
    }
    if (id == meId) return TeamResult(err: w('notSelf'), status: 400);
    final target = await accounts.get(id, tenantId: tenantId);
    if (target == null) throw const HttpError(404, 'No such account.');
    switch (action) {
      case 'role':
        await accounts.setRole(id, form['role'] ?? '', tenantId: tenantId);
        return TeamResult(ok: w('saved'));
      case 'reset':
        final pw = await accounts.resetPassword(id, tenantId: tenantId);
        return TeamResult(secret: (target.login, pw));
      case 'off' || 'on':
        await accounts.setDisabled(id, action == 'off', tenantId: tenantId);
        return TeamResult(ok: w(action == 'off' ? 'turnedOff' : 'turnedOn'));
      case 'delete':
        await accounts.remove(id, tenantId: tenantId);
        return TeamResult(ok: w('deleted'));
    }
    throw const HttpError(400, 'Unknown action.');
  } on HttpError catch (e) {
    return TeamResult(err: e.message, status: e.status);
  }
}

/// The team page's body.
String teamBody({
  required Uri uri,
  required String lang,
  required String action,
  required String csrf,
  required List<Account> list,
  required String meId,
  required List<RoleInfo> roles,
  required bool canManage,
  List<(String, String)> staff = const [],
  TeamResult? result,
}) {
  String w(String k) => accountWord(k, lang);
  final h = '<input type="hidden" name="csrf" value="$csrf">';
  final roleName = {for (final r in roles) r.key: r.label};
  final b = StringBuffer();
  if (result?.ok != null) b.write(msg('ok', result!.ok!));
  if (result?.err != null) b.write(msg('err', result!.err!));
  final secret = result?.secret;
  if (secret != null) {
    b.write(
      '<div class="msg ok" role="status">'
      '${esc(result!.status == 201 ? w('made') : w('newPassword'))} '
      '<span class="mut">${esc(w('for'))} ${esc(secret.$1)}</span>'
      '<div style="display:flex;gap:10px;align-items:center;margin-top:6px">'
      '<span class="secret" id="newpw">${esc(secret.$2)}</span>'
      '<button type="button" class="plain" data-copy="newpw" hidden>'
      '${esc(w('copy'))}</button></div></div>',
    );
  }
  if (canManage) {
    final roleOptions = [
      for (final r in roles)
        '<option value="${r.key}"${r == roles.last ? ' selected' : ''}>'
            '${esc(r.label)}</option>',
    ].join();
    b.write(
      '<div class="card"><h2>${esc(w('addPerson'))}</h2>'
      '<form method="post" action="$action">$h<input type="hidden" name="do" value="add">'
      '<div class="formgrid">'
      '<div><label for="t-name">${esc(w('name'))}</label>'
      '<input id="t-name" name="name" required maxlength="80" style="width:100%"></div>'
      '<div><label for="t-login">${esc(w('login'))}</label>'
      '<input id="t-login" name="login" required maxlength="200" autocomplete="off" '
      'style="width:100%"></div>'
      '<div><label for="t-role">${esc(w('role'))}</label>'
      '<select id="t-role" name="role" style="width:100%">$roleOptions</select></div>',
    );
    if (staff.isNotEmpty) {
      b.write(
        '<div><label for="t-staff">${esc(w('linkedStaff'))}</label>'
        '<select id="t-staff" name="staff_id" style="width:100%">'
        '<option value="">${esc(w('noStaff'))}</option>'
        '${[for (final s in staff) '<option value="${esc(s.$1)}">${esc(s.$2)}</option>'].join()}'
        '</select></div>',
      );
    }
    b.write(
      '</div><p class="mut">${esc(w('addHelp'))}</p>'
      '<button class="blue">${icon('team', size: 18)}${esc(w('add'))}</button>'
      '</form></div>',
    );
  }

  String actions(Account a) {
    if (!canManage) return '';
    if (a.id == meId) return '<span class="mut">${esc(w('you'))}</span>';
    String form(String act, String inner, {String? ask}) =>
        '<form class="inline" method="post" action="$action"'
        '${ask == null ? '' : ' data-confirm="${esc(ask)}"'}>$h'
        '<input type="hidden" name="do" value="$act">'
        '<input type="hidden" name="id" value="${esc(a.id)}">$inner</form>';
    final roleSelect = [
      for (final r in roles)
        '<option value="${r.key}"${r.key == a.role ? ' selected' : ''}>'
            '${esc(r.label)}</option>',
    ].join();
    return '<details class="rowmenu"><summary class="btn plain">'
        '${esc(w('manage'))}</summary><div class="menu">'
        '${form('role', '<select name="role" aria-label="${esc(w('role'))}">$roleSelect</select>'
            '<button class="plain">${esc(w('change'))}</button>')}'
        '${form('reset', '<button class="plain">${icon('key', size: 16)}${esc(w('reset'))}</button>', ask: w('resetAsk'))}'
        '${a.disabled ? form('on', '<button class="plain">${esc(w('turnOn'))}</button>') : form('off', '<button class="plain">${esc(w('turnOff'))}</button>', ask: w('offAsk'))}'
        '${form('delete', '<button class="danger">${icon('deletions', size: 16)}${esc(w('delete'))}</button>', ask: w('deleteAsk'))}'
        '</div></details>';
  }

  final cols = [
    Col('name', w('name')),
    Col('role', w('role')),
    Col('status', w('status')),
    Col('last', w('lastLogin')),
    Col('added', w('added')),
    if (canManage) Col('act', '', sortable: false),
  ];
  final rows = [
    for (final a in list)
      Row(
        [
          '<b>${esc(a.name)}</b>${a.id == meId ? ' <span class="tag">${esc(w('you'))}</span>' : ''}'
              '<div class="mut">${esc(a.login)}</div>',
          '<span class="tag">${esc(roleName[a.role] ?? a.role)}</span>',
          a.disabled
              ? '<span class="tag off">${esc(w('off'))}</span>'
              : a.mustChange
              ? '<span class="tag pending">${esc(w('mustChange'))}</span>'
              : '<span class="tag active">${esc(w('active'))}</span>',
          a.lastLogin == null
              ? '<span class="mut">${esc(w('never'))}</span>'
              : fmtDateTime(a.lastLogin!),
          '${fmtDate(a.created)}'
              '${a.createdBy == null ? '' : '<div class="mut">${esc(a.createdBy)}</div>'}',
          if (canManage) actions(a),
        ],
        {
          'name': a.name,
          'role': roleName[a.role] ?? a.role,
          'status': a.disabled ? 2 : (a.mustChange ? 1 : 0),
          'last': a.lastLogin,
          'added': a.created,
        },
      ),
  ];
  b.write(
    '<div class="card"><h2>${esc(w('team'))} <span class="mut">(${list.length})</span></h2>'
    '${dataTable(uri: uri, cols: cols, rows: rows, defaultSort: 'name', id: 'team')}</div>',
  );
  b.write('<div class="card"><h2>${esc(w('roles'))}</h2><div class="roles">');
  for (final r in roles) {
    b.write(
      '<div><b>${esc(r.label)}</b><p class="mut" style="margin:4px 0 0">'
      '${esc(r.what)}</p></div>',
    );
  }
  b.write('</div></div>');
  return '$b';
}

/// Carries out an account form (`do` = profile or password).
Future<TeamResult> accountAction(
  Accounts accounts,
  Map<String, String> form, {
  required String lang,
  required String meId,
  required String session,
  String? tenantId,
}) async {
  String w(String k) => accountWord(k, lang);
  try {
    switch (form['do']) {
      case 'profile':
        await accounts.rename(meId, form['name'] ?? '', tenantId: tenantId);
        return TeamResult(ok: w('saved'));
      case 'password':
        final next = form['next'] ?? '';
        if (next != (form['repeat'] ?? '')) {
          return TeamResult(err: w('noMatch'), status: 400);
        }
        await accounts.changeOwnPassword(
          meId,
          tenantId: tenantId,
          current: form['current'] ?? '',
          next: next,
          session: session,
        );
        return TeamResult(ok: w('pwChanged'));
    }
    throw const HttpError(400, 'Unknown action.');
  } on HttpError catch (e) {
    return TeamResult(err: e.message, status: e.status);
  }
}

/// The account page's body.
String accountBody({
  required String lang,
  required String action,
  required String csrf,
  required Account me,
  required String roleLabel,
  TeamResult? result,
}) {
  String w(String k) => accountWord(k, lang);
  final h = '<input type="hidden" name="csrf" value="$csrf">';
  final b = StringBuffer();
  if (me.mustChange) b.write(msg('warn', w('first')));
  if (result?.ok != null) b.write(msg('ok', result!.ok!));
  if (result?.err != null) b.write(msg('err', result!.err!));
  b.write(
    '<div class="grid2">'
    '<div class="card"><h2>${esc(w('profile'))}</h2>'
    '<div style="display:flex;gap:14px;align-items:center;margin:0 0 6px">'
    '<span class="av" style="width:52px;height:52px;font-size:20px">'
    '${esc(me.name.trim().isEmpty ? '?' : me.name.trim()[0].toUpperCase())}</span>'
    '<div><b>${esc(me.name)}</b><div class="mut">${esc(me.login)} · ${esc(roleLabel)}</div>'
    '<div class="mut">${esc(w('since'))} ${fmtDate(me.created)}'
    '${me.lastLogin == null ? '' : ' · ${esc(w('lastLogin'))}: ${fmtDateTime(me.lastLogin!)}'}</div></div></div>'
    '<form method="post" action="$action">$h<input type="hidden" name="do" value="profile">'
    '<label for="a-name">${esc(w('name'))}</label>'
    '<input id="a-name" name="name" value="${esc(me.name)}" required maxlength="80" style="width:100%">'
    '<p><button class="blue">${esc(w('save'))}</button></p></form></div>'
    '<div class="card" id="password"><h2>${esc(w('changePw'))}</h2>'
    '<form method="post" action="$action">$h<input type="hidden" name="do" value="password">'
    '<input type="text" name="username" value="${esc(me.login)}" autocomplete="username" hidden>'
    '<label for="current">${esc(w('current'))}</label>${passwordInput('current', 'current-password')}'
    '<label for="next">${esc(w('next'))}</label>${passwordInput('next', 'new-password')}'
    '<label for="repeat">${esc(w('repeat'))}</label>${passwordInput('repeat', 'new-password')}'
    '<p class="mut">${esc(w('pwHelp'))}</p>'
    '<button class="blue">${icon('key', size: 18)}${esc(w('changePw'))}</button></form></div>'
    '</div>',
  );
  return '$b';
}
