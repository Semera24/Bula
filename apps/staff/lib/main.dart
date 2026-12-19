import 'package:material_ui/material_ui.dart';

/// Bula staff app (BULA-101 skeleton). Feature screens start in BULA-106
/// after the hub decision; this only proves the project builds and tests.
void main() => runApp(const BulaStaffApp());

class BulaStaffApp extends StatelessWidget {
  const BulaStaffApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    title: 'Bula',
    home: Scaffold(
      body: Center(child: Text('Bula · ቡላ', textAlign: TextAlign.center)),
    ),
  );
}
