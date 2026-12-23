import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'command.dart';
import 'pairing.dart' show JoinException;

/// SHA-256 (hex) of a certificate's DER bytes: the value pinned at pairing.
String certificatePin(X509Certificate cert) =>
    sha256.convert(cert.der).toString();

/// Pin of the first certificate in a PEM file (same value as [certificatePin]
/// gives for that certificate on the wire).
String pinFromPem(String pem) {
  final m = RegExp(
    r'-----BEGIN CERTIFICATE-----([\s\S]*?)-----END CERTIFICATE-----',
  ).firstMatch(pem);
  if (m == null) throw const FormatException('no certificate in PEM');
  final der = base64.decode(m.group(1)!.replaceAll(RegExp(r'\s'), ''));
  return sha256.convert(der).toString();
}

/// Builds an [HttpClient] that trusts exactly one certificate.
///
/// System roots are switched off, so every server certificate reaches
/// [HttpClient.badCertificateCallback]; it is accepted only when its SHA-256
/// equals [pinSha256]. This replaces CA verification with an exact pin; it
/// never accepts "any certificate".
HttpClient pinnedHttpClient(String pinSha256, {Duration? connectionTimeout}) {
  final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = connectionTimeout ?? const Duration(seconds: 3)
    ..idleTimeout = const Duration(seconds: 15)
    ..badCertificateCallback = (cert, host, port) =>
        certificatePin(cert) == pinSha256.toLowerCase();
  return client;
}

/// Result of [LanClient.send]: the hub's answer plus how it was obtained.
class SendOutcome {
  SendOutcome(this.result, this.attempts, this.elapsed);
  final CommandResult result;
  final int attempts;
  final Duration elapsed;
}

/// Sends commands to the hub, retrying with the SAME command id until the
/// hub answers, so a lost reply can never create a second effect.
class LanClient {
  LanClient({
    required this.baseUri,
    required this.deviceToken,
    String? pinSha256,
    this.requestTimeout = const Duration(seconds: 5),
  }) : _http = pinSha256 == null
           ? (HttpClient()..connectionTimeout = const Duration(seconds: 3))
           : pinnedHttpClient(pinSha256),
       _pin = pinSha256;

  final Uri baseUri;
  final String deviceToken;
  final Duration requestTimeout;
  final HttpClient _http;
  final String? _pin;

  /// [dropFirstReplies]: test hook. The first N replies are read and then
  /// thrown away as if the network had cut them (the hub HAS committed).
  /// [retryFor]: keep retrying (with backoff) for this long, then rethrow.
  Future<SendOutcome> send(
    CommandEnvelope cmd, {
    int dropFirstReplies = 0,
    Duration retryFor = const Duration(minutes: 3),
  }) async {
    final watch = Stopwatch()..start();
    var attempts = 0;
    var backoff = const Duration(milliseconds: 100);
    final body = jsonEncode(cmd.toJson());
    while (true) {
      attempts++;
      try {
        final result = await _post(body).timeout(requestTimeout);
        if (attempts <= dropFirstReplies) {
          throw const SocketException('test: reply dropped');
        }
        return SendOutcome(result, attempts, watch.elapsed);
      } on Object catch (e) {
        if (e is! SocketException &&
            e is! TimeoutException &&
            e is! HttpException &&
            e is! HandshakeException &&
            e is! TlsException) {
          rethrow;
        }
        if (watch.elapsed > retryFor) rethrow;
        await Future<void>.delayed(backoff);
        final next = backoff * 2;
        backoff = next > const Duration(seconds: 2)
            ? const Duration(seconds: 2)
            : next;
      }
    }
  }

  Future<CommandResult> _post(String body) async {
    final req = await _http.postUrl(baseUri.resolve('/v1/commands'));
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $deviceToken')
      ..contentType = ContentType.json;
    req.write(body);
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    final json = jsonDecode(text);
    if (json is! Map<String, Object?> || json['status'] is! String) {
      throw HttpException('bad reply ${res.statusCode}');
    }
    if (res.statusCode >= 500) {
      throw HttpException('hub error ${res.statusCode}');
    }
    return CommandResult.fromJson(json);
  }

  Future<Map<String, Object?>> getJson(String path, {bool auth = true}) async {
    final req = await _http.getUrl(baseUri.resolve(path));
    if (auth) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $deviceToken');
    }
    final res = await req.close().timeout(requestTimeout);
    final json = jsonDecode(await utf8.decodeStream(res));
    if (json is! Map<String, Object?>) {
      throw const FormatException('not an object');
    }
    return json;
  }

  /// Adds another person on this (paired) phone with the code the owner
  /// gave them. Returns (staff id, staff name); throws [JoinException]
  /// ('wrong_code', 'unauthenticated', …) when the hub says no.
  Future<(String, String)> redeemJoinCode(String code) async {
    final req = await _http.postUrl(baseUri.resolve('/v1/join'));
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $deviceToken')
      ..contentType = ContentType.json;
    req.write(jsonEncode({'code': code}));
    final res = await req.close().timeout(requestTimeout);
    final json = jsonDecode(await utf8.decodeStream(res));
    if (json is! Map<String, Object?>) {
      throw const FormatException('not an object');
    }
    final id = json['staff_id'], name = json['staff_name'];
    if (res.statusCode != 200 || id is! String || name is! String) {
      throw JoinException('${json['status'] ?? res.statusCode}');
    }
    return (id, name);
  }

  /// Opens the event stream from [afterSeq].
  Future<WebSocket> openStream(int afterSeq) {
    final scheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final uri = baseUri.replace(
      scheme: scheme,
      path: '/v1/stream',
      queryParameters: {'after_seq': '$afterSeq'},
    );
    return WebSocket.connect(
      uri.toString(),
      headers: {HttpHeaders.authorizationHeader: 'Bearer $deviceToken'},
      customClient: _pin == null ? null : pinnedHttpClient(_pin),
    );
  }

  void close() => _http.close(force: true);
}
