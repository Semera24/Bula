// Stage 2a: the screens' repository on a real hub (in this process).
// Everything goes through RestaurantRepository, as the screens use it;
// the hub decides. Made-up café data only.
import 'dart:io';

import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/hub/hub_port.dart';
import 'package:bula_prototype/hub/hub_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_core/hub_core.dart' as hc;

const tenant = 'tenant-a', branch = 'branch-a';

hc.DeviceRecord device(String id) => hc.DeviceRecord(
  id: id,
  label: 'Counter tablet',
  tenantId: tenant,
  branchId: branch,
  role: hc.DeviceRole.pos,
  tokenHash: hc.Hub.hashToken('token-$id'),
);

const actors = [
  hc.ActorRecord(
    id: 'owner',
    name: 'Made-up Owner',
    tenantId: tenant,
    roles: {hc.StaffRole.owner},
  ),
  hc.ActorRecord(
    id: 'cash',
    name: 'Made-up Cashier',
    tenantId: tenant,
    roles: {hc.StaffRole.cashier},
  ),
  hc.ActorRecord(
    id: 'w1',
    name: 'Made-up Waiter',
    tenantId: tenant,
    roles: {hc.StaffRole.waiter},
  ),
  hc.ActorRecord(
    id: 'chef',
    name: 'Made-up Chef',
    tenantId: tenant,
    roles: {hc.StaffRole.kitchen},
  ),
];

void main() {
  late Directory dir;
  late hc.Hub hub;
  late HubRestaurantStore repo;
  String? who;
  final now = DateTime.utc(2026, 12, 23, 9, 30);
  var n = 0;

  /// Café set-up the screens cannot do yet (menu, tables, tax): straight
  /// hub commands from the owner.
  void seed(String type, String id, Map<String, Object?> payload) {
    final r = hub.handle(
      hc.CommandEnvelope(
        commandId: 'seed-${n++}',
        tenantId: tenant,
        branchId: branch,
        deviceId: 'pos',
        actorUserId: 'owner',
        type: type,
        entityId: id,
        expectedRevision: hub.revisionOf(id),
        issuedAtDevice: now.toIso8601String(),
        payload: payload,
      ),
      authDevice: hub.deviceForToken('token-pos'),
    );
    expect(r.status, hc.CommandStatus.ok, reason: r.message);
  }

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hub_store_test');
    hub = hc.Hub.open(
      journalPath: '${dir.path}/hub.jsonl',
      hubId: 'hub-a',
      tenantId: tenant,
      branchId: branch,
      devices: [device('pos')],
      actors: actors,
      clock: () => now,
    )..recordBoot();
    seed('tax_setting.set', 'tax-1', {
      'service_bp': 1000,
      'vat_bp': 1500,
      'prices_include_vat': true,
      'effective_from': '2026-01-01T00:00:00.000Z',
    });
    seed('menu_category.set', 'cat-food', {
      'name_en': 'Food',
      'name_am': 'ምግብ',
      'sort': 2,
      'active': true,
    });
    seed('menu_category.set', 'cat-hot', {
      'name_en': 'Hot drinks',
      'name_am': 'ትኩስ መጠጦች',
      'sort': 1,
      'active': true,
    });
    for (final (id, cat, en, am, price) in [
      ('item-buna', 'cat-hot', 'Buna', 'ቡና', 4500),
      ('item-shai', 'cat-hot', 'Shai', 'ሻይ', 2575),
      ('item-tibs', 'cat-food', 'Tibs', 'ጥብስ', 38000),
    ]) {
      seed('menu_item.set', id, {
        'category_id': cat,
        'name_en': en,
        'name_am': am,
        'price_santim': price,
        'available': true,
        'sort': n,
      });
    }
    for (final (id, label, area) in [
      ('t1', 'T1', 'Inside'),
      ('t2', 'T2', 'Terrace'),
    ]) {
      seed('dining_table.set', id, {
        'label': label,
        'area': area,
        'seats': 4,
        'active': true,
      });
    }
    who = null;
    repo = HubRestaurantStore(
      port: LocalHubPort(hub, device('pos'), clock: () => now),
      actor: () => who,
      restaurantName: 'Made-up Café',
      restaurantArea: const Bilingual('Test area', 'የሙከራ ሰፈር'),
      verifyPin: (id, pin) => pin == '1234',
    );
  });

  tearDown(() async {
    repo.dispose();
    await hub.close();
    dir.deleteSync(recursive: true);
  });

  test('reads the café from the hub', () {
    expect(repo.categories.map((c) => c.name.en), ['Hot drinks', 'Food']);
    expect(repo.menu.map((m) => m.priceSantim), [4500, 2575, 38000]);
    expect(repo.menu.first.art, DishArt.coffee);
    expect(repo.tables.map((t) => t.status), [
      TableStatus.free,
      TableStatus.free,
    ]);
    expect(repo.areas, ['Inside', 'Terrace']);
    expect(
      {for (final s in repo.staff) s.id: s.role},
      {
        'owner': StaffRole.owner,
        'cash': StaffRole.cashier,
        'w1': StaffRole.waiter,
        'chef': StaffRole.kitchen,
      },
    );
    expect(repo.staffById('w1')!.initials, 'MW');
    expect(repo.taxSettings.serviceBp, 1000);
    expect(repo.stock, isEmpty);
    expect(repo.expenses, isEmpty);
  });

  test(
    'a whole table: seat, order, kitchen, serve, bill, cash in two parts',
    () async {
      who = 'w1';
      repo.seatTable('t1', 3, 'w1');
      expect(repo.tableById('t1').status, TableStatus.seated);
      expect(repo.tableById('t1').guests, 3);
      expect(repo.tableById('t1').waiterId, 'w1');

      final menu = {for (final m in repo.menu) m.id: m};
      final order = repo.submitOrder(
        tableId: 't1',
        waiterId: 'w1',
        lines: [
          OrderLine(menu['item-buna']!, 2),
          OrderLine(menu['item-shai']!, 1, note: 'ስኳር የለም'),
        ],
      );
      expect(order.status, OrderStatus.newOrder);
      expect(order.number, 1);
      expect(order.lines[1].note, 'ስኳር የለም');
      expect(repo.tableById('t1').status, TableStatus.ordered);
      await flush();
      expect(
        repo.alerts.where(
          (a) => a.kind == AlertKind.newOrder && !a.acknowledged,
        ),
        hasLength(1),
      );

      // The screens' total equals the hub's own total for the order.
      final hubTotal = hub.domainView.stateOf(order.id)!['total_santim'];
      expect(repo.billFor('t1').total, hubTotal);
      expect(repo.dueFor('t1'), hubTotal);

      who = 'chef';
      repo.advanceOrder(order.id); // start
      expect(repo.orders.single.status, OrderStatus.preparing);
      repo
        ..markLineReady(order.id, 0)
        ..markLineReady(order.id, 0);
      expect(repo.orders.single.lines[0].readyQty, 2);
      expect(repo.orders.single.status, OrderStatus.preparing);
      repo.markLineReady(order.id, 1);
      expect(repo.orders.single.status, OrderStatus.ready);
      expect(repo.tableById('t1').status, TableStatus.ready);
      await flush();
      final ready = repo.alerts.where(
        (a) => a.kind == AlertKind.foodReady && !a.acknowledged,
      );
      expect(ready.single.staffId, 'w1');
      expect(
        repo.alerts.where(
          (a) => a.kind == AlertKind.newOrder && !a.acknowledged,
        ),
        isEmpty,
      );

      who = 'w1';
      repo
        ..advanceOrder(order.id) // served
        ..requestBill('t1');
      expect(repo.orders.single.status, OrderStatus.served);
      expect(repo.tableById('t1').status, TableStatus.billRequested);
      await flush();
      expect(
        repo.alerts.where(
          (a) => a.kind == AlertKind.billRequested && !a.acknowledged,
        ),
        hasLength(1),
      );

      who = 'cash';
      final due = repo.dueFor('t1');
      final first = repo.startPayment('t1', PayMethod.cash, amountSantim: 5000);
      expect(first.state, MatchState.matched);
      expect(repo.paidFor('t1'), 5000);
      expect(repo.tableById('t1').status, TableStatus.billRequested);
      repo.startPayment('t1', PayMethod.cash);
      await flush();
      expect(repo.tableById('t1').status, TableStatus.free);
      expect(repo.ordersForTable('t1'), isEmpty);
      expect(repo.orders.single.status, OrderStatus.paid);
      expect(
        repo.payments.map((p) => p.amountSantim).fold(0, (a, b) => a + b),
        due,
      );
      expect(repo.payments.every((p) => p.closed), isTrue);
      expect(
        repo.alerts.where((a) => a.kind == AlertKind.paid && !a.acknowledged),
        hasLength(1),
      );
      expect(repo.refusals, isEmpty);
    },
  );

  test('taking food off and discounts: the waiter asks, the owner decides; '
      'the owner\'s own discount is approved at once', () async {
    who = 'w1';
    final menu = {for (final m in repo.menu) m.id: m};
    final o = repo.submitOrder(
      tableId: 't2',
      waiterId: 'w1',
      lines: [OrderLine(menu['item-tibs']!, 2)],
    );
    final before = repo.dueFor('t2');
    final a = repo.requestAdjustment(
      tableId: 't2',
      kind: AdjustmentKind.lineVoid,
      reason: 'sent back',
      requestedBy: 'w1',
      orderId: o.id,
      lineIndex: 0,
    )!;
    expect(a.status, AdjustmentStatus.pending);
    expect(repo.pendingAdjustments, hasLength(1));
    await flush();
    expect(
      repo.alerts.where(
        (x) => x.kind == AlertKind.approvalNeeded && !x.acknowledged,
      ),
      hasLength(1),
    );
    // The waiter cannot approve.
    expect(repo.decideAdjustment(a.id, approve: true, by: 'w1'), isFalse);
    expect(repo.refusals.last.action, 'Approve');

    who = 'owner';
    expect(repo.decideAdjustment(a.id, approve: true, by: 'owner'), isTrue);
    expect(repo.dueFor('t2'), before - a.amountSantim);
    await flush();
    expect(
      repo.alerts.where(
        (x) => x.kind == AlertKind.approvalNeeded && !x.acknowledged,
      ),
      isEmpty,
    );

    final d = repo.requestAdjustment(
      tableId: 't2',
      kind: AdjustmentKind.discount,
      reason: 'regular',
      requestedBy: 'owner',
      amountSantim: 1000,
    )!;
    expect(d.status, AdjustmentStatus.approved);
    expect(repo.dueFor('t2'), before - a.amountSantim - 1000);
    // More than the bill is refused.
    expect(
      repo.requestAdjustment(
        tableId: 't2',
        kind: AdjustmentKind.discount,
        reason: 'too much',
        requestedBy: 'owner',
        amountSantim: before * 2,
      ),
      isNull,
    );
  });

  test('kitchen refuses and reports; the waiter hears it', () async {
    who = 'w1';
    final menu = {for (final m in repo.menu) m.id: m};
    final o = repo.submitOrder(
      tableId: 't1',
      waiterId: 'w1',
      lines: [OrderLine(menu['item-buna']!, 1)],
    );
    who = 'chef';
    repo.reportIssue(o.id, 0, IssueReason.outOfStock);
    expect(repo.orders.single.lines.single.issue, IssueReason.outOfStock);
    await flush();
    final issue = repo.alerts.singleWhere(
      (a) => a.kind == AlertKind.kitchenIssue,
    );
    expect(issue.staffId, 'w1');
    expect(issue.acknowledged, isFalse);
    repo.rejectOrder(o.id, 'no coffee left');
    expect(repo.orders.single.status, OrderStatus.cancelled);
    expect(repo.orders.single.cancelReason, 'no coffee left');
    expect(repo.ordersForTable('t1'), isEmpty);
    expect(repo.tableById('t1').status, TableStatus.seated);
    await flush();
    // Refusing the ticket ends its other alerts (as in the demo).
    final heard = {
      for (final a in repo.alerts.where((a) => !a.acknowledged)) a.kind,
    };
    expect(heard, {AlertKind.orderRejected});
  });

  test('menu and tax changes go through the hub, with its permissions', () {
    who = 'w1';
    repo.setItemPrice('item-buna', 9999);
    expect(repo.menu.first.priceSantim, 4500);
    expect(repo.refusals.single.action, 'Menu');

    who = 'owner';
    repo
      ..setItemPrice('item-buna', 5000)
      ..setItemAvailable('item-shai', false);
    expect(repo.menu.first.priceSantim, 5000);
    expect(repo.menu[1].available, isFalse);

    who = 'w1';
    final menu = {for (final m in repo.menu) m.id: m};
    repo.submitOrder(
      tableId: 't1',
      waiterId: 'w1',
      lines: [OrderLine(menu['item-shai']!, 1)],
    );
    expect(repo.refusals.last.message, contains('not available'));

    who = 'owner';
    repo.setTaxSettings(
      TaxSettings(
        serviceBp: 500,
        vatBp: 1500,
        pricesIncludeVat: true,
        effectiveFrom: now,
      ),
    );
    expect(repo.taxSettings.serviceBp, 500);
  });

  test('not on the hub yet: refused with a reason, nothing recorded', () {
    who = 'w1';
    final menu = {for (final m in repo.menu) m.id: m};
    repo.submitOrder(
      tableId: 't1',
      waiterId: 'w1',
      lines: [OrderLine(menu['item-buna']!, 1)],
    );
    who = 'cash';
    final p = repo.startPayment('t1', PayMethod.telebirr);
    expect(p.state, MatchState.needsReview);
    expect(repo.payments, isEmpty);
    expect(repo.paidFor('t1'), 0);
    repo
      ..addTip('w1', 1000, digital: false)
      ..payOutTip('w1')
      ..receiveStock('x', 1)
      ..confirmPayment(p.id);
    expect(repo.refusals.map((r) => r.action), [
      'Payment',
      'Tip',
      'Tip',
      'Supplies',
      'Payment',
    ]);
    who = null;
    repo.requestBill('t1');
    expect(repo.refusals.last.message, 'Sign in first.');
  });

  test('PIN: checked on this device, locked after 5 wrong tries', () {
    expect(repo.checkPin('w1', '1234').ok, isTrue);
    for (var i = 4; i > 0; i--) {
      expect(repo.checkPin('w1', '0000').attemptsLeft, i);
    }
    expect(repo.checkPin('w1', '0000').lockedFor, const Duration(seconds: 30));
    expect(repo.checkPin('w1', '1234').ok, isFalse);
    expect(repo.checkPin('nobody', '1234').ok, isFalse);
  });
}
