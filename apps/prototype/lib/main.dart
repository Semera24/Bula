// BULA-103 interactive UI prototype. Mock data only (lib/demo/); screens use
// the RestaurantRepository interface (lib/domain/) so real data can replace
// the demo store later without changing the screens.
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'app/access.dart';
import 'app/scope.dart';
import 'app/theme.dart';
import 'demo/demo_store.dart';
import 'screens/about_screen.dart';
import 'screens/access_denied_screen.dart';
import 'screens/admin_web_screen.dart';
import 'screens/cashier_screen.dart';
import 'screens/kitchen_screen.dart';
import 'screens/launcher_screen.dart';
import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/owner_dashboard_screen.dart';
import 'screens/pos_screen.dart';
import 'screens/qr_menu_screen.dart';
import 'screens/register_screen.dart';
import 'screens/supplies_screen.dart';
import 'screens/tips_screen.dart';
import 'screens/today_screen.dart';
import 'screens/waiter_screen.dart';
import 'screens/welcome_screen.dart';
import 'widgets/staff_shell.dart';

void main() => runApp(const BulaPrototype());

class BulaPrototype extends StatefulWidget {
  const BulaPrototype({super.key});
  @override
  State<BulaPrototype> createState() => _BulaPrototypeState();
}

class _BulaPrototypeState extends State<BulaPrototype> {
  // The only place the demo store is created. Swap here for the hub client.
  final repo = DemoRestaurantStore();
  final navigatorKey = GlobalKey<NavigatorState>();
  late final SessionState session = _startSession();

  // Deep links (web hash URL, or Android `--es route`) may carry ?lang=am.
  // Demo builds only: `as=<staff id>` starts signed in, for screenshots.
  SessionState _startSession() {
    final q = Uri.parse(
      WidgetsBinding.instance.platformDispatcher.defaultRouteName,
    ).queryParameters;
    final s = SessionState()..lang = q['lang'] == 'am' ? 'am' : 'en';
    final as = q['as'];
    if (kDemoMode && as != null && repo.staffById(as) != null) s.signIn(as);
    s.onLocked = () => navigatorKey.currentState?.pushNamedAndRemoveUntil(
      '/login',
      (_) => false,
    );
    return s;
  }

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  static final Map<String, WidgetBuilder> routes = {
    '/': (_) => const WelcomeScreen(),
    '/demo': (_) => const LauncherScreen(),
    '/register': (_) => const RegisterScreen(),
    '/join': (_) => const JoinScreen(),
    '/about': (_) => const AboutScreen(),
    '/onboarding': (_) => const OnboardingScreen(),
    '/login': (_) => const LoginScreen(),
    '/waiter': (_) => const WaiterScreen(),
    '/pos': (_) => const PosScreen(),
    '/kitchen': (_) => const KitchenScreen(),
    '/cashier': (_) => const CashierScreen(),
    '/tips': (_) => const TipsScreen(),
    '/today': (_) => const TodayScreen(),
    '/supplies': (_) => const SuppliesScreen(),
    '/owner': (_) => const OwnerDashboardScreen(),
    '/menu': (_) => const QrMenuScreen(),
    '/admin': (_) => const AdminWebScreen(),
  };

  @override
  Widget build(BuildContext context) => AppScope(
    repo: repo,
    session: session,
    // Any touch counts as activity for the inactivity lock.
    child: Listener(
      onPointerDown: (_) => session.touch(),
      child: ListenableBuilder(
        listenable: session,
        builder: (context, _) => MaterialApp(
          navigatorKey: navigatorKey,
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
            final path = routes.containsKey(uri.path) ? uri.path : '/';
            final me = session.staffId == null
                ? null
                : repo.staffById(session.staffId!);
            // Route guard (QA-001). Default deny lives in accessFor.
            final WidgetBuilder b = switch (accessFor(path, me)) {
              // Staff screens get the bottom bar / sidebar. The back office
              // has its own web layout.
              RouteAccess.allowed
                  when routeAccess.containsKey(path) && path != '/admin' =>
                (c) => StaffShell(route: path, child: routes[path]!(c)),
              RouteAccess.allowed => routes[path]!,
              RouteAccess.needsSignIn => (_) => LoginScreen(
                next: path == '/' ? null : s.name,
              ),
              RouteAccess.denied => (_) => AccessDeniedScreen(route: path),
            };
            return MaterialPageRoute<void>(builder: b, settings: s);
          },
        ),
      ),
    ),
  );
}
