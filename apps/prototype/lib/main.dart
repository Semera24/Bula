// Bula staff app. Demo builds (default) use made-up data (lib/demo/). With
// --dart-define=BULA_DEMO=false on a phone it is hub mode: the café hub runs
// on this device (lib/hub/), created or unlocked by the owner first (D-16,
// D-43). Screens use only the RestaurantRepository interface (lib/domain/).
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'app/access.dart';
import 'app/hub_boot.dart';
import 'app/hub_boot_none.dart'
    if (dart.library.io) 'hub/hub_boot_io.dart'
    as boot;
import 'app/scope.dart';
import 'app/strings.dart';
import 'app/theme.dart';
import 'demo/demo_store.dart';
import 'domain/models.dart';
import 'domain/restaurant_repository.dart';
import 'screens/about_screen.dart';
import 'screens/access_denied_screen.dart';
import 'screens/admin_web_screen.dart';
import 'screens/cashier_screen.dart';
import 'screens/kitchen_screen.dart';
import 'screens/hub_gate_screen.dart';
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

void main() =>
    runApp(BulaPrototype(hubBoot: kDemoMode ? null : boot.platformHubBoot()));

class BulaPrototype extends StatefulWidget {
  const BulaPrototype({super.key, this.hubBoot});

  /// Hub mode: the café hub on this device. Null: demo data.
  final HubBoot? hubBoot;
  @override
  State<BulaPrototype> createState() => _BulaPrototypeState();
}

/// Routes that belong to the demo (its sign-up story, and the guest QR menu,
/// which reaches a real café over the web later); hub mode signs in instead.
/// '/join' stays: in hub mode it adds a person on this phone (stage 3).
const _demoOnlyRoutes = {'/', '/register', '/demo', '/menu'};

class _BulaPrototypeState extends State<BulaPrototype> {
  /// Null in hub mode until the owner creates or unlocks the hub.
  RestaurantRepository? repo;
  final navigatorKey = GlobalKey<NavigatorState>();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final SessionState session = _startSession();
  String initialRoute = '/';
  var _refusalsSeen = 0;

  bool get hubMode => widget.hubBoot != null;

  @override
  void initState() {
    super.initState();
    if (!hubMode) _use(DemoRestaurantStore());
  }

  void _use(RestaurantRepository r) {
    repo = r;
    _refusalsSeen = r.refusals.length;
    r.addListener(_showRefusals);
  }

  /// Every change the hub refused is shown, with its reason (D-42).
  void _showRefusals() {
    final list = repo!.refusals;
    if (list.length <= _refusalsSeen) {
      _refusalsSeen = list.length;
      return;
    }
    final r = list.last;
    _refusalsSeen = list.length;
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('refusal'),
          content: Text(
            '${tr('notDone', session.lang)} · ${r.action}: ${r.message}',
          ),
        ),
      );
  }

  void _opened(HubOpened o, {required String route, bool signIn = false}) =>
      setState(() {
        _use(o.repo);
        // After creating the café the owner just chose their PIN; setup
        // continues in their name.
        if (signIn) session.signIn(o.personId);
        initialRoute = route;
      });

  // Deep links (web hash URL, or Android `--es route`) may carry ?lang=am.
  // Demo builds only: `as=<staff id>` starts signed in, for screenshots.
  SessionState _startSession() {
    final q = Uri.parse(
      WidgetsBinding.instance.platformDispatcher.defaultRouteName,
    ).queryParameters;
    final s = SessionState()..lang = q['lang'] == 'am' ? 'am' : 'en';
    final as = q['as'];
    final r = repo;
    if (kDemoMode && as != null && r != null && r.staffById(as) != null) {
      s.signIn(as);
    }
    s.onLocked = () => navigatorKey.currentState?.pushNamedAndRemoveUntil(
      '/login',
      (_) => false,
    );
    return s;
  }

  @override
  void dispose() {
    repo?.removeListener(_showRefusals);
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
  Widget build(BuildContext context) {
    final repo = this.repo;
    if (repo == null) {
      return ListenableBuilder(
        listenable: session,
        builder: (context, _) => HubGateApp(
          boot: widget.hubBoot!,
          session: session,
          onOpened: _opened,
        ),
      );
    }
    return _app(repo);
  }

  Widget _app(RestaurantRepository repo) => AppScope(
    repo: repo,
    session: session,
    // Any touch counts as activity for the inactivity lock.
    child: Listener(
      onPointerDown: (_) => session.touch(),
      child: ListenableBuilder(
        listenable: session,
        builder: (context, _) => MaterialApp(
          navigatorKey: navigatorKey,
          scaffoldMessengerKey: messengerKey,
          initialRoute: initialRoute,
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
            var path = routes.containsKey(uri.path) ? uri.path : '/';
            if (hubMode && _demoOnlyRoutes.contains(path)) path = '/login';
            final me = session.staffId == null
                ? null
                : repo.staffById(session.staffId!);
            // Route guard (QA-001). Default deny lives in accessFor. In hub
            // mode first-run setup writes the café's data: owner only.
            final access = hubMode && path == '/onboarding'
                ? (me == null
                      ? RouteAccess.needsSignIn
                      : me.role == StaffRole.owner
                      ? RouteAccess.allowed
                      : RouteAccess.denied)
                : accessFor(path, me);
            final WidgetBuilder b = switch (access) {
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
