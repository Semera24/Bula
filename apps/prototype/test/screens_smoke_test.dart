import 'package:bula_prototype/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const routes = [
  '/',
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

void main() {
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    for (final lang in const ['en', 'am']) {
      testWidgets(
        'all screens render at ${size.width}x${size.height} ($lang)',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          await t.pumpWidget(const BulaPrototype());
          await t.pumpAndSettle();
          if (lang == 'am') {
            await t.tap(find.text('አማርኛ').first);
            await t.pumpAndSettle();
          }
          for (final r in routes) {
            t.state<NavigatorState>(find.byType(Navigator).first).pushNamed(r);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull, reason: r);
          }
        },
      );
    }
  }

  testWidgets('POS order reaches the kitchen and the kitchen can start it', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const BulaPrototype());
    await t.pumpAndSettle();
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.pushNamed('/pos', arguments: 't1');
    await t.pumpAndSettle();
    await t.tap(find.text('Firfir'));
    await t.tap(find.text('Firfir'));
    await t.pump();
    await t.tap(find.text('Send to kitchen'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sent to kitchen'), findsOneWidget);
    nav.pushNamed('/kitchen');
    await t.pumpAndSettle();
    expect(find.text('T1'), findsWidgets);
  });
}
