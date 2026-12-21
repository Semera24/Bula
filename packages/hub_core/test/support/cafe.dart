import 'dart:io';

import 'package:hub_core/hub_core.dart';

const tenant = 'tenant-a';
const branch = 'branch-a';

DeviceRecord device(String id, DeviceRole role) => DeviceRecord(
  id: id,
  label: switch (role) {
    DeviceRole.pos => 'Front counter tablet',
    DeviceRole.kitchen => 'Kitchen display',
    DeviceRole.paymentPhone => 'Payment phone',
    _ => id,
  },
  tenantId: tenant,
  branchId: branch,
  role: role,
  tokenHash: Hub.hashToken('token-$id'),
);

/// Names match the prototype's demo staff (Dawit is a waiter there, a
/// manager here, so the manager rules are covered).
const actors = [
  ActorRecord(
    id: 'owner',
    name: 'Selamawit Haile',
    tenantId: tenant,
    roles: {StaffRole.owner},
  ),
  ActorRecord(
    id: 'mgr',
    name: 'Dawit Tesfaye',
    tenantId: tenant,
    roles: {StaffRole.manager},
  ),
  ActorRecord(
    id: 'cash',
    name: 'Meron Girma',
    tenantId: tenant,
    roles: {StaffRole.cashier},
  ),
  ActorRecord(
    id: 'w1',
    name: 'Abebe Kebede',
    tenantId: tenant,
    roles: {StaffRole.waiter},
  ),
  ActorRecord(
    id: 'w2',
    name: 'Hirut Alemu',
    tenantId: tenant,
    roles: {StaffRole.waiter},
  ),
  ActorRecord(
    id: 'chef',
    name: 'Tigist Bekele',
    tenantId: tenant,
    roles: {StaffRole.kitchen},
  ),
];

/// Drives one hub through the café flow. Tracks entity revisions the way a
/// device would (from each result).
class Cafe {
  Cafe(this.dir, {required this.sqlite}) {
    open();
  }

  final Directory dir;
  final bool sqlite;
  late Hub hub;
  final revs = <String, int>{};
  var _n = 0;
  DateTime now = DateTime.utc(2026, 12, 19, 9);

  String get dbPath => '${dir.path}/hub.db';

  void open() {
    hub = Hub.open(
      store: sqlite
          ? SqliteHubStore.open(dbPath)
          : JournalHubStore.open('${dir.path}/hub.jsonl'),
      hubId: 'hub-a',
      tenantId: tenant,
      branchId: branch,
      devices: [
        device('pos', DeviceRole.pos),
        device('kit', DeviceRole.kitchen),
        device('pay', DeviceRole.paymentPhone),
      ],
      actors: actors,
      clock: () => now,
    )..recordBoot();
  }

  Future<void> reopen() async {
    await hub.close();
    open();
  }

  CommandEnvelope cmd(
    String type,
    String entity,
    Map<String, Object?> payload, {
    String actor = 'owner',
    String device = 'pos',
    String? id,
    int? rev,
  }) => CommandEnvelope(
    commandId: id ?? 'c${_n++}',
    tenantId: tenant,
    branchId: branch,
    deviceId: device,
    actorUserId: actor,
    type: type,
    entityId: entity,
    expectedRevision: rev ?? revs[entity] ?? 0,
    issuedAtDevice: '2026-12-19T09:00:00Z',
    payload: payload,
  );

  CommandResult send(
    String type,
    String entity,
    Map<String, Object?> payload, {
    String actor = 'owner',
    String device = 'pos',
    String? id,
  }) =>
      sendCmd(cmd(type, entity, payload, actor: actor, device: device, id: id));

  CommandResult sendCmd(CommandEnvelope c) {
    final r = hub.handle(
      c,
      authDevice: hub.deviceForToken('token-${c.deviceId}'),
    );
    if (r.status == CommandStatus.ok) revs[c.entityId] = r.revision!;
    return r;
  }

  /// Menu with two items, one table, tax 10 % service + 15 % VAT included.
  void setUp() {
    ok(
      send('tax_setting.set', 'tax-1', {
        'service_bp': 1000,
        'vat_bp': 1500,
        'prices_include_vat': true,
        'effective_from': '2026-01-01T00:00:00.000Z',
      }),
    );
    ok(
      send('menu_category.set', 'cat-hot', {
        'name_en': 'Hot drinks',
        'name_am': 'ትኩስ መጠጦች',
        'sort': 1,
        'active': true,
      }),
    );
    ok(
      send('menu_item.set', 'item-buna', {
        'category_id': 'cat-hot',
        'name_en': 'Buna',
        'name_am': 'ቡና',
        'price_santim': 4500,
        'available': true,
        'sort': 1,
      }),
    );
    ok(
      send('menu_item.set', 'item-shai', {
        'category_id': 'cat-hot',
        'name_en': 'Shai',
        'name_am': 'ሻይ',
        'price_santim': 2575,
        'available': true,
        'sort': 2,
      }),
    );
    ok(
      send('dining_table.set', 'table-1', {
        'label': 'T1',
        'area': 'Inside',
        'seats': 4,
        'active': true,
      }),
    );
  }
}

/// Fails (in a test or a tool) unless [r] committed.
void ok(CommandResult r) {
  if (r.status != CommandStatus.ok) {
    throw StateError('expected ok, got ${r.status.name}: ${r.message}');
  }
}

/// A full visit: open, order (2 × buna, 1 × shai), kitchen starts and
/// readies it, served; a second order the kitchen refuses (out of stock);
/// a discount asked for and turned down by the owner; paid by telebirr
/// with a tip, closed. Total 127.33 birr.
void runCafeFlow(Cafe cafe) {
  ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}, actor: 'w1'));
  ok(
    cafe.send('order.place', 'o1', {
      'visit_id': 'v1',
      'lines': [
        {'item_id': 'item-buna', 'qty': 2},
        {'item_id': 'item-shai', 'qty': 1, 'note': 'ስኳር የለም'},
      ],
    }, actor: 'w1'),
  );
  ok(cafe.send('order.start', 'o1', {}, actor: 'chef', device: 'kit'));
  ok(
    cafe.send('order.place', 'o2', {
      'visit_id': 'v1',
      'lines': [
        {'item_id': 'item-shai', 'qty': 1},
      ],
    }, actor: 'w1'),
  );
  ok(
    cafe.send(
      'order.reject',
      'o2',
      {'reason': 'out of shai'},
      actor: 'chef',
      device: 'kit',
    ),
  );
  ok(
    cafe.send('adjustment.request', 'adj1', {
      'visit_id': 'v1',
      'kind': 'discount',
      'amount_santim': 1000,
      'reason': 'regular guest',
    }, actor: 'w1'),
  );
  ok(cafe.send('adjustment.decide', 'adj1', {'approve': false}));
  for (final (line, qty) in [(1, 2), (2, 1)]) {
    ok(
      cafe.send(
        'order.mark_ready',
        'o1',
        {'line_no': line, 'ready_qty': qty},
        actor: 'chef',
        device: 'kit',
      ),
    );
  }
  ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
  ok(
    cafe.send('payment.record', 'p1', {
      'visit_id': 'v1',
      'method': 'telebirr',
      'amount_santim': 12733,
      'tip_santim': 1000,
      'reference': 'TX998877',
    }, actor: 'cash'),
  );
  ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
}

/// After [runCafeFlow] (19 Dec, 12:00 Addis): a late visit on 19 Dec
/// (23:30 Addis) with a cash payment voided and paid again with a tip and a
/// discount left waiting; then just after midnight (20 Dec, 00:30 Addis)
/// another order still in the kitchen, a discount approved and a telebirr
/// part payment. The visit stays open. For the day reports (W3).
void runTwoDayFlow(Cafe cafe) {
  cafe.now = DateTime.utc(2026, 12, 19, 20, 30);
  ok(cafe.send('visit.open', 'v2', {'table_id': 'table-1'}, actor: 'w2'));
  ok(
    cafe.send('order.place', 'o3', {
      'visit_id': 'v2',
      'lines': [
        {'item_id': 'item-buna', 'qty': 3},
      ],
    }, actor: 'w2'),
  );
  ok(
    cafe.send('payment.record', 'p2', {
      'visit_id': 'v2',
      'method': 'cash',
      'amount_santim': 5000,
    }, actor: 'cash'),
  );
  ok(cafe.send('payment.void', 'p2', {'reason': 'wrong table'}));
  ok(
    cafe.send('payment.record', 'p3', {
      'visit_id': 'v2',
      'method': 'cash',
      'amount_santim': 5000,
      'tip_santim': 500,
    }, actor: 'cash'),
  );
  ok(
    cafe.send('adjustment.request', 'adj2', {
      'visit_id': 'v2',
      'kind': 'discount',
      'amount_santim': 500,
      'reason': 'order came late',
    }, actor: 'w2'),
  );
  cafe.now = DateTime.utc(2026, 12, 19, 21, 30);
  ok(
    cafe.send('order.place', 'o4', {
      'visit_id': 'v2',
      'lines': [
        {'item_id': 'item-shai', 'qty': 2},
      ],
    }, actor: 'w2'),
  );
  ok(
    cafe.send('adjustment.request', 'adj3', {
      'visit_id': 'v2',
      'kind': 'discount',
      'amount_santim': 300,
      'reason': 'regular guest',
    }, actor: 'w2'),
  );
  ok(cafe.send('adjustment.decide', 'adj3', {'approve': true}));
  ok(
    cafe.send('payment.record', 'p4', {
      'visit_id': 'v2',
      'method': 'telebirr',
      'amount_santim': 2000,
      'reference': 'TX112233',
    }, actor: 'cash'),
  );
}
