// Joining a phone to the café hub with a typed one-time code (stage 3,
// D-44). The owner adds a person on the hub phone and gets a 12-character
// code. On a new phone the person types the hub's address and the code:
//
//   1. The phone opens TLS to the hub and notes the certificate it was
//      shown (its SHA-256, F). It cannot check F yet, so it sends nothing
//      but a proof: HMAC(code, "client" | F | nonce).
//   2. The hub recomputes the proof with ITS certificate. A relay in the
//      middle shows the phone a different certificate, so the proof fails
//      there; the code itself never crosses the network.
//   3. The hub answers with a device token and its own proof,
//      HMAC(code, "hub" | F | nonce). The phone keeps the token only when
//      that proof is right, and pins F from then on.
//
// Codes are 12 characters from a 31-letter alphabet (about 59 bits), work
// once, expire after [JoinCodes.ttl], and stop working for everyone after
// [JoinCodes.maxFailures] wrong tries (a guessing attempt). A phone that is
// already paired sends the code itself, over its pinned connection, to add
// another person.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'authz.dart';
import 'key_derivation.dart';
import 'lan_client.dart' show certificatePin;

/// Letters a person cannot misread: no 0/O, 1/I/L.
const joinCodeAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
const joinCodeLength = 12;

/// "k7qf-2mxp 9tzd" → "K7QF2MXP9TZD": upper case, separators dropped.
String normalizeJoinCode(String typed) =>
    typed.toUpperCase().replaceAll(RegExp(r'[\s\-_.]'), '');

/// "K7QF2MXP9TZD" → "K7QF-2MXP-9TZD".
String formatJoinCode(String code) => [
  for (var i = 0; i < code.length; i += 4)
    code.substring(i, min(i + 4, code.length)),
].join('-');

String _proof(String code, String side, String pin, String nonce) {
  final mac = hmacSha256(
    utf8.encode(normalizeJoinCode(code)),
    utf8.encode('bula-join-1|$side|${pin.toLowerCase()}|$nonce'),
  );
  return base64Url.encode(mac);
}

/// The phone's proof that it knows [code] and saw certificate [pin].
String clientJoinProof(String code, String pin, String nonce) =>
    _proof(code, 'client', pin, nonce);

/// The hub's answer proof.
String hubJoinProof(String code, String pin, String nonce) =>
    _proof(code, 'hub', pin, nonce);

/// A code the owner made for one person.
class JoinCode {
  JoinCode._(this.code, this.staffId, this.deviceRole, this.expiresAt);
  final String code;
  final String staffId;

  /// Role a phone gets when it pairs with this code.
  final DeviceRole deviceRole;
  final DateTime expiresAt;
}

/// The codes the hub accepts right now. Kept in memory only: a hub restart
/// cancels them (the owner makes a new one).
class JoinCodes {
  JoinCodes({
    this.ttl = const Duration(minutes: 10),
    this.maxFailures = 10,
    DateTime Function()? clock,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final Duration ttl;
  final int maxFailures;
  final DateTime Function() _clock;
  final Random _random;
  final _live = <String, JoinCode>{};
  var _failures = 0;

  /// A new code for [staffId]. An older code for the same person stops
  /// working.
  JoinCode issue(String staffId, {DeviceRole deviceRole = DeviceRole.pos}) {
    _live.removeWhere((_, c) => c.staffId == staffId);
    _failures = 0;
    final code = String.fromCharCodes([
      for (var i = 0; i < joinCodeLength; i++)
        joinCodeAlphabet.codeUnitAt(_random.nextInt(joinCodeAlphabet.length)),
    ]);
    final c = JoinCode._(code, staffId, deviceRole, _clock().add(ttl));
    _live[code] = c;
    return c;
  }

  void _prune() {
    final now = _clock();
    _live.removeWhere((_, c) => !c.expiresAt.isAfter(now));
  }

  void _failed() {
    if (++_failures >= maxFailures) _live.clear();
  }

  /// Uses [typed] (a paired phone, or the hub phone itself). Null when it is
  /// wrong, used or expired.
  JoinCode? redeem(String typed) {
    _prune();
    final c = _live.remove(normalizeJoinCode(typed));
    if (c == null) _failed();
    return c;
  }

  /// Finds the code behind a new phone's [proof] for certificate [pin], and
  /// uses it. Null when no live code matches.
  JoinCode? redeemProof(String proof, String pin, String nonce) {
    _prune();
    for (final c in _live.values) {
      if (sameBytes(
        utf8.encode(clientJoinProof(c.code, pin, nonce)),
        utf8.encode(proof),
      )) {
        _live.remove(c.code);
        return c;
      }
    }
    _failed();
    return null;
  }

  /// Codes still open (for the owner's screen and tests).
  int get open {
    _prune();
    return _live.length;
  }
}

/// Why joining failed, in words for the screen.
class JoinException implements Exception {
  const JoinException(this.message);
  final String message;
  @override
  String toString() => 'JoinException: $message';
}

/// What a new phone gets when it joins.
class Joined {
  const Joined({
    required this.host,
    required this.port,
    required this.pin,
    required this.deviceId,
    required this.token,
    required this.hubId,
    required this.tenantId,
    required this.branchId,
    required this.staffId,
    required this.staffName,
    this.cafeName = '',
    this.cafeArea = '',
  });
  final String host;
  final int port;

  /// The hub certificate's SHA-256, pinned from now on.
  final String pin;
  final String deviceId;
  final String token;
  final String hubId;
  final String tenantId;
  final String branchId;
  final String staffId;
  final String staffName;
  final String cafeName;
  final String cafeArea;

  Map<String, Object?> toJson() => {
    'host': host,
    'port': port,
    'pin': pin,
    'device_id': deviceId,
    'token': token,
    'hub_id': hubId,
    'tenant_id': tenantId,
    'branch_id': branchId,
    'cafe_name': cafeName,
    'cafe_area': cafeArea,
  };
}

/// Joins this phone to the hub at [host]:[port] with [code] (steps 1–3
/// above). [label] names the phone on the owner's device list.
Future<Joined> joinHub({
  required String host,
  required int port,
  required String code,
  required String label,
  Duration timeout = const Duration(seconds: 8),
}) async {
  String? seen;
  // The certificate cannot be checked against a pin yet; it is checked by
  // the code-bound proofs instead, and nothing is trusted until the hub's
  // proof matches. Only this one request is made this way.
  final http = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = timeout
    ..badCertificateCallback = (cert, h, p) {
      seen = certificatePin(cert);
      return true;
    };
  try {
    final nonce = base64Url.encode([
      for (var i = 0; i < 16; i++) Random.secure().nextInt(256),
    ]);
    final req = await http
        .postUrl(Uri(scheme: 'https', host: host, port: port, path: '/v1/join'))
        .timeout(timeout);
    final pin = seen;
    if (pin == null) throw const JoinException('no hub certificate');
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'nonce': nonce,
        'proof': clientJoinProof(code, pin, nonce),
        'label': label,
      }),
    );
    final res = await req.close().timeout(timeout);
    final body = await utf8.decodeStream(res).timeout(timeout);
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      throw const JoinException('not a Bula hub');
    }
    if (json is! Map<String, Object?>) {
      throw const JoinException('not a Bula hub');
    }
    if (res.statusCode != 200) {
      throw JoinException(
        json['status'] == 'wrong_code'
            ? 'wrong_code'
            : '${json['status'] ?? res.statusCode}',
      );
    }
    final hubProof = json['proof'];
    if (hubProof is! String ||
        !sameBytes(
          utf8.encode(hubJoinProof(code, pin, nonce)),
          utf8.encode(hubProof),
        )) {
      throw const JoinException('hub_not_proven');
    }
    final answer = json;
    String need(String k) {
      final v = answer[k];
      if (v is! String || v.isEmpty) throw JoinException('missing $k');
      return v;
    }

    return Joined(
      host: host,
      port: port,
      pin: pin,
      deviceId: need('device_id'),
      token: need('token'),
      hubId: need('hub_id'),
      tenantId: need('tenant_id'),
      branchId: need('branch_id'),
      staffId: need('staff_id'),
      staffName: need('staff_name'),
      cafeName: answer['cafe_name'] is String
          ? answer['cafe_name']! as String
          : '',
      cafeArea: answer['cafe_area'] is String
          ? answer['cafe_area']! as String
          : '',
    );
  } finally {
    http.close(force: true);
  }
}
