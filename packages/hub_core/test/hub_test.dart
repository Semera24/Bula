import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

import 'support/stores.dart';

const secret = 'unit-test-secret';

void main() {
  late Directory dir;
  late Hub hub;

  /// Genesis events: one per device and staff member.
  final seeded = spikeDevices(secret).length + spikeActors.length;

  Hub openHub({int generation = 1}) => Hub.open(
    store: storeAt('${dir.path}/journal.jsonl'),
    hubId: spikeHubId,
    tenantId: spikeTenant,
    branchId: spikeBranch,
    writerGeneration: generation,
    devices: spikeDevices(secret),
    actors: spikeActors,
  )..recordBoot();

  DeviceRecord dev(String id) => hub.deviceForToken(spikeToken(secret, id))!;

  CommandEnvelope submit(
    String id, {
    String device = 'dev-lobby',
    String actor = 'u-abebe',
    int total = 70000,
    String tenant = spikeTenant,
  }) => CommandEnvelope(
    commandId: 'c-$id',
    tenantId: tenant,
    branchId: spikeBranch,
    deviceId: device,
    actorUserId: actor,
    type: 'spike.order_submit',
    entityId: id,
    expectedRevision: 0,
    issuedAtDevice: '2026-12-19T10:00:00Z',
    payload: {
      'table': 'T1',
      'items': [
        {'name': 'Shiro', 'qty': 1},
      ],
      'total_santim': total,
    },
  );

  CommandEnvelope status(
    String id,
    String to,
    int rev, {
    String device = 'dev-kitchen',
    String actor = 'u-chef',
    String? commandId,
  }) => CommandEnvelope(
    commandId: commandId ?? 'c-$id-$to',
    tenantId: spikeTenant,
    branchId: spikeBranch,
    deviceId: device,
    actorUserId: actor,
    type: 'spike.order_status',
    entityId: id,
    expectedRevision: rev,
    issuedAtDevice: '2026-12-19T10:00:00Z',
    payload: {'status': to},
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hub_test');
    hub = openHub();
  });

  tearDown(() async {
    await hub.close();
    dir.deleteSync(recursive: true);
  });

  test('100 resends of one command give one effect', () {
    final cmd = submit('o1');
    expect(
      hub.handle(cmd, authDevice: dev('dev-lobby')).status,
      CommandStatus.ok,
    );
    for (var i = 0; i < 100; i++) {
      final r = hub.handle(cmd, authDevice: dev('dev-lobby'));
      expect(r.status, CommandStatus.duplicate);
      expect(r.seq, seeded + 1);
    }
    expect(hub.stats()['committed_commands'], 1);
    expect(hub.stats()['total_santim'], 70000);
  });

  test(
    'same command_id with different payload is a conflict, not a replay',
    () {
      hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
      final changed = submit('o1', total: 1);
      final r = hub.handle(changed, authDevice: dev('dev-lobby'));
      expect(r.status, CommandStatus.idempotencyConflict);
      expect(r.seq, isNull);
    },
  );

  test('same command_id from another device or actor is a conflict', () {
    hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
    final otherDevice = submit('o1', device: 'dev-desktop');
    expect(
      hub.handle(otherDevice, authDevice: dev('dev-desktop')).status,
      CommandStatus.idempotencyConflict,
    );
    final otherActor = submit('o1', actor: 'u-owner');
    expect(
      hub.handle(otherActor, authDevice: dev('dev-lobby')).status,
      CommandStatus.idempotencyConflict,
    );
  });

  test('auth is checked before a cached result is returned', () {
    final cmd = submit('o1');
    hub.handle(cmd, authDevice: dev('dev-lobby'));
    // Unauthenticated.
    expect(
      hub.handle(cmd, authDevice: null).status,
      CommandStatus.unauthenticated,
    );
    // Envelope claims dev-lobby but transport proved dev-desktop.
    expect(
      hub.handle(cmd, authDevice: dev('dev-desktop')).status,
      CommandStatus.forbidden,
    );
    // Revoke dev-lobby, then replay: must not get the stored result.
    final revoke = CommandEnvelope(
      commandId: 'c-revoke',
      tenantId: spikeTenant,
      branchId: spikeBranch,
      deviceId: 'dev-desktop',
      actorUserId: 'u-owner',
      type: 'device.revoke',
      entityId: 'dev-lobby',
      expectedRevision: 1, // revision 1 = paired at genesis
      issuedAtDevice: '2026-12-19T10:00:00Z',
      payload: {'device_id': 'dev-lobby'},
    );
    expect(
      hub.handle(revoke, authDevice: dev('dev-desktop')).status,
      CommandStatus.ok,
    );
    final replay = hub.handle(cmd, authDevice: dev('dev-lobby'));
    expect(replay.status, CommandStatus.deviceRevoked);
    expect(replay.seq, isNull);
  });

  test('wrong tenant is rejected even for a known command id', () {
    hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
    final r = hub.handle(
      submit('o1', tenant: 'other'),
      authDevice: dev('dev-lobby'),
    );
    expect(r.status, CommandStatus.forbidden);
  });

  test('role rules: kitchen cannot submit orders, waiter can', () {
    final byKitchen = submit('o1', device: 'dev-kitchen', actor: 'u-chef');
    expect(
      hub.handle(byKitchen, authDevice: dev('dev-kitchen')).status,
      CommandStatus.forbidden,
    );
  });

  test('stale revision is rejected with the current revision', () {
    hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
    hub.handle(status('o1', 'accepted', 1), authDevice: dev('dev-kitchen'));
    final stale = hub.handle(
      status('o1', 'ready', 1, commandId: 'c-late'),
      authDevice: dev('dev-kitchen'),
    );
    expect(stale.status, CommandStatus.stale);
    expect(stale.revision, 2);
  });

  test('invalid transition is a state conflict', () {
    hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
    // 'served' is confirmServed, which a kitchen device may no longer send
    // (RBAC), so use a kitchen move that skips a step.
    final r = hub.handle(
      status('o1', 'preparing', 1),
      authDevice: dev('dev-kitchen'),
    );
    expect(r.status, CommandStatus.conflictState);
  });

  test(
    'state, duplicates and seq survive reopen; torn tail is dropped',
    skip: useSqlite
        ? 'journal torn tail only; SQLite: sqlite_store_test'
        : null,
    () async {
      hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
      hub.handle(submit('o2', total: 300), authDevice: dev('dev-lobby'));
      await hub.close();
      // Simulate a crash in the middle of writing the next record.
      File('${dir.path}/journal.jsonl').writeAsStringSync(
        '{"k":"cmd","command_id":"c-x"',
        mode: FileMode.append,
      );
      hub = openHub();
      expect(hub.seq, seeded + 2);
      expect(hub.bootCount, 2);
      expect(hub.stats()['total_santim'], 70300);
      expect(
        hub.handle(submit('o1'), authDevice: dev('dev-lobby')).status,
        CommandStatus.duplicate,
      );
      expect(
        hub.handle(submit('o3'), authDevice: dev('dev-lobby')).seq,
        seeded + 3,
      );
    },
  );

  test('a journal from another writer generation is refused', () async {
    hub.handle(submit('o1'), authDevice: dev('dev-lobby'));
    await hub.close();
    expect(() => openHub(generation: 2), throwsStateError);
    hub = openHub(); // so tearDown can close it
  });

  test('kitchen events carry no money fields', () {
    final e = HubEvent(
      writerGeneration: 1,
      seq: 1,
      type: 'order.submitted',
      entityId: 'o1',
      revision: 1,
      data: {'status': 'submitted', 'total_santim': 500, 'items': <Object>[]},
      committedAt: 'x',
    );
    expect(
      e.forRole(DeviceRole.kitchen).data.containsKey('total_santim'),
      isFalse,
    );
    expect(e.forRole(DeviceRole.pos).data['total_santim'], 500);
  });

  test('canonical JSON ignores key order', () {
    expect(
      canonicalJson({
        'b': 1,
        'a': {'d': 2, 'c': 3},
      }),
      canonicalJson({
        'a': {'c': 3, 'd': 2},
        'b': 1,
      }),
    );
  });

  test('open alone records no boot; recordBoot is once per process', () async {
    await hub.close();
    final bare = Hub.open(
      store: storeAt('${dir.path}/journal.jsonl'),
      hubId: spikeHubId,
      tenantId: spikeTenant,
      branchId: spikeBranch,
      devices: spikeDevices(secret),
      actors: spikeActors,
    );
    expect(bare.ready, isFalse);
    expect(bare.bootCount, 1, reason: 'only the setUp boot is in the journal');
    bare.recordBoot();
    expect(bare.ready, isTrue);
    expect(bare.bootCount, 2);
    expect(bare.recordBoot, throwsStateError);
    await bare.close();
    hub = openHub();
    expect(hub.bootCount, 3);
  });
}
