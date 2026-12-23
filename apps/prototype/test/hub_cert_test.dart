// The hub phone's TLS certificate is made on the phone by HubCert.java
// (Android's own crypto, no extra library). Run here with a desktop JDK:
// the certificate and key it prints must serve TLS from Dart, and a staff
// phone must reach it by its pin. Skipped when no JDK is found.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_core/hub_core.dart' as hc;

String? _java() {
  final home = Platform.environment['JAVA_HOME'];
  final candidates = [
    if (home != null && home.isNotEmpty) '$home/bin/java',
    'java',
  ];
  for (final j in candidates) {
    try {
      if (Process.runSync(j, ['-version']).exitCode == 0) return j;
    } on ProcessException {
      // try the next one
    }
  }
  return null;
}

void main() {
  final java = _java();
  test('HubCert.java makes a certificate Dart serves and pins', () async {
    final r = Process.runSync(java!, [
      'android/app/src/main/java/et/bula/bula_prototype/HubCert.java',
      'bula-hub',
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final out = r.stdout as String;
    final cert = RegExp(
      r'-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----\s*',
    ).firstMatch(out)!.group(0)!;
    final key = RegExp(
      r'-----BEGIN PRIVATE KEY-----[\s\S]+?-----END PRIVATE KEY-----\s*',
    ).firstMatch(out)!.group(0)!;

    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChainBytes(utf8.encode(cert))
        ..usePrivateKeyBytes(utf8.encode(key)),
    );
    server.listen(
      (q) => q.response
        ..write('ok')
        ..close(),
    );
    final pin = hc.pinFromPem(cert);
    final client = HttpClient()
      ..badCertificateCallback = (c, host, port) => hc.pinFromPem(c.pem) == pin;
    try {
      final q = await client.getUrl(
        Uri(scheme: 'https', host: '127.0.0.1', port: server.port),
      );
      final a = await q.close();
      expect(await a.transform(utf8.decoder).join(), 'ok');
      // Each run makes a new key.
      final again =
          Process.runSync(java, [
                'android/app/src/main/java/et/bula/bula_prototype/HubCert.java',
              ]).stdout
              as String;
      expect(again, isNot(contains(cert.trim())));
    } finally {
      client.close(force: true);
      await server.close(force: true);
    }
  }, skip: java == null ? 'no JDK found' : false);
}
