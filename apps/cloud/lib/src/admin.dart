/// Setting up a café in the cloud, run by the operator as the tables'
/// owner (`bin/admin.dart`). The web sign-up and hub pairing screens come
/// later (W2/BULA-503); until then these are the only way in.
library;

import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import 'db.dart';
import 'passwords.dart';
import 'subscriptions.dart' show defaultTrialDays;

final _id = RegExp(r'^[a-z0-9][a-z0-9-]{1,62}$');

void _checkId(String what, String v) {
  if (!_id.hasMatch(v)) {
    throw ArgumentError('$what must be 2-63 lowercase letters, digits or -');
  }
}

/// A new café (tenant) with its first branch, on trial.
///
/// The café gets the free trial set by an operator (`trial_days`, default
/// [defaultTrialDays]; 0 = none) from [now] (default: the database's
/// time). [trialDays] overrides the setting.
Future<void> createCafe(
  Session owner, {
  required String tenantId,
  required String name,
  required String branchId,
  required String branchName,
  DateTime? now,
  int? trialDays,
}) async {
  _checkId('tenant', tenantId);
  _checkId('branch', branchId);
  await owner.execute(
    r"INSERT INTO tenant (id, name, status) VALUES ($1, $2, 'trial')",
    parameters: [tenantId, name],
  );
  await owner.execute(
    r'INSERT INTO branch (tenant_id, id, name) VALUES ($1, $2, $3)',
    parameters: [tenantId, branchId, branchName],
  );
  final days =
      trialDays ??
      int.tryParse(
        '${(await owner.execute("SELECT value FROM cloud_setting WHERE key = 'trial_days'")).firstOrNull?.first ?? ''}',
      ) ??
      defaultTrialDays;
  if (days > 0) {
    await owner.execute(
      'INSERT INTO tenant_subscription '
      '(tenant_id, paid_until, trial_until, updated_at) '
      r'SELECT $1, t + make_interval(days => $2::int), '
      r't + make_interval(days => $2::int), t '
      r'FROM (SELECT COALESCE($3::timestamptz, now()) AS t) s',
      parameters: [tenantId, days, now?.toUtc()],
    );
  }
}

/// A web sign-in for an owner or manager. [login] is an email address or
/// phone number; stored lowercase.
Future<String> addWebAccount(
  Session owner, {
  required String tenantId,
  required String login,
  required String displayName,
  required String password,
  String role = 'owner',
  String? staffId,
  int iterations = passwordIterations,
}) async {
  final problem = passwordProblem(password);
  if (problem != null) throw ArgumentError(problem);
  final l = login.trim().toLowerCase();
  if (l.isEmpty || l.length > 200) throw ArgumentError('login is empty');
  final id = 'acc-${newToken().substring(0, 12).toLowerCase()}';
  await owner.execute(
    'INSERT INTO web_account (id, tenant_id, staff_id, login, display_name, '
    r'role, password_hash) VALUES ($1, $2, $3, $4, $5, $6, $7)',
    parameters: [
      id,
      tenantId,
      staffId,
      l,
      displayName,
      role,
      hashPassword(password, iterations: iterations),
    ],
  );
  return id;
}

/// A Guangut operator for `/admin`: `admin` may change things, `viewer`
/// may only look.
Future<String> addOperator(
  Session owner, {
  required String login,
  required String displayName,
  required String password,
  String role = 'admin',
  int iterations = passwordIterations,
}) async {
  final problem = passwordProblem(password);
  if (problem != null) throw ArgumentError(problem);
  if (role != 'admin' && role != 'viewer') {
    throw ArgumentError('role is admin or viewer');
  }
  final l = login.trim().toLowerCase();
  if (l.isEmpty || l.length > 200) throw ArgumentError('login is empty');
  final id = 'op-${newToken().substring(0, 12).toLowerCase()}';
  await owner.execute(
    'INSERT INTO operator_account (id, login, display_name, role, '
    r'password_hash) VALUES ($1, $2, $3, $4, $5)',
    parameters: [
      id,
      l,
      displayName,
      role,
      hashPassword(password, iterations: iterations),
    ],
  );
  return id;
}

/// Registers the hub that writes for a branch and returns its token. The
/// token is shown once; only its hash is stored.
Future<String> addHub(
  SessionExecutor owner, {
  required String tenantId,
  required String branchId,
  required String hubId,
  int writerGeneration = 1,
}) async {
  _checkId('hub', hubId);
  final token = newToken();
  await inTenant(owner, tenantId, (tx) async {
    await tx.execute(
      'INSERT INTO hub_credential (hub_id, tenant_id, branch_id, token_hash) '
      r'VALUES ($1, $2, $3, $4)',
      parameters: [hubId, tenantId, branchId, hashToken(token)],
    );
    final db = _TxSyncDb(tx);
    await CloudIngest(db).registerHub(
      tenantId: tenantId,
      branchId: branchId,
      hubId: hubId,
      writerGeneration: writerGeneration,
    );
  });
  return token;
}

/// [SyncDb] over an open transaction (admin use).
class _TxSyncDb implements SyncDb {
  _TxSyncDb(this.tx);
  final TxSession tx;
  @override
  Dialect get dialect => Dialect.postgres;
  @override
  Future<List<Map<String, Object?>>> select(String sql, List<Object?> p) =>
      rows(tx, sql, p);
  @override
  Future<void> execute(String sql, List<Object?> p) async {
    await tx.execute(sql, parameters: p, ignoreRows: true);
  }

  @override
  Future<void> transaction(Future<void> Function() body) => body();
}
