// App ↔ hub wiring, stage 1: the hub's snapshot, a device's mirror of it,
// and the live link over pinned TLS. Made-up café data only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

import 'support/cafe.dart';

/// As it arrives over the wire.
Map<String, Object?> wire(Map<String, Object?> m) =>
    jsonDecode(jsonEncode(m)) as Map<String, Object?>;

/// Entities keyed by table/id, so two snapshots compare without caring
/// about order.
Map<String, Object?> byKey(Map<String, Object?> snap) => {
  for (final e
      in (wire(snap)['entities']! as List).cast<Map<String, Object?>>())
    '${e['table']}/${e['id']}': {
      'revision': e['revision'],
      'state': e['state'],
    },
};

bool hasMoney(Object? v) => switch (v) {
  final Map<String, Object?> m => m.entries.any(
    (e) => e.key.endsWith('_santim') || hasMoney(e.value),
  ),
  final List<Object?> l => l.any(hasMoney),
  _ => false,
};

void main() {
  group('snapshot and mirror (no network)', () {
    late Directory dir;
    late Cafe cafe;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('mirror_test');
      cafe = Cafe(dir, sqlite: false)..setUp();
    });
    tearDown(() async {
      await cafe.hub.close();
      dir.deleteSync(recursive: true);
    });

    /// A device of [role] loads the snapshot now and follows every later
    /// event as the stream would send it.
    HubMirror follow(DeviceRole role, void Function() work) {
      final m = HubMirror()..loadSnapshot(wire(cafe.hub.snapshotFor(role)));
      final from = m.seq;
      work();
      for (final e in cafe.hub.eventsAfter(from)!) {
        final scoped = scopeEventFor(e, deviceRole: role);
        if (scoped != null) {
          m.apply(
            HubEvent.fromJson(wire({'kind': 'event', ...scoped.toJson()})),
          );
        }
      }
      return m;
    }

    test('counter device: snapshot + stream equals a fresh snapshot', () {
      final m = follow(DeviceRole.pos, () {
        runCafeFlow(cafe);
        runTwoDayFlow(cafe);
      });
      final fresh = cafe.hub.snapshotFor(DeviceRole.pos);
      expect(m.seq, fresh['seq']);
      expect(byKey(m.toSnapshot()), byKey(fresh));
      // Everything a counter screen needs is there.
      final tables = {for (final e in byKey(fresh).keys) e.split('/').first};
      expect(
        tables,
        containsAll([
          'menu_category',
          'menu_item',
          'dining_table',
          'tax_setting',
          'visit',
          'customer_order',
          'payment',
          'bill_adjustment',
          'staff_member',
        ]),
      );
      expect(m.byId('menu_item', 'item-buna')!.state['price_santim'], 4500);
      expect(m.revisionOf('o1'), cafe.hub.revisionOf('o1'));
      expect(m.revisionOf('nothing'), 0);
    });

    test('a snapshot taken mid-service catches up the same way', () {
      runCafeFlow(cafe);
      final m = follow(DeviceRole.pos, () => runTwoDayFlow(cafe));
      expect(
        byKey(m.toSnapshot()),
        byKey(cafe.hub.snapshotFor(DeviceRole.pos)),
      );
    });

    test('kitchen: orders only, never money; payment phone: nothing', () {
      final m = follow(DeviceRole.kitchen, () {
        runCafeFlow(cafe);
        runTwoDayFlow(cafe);
      });
      final kitchen = cafe.hub.snapshotFor(DeviceRole.kitchen);
      expect(byKey(m.toSnapshot()), byKey(kitchen));
      expect(
        {for (final k in byKey(kitchen).keys) k.split('/').first},
        {'customer_order'},
      );
      expect(hasMoney(wire(kitchen)), isFalse);
      expect(hasMoney(m.toSnapshot()), isFalse);
      final o1 = m.byId('customer_order', 'o1')!.state;
      expect((o1['lines']! as List), hasLength(2));
      expect(
        cafe.hub.snapshotFor(DeviceRole.paymentPhone)['entities'],
        isEmpty,
      );
    });

    test('old events are ignored; a new writer or an unknown entity '
        'needs a new snapshot', () {
      runCafeFlow(cafe);
      final m = HubMirror()
        ..loadSnapshot(wire(cafe.hub.snapshotFor(DeviceRole.pos)));
      final last = cafe.hub.eventsAfter(m.seq - 1)!.single;
      expect(m.apply(last), isFalse);

      HubEvent next(Map<String, Object?> change) => HubEvent.fromJson(
        wire({...last.toJson(), 'seq': m.seq + 1, ...change}),
      );
      expect(
        () => m.apply(next({'writer_generation': 2})),
        throwsA(isA<MirrorReset>()),
      );
      expect(
        () => m.apply(
          next({'type': 'order.served', 'entity_id': 'never-seen', 'data': {}}),
        ),
        throwsA(isA<MirrorReset>()),
      );
      expect(() => HubMirror().apply(last), throwsA(isA<MirrorReset>()));
      expect(
        () => HubMirror().loadSnapshot({'status': 'not_ready'}),
        throwsFormatException,
      );
    });
  });

  group('live link over pinned TLS', () {
    late Directory dir;
    late Hub hub;
    late LanServer server;
    late String pin;
    var n = 0;
    final now = DateTime.utc(2026, 12, 23, 9);

    setUpAll(() async {
      dir = Directory.systemTemp.createTempSync('link_test');
      hub = Hub.open(
        journalPath: '${dir.path}/hub.jsonl',
        hubId: 'hub-a',
        tenantId: tenant,
        branchId: branch,
        devices: [
          device('pos', DeviceRole.pos),
          device('pos2', DeviceRole.pos),
          device('kit', DeviceRole.kitchen),
        ],
        actors: actors,
        clock: () => now,
      );
      final cert = '${dir.path}/c.pem', key = '${dir.path}/k.pem';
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
      pin = pinFromPem(File(cert).readAsStringSync());
      server = await LanServer.start(
        hub,
        address: InternetAddress.loopbackIPv4,
        port: 0,
        tls: SecurityContext()
          ..useCertificateChain(cert)
          ..usePrivateKey(key),
        selfCheckPin: pin,
      );
    });

    tearDownAll(() async {
      await server.close();
      await hub.close();
      dir.deleteSync(recursive: true);
    });

    HubLink link(String deviceId, {String? token}) => HubLink(
      LanClient(
        baseUri: Uri.parse('https://127.0.0.1:${server.port}'),
        deviceToken: token ?? 'token-$deviceId',
        pinSha256: pin,
      ),
      minBackoff: const Duration(milliseconds: 50),
      maxBackoff: const Duration(milliseconds: 200),
    );

    CommandEnvelope cmd(
      HubLink l,
      String type,
      String entity,
      Map<String, Object?> payload, {
      String actor = 'owner',
      String deviceId = 'pos',
    }) => CommandEnvelope(
      commandId: 'link-${n++}',
      tenantId: tenant,
      branchId: branch,
      deviceId: deviceId,
      actorUserId: actor,
      type: type,
      entityId: entity,
      expectedRevision: l.mirror.revisionOf(entity),
      issuedAtDevice: '2026-12-23T09:00:00Z',
      payload: payload,
    );

    Future<void> until(HubLink l, bool Function() done) async {
      if (done()) return;
      await l.changes
          .firstWhere((_) => done())
          .timeout(const Duration(seconds: 10));
    }

    test('goes live with the snapshot and sees its own and others\' '
        'changes', () async {
      final a = link('pos')..start();
      final b = link('pos2')..start();
      await until(a, () => a.state == LinkState.live);
      await until(b, () => b.state == LinkState.live);
      expect(a.snapshots, 1);
      expect(
        a.mirror.rows('staff_member').map((e) => e.id),
        containsAll(['owner', 'w1', 'chef']),
      );

      for (final (type, id, payload) in [
        (
          'tax_setting.set',
          'tax-1',
          {
            'service_bp': 1000,
            'vat_bp': 1500,
            'prices_include_vat': true,
            'effective_from': '2026-01-01T00:00:00.000Z',
          },
        ),
        (
          'menu_category.set',
          'cat-hot',
          {
            'name_en': 'Hot drinks',
            'name_am': 'ትኩስ መጠጦች',
            'sort': 1,
            'active': true,
          },
        ),
        (
          'menu_item.set',
          'item-buna',
          {
            'category_id': 'cat-hot',
            'name_en': 'Buna',
            'name_am': 'ቡና',
            'price_santim': 4500,
            'available': true,
            'sort': 1,
          },
        ),
        (
          'dining_table.set',
          'table-1',
          {'label': 'T1', 'area': 'Inside', 'seats': 4, 'active': true},
        ),
      ]) {
        final r = await a.send(cmd(a, type, id, payload));
        expect(r.status, CommandStatus.ok, reason: r.message);
        await until(a, () => a.mirror.revisionOf(id) == r.revision);
      }
      // The other tablet sees the menu without asking.
      await until(b, () => b.mirror.byId('menu_item', 'item-buna') != null);
      expect(b.mirror.byId('menu_item', 'item-buna')!.state['name_am'], 'ቡና');

      // A price change uses the revision from the mirror.
      final r = await b.send(
        cmd(b, 'menu_item.set', 'item-buna', {
          'category_id': 'cat-hot',
          'name_en': 'Buna',
          'name_am': 'ቡና',
          'price_santim': 5000,
          'available': true,
          'sort': 1,
        }, deviceId: 'pos2'),
      );
      expect(r.status, CommandStatus.ok, reason: r.message);
      await until(
        a,
        () =>
            a.mirror.byId('menu_item', 'item-buna')!.state['price_santim'] ==
            5000,
      );
      expect(
        byKey(a.mirror.toSnapshot()),
        byKey(hub.snapshotFor(DeviceRole.pos)),
      );
      await a.dispose();
      await b.dispose();
    });

    test('stopped while orders come in: catches up from where it stopped, '
        'no new snapshot', () async {
      final a = link('pos')..start();
      await until(a, () => a.state == LinkState.live);
      await a.stop();
      expect(a.state, LinkState.stopped);

      final other = link('pos2')..start();
      await until(other, () => other.state == LinkState.live);
      final opened = await other.send(
        cmd(
          other,
          'visit.open',
          'v1',
          {'table_id': 'table-1'},
          actor: 'w1',
          deviceId: 'pos2',
        ),
      );
      expect(opened.status, CommandStatus.ok, reason: opened.message);
      expect(
        (await other.send(
          cmd(
            other,
            'order.place',
            'o1',
            {
              'visit_id': 'v1',
              'lines': [
                {'item_id': 'item-buna', 'qty': 2},
              ],
            },
            actor: 'w1',
            deviceId: 'pos2',
          ),
        )).status,
        CommandStatus.ok,
      );

      a.start();
      await until(a, () => a.mirror.byId('customer_order', 'o1') != null);
      expect(a.snapshots, 1);
      expect(
        byKey(a.mirror.toSnapshot()),
        byKey(hub.snapshotFor(DeviceRole.pos)),
      );
      await a.dispose();
      await other.dispose();
    });

    test('kitchen link never receives money', () async {
      final k = link('kit')..start();
      await until(k, () => k.mirror.byId('customer_order', 'o1') != null);
      final c = link('pos')..start();
      await until(c, () => c.state == LinkState.live);
      expect(
        (await c.send(
          cmd(c, 'order.place', 'o2', {
            'visit_id': 'v1',
            'lines': [
              {'item_id': 'item-buna', 'qty': 1},
            ],
          }, actor: 'w1'),
        )).status,
        CommandStatus.ok,
      );
      await until(k, () => k.mirror.byId('customer_order', 'o2') != null);
      expect(hasMoney(k.mirror.toSnapshot()), isFalse);
      expect(k.mirror.rows('menu_item'), isEmpty);
      await k.dispose();
      await c.dispose();
    });

    test('unknown device is refused and stops trying', () async {
      final x = link('pos', token: 'not-a-token')..start();
      await until(x, () => x.state == LinkState.refused);
      expect(x.mirror.loaded, isFalse);
      await x.dispose();
    });

    test(
      'revoked while live: the stream closes and the link is refused',
      () async {
        final victim = link('pos2')..start();
        await until(victim, () => victim.state == LinkState.live);
        final owner = link('pos')..start();
        await until(owner, () => owner.state == LinkState.live);
        final r = await owner.send(
          cmd(owner, 'device.revoke', 'pos2', {'device_id': 'pos2'}),
        );
        expect(r.status, CommandStatus.ok, reason: r.message);
        await until(victim, () => victim.state == LinkState.refused);
        await victim.dispose();
        await owner.dispose();
      },
    );

    test('hub not reachable: offline, keeps retrying, stops cleanly', () async {
      final dead = HubLink(
        LanClient(
          baseUri: Uri.parse('https://127.0.0.1:9'),
          deviceToken: 'token-pos',
          pinSha256: pin,
          requestTimeout: const Duration(milliseconds: 300),
        ),
        minBackoff: const Duration(milliseconds: 20),
        maxBackoff: const Duration(milliseconds: 50),
      )..start();
      // Windows takes about 2 s to refuse a closed local port.
      var offline = 0;
      final sub = dead.changes.listen((_) {
        if (dead.state == LinkState.offline) offline++;
      });
      await until(dead, () => offline >= 2);
      expect(dead.mirror.loaded, isFalse);
      await dead.dispose();
      await sub.cancel();
      expect(dead.state, LinkState.stopped);
    });
  });
}
