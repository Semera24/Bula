// Stage 2b: the app in hub mode, as the owner meets it. First start creates
// the café hub and walks through setup; a restart asks for the unlock
// phrase; every refused change is shown. Real encrypted hub in a temp
// folder; made-up data only.
import 'dart:io';

import 'package:bula_prototype/app/alert_sound.dart';
import 'package:bula_prototype/app/hub_boot.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/hub/hub_boot_io.dart';
import 'package:bula_prototype/main.dart';
import 'package:bula_prototype/screens/login_screen.dart';
import 'package:bula_prototype/screens/onboarding_screen.dart';
import 'package:bula_prototype/screens/owner_dashboard_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Quiet implements AlertSound {
  @override
  Future<void> ring(AlertKind kind, {Spoken? say}) async {}
}

const phrase = 'made-up unlock phrase';

/// Remembers what it opened, so a test can reach the repository.
class _Recording implements HubBoot {
  _Recording(this.inner);
  final IoHubBoot inner;
  HubOpened? opened;
  @override
  Future<HubBootState> check() => inner.check();
  @override
  Future<HubOpened> create({
    required String? Function() actor,
    required String ownerName,
    required String pin,
    required String phrase,
    required String cafeName,
    required String area,
  }) async => opened = await inner.create(
    actor: actor,
    ownerName: ownerName,
    pin: pin,
    phrase: phrase,
    cafeName: cafeName,
    area: area,
  );
  @override
  Future<HubOpened?> unlock(
    String phrase, {
    required String? Function() actor,
  }) async => opened = await inner.unlock(phrase, actor: actor);
  @override
  Future<HubOpened> join({
    required String address,
    required String code,
    required String pin,
    required String? Function() actor,
  }) async => opened = await inner.join(
    address: address,
    code: code,
    pin: pin,
    actor: actor,
  );
  @override
  Future<HubOpened> openPaired({required String? Function() actor}) async =>
      opened = await inner.openPaired(actor: actor);
}

/// Lets real work (files, the key isolate) finish, pumping frames, until
/// [f] shows.
Future<void> settle(WidgetTester t, Finder f) async {
  for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump();
  }
  await t.pump(const Duration(milliseconds: 400));
  expect(f, findsWidgets);
}

void main() {
  late Directory dir;
  late _Recording boot;

  setUp(() {
    alertSound = _Quiet();
    dir = Directory.systemTemp.createTempSync('hub_mode_app_test');
    boot = _Recording(IoHubBoot(() async => dir.path, rounds: 1000));
  });

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(BulaPrototype(hubBoot: boot));
    await settle(t, find.byType(Scaffold));
  }

  Future<void> next(WidgetTester t) async {
    await t.tap(find.byKey(const Key('setup-next')));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('first start: create the café, set it up, land on the owner '
      'screen', (t) async {
    await start(t);
    // A new phone first asks: start the café here, or join one.
    expect(find.byKey(const Key('gate-join')), findsOneWidget);
    await t.tap(find.byKey(const Key('gate-hub')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('hub-owner')), findsOneWidget);
    expect(
      find.byKey(const Key('hub-create'), skipOffstage: false),
      findsOneWidget,
    );
    for (final (k, v) in [
      ('hub-owner', 'Made-up Owner'),
      ('hub-cafe', 'Made-up Café'),
      ('hub-area', 'Test area'),
      ('hub-pin', '2580'),
      ('hub-pin2', '2580'),
      ('hub-phrase', phrase),
      ('hub-phrase2', phrase),
    ]) {
      await t.enterText(find.byKey(Key(k)), v);
    }
    await t.ensureVisible(find.byKey(const Key('hub-create')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('hub-create')));
    await settle(t, find.byType(OnboardingScreen));

    await next(t); // business
    await next(t); // tables (the suggested 8 + 5 + 2)
    // Menu: nothing added yet, so it stays.
    await next(t);
    expect(find.text('Add at least one item'), findsOneWidget);
    await t.enterText(find.byKey(const Key('setup-item-name')), 'Buna');
    await t.enterText(find.byKey(const Key('setup-item-price')), '45');
    await t.tap(find.byKey(const Key('setup-item-add')));
    await t.pump();
    expect(find.text('Buna'), findsOneWidget);
    await next(t); // menu
    await next(t); // payments
    await next(t); // staff: finish
    await settle(t, find.byType(OwnerDashboardScreen));
    // A real café's figures are never labelled as demo data (found on the
    // A36, stage 4).
    expect(find.textContaining('demo data'), findsNothing);

    final repo = boot.opened!.repo;
    expect(repo.needsSetup, isFalse);
    expect(repo.tables, hasLength(15));
    expect(repo.menu.single.priceSantim, 4500);
    expect(repo.refusals, isEmpty);
  });

  testWidgets('after a restart the owner unlocks; a wrong phrase is said '
      'plainly', (t) async {
    await t.runAsync(
      () => boot.inner.create(
        actor: () => null,
        ownerName: 'Made-up Owner',
        pin: '2580',
        phrase: phrase,
        cafeName: 'Made-up Café',
        area: 'Test area',
      ),
    );
    await start(t);
    expect(find.byKey(const Key('hub-unlock')), findsOneWidget);

    await t.enterText(
      find.byKey(const Key('hub-unlock-phrase')),
      'not it at all',
    );
    await t.tap(find.byKey(const Key('hub-unlock')));
    await settle(t, find.byKey(const Key('hub-error')));
    expect(find.text('Wrong unlock phrase'), findsOneWidget);

    await t.enterText(find.byKey(const Key('hub-unlock-phrase')), phrase);
    await t.tap(find.byKey(const Key('hub-unlock')));
    // Not set up yet: setup is for the owner, so sign-in comes first.
    await settle(t, find.byType(LoginScreen));
    expect(boot.opened!.repo.needsSetup, isTrue);
  });

  testWidgets('a change the hub refuses is shown with its reason', (t) async {
    await t.runAsync(
      () => boot.inner.create(
        actor: () => null,
        ownerName: 'Made-up Owner',
        pin: '2580',
        phrase: phrase,
        cafeName: 'Made-up Café',
        area: 'Test area',
      ),
    );
    await start(t);
    await t.enterText(find.byKey(const Key('hub-unlock-phrase')), phrase);
    await t.tap(find.byKey(const Key('hub-unlock')));
    await settle(t, find.byType(LoginScreen));

    final o = boot.opened!;
    AppScope.of(t.element(find.byType(LoginScreen))).session.signIn(o.personId);
    o.repo.addTip(o.personId, 1000, digital: false);
    await t.pump();
    expect(find.byKey(const Key('refusal')), findsOneWidget);
    expect(find.textContaining('Not done'), findsOneWidget);
  });
}
