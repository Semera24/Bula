// Stage 3 (D-44): phones join the hub with a typed one-time code. Codes,
// the code-bound proofs, a new phone joining over real TLS, a relay with
// its own certificate failing on both sides, a paired phone adding a
// person, and paired phones surviving a hub restart. Made-up data only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

const tenant = 'tenant-a', branch = 'branch-a';

DeviceRecord device(String id, DeviceRole role) => DeviceRecord(
  id: id,
  tenantId: tenant,
  branchId: branch,
  role: role,
  tokenHash: Hub.hashToken('token-$id'),
);

const actors = [
  ActorRecord(
    id: 'owner',
    name: 'Made-up Owner',
    tenantId: tenant,
    roles: {StaffRole.owner},
  ),
  ActorRecord(
    id: 'w1',
    name: 'Made-up Waiter',
    tenantId: tenant,
    roles: {StaffRole.waiter},
  ),
  ActorRecord(
    id: 'c1',
    name: 'Made-up Cashier',
    tenantId: tenant,
    roles: {StaffRole.cashier},
  ),
];

/// A throwaway self-signed certificate (openssl, as the other LAN tests).
(String cert, String key, String pin) makeCert(Directory dir, String name) {
  final cert = '${dir.path}/$name.pem', key = '${dir.path}/$name.key';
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
      '/CN=$name',
    ],
    environment: {'MSYS_NO_PATHCONV': '1'},
  );
  if (r.exitCode != 0) fail('openssl failed: ${r.stderr}');
  return (cert, key, pinFromPem(File(cert).readAsStringSync()));
}

void main() {
  group('codes', () {
    var now = DateTime.utc(2026, 12, 23, 10);
    late JoinCodes codes;
    setUp(() {
      now = DateTime.utc(2026, 12, 23, 10);
      codes = JoinCodes(clock: () => now, random: Random(7));
    });

    test('12 letters from the clear alphabet, typed any way', () {
      final c = codes.issue('w1');
      expect(c.code, hasLength(joinCodeLength));
      expect(c.code.split('').every(joinCodeAlphabet.contains), isTrue);
      final typed = formatJoinCode(c.code).toLowerCase();
      expect(typed, matches(RegExp(r'^.{4}-.{4}-.{4}$')));
      expect(codes.redeem(' $typed ')?.staffId, 'w1');
    });

    test('works once, then never again', () {
      final c = codes.issue('w1');
      expect(codes.redeem(c.code), isNotNull);
      expect(codes.redeem(c.code), isNull);
    });

    test('expires after ten minutes', () {
      final c = codes.issue('w1');
      now = now.add(const Duration(minutes: 10));
      expect(codes.redeem(c.code), isNull);
    });

    test('a new code for the same person replaces the old one', () {
      final old = codes.issue('w1');
      final fresh = codes.issue('w1');
      expect(codes.redeem(old.code), isNull);
      expect(codes.redeem(fresh.code)?.staffId, 'w1');
    });

    test('guessing closes every open code', () {
      final c = codes.issue('w1');
      for (var i = 0; i < codes.maxFailures; i++) {
        expect(codes.redeem('ZZZZZZZZZZZZ'), isNull);
      }
      expect(codes.open, 0);
      expect(codes.redeem(c.code), isNull);
    });

    test('a proof made for another certificate matches nothing', () {
      final c = codes.issue('w1');
      final relayed = clientJoinProof(c.code, 'aa' * 32, 'n1');
      expect(codes.redeemProof(relayed, 'bb' * 32, 'n1'), isNull);
      final right = clientJoinProof(c.code, 'bb' * 32, 'n2');
      expect(codes.redeemProof(right, 'bb' * 32, 'n2')?.staffId, 'w1');
    });
  });

  group('over the LAN (TLS)', () {
    late Directory dir;
    late Hub hub;
    late LanServer server;
    late JoinCodes codes;
    late String pin;
    late (String, String, String) tls;
    final now = DateTime.utc(2026, 12, 23, 10);

    Future<LanServer> serve(Hub h) => LanServer.start(
      h,
      address: InternetAddress.loopbackIPv4,
      port: 0,
      tls: SecurityContext()
        ..useCertificateChain(tls.$1)
        ..usePrivateKey(tls.$2),
      selfCheckPin: pin,
      joins: codes,
    );

    Hub open() => Hub.open(
      store: SqliteHubStore.open('${dir.path}/hub.db'),
      hubId: 'hub-a',
      tenantId: tenant,
      branchId: branch,
      devices: [device('hubphone', DeviceRole.pos)],
      actors: actors,
      clock: () => now,
    );

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('pairing_test');
      tls = makeCert(dir, 'hub');
      pin = tls.$3;
      codes = JoinCodes();
      hub = open();
      server = await serve(hub);
    });

    tearDown(() async {
      await server.close();
      await hub.close();
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows may still hold the database for a moment.
      }
    });

    Future<Joined> join(String code) => joinHub(
      host: '127.0.0.1',
      port: server.port,
      code: code,
      label: 'Made-up waiter phone',
    );

    LanClient clientFor(Joined j) => LanClient(
      baseUri: Uri.parse('https://127.0.0.1:${j.port}'),
      deviceToken: j.token,
      pinSha256: j.pin,
    );

    test('a new phone joins, pins the hub and can read the café', () async {
      final j = await join(formatJoinCode(codes.issue('w1').code));
      expect(j.pin, pin);
      expect(j.staffId, 'w1');
      expect(j.staffName, 'Made-up Waiter');
      expect(j.hubId, 'hub-a');
      expect(hub.deviceById(j.deviceId)?.role, DeviceRole.pos);
      expect(hub.deviceById(j.deviceId)?.label, 'Made-up waiter phone');
      final c = clientFor(j);
      final snap = await c.getJson('/v1/snapshot');
      expect(snap['hub_id'], 'hub-a');
      c.close();
      // The registry sees the phone; its token hash is not in the event.
      final paired = hub
          .eventsAfter(0)!
          .where((e) => e.type == 'device.paired' && e.entityId == j.deviceId)
          .single;
      expect(paired.data.keys, unorderedEquals(['label', 'role', 'revoked']));
    });

    test('a wrong or used code is refused', () async {
      await expectLater(
        join('ZZZZ-ZZZZ-ZZZZ'),
        throwsA(
          isA<JoinException>().having((e) => e.message, 'm', 'wrong_code'),
        ),
      );
      final code = codes.issue('w1').code;
      await join(code);
      await expectLater(join(code), throwsA(isA<JoinException>()));
    });

    test('a fake hub with its own certificate is not trusted', () async {
      // It answers like a hub but cannot make the hub's proof: it does not
      // know the code, and the phone saw a different certificate.
      final fake = makeCert(dir, 'fake');
      final f = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain(fake.$1)
          ..usePrivateKey(fake.$2),
      );
      final seen = <Map<String, Object?>>[];
      f.listen((req) async {
        seen.add(
          jsonDecode(await utf8.decodeStream(req)) as Map<String, Object?>,
        );
        req.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'device_id': 'd',
              'token': 't',
              'hub_id': 'h',
              'tenant_id': 'x',
              'branch_id': 'y',
              'staff_id': 'w1',
              'staff_name': 'n',
              'proof': 'not-the-proof',
            }),
          );
        await req.response.close();
      });
      final code = codes.issue('w1').code;
      await expectLater(
        joinHub(host: '127.0.0.1', port: f.port, code: code, label: 'p'),
        throwsA(
          isA<JoinException>().having((e) => e.message, 'm', 'hub_not_proven'),
        ),
      );
      await f.close(force: true);
      // The fake never saw the code, and what it saw is useless at the real
      // hub (made for the fake's certificate).
      expect(jsonEncode(seen), isNot(contains(code)));
      final relayed = seen.single;
      expect(
        codes.redeemProof(
          relayed['proof']! as String,
          pin,
          relayed['nonce']! as String,
        ),
        isNull,
      );
    });

    test('a paired phone adds another person with their code', () async {
      final j = await join(codes.issue('w1').code);
      final c = clientFor(j);
      final (id, name) = await c.redeemJoinCode(
        formatJoinCode(codes.issue('c1').code),
      );
      expect((id, name), ('c1', 'Made-up Cashier'));
      await expectLater(
        c.redeemJoinCode('ZZZZZZZZZZZZ'),
        throwsA(isA<JoinException>()),
      );
      c.close();
    });

    test('joined phones still work after the hub restarts', () async {
      final j = await join(codes.issue('w1').code);
      await server.close();
      await hub.close();
      hub = open();
      server = await serve(hub);
      expect(hub.deviceById(j.deviceId), isNotNull);
      final c = LanClient(
        baseUri: Uri.parse('https://127.0.0.1:${server.port}'),
        deviceToken: j.token,
        pinSha256: j.pin,
      );
      expect((await c.getJson('/v1/snapshot'))['hub_id'], 'hub-a');
      c.close();
    });

    test('a revoked phone stays revoked after a restart', () async {
      final j = await join(codes.issue('w1').code);
      final r = hub.handle(
        CommandEnvelope(
          commandId: 'revoke-1',
          tenantId: tenant,
          branchId: branch,
          deviceId: 'hubphone',
          actorUserId: 'owner',
          type: 'device.revoke',
          entityId: j.deviceId,
          expectedRevision: hub.revisionOf(j.deviceId),
          issuedAtDevice: now.toIso8601String(),
          payload: {'device_id': j.deviceId},
        ),
        authDevice: hub.deviceById('hubphone')!,
      );
      expect(r.status, CommandStatus.ok, reason: r.message);
      await server.close();
      await hub.close();
      hub = open();
      server = await serve(hub);
      expect(hub.deviceById(j.deviceId)!.revoked, isTrue);
    });

    test('this hub keeps its own secrets in its encrypted store', () {
      final s = SqliteHubStore.open('${dir.path}/other.db');
      expect(s.secret('tls_key'), isNull);
      s
        ..putSecret('tls_key', 'made-up')
        ..putSecret('tls_key', 'made-up-2');
      expect(s.secret('tls_key'), 'made-up-2');
      s.close();
    });
  });
}
