/// Password sign-in and sessions, shared by café owners (`web_account`) and
/// Guangut operators (`operator_account`). The same rules for both:
/// generic refusals, lockout, hashed session tokens.
library;

import 'package:postgres/postgres.dart';

import 'db.dart';
import 'passwords.dart';

const maxFailedLogins = 5;
const lockDuration = Duration(minutes: 15);
const sessionLifetime = Duration(hours: 12);

/// The café owners' web session cookie (JSON API and `/owner` pages).
const sessionCookieName = 'bula_session';

/// Same message for an unknown login, a wrong password, a disabled or a
/// locked account, so the reply does not tell which logins exist.
const loginRefused =
    'Wrong login or password. After $maxFailedLogins wrong tries the '
    'account waits 15 minutes.';

/// Same message for unknown, used and cancelled activation codes.
const codeRefused = 'This code is not valid or was already used.';

class AccountTables {
  const AccountTables(
    this.accounts,
    this.sessions, {
    this.tenantScoped = false,
  });
  final String accounts;
  final String sessions;

  /// Accounts belong to a café: changes run with `bula.tenant_id` set
  /// (row-level security on web_account).
  final bool tenantScoped;
}

const webAccounts = AccountTables(
  'web_account',
  'web_session',
  tenantScoped: true,
);
const operatorAccounts = AccountTables('operator_account', 'operator_session');

class SignIn {
  SignIn(this.pool, this.tables, this.clock);
  final Pool<Object?> pool;
  final AccountTables tables;
  final DateTime Function() clock;

  String get _a => tables.accounts;
  String get _s => tables.sessions;

  /// Runs [body] in a transaction, set to [tenantId]'s café when the
  /// accounts are café accounts.
  Future<void> _tx(String? tenantId, Future<void> Function(TxSession) body) =>
      pool.runTx((tx) async {
        if (tables.tenantScoped) {
          await tx.execute(
            r"SELECT set_config('bula.tenant_id', $1, true)",
            parameters: [tenantId ?? ''],
          );
        }
        await body(tx);
      });

  /// A new session token when [login] and [password] match an enabled,
  /// unlocked account; null otherwise (whatever the reason). [mustChange]:
  /// the account was made or reset by someone else and must choose its own
  /// password before anything else.
  Future<({String token, String accountId, bool mustChange})?> attempt(
    String login,
    String password,
  ) async {
    final now = clock().toUtc();
    final acc = (await rows(
      pool,
      'SELECT id, password_hash, failed_logins, locked_until, disabled, '
      'must_change_password${tables.tenantScoped ? ', tenant_id' : ''} '
      'FROM $_a WHERE login = \$1',
      [login.trim().toLowerCase()],
    )).firstOrNull;
    final locked = acc?['locked_until'] as DateTime?;
    if (acc == null ||
        acc['disabled'] == true ||
        (locked != null && locked.isAfter(now))) {
      await verifyPasswordAsync(password, dummyPasswordHash); // same time
      return null;
    }
    final id = acc['id']! as String;
    final tenantId = acc['tenant_id'] as String?;
    if (!await verifyPasswordAsync(password, acc['password_hash']! as String)) {
      final failed = (acc['failed_logins']! as int) + 1;
      final lock = failed >= maxFailedLogins;
      await _tx(
        tenantId,
        (tx) => tx.execute(
          'UPDATE $_a SET failed_logins = \$2, locked_until = \$3 '
          'WHERE id = \$1',
          parameters: [
            id,
            lock ? 0 : failed,
            if (lock) now.add(lockDuration) else null,
          ],
        ),
      );
      return null;
    }
    final token = newToken();
    await _tx(tenantId, (tx) async {
      await tx.execute(
        'UPDATE $_a SET failed_logins = 0, locked_until = NULL, '
        'last_login_at = \$2 WHERE id = \$1',
        parameters: [id, now],
      );
      await tx.execute(
        'INSERT INTO $_s (token_hash, account_id, created_at, expires_at) '
        'VALUES (\$1, \$2, \$3, \$4)',
        parameters: [hashToken(token), id, now, now.add(sessionLifetime)],
      );
      await tx.execute(
        'DELETE FROM $_s WHERE account_id = \$1 AND expires_at < \$2',
        parameters: [id, now],
      );
    });
    return (
      token: token,
      accountId: id,
      mustChange: acc['must_change_password'] == true,
    );
  }

  /// The account a session token belongs to, or null (unknown, expired,
  /// or the account was disabled).
  Future<String?> accountFor(String? token) async {
    if (token == null || token.isEmpty || token.length > 100) return null;
    final s = (await rows(
      pool,
      'SELECT s.account_id FROM $_s s JOIN $_a a ON a.id = s.account_id '
      'WHERE s.token_hash = \$1 AND s.expires_at > \$2 AND NOT a.disabled',
      [hashToken(token), clock().toUtc()],
    )).firstOrNull;
    return s?['account_id'] as String?;
  }

  Future<void> end(String token) => pool.execute(
    'DELETE FROM $_s WHERE token_hash = \$1',
    parameters: [hashToken(token)],
  );

  /// Removes expired sessions (daily job).
  Future<void> prune() => pool.execute(
    'DELETE FROM $_s WHERE expires_at < \$1',
    parameters: [clock().toUtc()],
  );
}
