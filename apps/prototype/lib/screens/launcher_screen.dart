import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../widgets/common.dart';

/// Prototype home: every surface, grouped by where it runs.
class LauncherScreen extends StatelessWidget {
  const LauncherScreen({super.key});

  static const _groups = [
    (
      'staffApp',
      Icons.tablet_android_rounded,
      [
        ('/', 'welcome', Icons.waving_hand_rounded),
        ('/register', 'registerCafe', Icons.app_registration_rounded),
        ('/join', 'haveInvite', Icons.vpn_key_rounded),
        ('/onboarding', 'onboarding', Icons.storefront_rounded),
        ('/login', 'login', Icons.pin_rounded),
        ('/waiter', 'waiter', Icons.table_restaurant_rounded),
        ('/pos', 'pos', Icons.point_of_sale_rounded),
        ('/kitchen', 'kitchen', Icons.soup_kitchen_rounded),
        ('/cashier', 'cashier', Icons.receipt_long_rounded),
        ('/tips', 'tips', Icons.volunteer_activism_rounded),
        ('/supplies', 'supplies', Icons.inventory_2_rounded),
        ('/owner', 'owner', Icons.insights_rounded),
        ('/about', 'about', Icons.info_outline_rounded),
      ],
    ),
    (
      'guestWeb',
      Icons.qr_code_2_rounded,
      [('/menu', 'qrMenu', Icons.restaurant_menu_rounded)],
    ),
    (
      'ownerWeb',
      Icons.language_rounded,
      [('/admin', 'admin', Icons.dashboard_customize_rounded)],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final cols = MediaQuery.sizeOf(context).width >= 1000
        ? 4
        : MediaQuery.sizeOf(context).width >= 640
        ? 3
        : 2;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _Hero()),
          for (final (title, icon, items) in _groups) ...[
            SliverToBoxAdapter(
              child: MaxWidth(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
                  child: Row(
                    children: [
                      Icon(icon, color: BulaColors.brand),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          context.t(title),
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: MaxWidth(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: GridView(
                    // No implicit safe-area padding: the header covers it.
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 128,
                    ),
                    children: [
                      for (final (route, label, ic) in items)
                        _Tile(route: route, label: context.t(label), icon: ic),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(gradient: BulaColors.shine),
    child: SafeArea(
      bottom: false,
      child: MaxWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  BulaWordmark(light: true),
                  Spacer(),
                  LangButton(light: true),
                ],
              ),
              const SizedBox(height: 30),
              Text(
                context.repo.restaurantName,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.t('appTagline'),
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 14),
              Pill(
                context.t('demoNotice'),
                color: Colors.white,
                icon: Icons.science_rounded,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.route, required this.label, required this.icon});
  final String route;
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.of(context).pushNamed(route),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: BulaColors.tint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: BulaColors.brand),
            ),
            const Spacer(),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ],
        ),
      ),
    ),
  );
}
