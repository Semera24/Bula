import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';
import '../widgets/dish_card.dart';
import '../widgets/food_art.dart';

/// Guest web menu opened from the table QR code: /#/menu?table=t7
/// Orders go to the waiter to confirm (docs/phase0/02 §8.1); status follows
/// the kitchen live.
class QrMenuScreen extends StatefulWidget {
  const QrMenuScreen({super.key});
  @override
  State<QrMenuScreen> createState() => _QrMenuScreenState();
}

class _QrMenuScreenState extends State<QrMenuScreen> {
  String? category;
  final Map<String, OrderLine> cart = {};
  String? placedOrderId;
  late String tableId;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final name = ModalRoute.of(context)?.settings.name ?? '';
    final q = Uri.parse(name).queryParameters['table'];
    tableId = context.repo.tables.any((t) => t.id == q) ? q! : 't7';
  }

  int get count => cart.values.fold(0, (s, l) => s + l.qty);
  int get subtotal => cart.values.fold(0, (s, l) => s + l.totalSantim);

  void add(MenuItem m) => setState(
    () =>
        cart.update(m.id, (l) => l..qty += 1, ifAbsent: () => OrderLine(m, 1)),
  );

  void place() {
    final repo = context.repo;
    final t = repo.tableById(tableId);
    final o = repo.submitOrder(
      tableId: t.id,
      waiterId: t.waiterId ?? 's-hirut',
      lines: [for (final l in cart.values) OrderLine(l.item, l.qty)],
      fromGuestQr: true,
    );
    setState(() {
      cart.clear();
      placedOrderId = o.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final table = repo.tableById(tableId);
    final items = [
      for (final m in repo.menu)
        if (category == null || m.categoryId == category) m,
    ];
    final w = MediaQuery.sizeOf(context).width.clamp(0, 640).toDouble();
    final cols = w >= 520 ? 3 : 2;
    return Scaffold(
      backgroundColor: BulaColors.tint,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Material(
            color: BulaColors.canvas,
            elevation: MediaQuery.sizeOf(context).width > 640 ? 6 : 0,
            child: placedOrderId != null
                ? _Placed(
                    orderId: placedOrderId!,
                    onMore: () => setState(() => placedOrderId = null),
                  )
                : Stack(
                    children: [
                      CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _Header(tableLabel: table.label),
                          ),
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _Pinned(
                              child: Container(
                                color: BulaColors.canvas,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: CategoryBar(
                                  selected: category,
                                  onSelect: (c) => setState(() => category = c),
                                ),
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                            sliver: SliverGrid.count(
                              crossAxisCount: cols,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.72,
                              children: [
                                for (final m in items)
                                  DishCard(
                                    item: m,
                                    qty: cart[m.id]?.qty ?? 0,
                                    onAdd: () => add(m),
                                    showDescription: true,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (cart.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: SafeArea(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: BulaColors.brand,
                                  minimumSize: const Size(0, 60),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                onPressed: () => _review(context),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: Colors.white,
                                      child: Text(
                                        '$count',
                                        style: const TextStyle(
                                          color: BulaColors.alert,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(context.t('yourOrder')),
                                    const Spacer(),
                                    Text(formatBirr(subtotal)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  void _review(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: BulaColors.canvas,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (s) => StatefulBuilder(
        builder: (s, set) {
          final service = subtotal * 10 ~/ 100;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.t('yourOrder'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 10),
                  for (final l in cart.values.toList())
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 46,
                            height: 46,
                            child: FoodArt(l.item.art, radius: 12),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              context.b(l.item.name),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => set(
                              () => setState(() {
                                l.qty--;
                                if (l.qty == 0) cart.remove(l.item.id);
                              }),
                            ),
                            icon: const Icon(
                              Icons.remove_circle_outline_rounded,
                            ),
                          ),
                          Text(
                            '${l.qty}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          IconButton(
                            onPressed: () => set(() => setState(() => l.qty++)),
                            icon: const Icon(Icons.add_circle_outline_rounded),
                          ),
                        ],
                      ),
                    ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Text(context.t('service')),
                      const Spacer(),
                      Text(formatBirr(service)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        context.t('total'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        formatBirr(subtotal + service),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: BulaColors.brand,
                      minimumSize: const Size(0, 56),
                    ),
                    onPressed: cart.isEmpty
                        ? null
                        : () {
                            Navigator.of(s).pop();
                            place();
                          },
                    icon: const Icon(Icons.check_rounded),
                    label: Text(context.t('placeOrder')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.tableLabel});
  final String tableLabel;
  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [BulaColors.brand, BulaColors.brandBright],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const BulaMark(size: 30, light: true),
                    const Spacer(),
                    const LangButton(light: true),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  context.repo.restaurantName,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  context.b(context.repo.restaurantArea),
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Pill(
                      '${context.t('table')} $tableLabel',
                      color: BulaColors.accent,
                      foreground: BulaColors.ink,
                      solid: true,
                      icon: Icons.table_restaurant_rounded,
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                        minimumSize: const Size(0, 38),
                      ),
                      onPressed: () => showToast(
                        context,
                        context.t('waiterCalled'),
                        icon: Icons.notifications_active_rounded,
                      ),
                      icon: const Icon(
                        Icons.notifications_active_rounded,
                        size: 18,
                      ),
                      label: Text(context.t('callWaiter')),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  context.t('welcomeGuest'),
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(
          height: 10,
          width: double.infinity,
          child: CustomPaint(painter: TibebBand()),
        ),
      ],
    ),
  );
}

/// Woven-border band inspired by tibeb textile edges (original geometric
/// pattern; Bula accent colours).
class TibebBand extends CustomPainter {
  const TibebBand();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = BulaColors.accent);
    final colors = [BulaColors.alert, BulaColors.green, BulaColors.brand];
    final h = size.height;
    var i = 0;
    for (double x = 0; x < size.width; x += h) {
      final p = Path()
        ..moveTo(x, h)
        ..lineTo(x + h / 2, 0)
        ..lineTo(x + h, h)
        ..close();
      canvas.drawPath(p, Paint()..color = colors[i++ % 3]);
    }
  }

  @override
  bool shouldRepaint(TibebBand old) => false;
}

class _Pinned extends SliverPersistentHeaderDelegate {
  _Pinned({required this.child});
  final Widget child;
  @override
  double get minExtent => 58;
  @override
  double get maxExtent => 58;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;
  @override
  bool shouldRebuild(_Pinned old) => true;
}

class _Placed extends StatelessWidget {
  const _Placed({required this.orderId, required this.onMore});
  final String orderId;
  final VoidCallback onMore;
  @override
  Widget build(BuildContext context) {
    final o = context.repo.orders.firstWhere((x) => x.id == orderId);
    final step = switch (o.status) {
      OrderStatus.newOrder => 0,
      OrderStatus.preparing => 1,
      OrderStatus.ready => 2,
      _ => 3,
    };
    final steps = [
      (context.t('stReceived'), Icons.receipt_rounded),
      (context.t('stCooking'), Icons.local_fire_department_rounded),
      (context.t('stOnTheWay'), Icons.room_service_rounded),
      (context.t('served'), Icons.restaurant_rounded),
    ];
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 30),
        const Center(
          child: CircleAvatar(
            radius: 44,
            backgroundColor: BulaColors.green,
            child: Icon(Icons.check_rounded, color: Colors.white, size: 50),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          context.t('orderPlaced'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          '#${o.number} · ${context.t('orderPlacedSub')}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: BulaColors.muted),
        ),
        const SizedBox(height: 28),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                for (var i = 0; i < steps.length; i++)
                  Row(
                    children: [
                      Column(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: i <= step
                                ? BulaColors.alert
                                : BulaColors.tint,
                            child: Icon(
                              steps[i].$2,
                              size: 18,
                              color: i <= step
                                  ? Colors.white
                                  : BulaColors.muted,
                            ),
                          ),
                          if (i < steps.length - 1)
                            Container(
                              width: 3,
                              height: 26,
                              color: i < step
                                  ? BulaColors.alert
                                  : BulaColors.tint,
                            ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 26),
                        child: Text(
                          steps[i].$1,
                          style: TextStyle(
                            fontWeight: i == step
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: i <= step
                                ? BulaColors.ink
                                : BulaColors.muted,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: onMore,
          icon: const Icon(Icons.add_rounded),
          label: Text(context.t('add')),
        ),
      ],
    );
  }
}
