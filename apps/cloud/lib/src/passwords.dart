/// Password and token hashing for web sign-in (BULA-403).
///
/// Passwords: PBKDF2-HMAC-SHA256 with a random 16-byte salt, stored as
/// `pbkdf2-sha256$<iterations>$<salt>$<hash>` (base64url, no padding), so
/// the iteration count can be raised later without breaking old hashes.
/// Tokens (sessions, hub credentials) are long random values, so a single
/// SHA-256 is enough to store them.
library;

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Iterations for new passwords. OWASP's current advice is 600,000 for
/// PBKDF2-HMAC-SHA256; pure Dart needs about 4.5 µs per round on the
/// development laptop, so 600,000 would make each sign-in wait ~2.7 s.
/// 310,000 (OWASP's previous figure, ~1.4 s) for now; stored hashes keep
/// their own count, so this can be raised later.
const passwordIterations = 310000;

/// Shortest password accepted for a web account.
const minPasswordLength = 10;

final _random = Random.secure();

/// [n] random bytes from the operating system's secure generator.
Uint8List randomBytes(int n) =>
    Uint8List.fromList(List<int>.generate(n, (_) => _random.nextInt(256)));

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _unb64(String s) =>
    base64Url.decode(s.padRight((s.length + 3) & ~3, '='));

/// A new random token: 32 bytes, base64url (43 characters).
String newToken() => _b64(randomBytes(32));

/// How a token is stored: hex SHA-256.
String hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

/// PBKDF2-HMAC-SHA256 (RFC 8018), 32-byte output.
Uint8List pbkdf2(List<int> password, List<int> salt, int iterations) {
  final hmac = Hmac(sha256, password);
  // One block is enough for 32 bytes: U1 = HMAC(salt || INT(1)).
  var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

/// The stored form of [password].
String hashPassword(String password, {int iterations = passwordIterations}) {
  final salt = randomBytes(16);
  final h = pbkdf2(utf8.encode(password), salt, iterations);
  return 'pbkdf2-sha256\$$iterations\$${_b64(salt)}\$${_b64(h)}';
}

/// True when [password] matches [stored]. Compares in constant time.
/// A malformed [stored] value never matches.
bool verifyPassword(String password, String stored) {
  final p = stored.split(r'$');
  if (p.length != 4 || p[0] != 'pbkdf2-sha256') return false;
  final iterations = int.tryParse(p[1]);
  if (iterations == null || iterations < 1 || iterations > 10000000) {
    return false;
  }
  final List<int> salt, want;
  try {
    salt = _unb64(p[2]);
    want = _unb64(p[3]);
  } on FormatException {
    return false;
  }
  return constantTimeEquals(
    pbkdf2(utf8.encode(password), salt, iterations),
    want,
  );
}

/// [verifyPassword] on another isolate, so a sign-in does not hold up
/// other requests while it hashes.
Future<bool> verifyPasswordAsync(String password, String stored) =>
    Isolate.run(() => verifyPassword(password, stored));

/// A stored hash in the right format but for no password, used when the
/// login is unknown so that the reply takes as long as for a known one.
final String dummyPasswordHash = hashPassword(_b64(randomBytes(12)));

/// Computes [dummyPasswordHash] now (about a second), so the first
/// sign-in after a start does not wait for it.
void warmUpPasswords() {
  if (dummyPasswordHash.isEmpty) throw StateError('no dummy hash');
}

bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// Why [password] is refused for a new account, or null when it is fine.
String? passwordProblem(String password) {
  if (password.length < minPasswordLength) {
    return 'Use at least $minPasswordLength characters.';
  }
  if (password.trim() != password) return 'No spaces at the start or end.';
  if (RegExp(r'^(.)\1*$').hasMatch(password)) {
    return 'Not the same character repeated.';
  }
  return null;
}
