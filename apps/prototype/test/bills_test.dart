// Phase 2 in the app: kitchen refusal, bill adjustments with the owner's
// approval, split payments and the internal receipt. Same rules as the
// hub (packages/hub_core test/phase2_test.dart).
import 'package:bula_prototype/app/alert_sound.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/demo/demo_store.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/main.dart';
import 'package:bula_prototype/screens/cashier_screen.dart';
import 'package:bula_prototype/widgets/bill_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Quiet implements AlertSound {
  @override
  Future<void> ring(AlertKind kind, {Spoken? say}) async {}
}

AppScope scope(WidgetTester t) =>
    AppScope.of(t.element(find.byType(MaterialApp)));

Future<void> openAs(
  WidgetTester t,
  String staffId,
  String route, {
  Size size = const Size(1280, 800),
  bool fresh = true,
}) async {
  if (fresh) {
    alertSound = _Quiet();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const BulaPrototype());
    await t.pumpAndSettle();
  }
  scope(t).session.signIn(staffId);
  t
      .state<NavigatorState>(find.byType(Navigator).first)
      .pushNamedAndRemoveUntil(route, (_) => false);
  await t.pumpAndSettle();
}

/// Scrolls the cashier's bill panel until [key] is built and on screen.
Future<void> reveal(WidgetTester t, Key key) async {
  await t.scrollUntilVisible(
    find.byKey(key),
    150,
    scrollable: find
        .ancestor(
          of: find.byKey(const Key('not-fiscal')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await t.pumpAndSettle();
}

void main() {
  group('demo store follows the hub rules', () {
    late DemoRestaurantStore repo;
    Order send(String table, List<(String, int)> items) {
      repo.seatTable(table, 2, 's-abebe');
      return repo.submitOrder(
        tableId: table,
        waiterId: 's-abebe',
        lines: [
          for (final (id, q) in items)
            OrderLine(repo.menu.firstWhere((m) => m.id == id), q),
        ],
      );
    }

    setUp(() => repo = DemoRestaurantStore());

    test('kitchen refuses: off the bill, the waiter is told', () {
      final a = send('t1', [('m-shiro', 1)]);
      final b = send('t1', [('m-tibs', 1)]);
      final before = repo.dueFor('t1');
      repo.rejectOrder(b.id, 'Out of stock');
      expect(b.status, OrderStatus.cancelled);
      expect(b.cancelReason, 'Out of stock');
      expect(repo.dueFor('t1'), before - BillTotals.of([b]).total);
      final alert = repo.alerts.last;
      expect((alert.kind, alert.staffId), (AlertKind.orderRejected, 's-abebe'));
      // Ready food is not refused.
      repo
        ..advanceOrder(a.id)
        ..advanceOrder(a.id);
      repo.rejectOrder(a.id, 'x');
      expect(a.status, OrderStatus.ready);
    });

    test('taking food off waits for the owner; then lowers the bill', () {
      final o = send('t1', [('m-shiro', 2), ('m-tibs', 1)]);
      final total = repo.dueFor('t1');
      final adj = repo.requestAdjustment(
        tableId: 't1',
        kind: AdjustmentKind.lineVoid,
        reason: 'Returned by guest',
        requestedBy: 's-meron',
        orderId: o.id,
        lineIndex: 0,
      )!;
      expect(adj.status, AdjustmentStatus.pending);
      expect(repo.dueFor('t1'), total, reason: 'pending changes nothing');
      expect(repo.alerts.last.kind, AlertKind.approvalNeeded);
      // Only two portions exist: asking for two more is refused.
      expect(
        repo.requestAdjustment(
          tableId: 't1',
          kind: AdjustmentKind.lineVoid,
          reason: 'x',
          requestedBy: 's-meron',
          orderId: o.id,
          lineIndex: 0,
          qty: 2,
        ),
        isNull,
      );
      // A cashier cannot approve.
      expect(
        repo.decideAdjustment(adj.id, approve: true, by: 's-meron'),
        isFalse,
      );
      expect(
        repo.decideAdjustment(adj.id, approve: true, by: 's-selam'),
        isTrue,
      );
      final shiro = o.lines[0].item.priceSantim;
      expect(repo.dueFor('t1'), total - orderShareSantim(o, shiro));
      expect(repo.alerts.last.acknowledged, isTrue, reason: 'answered');
    });

    test('the owner\'s own discount is approved at once', () {
      send('t1', [('m-tibs', 2)]);
      final total = repo.dueFor('t1');
      final d = repo.requestAdjustment(
        tableId: 't1',
        kind: AdjustmentKind.discount,
        reason: 'Regular guest',
        requestedBy: 's-selam',
        amountSantim: 1000,
      )!;
      expect(d.status, AdjustmentStatus.approved);
      expect(repo.dueFor('t1'), total - 1000);
      // Never more than what is left to pay.
      expect(
        repo.requestAdjustment(
          tableId: 't1',
          kind: AdjustmentKind.discount,
          reason: 'x',
          requestedBy: 's-selam',
          amountSantim: total,
        ),
        isNull,
      );
    });

    test('split bill: cash part, then telebirr; closes on the last', () {
      send('t1', [('m-tibs', 2)]);
      final total = repo.dueFor('t1');
      repo.startPayment('t1', PayMethod.cash, amountSantim: 10000);
      expect(repo.paidFor('t1'), 10000);
      expect(repo.tableById('t1').status, isNot(TableStatus.free));
      final p = repo.startPayment('t1', PayMethod.telebirr);
      expect(p.amountSantim, total - 10000, reason: 'the rest by default');
      expect(repo.tableById('t1').status, isNot(TableStatus.free));
      repo.confirmPayment(p.id);
      expect(repo.tableById('t1').status, TableStatus.free);
      expect(repo.paidFor('t1'), 0, reason: 'a new bill starts empty');
    });

    test('a pending request keeps the bill open until decided', () {
      final o = send('t1', [('m-tibs', 1), ('m-shiro', 1)]);
      repo.requestAdjustment(
        tableId: 't1',
        kind: AdjustmentKind.lineVoid,
        reason: 'Cold',
        requestedBy: 's-abebe',
        orderId: o.id,
        lineIndex: 1,
      );
      final rest =
          repo.dueFor('t1') - orderShareSantim(o, o.lines[1].item.priceSantim);
      repo.startPayment('t1', PayMethod.cash, amountSantim: rest);
      expect(repo.tableById('t1').status, isNot(TableStatus.free));
      final adj = repo.pendingAdjustments.single;
      expect(
        repo.decideAdjustment(adj.id, approve: true, by: 's-selam'),
        isTrue,
      );
      expect(repo.tableById('t1').status, TableStatus.free);
    });
  });

  test('typed birr amounts become santim', () {
    expect(parseBirr('120'), 12000);
    expect(parseBirr('120.5'), 12050);
    expect(parseBirr('120,25'), 12025);
    expect(parseBirr('abc'), isNull);
    expect(parseBirr('1.234'), isNull);
  });

  testWidgets('kitchen: refuse a ticket with a reason', (t) async {
    await openAs(t, 's-tigist', '/kitchen');
    final repo = scope(t).repo;
    final o = repo.orders.firstWhere((x) => x.status == OrderStatus.newOrder);
    await t.ensureVisible(find.byKey(Key('refuse-${o.id}')));
    await t.tap(find.byKey(Key('refuse-${o.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('refuse-reason-refuseOut')));
    await t.pumpAndSettle();
    expect(o.status, OrderStatus.cancelled);
    expect(o.cancelReason, 'Out of stock');
    expect(find.byKey(Key('refuse-${o.id}')), findsNothing);
  });

  testWidgets('cashier asks, owner approves, bill goes down', (t) async {
    await openAs(t, 's-meron', '/cashier');
    final repo = scope(t).repo;
    await t.tap(find.text('V1').first);
    await t.pumpAndSettle();
    final order = repo.ordersForTable('v1').first;
    final before = repo.dueFor('v1');
    await t.tap(find.byKey(Key('remove-${order.id}-0')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('remove-reason-reasonReturned')));
    await t.pumpAndSettle();
    expect(find.text('Sent to the owner for approval'), findsOneWidget);
    expect(find.text('Approve'), findsNothing, reason: 'cashier');
    expect(repo.dueFor('v1'), before);

    await openAs(t, 's-selam', '/owner', fresh: false);
    expect(find.byKey(const Key('alert-banner-approvalNeeded')), findsOne);
    final adj = repo.pendingAdjustments.single;
    await t.ensureVisible(find.byKey(Key('adj-approve-${adj.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('adj-approve-${adj.id}')));
    await t.pumpAndSettle();
    expect(repo.dueFor('v1'), before - adj.amountSantim);
    expect(find.byKey(const Key('alert-banner-approvalNeeded')), findsNothing);
  });

  testWidgets('cashier takes half in cash, then the rest; receipt', (t) async {
    await openAs(t, 's-meron', '/cashier');
    final repo = scope(t).repo;
    await t.tap(find.text('T2').first);
    await t.pumpAndSettle();
    final due = repo.dueFor('t2');
    await t.tap(find.byKey(const Key('bill-receipt')));
    await t.pumpAndSettle();
    final shown = find.byKey(const Key('receipt-text'));
    expect(
      find.descendant(of: shown, matching: find.text('Not a fiscal receipt.')),
      findsOneWidget,
    );
    final text = receiptTextFor(t.element(shown), 't2');
    expect(text, contains('Not a fiscal receipt.'));
    expect(text, contains('Doro Wat'));
    for (final line in text.split('\n')) {
      expect(line.length, lessThanOrEqualTo(32), reason: line);
    }
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();

    await reveal(t, const Key('pay-half'));
    await t.tap(find.byKey(const Key('pay-half')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cash').last);
    await t.pumpAndSettle();
    await reveal(t, const Key('take-payment'));
    await t.tap(find.byKey(const Key('take-payment')));
    await t.pumpAndSettle();
    expect(repo.paidFor('t2'), due ~/ 2);
    expect(find.byKey(const Key('bill-balance')), findsOneWidget);
    expect(find.text('Part paid. Take the rest when ready.'), findsOneWidget);
    // The message goes after a few seconds.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await reveal(t, const Key('take-payment'));
    await t.tap(find.byKey(const Key('take-payment')));
    await t.pumpAndSettle();
    expect(repo.tableById('t2').status, TableStatus.free);
    expect(find.text('Paid'), findsWidgets);
  });
}
