// Child process for sqlite_store_test's crash test: commits orders as fast
// as it can and prints "ack <seq>" after each one is durable. The parent
// kills it mid-run and checks that every acknowledged order survived.
import 'dart:io';

import 'package:hub_core/hub_core.dart';

void main(List<String> args) {
  final path = args[0];
  final start = int.parse(args[1]);
  final hub = Hub.open(
    store: SqliteHubStore.open(path),
    hubId: spikeHubId,
    tenantId: spikeTenant,
    branchId: spikeBranch,
    devices: spikeDevices('crash-secret'),
    actors: spikeActors,
  )..recordBoot();
  final dev = hub.deviceForToken(spikeToken('crash-secret', 'dev-lobby'))!;
  for (var i = start; ; i++) {
    final r = hub.handle(
      CommandEnvelope(
        commandId: 'c-$i',
        tenantId: spikeTenant,
        branchId: spikeBranch,
        deviceId: 'dev-lobby',
        actorUserId: 'u-abebe',
        type: 'spike.order_submit',
        entityId: 'o$i',
        expectedRevision: 0,
        issuedAtDevice: '2026-12-19T10:00:00Z',
        payload: {
          'table': 'T1',
          'items': [
            {'name': 'Shiro', 'qty': 1},
          ],
          'total_santim': 100,
        },
      ),
      authDevice: dev,
    );
    if (r.status != CommandStatus.ok) {
      stderr.writeln('unexpected ${r.status}');
      exit(2);
    }
    stdout.writeln('ack ${r.seq} c-$i');
  }
}
