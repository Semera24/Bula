import 'package:bula_prototype/app/access.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/main.dart';
import 'package:bula_prototype/screens/kitchen_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const routes = [
  '/',
  '/demo',
  '/register',
  '/join',
  '/about',
  '/onboarding',
  '/login',
  '/waiter',
  '/pos',
  '/kitchen',
  '/cashier',
  '/tips',
  '/supplies',
  '/owner',
  '/menu',
  '/admin',
];

// Demo staff ids per role (lib/demo/demo_data.dart).
const roleUser = {
  StaffRole.waiter: 's-abebe',
  StaffRole.cashier: 's-meron',
  StaffRole.kitchen: 's-tigist',
  StaffRole.owner: 's-selam',
};

SessionState session(WidgetTester t) =>
    AppScope.of(t.element(find.byType(MaterialApp))).session;

/// The kitchen's first vertical list (lists build only what is on screen;
/// the tablet sidebar is a list too, so look inside the kitchen screen).
final vertical = find
    .descendant(
      of: find.byType(KitchenScreen),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    )
    .first;

NavigatorState nav(WidgetTester t) =>
    t.state<NavigatorState>(find.byType(Navigator).first);

Future<void> start(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const BulaPrototype());
  await t.pumpAndSettle();
}

Future<void> open(WidgetTester t, String route, {Object? arguments}) async {
  nav(t).pushNamedAndRemoveUntil(route, (_) => false, arguments: arguments);
  await t.pumpAndSettle();
}

void main() {
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    for (final lang in const ['en', 'am']) {
      testWidgets(
        'all screens render for the owner at ${size.width}x${size.height} ($lang)',
        (t) async {
          await start(t, size);
          if (lang == 'am') {
            await t.tap(find.text('አማርኛ').first);
            await t.pumpAndSettle();
          }
          session(t).signIn(roleUser[StaffRole.owner]!);
          for (final r in routes) {
            await open(t, r);
            expect(t.takeException(), isNull, reason: r);
            expect(
              find.byKey(const Key('access-denied')),
              findsNothing,
              reason: r,
            );
          }
        },
      );
    }
  }

  testWidgets('signed out: every staff route asks for sign-in', (t) async {
    await start(t, const Size(390, 844));
    for (final r in routeAccess.keys) {
      await open(t, r);
      expect(find.text('Who is working?'), findsOneWidget, reason: r);
    }
  });

  testWidgets('each role is denied the screens it may not open', (t) async {
    await start(t, const Size(1280, 800));
    for (final MapEntry(key: role, value: id) in roleUser.entries) {
      session(t).signIn(id);
      for (final MapEntry(key: r, value: allowed) in routeAccess.entries) {
        await open(t, r);
        expect(t.takeException(), isNull, reason: '$role $r');
        expect(
          find.byKey(const Key('access-denied')),
          allowed.contains(role) ? findsNothing : findsOneWidget,
          reason: '$role on $r',
        );
      }
    }
  });

  testWidgets('waiter sees amounts only for own tables', (t) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-abebe'); // T2 and T5 are Abebe's, T4 is Hirut's
    await open(t, '/waiter');
    expect(find.text('2,761 ETB'), findsOneWidget); // own T2
    expect(find.text('1,122 ETB'), findsNothing); // Hirut's T4
    await t.tap(find.text('T4'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('occupancy-only')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('New order'),
      ),
      findsNothing,
    );
  });

  testWidgets('PIN: no demo PIN shown; 5 wrong tries lock the account', (
    t,
  ) async {
    await start(t, const Size(390, 844));
    await open(t, '/login');
    expect(find.textContaining('1234'), findsNothing);
    await t.tap(find.text('Abebe\nKebede'));
    await t.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      for (final d in ['0', '0', '0', '0']) {
        await t.tap(find.text(d).last);
      }
      await t.pumpAndSettle();
    }
    expect(find.textContaining('Locked for'), findsOneWidget);
    expect(session(t).staffId, isNull);
  });

  testWidgets('correct PIN signs in and lands on the role screen', (t) async {
    await start(t, const Size(1280, 800));
    await open(t, '/login');
    await t.tap(find.text('Tigist\nBekele'));
    await t.pumpAndSettle();
    for (final d in ['7', '5', '3', '1']) {
      await t.tap(find.text(d).last);
    }
    await t.pumpAndSettle();
    expect(session(t).staffId, 's-tigist');
    expect(find.text('Kitchen display'), findsWidgets);
  });

  testWidgets('inactivity locks the session and returns to sign-in', (t) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-meron');
    await open(t, '/cashier');
    await t.pump(const Duration(minutes: 3, seconds: 1));
    await t.pumpAndSettle();
    expect(session(t).staffId, isNull);
    expect(find.text('Who is working?'), findsOneWidget);
  });

  testWidgets('waiter order reaches the kitchen and the kitchen can see it', (
    t,
  ) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-abebe');
    await open(t, '/pos', arguments: 't1');
    await t.tap(find.text('Firfir'));
    await t.tap(find.text('Firfir'));
    await t.pump();
    await t.tap(find.text('Send to kitchen'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sent to kitchen'), findsOneWidget);
    session(t).signIn('s-tigist');
    await open(t, '/kitchen');
    // The newest ticket is last in the "New" column (oldest first).
    await t.scrollUntilVisible(find.text('T1'), 200, scrollable: vertical);
    expect(find.text('T1'), findsWidgets);
  });

  testWidgets('owner admin shows truthful roles, devices and backup state', (
    t,
  ) async {
    await start(t, const Size(1280, 800));
    session(t).signIn(roleUser[StaffRole.owner]!);
    await open(t, '/admin');
    for (final (label, key) in const [
      ('Roles & permissions', 'rbac-table'),
      ('Devices & hub', 'no-devices'),
      ('Backup & recovery', 'backup-never'),
    ]) {
      await t.tap(find.text(label).first);
      await t.pumpAndSettle();
      expect(find.byKey(Key(key)), findsOneWidget, reason: label);
      expect(t.takeException(), isNull, reason: label);
    }
    // Backup screen claims nothing it cannot do.
    expect(find.text('Never'), findsNWidgets(2));
    expect(find.text('Not tested'), findsOneWidget);
  });

  testWidgets('onboarding has no casual hub switch', (t) async {
    await start(t, const Size(390, 844));
    await open(t, '/onboarding');
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('kitchen header counts what is shown; ready waits for waiter', (
    t,
  ) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-tigist');
    await open(t, '/kitchen');
    final repo = AppScope.of(t.element(find.byType(MaterialApp))).repo;
    int n(OrderStatus s) => repo.orders.where((o) => o.status == s).length;
    final active = n(OrderStatus.newOrder) + n(OrderStatus.preparing);
    expect(
      find.text('$active in progress · ${n(OrderStatus.ready)} ready'),
      findsOneWidget,
    );
    // No "Served" action in the kitchen; ready tickets wait for the waiter.
    expect(find.text('Served'), findsNothing);
    expect(
      find.byKey(const Key('waiting-waiter')),
      findsNWidgets(n(OrderStatus.ready)),
    );
  });

  testWidgets('kitchen-reported problem reaches the waiter', (t) async {
    await start(t, const Size(390, 844));
    final repo = AppScope.of(t.element(find.byType(MaterialApp))).repo;
    final o = repo.submitOrder(
      tableId: 't1',
      waiterId: 's-abebe',
      lines: [OrderLine(repo.menu.first, 1)],
    );
    session(t).signIn('s-tigist');
    await open(t, '/kitchen');
    await t.scrollUntilVisible(
      find.byKey(Key('issue-${o.id}-0')),
      200,
      scrollable: vertical,
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('issue-${o.id}-0')));
    await t.pumpAndSettle();
    await t.tap(find.text('Out of stock'));
    await t.pumpAndSettle();
    session(t).signIn('s-abebe');
    await open(t, '/waiter');
    expect(find.byKey(Key('issue-alert-${o.id}')), findsOneWidget);
    expect(find.textContaining('Out of stock'), findsOneWidget);
  });

  testWidgets('cashier bill shows configured rates and no fiscal claim', (
    t,
  ) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-meron');
    await open(t, '/cashier');
    // Open the first table that has a bill.
    await t.tap(find.text('V1').first);
    await t.pumpAndSettle();
    expect(find.text('Service 10%'), findsOneWidget);
    expect(find.text('VAT included 15%'), findsOneWidget);
    expect(find.byKey(const Key('not-fiscal')), findsOneWidget);
  });

  testWidgets('owner changes service charge in Settings', (t) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-selam');
    await open(t, '/admin');
    await t.ensureVisible(find.text('Settings').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Settings').first);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('service-pct')), 'abc');
    await t.tap(find.byKey(const Key('save-tax')));
    await t.pumpAndSettle();
    expect(find.textContaining('Enter a percentage'), findsOneWidget);
    await t.enterText(find.byKey(const Key('service-pct')), '7.5');
    await t.tap(find.byKey(const Key('save-tax')));
    await t.pumpAndSettle();
    final repo = AppScope.of(t.element(find.byType(MaterialApp))).repo;
    expect(repo.taxSettings.serviceBp, 750);
  });

  testWidgets('admin deep link opens a section', (t) async {
    await start(t, const Size(1280, 800));
    session(t).signIn('s-selam');
    await open(t, '/admin?section=backupNav');
    expect(find.byKey(const Key('backup-never')), findsOneWidget);
  });
}
