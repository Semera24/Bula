import 'package:bula_staff/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('skeleton app starts', (tester) async {
    await tester.pumpWidget(const BulaStaffApp());
    expect(find.text('Bula · ቡላ'), findsOneWidget);
  });
}
