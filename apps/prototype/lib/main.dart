// BULA-103 interactive UI prototype. Mock data only (lib/demo/); screens use
// the RestaurantRepository interface (lib/domain/) so real data can replace
// the demo store later without changing the screens.
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'app/scope.dart';
import 'app/theme.dart';
import 'demo/demo_store.dart';
import 'screens/admin_web_screen.dart';
import 'screens/cashier_screen.dart';
import 'screens/kitchen_screen.dart';
import 'screens/launcher_screen.dart';
import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/owner_dashboard_screen.dart';
import 'screens/pos_screen.dart';
import 'screens/qr_menu_screen.dart';
import 'screens/supplies_screen.dart';
import 'screens/tips_screen.dart';
import 'screens/waiter_screen.dart';

void main() => runApp(const BulaPrototype());

class BulaPrototype extends StatefulWidget {
  const BulaPrototype({super.key});
  @override
  State<BulaPrototype> createState() => _BulaPrototypeState();
}

class _BulaPrototypeState extends State<BulaPrototype> {
  // The only place the demo store is created. Swap here for the hub client.
  final repo = DemoRestaurantStore();
  // Deep links (web hash URL, or Android `--es route`) may carry ?lang=am.
  final session = SessionState()
    ..lang =
        Uri.parse(WidgetsBinding.instance.platformDispatcher.defaultRouteName)
                .queryParameters['lang'] ==
            'am'
        ? 'am'
        : 'en';

  static final Map<String, WidgetBuilder> routes = {
    '/': (_) => const LauncherScreen(),
    '/onboarding': (_) => const OnboardingScreen(),
    '/login': (_) => const LoginScreen(),
    '/waiter': (_) => const WaiterScreen(),
    '/pos': (_) => const PosScreen(),
    '/kitchen': (_) => const KitchenScreen(),
    '/cashier': (_) => const CashierScreen(),
    '/tips': (_) => const TipsScreen(),
    '/supplies': (_) => const SuppliesScreen(),
    '/owner': (_) => const OwnerDashboardScreen(),
    '/menu': (_) => const QrMenuScreen(),
    '/admin': (_) => const AdminWebScreen(),
  };

  @override
  Widget build(BuildContext context) => AppScope(
    repo: repo,
    session: session,
    child: ListenableBuilder(
      listenable: session,
      builder: (context, _) => MaterialApp(
        title: 'Bula',
        debugShowCheckedModeBanner: false,
        theme: bulaTheme(),
        locale: Locale(session.lang),
        supportedLocales: const [Locale('en'), Locale('am')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        onGenerateRoute: (s) {
          final uri = Uri.parse(s.name ?? '/');
          final b = routes[uri.path] ?? routes['/']!;
          return MaterialPageRoute<void>(builder: b, settings: s);
        },
      ),
    ),
  );
}
