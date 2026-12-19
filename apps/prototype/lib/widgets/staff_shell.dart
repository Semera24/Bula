import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import 'common.dart';

/// One place a signed-in staff member can go.
typedef NavDest = ({String route, String label, IconData icon});

const NavDest _tables = (
  route: '/waiter',
  label: 'navTables',
  icon: Icons.table_restaurant_rounded,
);
const NavDest _order = (
  route: '/pos',
  label: 'navOrder',
  icon: Icons.add_shopping_cart_rounded,
);
const NavDest _kitchen = (
  route: '/kitchen',
  label: 'navKitchen',
  icon: Icons.soup_kitchen_rounded,
);
const NavDest _payments = (
  route: '/cashier',
  label: 'navPayments',
  icon: Icons.point_of_sale_rounded,
);
const NavDest _tips = (
  route: '/tips',
  label: 'navTips',
  icon: Icons.volunteer_activism_rounded,
);
const NavDest _supplies = (
  route: '/supplies',
  label: 'navSupplies',
  icon: Icons.inventory_2_rounded,
);
const NavDest _dashboard = (
  route: '/owner',
  label: 'navDashboard',
  icon: Icons.insights_rounded,
);
const NavDest _backOffice = (
  route: '/admin',
  label: 'navBackOffice',
  icon: Icons.dashboard_customize_rounded,
);
const NavDest _setup = (
  route: '/onboarding',
  label: 'navSetup',
  icon: Icons.storefront_rounded,
);
const NavDest _guestMenu = (
  route: '/menu',
  label: 'navGuestMenu',
  icon: Icons.qr_code_2_rounded,
);

/// The few screens a role uses all shift long: the phone's bottom bar, and
/// the top of the tablet sidebar. At most four, so labels stay readable.
List<NavDest> mainDestinations(StaffRole r) => switch (r) {
  StaffRole.waiter => [_tables, _order, _tips],
  StaffRole.cashier => [_payments, _tables, _tips],
  StaffRole.kitchen => [_kitchen, _supplies],
  StaffRole.owner => [_dashboard, _tables, _payments, _kitchen],
};

/// Everything else the role may open: the phone's menu (☰ or "More") and
/// the lower part of the tablet sidebar. Filtered by [accessFor], so a menu
/// never offers a screen the role would be refused.
List<NavDest> moreDestinations(StaffRole r) => switch (r) {
  StaffRole.owner => [
    _order,
    _tips,
    _supplies,
    _backOffice,
    _setup,
    _guestMenu,
  ],
  _ => const [],
};

/// Lets [bulaAppBar] show the menu button that opens the shell's drawer.
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required this.openMenu, required super.child});

  /// Opens the phone menu; null on tablets (the sidebar has its own toggle).
  final VoidCallback? openMenu;

  static ShellScope? maybeOf(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<ShellScope>();

  @override
  bool updateShouldNotify(ShellScope old) => old.openMenu != openMenu;
}

/// Frame around every staff screen.
///
/// Phone (< 600 dp wide): the role's main screens in a bottom bar, plus
/// "More", which opens a menu with the other screens, language, About,
/// switch user and sign out.
///
/// Tablet: a blue sidebar with all of that. Its toggle collapses it to
/// icons, and the choice is kept for the session.
class StaffShell extends StatefulWidget {
  const StaffShell({super.key, required this.route, required this.child});

  /// The route this screen was opened as, to highlight it.
  final String route;
  final Widget child;

  @override
  State<StaffShell> createState() => _StaffShellState();
}

class _StaffShellState extends State<StaffShell> {
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final me = context.me;
    if (me == null) return widget.child;
    bool allowed(NavDest d) => accessFor(d.route, me) == RouteAccess.allowed;
    final main = mainDestinations(me.role).where(allowed).toList();
    final more = moreDestinations(me.role).where(allowed).toList();
    final tablet = MediaQuery.sizeOf(context).width >= 600;

    if (tablet) {
      final mq = MediaQuery.of(context);
      final open = context.scope.session.sidebarOpen;
      final side = open ? _Sidebar.openWidth : _Sidebar.closedWidth;
      return Scaffold(
        body: Row(
          children: [
            _Sidebar(
              route: widget.route,
              main: main,
              more: more,
              me: me,
              open: open,
            ),
            Expanded(
              // Screens pick their layout from the window width; give them
              // the width that is left beside the sidebar.
              child: MediaQuery(
                data: mq.copyWith(
                  size: Size(mq.size.width - side, mq.size.height),
                  padding: mq.padding.copyWith(left: 0),
                  viewPadding: mq.viewPadding.copyWith(left: 0),
                ),
                child: ShellScope(openMenu: null, child: widget.child),
              ),
            ),
          ],
        ),
      );
    }

    final index = main.indexWhere((d) => d.route == widget.route);
    return Scaffold(
      key: _scaffold,
      drawer: Drawer(
        key: const Key('staff-menu'),
        child: _MenuPanel(route: widget.route, items: more, me: me),
      ),
      body: ShellScope(
        openMenu: () => _scaffold.currentState?.openDrawer(),
        child: widget.child,
      ),
      bottomNavigationBar: NavigationBar(
        key: const Key('staff-footer'),
        // A screen opened from the menu highlights "More".
        selectedIndex: index < 0 ? main.length : index,
        onDestinationSelected: (i) => i == main.length
            ? _scaffold.currentState?.openDrawer()
            : goTo(context, main[i].route),
        destinations: [
          for (final d in main)
            NavigationDestination(
              icon: Icon(d.icon),
              label: context.t(d.label),
            ),
          NavigationDestination(
            icon: const Icon(Icons.menu_rounded),
            label: context.t('navMore'),
          ),
        ],
      ),
    );
  }
}

/// Opens a staff screen in place of the current one (no back stack between
/// tabs, as in any bottom-bar app). Screens with their own layout (back
/// office, café setup, guest menu) open on top, so Back returns here.
void goTo(BuildContext context, String route) {
  final current = ModalRoute.of(context)?.settings.name;
  if (current != null && Uri.parse(current).path == route) return;
  final nav = Navigator.of(context);
  if (routeAccess.containsKey(route) && route != '/admin') {
    nav.pushNamedAndRemoveUntil(route, (_) => false);
  } else {
    nav.pushNamed(route);
  }
}

/// Language, About, switch user, sign out (and the demo tour in demo
/// builds): the same on phone and tablet.
List<_Action> _commonActions(BuildContext context) {
  final session = context.scope.session;
  final nav = Navigator.of(context);
  return [
    (
      key: 'lang',
      icon: Icons.translate_rounded,
      label: context.lang == 'am' ? 'English' : 'አማርኛ',
      onTap: session.toggleLang,
    ),
    (
      key: 'about',
      icon: Icons.info_outline_rounded,
      label: context.t('about'),
      onTap: () => nav.pushNamed('/about'),
    ),
    if (kDemoMode)
      (
        key: 'demo',
        icon: Icons.apps_rounded,
        label: context.t('demoTour'),
        onTap: () => nav.pushNamedAndRemoveUntil('/demo', (_) => false),
      ),
    (
      key: 'switch',
      icon: Icons.switch_account_rounded,
      label: context.t('switchUser'),
      onTap: () {
        session.signOut();
        nav.pushNamedAndRemoveUntil('/login', (_) => false);
      },
    ),
    (
      key: 'signout',
      icon: Icons.logout_rounded,
      label: context.t('signOut'),
      onTap: () {
        session.signOut();
        nav.pushNamedAndRemoveUntil('/', (_) => false);
      },
    ),
  ];
}

typedef _Action = ({
  String key,
  IconData icon,
  String label,
  VoidCallback onTap,
});

/// Phone menu (drawer): who is signed in, the role's other screens, then
/// the common actions.
class _MenuPanel extends StatelessWidget {
  const _MenuPanel({
    required this.route,
    required this.items,
    required this.me,
  });
  final String route;
  final List<NavDest> items;
  final StaffMember me;

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(gradient: BulaColors.shine),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: _Who(me: me),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final d in items)
                ListTile(
                  key: Key('menu-${d.route}'),
                  leading: Icon(d.icon, color: BulaColors.brand),
                  title: Text(context.t(d.label)),
                  selected: d.route == route,
                  onTap: () {
                    close();
                    goTo(context, d.route);
                  },
                ),
              if (items.isNotEmpty) const Divider(height: 16),
              for (final a in _commonActions(context))
                ListTile(
                  key: Key('menu-${a.key}'),
                  leading: Icon(a.icon, color: BulaColors.muted),
                  title: Text(a.label),
                  onTap: () {
                    if (a.key != 'lang') close();
                    a.onTap();
                  },
                ),
            ],
          ),
        ),
        const _MadeBy(),
      ],
    );
  }
}

/// Tablet sidebar on the shiny blue, yellow for the current screen.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.route,
    required this.main,
    required this.more,
    required this.me,
    required this.open,
  });
  final String route;
  final List<NavDest> main;
  final List<NavDest> more;
  final StaffMember me;
  final bool open;

  static const openWidth = 264.0;
  static const closedWidth = 76.0;

  @override
  Widget build(BuildContext context) {
    final session = context.scope.session;
    Widget item({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool selected = false,
    }) {
      final fg = selected ? BulaColors.ink : Colors.white;
      final tile = Material(
        color: selected ? BulaColors.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                SizedBox(width: 52, child: Icon(icon, color: fg)),
                if (open)
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: open ? tile : Tooltip(message: label, child: tile),
      );
    }

    Widget dest(NavDest d) => item(
      key: Key('side-${d.route}'),
      icon: d.icon,
      label: context.t(d.label),
      selected: d.route == route,
      onTap: () => goTo(context, d.route),
    );

    return AnimatedContainer(
      key: const Key('staff-sidebar'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: open ? openWidth : closedWidth,
      decoration: const BoxDecoration(gradient: BulaColors.shine),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('sidebar-toggle'),
                    tooltip: context.t(open ? 'collapse' : 'expand'),
                    color: Colors.white,
                    icon: Icon(
                      open ? Icons.menu_open_rounded : Icons.menu_rounded,
                    ),
                    onPressed: session.toggleSidebar,
                  ),
                  if (open) ...[
                    const SizedBox(width: 4),
                    const Flexible(child: BulaWordmark(light: true)),
                  ],
                ],
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: _Who(me: me, compact: true),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (final d in main) dest(d),
                  if (more.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 8,
                      ),
                      child: Divider(color: Colors.white24),
                    ),
                  for (final d in more) dest(d),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                    child: Divider(color: Colors.white24),
                  ),
                  // In the same list, so short landscape tablets scroll
                  // instead of squeezing the screens out.
                  for (final a in _commonActions(context))
                    item(
                      key: Key('side-${a.key}'),
                      icon: a.icon,
                      label: a.label,
                      onTap: a.onTap,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Avatar, name, role and café, on the blue.
class _Who extends StatelessWidget {
  const _Who({required this.me, this.compact = false});
  final StaffMember me;
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      StaffAvatar(me, size: compact ? 38 : 48),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.b(me.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
            Text(
              '${roleLabel(context, me.role)} · ${context.repo.restaurantName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 13),
            ),
          ],
        ),
      ),
    ],
  );
}

/// "Guangut Software" credit at the foot of the phone menu.
class _MadeBy extends StatelessWidget {
  const _MadeBy();
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
      child: Text(
        context.t('madeBy'),
        style: const TextStyle(color: BulaColors.muted, fontSize: 12),
      ),
    ),
  );
}
