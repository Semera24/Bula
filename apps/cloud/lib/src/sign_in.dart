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
  const AccountTables(this.accounts, this.sessions);
  final String accounts;
  final String sessions;
}

const webAccounts = AccountTables('web_account', 'web_session');
const operatorAccounts = AccountTables('operator_account', 'operator_session');

class SignIn {
  SignIn(this.pool, this.tables, this.clock);
  final Pool<Object?> pool;
  final AccountTables tables;
  final DateTime Function() clock;

  String get _a => tables.accounts;
  String get _s => tables.sessions;

  /// A new session token when [login] and [password] match an enabled,
  /// unlocked account; null otherwise (whatever the reason).
  Future<({String token, String accountId})?> attempt(
    String login,
    String password,
  ) async {
    final now = clock().toUtc();
    final acc = (await rows(
      pool,
      'SELECT id, password_hash, failed_logins, locked_until, disabled '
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
    if (!await verifyPasswordAsync(password, acc['password_hash']! as String)) {
      final failed = (acc['failed_logins']! as int) + 1;
      final lock = failed >= maxFailedLogins;
      await pool.execute(
        'UPDATE $_a SET failed_logins = \$2, locked_until = \$3 WHERE id = \$1',
        parameters: [
          id,
          lock ? 0 : failed,
          if (lock) now.add(lockDuration) else null,
        ],
      );
      return null;
    }
    final token = newToken();
    await pool.runTx((tx) async {
      await tx.execute(
        'UPDATE $_a SET failed_logins = 0, locked_until = NULL WHERE id = \$1',
        parameters: [id],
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
    return (token: token, accountId: id);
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
