import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

import 'support/stores.dart';

const secret = 'lan-test-secret';

void main() {
  late Directory dir;
  late Hub hub;
  late LanServer server;
  String? pin;
  late String certPath;
  late String keyPath;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('lan_test');
    hub = Hub.open(
      store: storeAt('${dir.path}/j.jsonl'),
      hubId: spikeHubId,
      tenantId: spikeTenant,
      branchId: spikeBranch,
      devices: spikeDevices(secret),
      actors: spikeActors,
    );
    final cert = '${dir.path}/c.pem';
    final key = '${dir.path}/k.pem';
    final r = Process.runSync(
      'openssl',
      [
        'req',
        '-x509',
        '-newkey',
        'ec',
        '-pkeyopt',
        'ec_paramgen_curve:prime256v1',
        '-nodes',
        '-keyout',
        key,
        '-out',
        cert,
        '-days',
        '1',
        '-subj',
        '/CN=bula-test',
      ],
      environment: {'MSYS_NO_PATHCONV': '1'},
    );
    if (r.exitCode != 0) fail('openssl failed: ${r.stderr}');
    certPath = cert;
    keyPath = key;
    server = await LanServer.start(
      hub,
      address: InternetAddress.loopbackIPv4,
      port: 0,
      tls: SecurityContext()
        ..useCertificateChain(cert)
        ..usePrivateKey(key),
      selfCheckPin: pinFromPem(File(cert).readAsStringSync()),
    );
    // Learn the pin by connecting once and reading the presented cert.
    final socket = await SecureSocket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
      onBadCertificate: (_) => true, // test-only: read the cert to pin it
    );
    pin = certificatePin(socket.peerCertificate!);
    await socket.close();
    expect(pin, pinFromPem(File(cert).readAsStringSync()));
  });

  Hub freshHub(String name) => Hub.open(
    store: storeAt('${dir.path}/$name.jsonl'),
    hubId: spikeHubId,
    tenantId: spikeTenant,
    branchId: spikeBranch,
    devices: spikeDevices(secret),
    actors: spikeActors,
  );

  SecurityContext tls() => SecurityContext()
    ..useCertificateChain(certPath)
    ..usePrivateKey(keyPath);

  tearDownAll(() async {
    await server.close();
    await hub.close();
    dir.deleteSync(recursive: true);
  });

  LanClient client({String device = 'dev-desktop', String? pinOverride}) =>
      LanClient(
        baseUri: Uri.parse('https://127.0.0.1:${server.port}'),
        deviceToken: spikeToken(secret, device),
        pinSha256: pinOverride ?? pin,
      );

  test(
    '500 commands over pinned TLS: no loss, no duplicates, stream complete',
    () async {
      final c = client();
      final report = await runSpikeLoad(
        c,
        deviceId: 'dev-desktop',
        runId: 'lt',
      );
      c.close();
      final j = report.toJson();
      expect(j['problems'], isEmpty);
      expect(report.passed, isTrue, reason: '$j');
      expect(report.commandsPlanned, 500);
      expect(report.committedDelta, 500);
      expect(report.duplicateReplies, greaterThan(0));
    },
  );

  test('wrong pin: connection refused by the client', () async {
    final c = client(pinOverride: '00' * 32);
    await expectLater(
      c.getJson('/v1/health', auth: false),
      throwsA(isA<HandshakeException>()),
    );
    c.close();
  });

  test('F-7: health reports ready only after the self-check', () async {
    expect(server.ready, isTrue);
    expect(hub.bootCount, 1);
    final h = await client().getJson('/v1/health', auth: false);
    expect(h['ready'], isTrue);
  });

  test('F-7: port already in use -> start fails, no boot recorded', () async {
    final second = freshHub('busy');
    await expectLater(
      LanServer.start(
        second,
        address: InternetAddress.loopbackIPv4,
        port: server.port,
        tls: tls(),
        selfCheckPin: pin,
      ),
      throwsA(isA<SocketException>()),
    );
    expect(second.ready, isFalse);
    expect(second.bootCount, 0);
    await second.close();
    final reopened = freshHub('busy');
    expect(reopened.bootCount, 0, reason: 'journal must hold no boot record');
    await reopened.close();
  });

  test('F-7: failed self-check -> start fails, nothing recorded, '
      'port released', () async {
    final third = freshHub('selfcheck');
    await expectLater(
      LanServer.start(
        third,
        address: InternetAddress.loopbackIPv4,
        port: 0,
        tls: tls(),
        selfCheckPin: '00' * 32, // not this certificate
        selfCheckLimit: const Duration(milliseconds: 500),
      ),
      throwsA(isA<StateError>()),
    );
    expect(third.ready, isFalse);
    expect(third.bootCount, 0);
    // The same hub can then start properly; exactly one boot is recorded.
    final ok = await LanServer.start(
      third,
      address: InternetAddress.loopbackIPv4,
      port: 0,
      tls: tls(),
      selfCheckPin: pin,
    );
    expect(third.bootCount, 1);
    await ok.close();
    await third.close();
    final reopened = freshHub('selfcheck');
    expect(reopened.bootCount, 1);
    await reopened.close();
  });

  test('F-7: tls without a self-check pin is refused', () async {
    final h = freshHub('nopin');
    await expectLater(
      LanServer.start(
        h,
        address: InternetAddress.loopbackIPv4,
        port: 0,
        tls: tls(),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(h.bootCount, 0);
    await h.close();
  });

  test('unknown token gets 401', () async {
    final c = LanClient(
      baseUri: Uri.parse('https://127.0.0.1:${server.port}'),
      deviceToken: 'nope',
      pinSha256: pin,
    );
    final r = await c.send(
      spikeCommand(
        commandId: 'x1',
        deviceId: 'dev-desktop',
        actor: 'u-abebe',
        type: 'spike.order_submit',
        entityId: 'x1',
        expectedRevision: 0,
        payload: {
          'items': [1],
          'total_santim': 1,
        },
      ),
    );
    expect(r.result.status, CommandStatus.unauthenticated);
    c.close();
  });
}
