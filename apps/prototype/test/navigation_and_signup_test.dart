import 'package:bula_prototype/app/about_info.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/main.dart';
import 'package:bula_prototype/screens/register_screen.dart' show weakPin;
import 'package:bula_prototype/widgets/common.dart' show BulaMark;
import 'package:bula_prototype/widgets/staff_invite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const phone = Size(390, 844);
const tablet = Size(1280, 800);

SessionState session(WidgetTester t) =>
    AppScope.of(t.element(find.byType(MaterialApp))).session;

NavigatorState nav(WidgetTester t) =>
    t.state<NavigatorState>(find.byType(Navigator).first);

Future<void> start(WidgetTester t, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(const BulaPrototype());
  await t.pumpAndSettle();
}

Future<void> open(WidgetTester t, String route) async {
  nav(t).pushNamedAndRemoveUntil(route, (_) => false);
  await t.pumpAndSettle();
}

String? currentRoute(WidgetTester t) {
  String? name;
  nav(t).popUntil((r) {
    name = r.settings.name;
    return true;
  });
  return name;
}

void main() {
  testWidgets('welcome offers sign in, register and invite', (t) async {
    await start(t, phone);
    expect(find.byKey(const Key('welcome-signin')), findsOneWidget);
    expect(find.byKey(const Key('welcome-register')), findsOneWidget);
    expect(find.byKey(const Key('welcome-join')), findsOneWidget);
    await t.tap(find.byKey(const Key('welcome-signin')));
    await t.pumpAndSettle();
    expect(find.text('Who is working?'), findsOneWidget);
  });

  testWidgets('phone: waiter footer holds the main screens', (t) async {
    await start(t, phone);
    session(t).signIn('s-abebe');
    await open(t, '/waiter');
    final footer = find.byKey(const Key('staff-footer'));
    expect(footer, findsOneWidget);
    for (final label in ['Tables', 'New order', 'Tips', 'More']) {
      expect(
        find.descendant(of: footer, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    // Footer switches screens without a back stack.
    await t.tap(find.descendant(of: footer, matching: find.text('Tips')));
    await t.pumpAndSettle();
    expect(currentRoute(t), '/tips');
    expect(nav(t).canPop(), isFalse);
  });

  testWidgets('phone: the menu holds the rest and signs out', (t) async {
    await start(t, phone);
    session(t).signIn('s-selam');
    await open(t, '/owner');
    await t.tap(find.byKey(const Key('open-menu')));
    await t.pumpAndSettle();
    final menu = find.byKey(const Key('staff-menu'));
    expect(menu, findsOneWidget);
    for (final r in [
      '/pos',
      '/today',
      '/tips',
      '/supplies',
      '/admin',
      '/onboarding',
    ]) {
      expect(find.byKey(Key('menu-$r')), findsOneWidget, reason: r);
    }
    // A waiter's menu offers no owner screens.
    await t.scrollUntilVisible(
      find.byKey(const Key('menu-signout')),
      120,
      scrollable: find.descendant(of: menu, matching: find.byType(Scrollable)),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('menu-signout')));
    await t.pumpAndSettle();
    expect(session(t).staffId, isNull);
    expect(find.byKey(const Key('welcome-signin')), findsOneWidget);

    session(t).signIn('s-abebe');
    await open(t, '/waiter');
    await t.tap(find.byKey(const Key('open-menu')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('menu-/admin')), findsNothing);
    expect(find.byKey(const Key('menu-about')), findsOneWidget);
  });

  testWidgets('tablet: sidebar collapses to icons and stays so', (t) async {
    await start(t, tablet);
    session(t).signIn('s-selam');
    await open(t, '/owner');
    final side = find.byKey(const Key('staff-sidebar'));
    expect(side, findsOneWidget);
    expect(find.byKey(const Key('staff-footer')), findsNothing);
    expect(t.getSize(side).width, 264);
    await t.tap(find.byKey(const Key('sidebar-toggle')));
    await t.pumpAndSettle();
    expect(t.getSize(side).width, 76);
    await t.tap(find.byKey(const Key('side-/kitchen')));
    await t.pumpAndSettle();
    expect(currentRoute(t), '/kitchen');
    expect(t.getSize(find.byKey(const Key('staff-sidebar'))).width, 76);
  });

  testWidgets('register checks the form before going on', (t) async {
    await start(t, phone);
    await open(t, '/register');
    Future<void> submit() async {
      await t.ensureVisible(find.byKey(const Key('reg-submit')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('reg-submit')));
      await t.pumpAndSettle();
    }

    await submit();
    expect(find.text('Required'), findsWidgets);
    expect(find.text('Enter an Ethiopian mobile number'), findsOneWidget);
    expect(find.text('Please agree to continue'), findsOneWidget);

    await t.enterText(find.byKey(const Key('reg-name')), 'Selamawit Haile');
    await t.enterText(find.byKey(const Key('reg-phone')), '0911 234 567');
    await t.enterText(find.byKey(const Key('reg-cafe')), 'Selam Café');
    await t.enterText(find.byKey(const Key('reg-city')), 'Addis Ababa');
    await t.enterText(find.byKey(const Key('reg-pin')), '1234');
    await t.enterText(find.byKey(const Key('reg-pin2')), '1234');
    await t.ensureVisible(find.byKey(const Key('reg-agree')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('reg-agree')));
    await submit();
    expect(find.textContaining('not easy to guess'), findsOneWidget);

    await t.enterText(find.byKey(const Key('reg-pin')), '8642');
    await t.enterText(find.byKey(const Key('reg-pin2')), '8641');
    await submit();
    expect(find.text('The PINs do not match'), findsOneWidget);

    await t.enterText(find.byKey(const Key('reg-pin2')), '8642');
    await submit();
    expect(currentRoute(t), '/onboarding');
    expect(find.textContaining('nothing was sent or saved'), findsOneWidget);
  });

  testWidgets('join needs a valid invite code, then goes to sign-in', (
    t,
  ) async {
    await start(t, phone);
    await open(t, '/join');
    await t.enterText(find.byKey(const Key('join-code')), 'AB01IL');
    await t.enterText(find.byKey(const Key('join-pin')), '5829');
    await t.enterText(find.byKey(const Key('join-pin2')), '5829');
    await t.tap(find.byKey(const Key('join-submit')));
    await t.pumpAndSettle();
    expect(find.textContaining('6 letters or digits'), findsOneWidget);
    await t.enterText(find.byKey(const Key('join-code')), 'k7m2qx');
    await t.tap(find.byKey(const Key('join-submit')));
    await t.pumpAndSettle();
    expect(currentRoute(t), '/login');
  });

  testWidgets('about names the developer, company and contact', (t) async {
    await start(t, phone);
    await open(t, '/about');
    expect(find.text(developerName), findsOneWidget);
    expect(find.text(companyName), findsWidgets);
    expect(find.text(contactEmail), findsOneWidget);
  });

  test('weak PINs are refused', () {
    for (final p in ['1234', '4321', '0000', '7777', '0987', '6789', '123']) {
      expect(weakPin(p), isTrue, reason: p);
    }
    for (final p in ['8642', '2580', '1470', '5829']) {
      expect(weakPin(p), isFalse, reason: p);
    }
  });
  testWidgets('the owner adds staff with an invite code the join screen '
      'accepts', (t) async {
    await start(t, tablet);
    session(t).signIn('s-selam'); // the demo owner
    await open(t, '/admin?section=staffNav');
    await t.tap(find.byKey(const Key('add-staff')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('invite-make')));
    await t.pumpAndSettle();
    expect(find.text('Enter their name'), findsOneWidget);
    await t.enterText(find.byKey(const Key('invite-name')), 'Made-up Waiter');
    await t.tap(find.byKey(const Key('invite-make')));
    await t.pumpAndSettle();
    final code = t
        .widget<SelectableText>(find.byKey(const Key('invite-code')))
        .data!;
    expect(code, matches(RegExp(r'^[2-9A-HJKMNP-Z]{6}$')));
    expect(find.text('Made-up Waiter'), findsOneWidget);
    await t.tap(find.byKey(const Key('invite-done')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('invite-code')), findsNothing);

    // That code opens the join screen's door.
    await open(t, '/join');
    await t.enterText(find.byKey(const Key('join-code')), code);
    await t.enterText(find.byKey(const Key('join-pin')), '5829');
    await t.enterText(find.byKey(const Key('join-pin2')), '5829');
    await t.tap(find.byKey(const Key('join-submit')));
    await t.pumpAndSettle();
    expect(currentRoute(t), '/login');
  });

  test('invite codes avoid look-alike characters', () {
    for (var i = 0; i < 200; i++) {
      expect(newInviteCode(), isNot(matches(RegExp('[01OIL]'))));
    }
  });

  testWidgets('phone header: one picture, the signed-in person', (t) async {
    await start(t, phone);
    session(t).signIn('s-abebe');
    await open(t, '/waiter');
    final bar = find.byType(AppBar).first;
    expect(
      find.descendant(of: bar, matching: find.byType(BulaMark)),
      findsNothing,
    );
    expect(find.byKey(const Key('account-menu')), findsOneWidget);
  });
}
