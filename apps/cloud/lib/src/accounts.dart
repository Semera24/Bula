/// Managing web accounts from the web: a café owner manages the café's
/// owner and manager accounts (`/owner/team`), an operator admin manages
/// operator accounts (`/admin/team`). Everyone changes their own name and
/// password.
///
/// New and reset accounts get a temporary password, shown once to the
/// person who made it, and must choose their own at the next sign-in.
/// Café accounts change only inside their café (row-level security).
library;

import 'dart:isolate';
import 'dart:math';

import 'package:postgres/postgres.dart';

import 'db.dart';
import 'http_util.dart';
import 'passwords.dart';
import 'sign_in.dart';

/// 12 letters and digits in 3 groups, without 0/O/1/I/L: easy to read out.
String temporaryPassword() {
  const alphabet = '23456789abcdefghjkmnpqrstuvwxyz';
  final r = Random.secure();
  String group() => String.fromCharCodes([
    for (var i = 0; i < 4; i++) alphabet.codeUnitAt(r.nextInt(alphabet.length)),
  ]);
  return '${group()}-${group()}-${group()}';
}

final _loginPattern = RegExp(
  r'^([a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}|\+?[0-9]{9,15})$',
);

/// The login as stored (trimmed, lower case), or an [HttpError] when it is
/// neither an email nor a phone number.
String normalizeLogin(String login) {
  final l = login.trim().toLowerCase().replaceAll(' ', '');
  if (l.length > 200 || !_loginPattern.hasMatch(l)) {
    throw const HttpError(400, 'The login must be an email or a phone number.');
  }
  return l;
}

String _name(String name) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.isEmpty || n.length > 80) {
    throw const HttpError(400, 'Enter a name (at most 80 characters).');
  }
  return n;
}

class Account {
  const Account({
    required this.id,
    required this.login,
    required this.name,
    required this.role,
    required this.disabled,
    required this.mustChange,
    required this.lastLogin,
    required this.created,
    required this.createdBy,
    required this.staffId,
  });
  final String id;
  final String login;
  final String name;
  final String role;
  final bool disabled;
  final bool mustChange;
  final DateTime? lastLogin;
  final DateTime created;
  final String? createdBy;
  final String? staffId;

  static Account fromRow(Map<String, Object?> r) => Account(
    id: r['id']! as String,
    login: r['login']! as String,
    name: r['display_name']! as String,
    role: r['role']! as String,
    disabled: r['disabled'] == true,
    mustChange: r['must_change_password'] == true,
    lastLogin: r['last_login_at'] as DateTime?,
    created: r['created_at']! as DateTime,
    createdBy: r['created_by'] as String?,
    staffId: r['staff_id'] as String?,
  );
}

class Accounts {
  Accounts(
    this.pool,
    this.tables, {
    required this.roles,
    this.iterations = passwordIterations,
  });

  final Pool<Object?> pool;
  final AccountTables tables;

  /// The roles that may be given (`owner`, `manager` / `admin`, `viewer`).
  final List<String> roles;

  /// PBKDF2 rounds for new passwords (tests use fewer).
  final int iterations;

  String get _a => tables.accounts;
  String get _s => tables.sessions;
  bool get _cafe => tables.tenantScoped;

  Future<R> _run<R>(String? tenantId, Future<R> Function(Session s) body) =>
      _cafe ? inTenant(pool, tenantId!, body) : pool.runTx(body);

  Future<String> _hash(String password) {
    final n = iterations;
    return Isolate.run(() => hashPassword(password, iterations: n));
  }

  String get _cols =>
      'id, login, display_name, role, disabled, must_change_password, '
      'last_login_at, created_at, created_by'
      '${_cafe ? ', staff_id' : ', NULL::text AS staff_id'}';

  /// The accounts (of [tenantId]'s café for café accounts).
  Future<List<Account>> list({String? tenantId}) => _run(tenantId, (s) async {
    final r = await rows(
      s,
      'SELECT $_cols FROM $_a${_cafe ? r' WHERE tenant_id = $1' : ''} '
      'ORDER BY display_name, login',
      [if (_cafe) tenantId],
    );
    return [for (final x in r) Account.fromRow(x)];
  });

  Future<Account?> get(String id, {String? tenantId}) =>
      _run(tenantId, (s) async {
        final r = await rows(
          s,
          'SELECT $_cols FROM $_a WHERE id = \$1'
          '${_cafe ? r' AND tenant_id = $2' : ''}',
          [id, if (_cafe) tenantId],
        );
        return r.isEmpty ? null : Account.fromRow(r.single);
      });

  void _role(String role) {
    if (!roles.contains(role)) throw const HttpError(400, 'Unknown role.');
  }

  /// Adds an account. Returns its id and the temporary password (shown
  /// once): [password] when given, else a new one.
  Future<({String id, String password})> add({
    String? tenantId,
    required String login,
    required String name,
    required String role,
    required String by,
    String? staffId,
    String? password,
  }) async {
    final l = normalizeLogin(login);
    final n = _name(name);
    _role(role);
    final pw = (password == null || password.isEmpty)
        ? temporaryPassword()
        : password;
    final problem = passwordProblem(pw);
    if (problem != null) throw HttpError(400, problem);
    final hash = await _hash(pw);
    final id =
        '${_cafe ? 'acc' : 'op'}-${newToken().substring(0, 12).toLowerCase()}';
    try {
      await _run(tenantId, (s) async {
        await s.execute(
          'INSERT INTO $_a (id, ${_cafe ? 'tenant_id, staff_id, ' : ''}login, '
          'display_name, role, password_hash, must_change_password, '
          'created_by) VALUES (${_cafe ? r'$1, $2, $3, $4, $5, $6, $7, true, $8' : r'$1, $2, $3, $4, $5, true, $6'})',
          parameters: [
            id,
            if (_cafe) tenantId,
            if (_cafe) (staffId == null || staffId.isEmpty) ? null : staffId,
            l,
            n,
            role,
            hash,
            by,
          ],
        );
      });
    } on UniqueViolationException {
      throw const HttpError(409, 'That login is already used.');
    }
    return (id: id, password: pw);
  }

  Future<void> _update(
    String id,
    String? tenantId,
    String set,
    List<Object?> values,
  ) async {
    final n = await _run(tenantId, (s) async {
      final r = await s.execute(
        'UPDATE $_a SET $set WHERE id = \$1'
        '${_cafe ? ' AND tenant_id = \$${values.length + 2}' : ''}',
        parameters: [id, ...values, if (_cafe) tenantId],
      );
      return r.affectedRows;
    });
    if (n != 1) throw const HttpError(404, 'No such account.');
  }

  Future<void> _endSessions(String id, {String? except}) => pool.execute(
    'DELETE FROM $_s WHERE account_id = \$1'
    '${except == null ? '' : r' AND token_hash <> $2'}',
    parameters: [id, if (except != null) hashToken(except)],
  );

  Future<void> setRole(String id, String role, {String? tenantId}) {
    _role(role);
    return _update(id, tenantId, r'role = $2', [role]);
  }

  Future<void> rename(String id, String name, {String? tenantId}) =>
      _update(id, tenantId, r'display_name = $2', [_name(name)]);

  /// Disabled accounts cannot sign in; their sessions end now.
  Future<void> setDisabled(String id, bool disabled, {String? tenantId}) async {
    await _update(id, tenantId, r'disabled = $2', [disabled]);
    if (disabled) await _endSessions(id);
  }

  /// A new temporary password (returned, shown once); sessions end and the
  /// lock is lifted.
  Future<String> resetPassword(String id, {String? tenantId}) async {
    final pw = temporaryPassword();
    await _update(
      id,
      tenantId,
      r'password_hash = $2, must_change_password = true, failed_logins = 0, '
      'locked_until = NULL',
      [await _hash(pw)],
    );
    await _endSessions(id);
    return pw;
  }

  Future<void> remove(String id, {String? tenantId}) async {
    final n = await _run(tenantId, (s) async {
      final r = await s.execute(
        'DELETE FROM $_a WHERE id = \$1${_cafe ? r' AND tenant_id = $2' : ''}',
        parameters: [id, if (_cafe) tenantId],
      );
      return r.affectedRows;
    });
    if (n != 1) throw const HttpError(404, 'No such account.');
  }

  /// The signed-in person changes their own password. Other sessions end;
  /// [session] (the one making the change) stays.
  Future<void> changeOwnPassword(
    String id, {
    String? tenantId,
    required String current,
    required String next,
    required String session,
  }) async {
    final stored =
        (await rows(pool, 'SELECT password_hash FROM $_a WHERE id = \$1', [
              id,
            ])).single['password_hash']!
            as String;
    if (!await verifyPasswordAsync(current, stored)) {
      throw const HttpError(400, 'Your current password is not right.');
    }
    final problem = passwordProblem(next);
    if (problem != null) throw HttpError(400, problem);
    if (next == current) {
      throw const HttpError(
        400,
        'Choose a password different from the old one.',
      );
    }
    await _update(
      id,
      tenantId,
      r'password_hash = $2, must_change_password = false',
      [await _hash(next)],
    );
    await _endSessions(id, except: session);
  }

  /// Whether the account must choose a new password first.
  Future<bool> mustChange(String id) async {
    final r = await rows(
      pool,
      'SELECT must_change_password FROM $_a WHERE id = \$1',
      [id],
    );
    return r.isNotEmpty && r.single['must_change_password'] == true;
  }
}
