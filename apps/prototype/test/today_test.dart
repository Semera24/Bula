import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/demo/demo_store.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/main.dart';
import 'package:bula_prototype/screens/today_screen.dart';
import 'package:bula_prototype/screens/waiter_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppScope scope(WidgetTester t) =>
    AppScope.of(t.element(find.byType(MaterialApp)));

Future<void> openAs(WidgetTester t, String staffId, String route) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const BulaPrototype());
  await t.pumpAndSettle();
  scope(t).session.signIn(staffId);
  t
      .state<NavigatorState>(find.byType(Navigator).first)
      .pushNamedAndRemoveUntil(route, (_) => false);
  await t.pumpAndSettle();
}

void main() {
  group('todayOrders', () {
    final repo = DemoRestaurantStore();
    final abebe = repo.staffById('s-abebe')!;
    final chef = repo.staffById('s-tigist')!;
    final now = DateTime.now();

    test('a waiter gets only their own orders; kitchen gets all', () {
      final mine = todayOrders(repo.orders, abebe, now);
      expect(mine, isNotEmpty);
      expect(mine.every((o) => o.waiterId == 's-abebe'), isTrue);
      final all = todayOrders(repo.orders, chef, now);
      expect(all.length, repo.orders.length);
    });

    test('yesterday\'s orders are gone: the list renews every day', () {
      final tomorrow = now.add(const Duration(days: 1));
      expect(todayOrders(repo.orders, chef, tomorrow), isEmpty);
      final o = repo.orders.first;
      final kept = o.placedAt;
      o.placedAt = now.subtract(const Duration(days: 1));
      expect(todayOrders(repo.orders, chef, now), isNot(contains(o)));
      o.placedAt = kept;
    });

    test('sorts newest, oldest, by table, amount and status', () {
      List<Order> by(TodaySort s) =>
          todayOrders(repo.orders, chef, now, sort: s, tables: repo.tables);
      final newest = by(TodaySort.newest);
      for (var i = 1; i < newest.length; i++) {
        expect(newest[i - 1].placedAt.isBefore(newest[i].placedAt), isFalse);
      }
      expect(by(TodaySort.oldest).first, newest.last);
      final byTable = by(TodaySort.table).map((o) => o.tableId).toList();
      final floor = repo.tables.map((t) => t.id).toList();
      for (var i = 1; i < byTable.length; i++) {
        expect(
          floor.indexOf(byTable[i - 1]) <= floor.indexOf(byTable[i]),
          isTrue,
        );
      }
      final amounts = by(TodaySort.amount)
          .map((o) => BillTotals.of([o]).total)
          .toList();
      expect(amounts, [...amounts]..sort((a, b) => b - a));
      final st = by(TodaySort.status).map((o) => o.status.index).toList();
      expect(st, [...st]..sort());
    });
  });

  test('waiter tables sort by number, urgency and waiting time', () {
    final repo = DemoRestaurantStore();
    final indoor = repo.tables.where((t) => t.area == 'indoor').toList();
    expect(sortTables(indoor, TableSort.number), indoor);
    final urgent = sortTables(indoor, TableSort.status);
    expect(urgent.last.status, TableStatus.free);
    expect(urgent.first.status, isNot(TableStatus.free));
    final waiting = sortTables(indoor, TableSort.waiting);
    expect(
      waiting.first.seatedMinutesAgo,
      indoor
          .where((t) => t.status != TableStatus.free)
          .map((t) => t.seatedMinutesAgo)
          .reduce((a, b) => a > b ? a : b),
    );
  });

  testWidgets('waiter: My day in the footer, own orders with money', (t) async {
    await openAs(t, 's-abebe', '/waiter');
    await t.tap(find.text('My day').last);
    await t.pumpAndSettle();
    expect(find.text('Starts fresh every day at midnight.'), findsOneWidget);
    final repo = scope(t).repo;
    for (final o in repo.orders) {
      expect(
        find.byKey(Key('today-row-${o.id}')),
        o.waiterId == 's-abebe' ? findsOneWidget : findsNothing,
      );
    }
    expect(find.byKey(const Key('today-sort-amount')), findsOneWidget);
    await t.tap(find.byKey(const Key('today-sort-oldest')));
    await t.pumpAndSettle();
    expect(find.textContaining('ETB'), findsWidgets);
  });

  testWidgets('kitchen: whole café, no prices, no amount sort', (t) async {
    await openAs(t, 's-tigist', '/kitchen');
    await t.tap(find.text('My day').last);
    await t.pumpAndSettle();
    expect(find.text('Kitchen today'), findsOneWidget);
    expect(find.byKey(const Key('today-sort-amount')), findsNothing);
    expect(find.textContaining('ETB'), findsNothing);
    expect(find.text('Dishes made'), findsOneWidget);
  });

  testWidgets('cashier cannot open My day', (t) async {
    await openAs(t, 's-meron', '/today');
    expect(find.byType(TodayScreen), findsNothing);
  });
}
