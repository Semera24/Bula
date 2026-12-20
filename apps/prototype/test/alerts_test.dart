import 'package:bula_prototype/app/alert_sound.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class RecordingSound implements AlertSound {
  final rung = <AlertKind>[];
  final said = <Spoken?>[];
  @override
  Future<void> ring(AlertKind kind, {Spoken? say}) async {
    rung.add(kind);
    said.add(say);
  }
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

  testWidgets('the phone says what happened, in the staff language', (t) async {
    await start(t);
    await openAs(t, 's-tigist', '/kitchen');
    send(t, table: 't5');
    await t.pumpAndSettle();
    expect(sound.said.last?.text, 'New order, table 5');
    expect(sound.said.last?.lang, 'en');

    scope(t).session.toggleLang();
    send(t, table: 't1');
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    expect(sound.said.last?.text, 'አዲስ ትዕዛዝ፣ ጠረጴዛ 1');
    expect(sound.said.last?.lang, 'am');
    expect(sound.said.last?.english, 'New order, table 1');

    // Voice off: the tone still rings, nothing is said.
    scope(t).session.toggleAlertVoice();
    send(t, table: 't3');
    await t.pumpAndSettle();
    expect(sound.rung, hasLength(3));
    expect(sound.said.last, isNull);
  });

  testWidgets('cashier closing the bill rings that table\'s waiter', (t) async {
    await start(t);
    final repo = scope(t).repo;
    // T2 is Abebe's table in the demo data.
    repo.requestBill('t2');
    repo.startPayment('t2', PayMethod.cash);
    await openAs(t, 's-hirut', '/waiter');
    expect(sound.rung, isEmpty, reason: 'not her table');
    await openAs(t, 's-abebe', '/waiter');
    expect(sound.rung, [AlertKind.paid]);
    expect(find.text('Paid · T2'), findsOneWidget);
    expect(sound.said.last?.text, 'Table 2 is paid. The receipt is done.');

    // A matched mobile-money payment does the same.
    repo.seatTable('t3', 2, 's-abebe');
    send(t, table: 't3');
    final p = repo.startPayment('t3', PayMethod.telebirr);
    await t.pumpAndSettle();
    expect(sound.rung.where((k) => k == AlertKind.paid), hasLength(1));
    repo.confirmPayment(p.id);
    await t.pumpAndSettle();
    expect(find.text('Paid · T3'), findsOneWidget);
  });

  testWidgets('a recorded tip rings only that waiter', (t) async {
    await start(t);
    scope(t).repo.addTip('s-abebe', 5000, digital: false);
    await openAs(t, 's-selam', '/waiter');
    expect(sound.rung, isEmpty, reason: 'tips are personal');
    await openAs(t, 's-abebe', '/waiter');
    expect(sound.rung, [AlertKind.tipAdded]);
    expect(find.text('Tip received · 50 ETB'), findsOneWidget);
    expect(sound.said.last?.text, 'You got a tip, 50 birr');
  });
}
