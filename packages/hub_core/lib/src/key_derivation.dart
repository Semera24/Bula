// Database key from the owner's unlock phrase (D-16: the owner unlocks the
// hub after a restart; D-43: until key custody, BULA-105, the key is derived
// from that phrase and never stored).
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// PBKDF2 with HMAC-SHA-256 (RFC 8018), [length] bytes.
Uint8List pbkdf2HmacSha256(
  List<int> password,
  List<int> salt,
  int iterations, {
  int length = 32,
}) {
  if (iterations < 1) throw ArgumentError.value(iterations, 'iterations');
  if (length < 1) throw ArgumentError.value(length, 'length');
  final mac = Hmac(sha256, password);
  final out = Uint8List(length);
  var filled = 0;
  for (var block = 1; filled < length; block++) {
    final first = Uint8List(salt.length + 4)
      ..setAll(0, salt)
      ..buffer.asByteData().setUint32(salt.length, block);
    var u = mac.convert(first).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = mac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    final n = (length - filled).clamp(0, t.length);
    out.setRange(filled, filled + n, t);
    filled += n;
  }
  return out;
}

/// Unlock-phrase key for the hub database: [storeKeyIterations] rounds,
/// 32 bytes. The phrase is used as typed, without trimming.
Uint8List storeKeyFromPhrase(
  String phrase,
  List<int> salt, {
  int iterations = storeKeyIterations,
}) => pbkdf2HmacSha256(utf8.encode(phrase), salt, iterations);

/// Rounds for [storeKeyFromPhrase]; set from timing on a mid-range phone.
const storeKeyIterations = 300000;

/// Compares two byte lists in time that does not depend on where they
/// differ.
bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

/// HMAC-SHA-256 of [data] under [key].
Uint8List hmacSha256(List<int> key, List<int> data) =>
    Uint8List.fromList(Hmac(sha256, key).convert(data).bytes);
