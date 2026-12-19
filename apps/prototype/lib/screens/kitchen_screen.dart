import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Kitchen display: New → Preparing → Ready. Shows no prices (the hub strips
/// money fields from the kitchen's event stream).
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key});
  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  OrderStatus phoneTab = OrderStatus.newOrder;

  static const _cols = [
    (OrderStatus.newOrder, 'kNew', BulaColors.blue),
    (OrderStatus.preparing, 'kPreparing', BulaColors.gold),
    (OrderStatus.ready, 'kReady', BulaColors.green),
  ];

  @override
  Widget build(BuildContext context) {
    final orders = context.repo.orders;
    List<Order> of(OrderStatus s) => [
      for (final o in orders)
        if (o.status == s) o,
    ]..sort((a, b) => b.minutesAgo.compareTo(a.minutesAgo));
    final wide = context.medium;
    return Scaffold(
      backgroundColor: BulaColors.kitchenBg,
      appBar: bulaAppBar(
        context,
        context.t('kitchen'),
        dark: true,
        subtitle: Text(
          '${of(OrderStatus.newOrder).length + of(OrderStatus.preparing).length} ${context.t('ordersCount').toLowerCase()}',
        ),
      ),
      body: Column(
        children: [
          const HubStatusBar(dark: true),
          if (!wide)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<OrderStatus>(
                style: SegmentedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  selectedForegroundColor: BulaColors.ink,
                  selectedBackgroundColor: BulaColors.gold,
                  side: const BorderSide(color: Colors.white24),
                ),
                segments: [
                  for (final (s, label, _) in _cols)
                    ButtonSegment(
                      value: s,
                      label: Text('${context.t(label)} (${of(s).length})'),
                    ),
                ],
                selected: {phoneTab},
                onSelectionChanged: (v) => setState(() => phoneTab = v.first),
              ),
            ),
          Expanded(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (s, label, color) in _cols)
                        Expanded(
                          child: _Column(
                            title: context.t(label),
                            color: color,
                            orders: of(s),
                          ),
                        ),
                    ],
                  )
                : _Column(
                    title: null,
                    color: _cols.firstWhere((c) => c.$1 == phoneTab).$3,
                    orders: of(phoneTab),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({
    required this.title,
    required this.color,
    required this.orders,
  });
  final String? title;
  final Color color;
  final List<Order> orders;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                title!,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${orders.length}',
                style: const TextStyle(color: Colors.white54, fontSize: 18),
              ),
            ],
          ),
        ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 20),
          children: [for (final o in orders) _Ticket(order: o, color: color)],
        ),
      ),
    ],
  );
}

class _Ticket extends StatelessWidget {
  const _Ticket({required this.order, required this.color});
  final Order order;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final t = repo.tableById(order.tableId);
    final w = repo.staffById(order.waiterId);
    final late = order.minutesAgo >= 15 && order.status != OrderStatus.ready;
    final action = switch (order.status) {
      OrderStatus.newOrder => (
        context.t('start'),
        Icons.local_fire_department_rounded,
      ),
      OrderStatus.preparing => (context.t('done'), Icons.check_rounded),
      _ => (context.t('served'), Icons.room_service_rounded),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: BulaColors.kitchenCard,
        borderRadius: BorderRadius.circular(16),
        border: Border(
          top: BorderSide(color: late ? BulaColors.berbere : color, width: 4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  t.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '#${order.number}',
                  style: const TextStyle(color: Colors.white54),
                ),
                const Spacer(),
                Icon(
                  Icons.timer_outlined,
                  size: 18,
                  color: late ? BulaColors.berbere : Colors.white60,
                ),
                Text(
                  ' ${order.minutesAgo} ${context.t('minAgo')}',
                  style: TextStyle(
                    color: late ? BulaColors.berbere : Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                if (w != null)
                  Text(
                    context.b(w.name),
                    style: const TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                if (order.fromGuestQr) ...[
                  const SizedBox(width: 8),
                  Pill(
                    context.t('guestQr'),
                    color: BulaColors.gold,
                    icon: Icons.qr_code_rounded,
                  ),
                ],
              ],
            ),
            const Divider(color: Colors.white12, height: 20),
            for (final l in order.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${l.qty}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.b(l.item.name),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (l.item.fasting)
                            Text(
                              context.t('fasting'),
                              style: const TextStyle(
                                color: Color(0xFF7FD3A6),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: order.status == OrderStatus.preparing
                    ? BulaColors.ink
                    : Colors.white,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () => repo.advanceOrder(order.id),
              icon: Icon(action.$2),
              label: Text(action.$1),
            ),
          ],
        ),
      ),
    );
  }
}
