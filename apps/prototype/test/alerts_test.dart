import 'package:bula_prototype/app/alert_sound.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class RecordingSound implements AlertSound {
  final rung = <AlertKind>[];
  @override
  Future<void> ring(AlertKind kind) async => rung.add(kind);
}

late RecordingSound sound;

AppScope scope(WidgetTester t) =>
    AppScope.of(t.element(find.byType(MaterialApp)));

Future<void> start(WidgetTester t, {Size size = const Size(390, 844)}) async {
  sound = RecordingSound();
  alertSound = sound;
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const BulaPrototype());
  await t.pumpAndSettle();
}

Future<void> openAs(WidgetTester t, String staffId, String route) async {
  scope(t).session.signIn(staffId);
  t
      .state<NavigatorState>(find.byType(Navigator).first)
      .pushNamedAndRemoveUntil(route, (_) => false);
  await t.pumpAndSettle();
}

Order send(WidgetTester t, {String waiter = 's-abebe', String table = 't1'}) {
  final repo = scope(t).repo;
  return repo.submitOrder(
    tableId: table,
    waiterId: waiter,
    lines: [OrderLine(repo.menu.first, 1)],
  );
}

void main() {
  testWidgets('a sent order rings the kitchen until it is started', (t) async {
    await start(t);
    await openAs(t, 's-tigist', '/kitchen');
    expect(sound.rung, isEmpty);
    final o = send(t);
    await t.pumpAndSettle();
    expect(sound.rung, [AlertKind.newOrder]);
    expect(find.byKey(const Key('alert-banner-newOrder')), findsOneWidget);
    expect(find.text('New order · T1'), findsOneWidget);

    // Unanswered: rings again after 20 s.
    await t.pump(const Duration(seconds: 21));
    expect(sound.rung, [AlertKind.newOrder, AlertKind.newOrder]);

    // The kitchen starts the order: the alert ends by itself.
    scope(t).repo.advanceOrder(o.id);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('alert-banner-newOrder')), findsNothing);
    await t.pump(const Duration(seconds: 21));
    expect(sound.rung, hasLength(2));
  });

  testWidgets('food ready rings only the waiter who took the order', (t) async {
    await start(t);
    final o = send(t, waiter: 's-abebe');
    final repo = scope(t).repo
      ..advanceOrder(o.id) // preparing
      ..advanceOrder(o.id); // ready
    await openAs(t, 's-hirut', '/waiter');
    expect(sound.rung, isEmpty, reason: 'another waiter');
    await openAs(t, 's-abebe', '/waiter');
    expect(sound.rung, [AlertKind.foodReady]);
    expect(find.text('Food ready · T1'), findsOneWidget);
    // Served: the ring stops.
    repo.advanceOrder(o.id);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('alert-banner-foodReady')), findsNothing);
  });

  testWidgets('bill request rings the cashier; OK answers it', (t) async {
    await start(t, size: const Size(1280, 800));
    await openAs(t, 's-meron', '/cashier');
    scope(t).repo.requestBill('t2');
    await t.pumpAndSettle();
    expect(sound.rung, [AlertKind.billRequested]);
    expect(find.text('Bill requested · T2'), findsOneWidget);
    await t.tap(find.byKey(const Key('alert-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('alert-banner-billRequested')), findsNothing);
    await t.pump(const Duration(seconds: 21));
    expect(sound.rung, hasLength(1));
  });

  testWidgets('a kitchen problem rings the waiter', (t) async {
    await start(t);
    final o = send(t);
    scope(t).repo.reportIssue(o.id, 0, IssueReason.outOfStock);
    await openAs(t, 's-abebe', '/waiter');
    expect(sound.rung.last, AlertKind.kitchenIssue);
    expect(find.text('Kitchen problem · T1'), findsOneWidget);
  });

  testWidgets('sounds off: banner only, no tone', (t) async {
    await start(t);
    await openAs(t, 's-tigist', '/kitchen');
    scope(t).session.toggleAlertSounds();
    send(t);
    await t.pumpAndSettle();
    expect(sound.rung, isEmpty);
    expect(find.byKey(const Key('alert-banner-newOrder')), findsOneWidget);
  });

  testWidgets('rings at most 4 times, and owners hear it on that screen', (
    t,
  ) async {
    await start(t);
    await openAs(t, 's-selam', '/owner');
    send(t);
    await t.pumpAndSettle();
    expect(sound.rung, isEmpty, reason: 'owner on the dashboard');
    await openAs(t, 's-selam', '/kitchen');
    expect(sound.rung, [AlertKind.newOrder]);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(seconds: 21));
    }
    expect(sound.rung, hasLength(4));
  });
}
