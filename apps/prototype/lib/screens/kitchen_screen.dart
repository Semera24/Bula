import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/strings.dart';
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
    (OrderStatus.preparing, 'kPreparing', BulaColors.accent),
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
        // QA-008: the header counts exactly what the columns show.
        subtitle: Text(
          '${of(OrderStatus.newOrder).length + of(OrderStatus.preparing).length} ${context.t('activeTickets')} · ${of(OrderStatus.ready).length} ${context.t('readyTickets')}',
          key: const Key('kitchen-count'),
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
                  selectedBackgroundColor: BulaColors.accent,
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
    // The kitchen never marks food served: the waiter confirms that
    // (hub permission confirmServed; kitchen devices are capped to kitchenPrep).
    final action = switch (order.status) {
      OrderStatus.newOrder => (
        context.t('start'),
        Icons.local_fire_department_rounded,
      ),
      OrderStatus.preparing => (context.t('allDone'), Icons.check_rounded),
      _ => null,
    };
    final preparing = order.status == OrderStatus.preparing;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: BulaColors.kitchenCard,
        borderRadius: BorderRadius.circular(16),
        border: Border(
          top: BorderSide(color: late ? BulaColors.alert : color, width: 4),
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
                  color: late ? BulaColors.alert : Colors.white60,
                ),
                Text(
                  ' ${order.minutesAgo} ${context.t('minAgo')}',
                  style: TextStyle(
                    color: late ? BulaColors.alert : Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Wraps on narrow tickets (three columns beside the sidebar).
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (w != null)
                  Text(
                    context.b(w.name),
                    style: const TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                if (order.fromGuestQr) ...[
                  Pill(
                    context.t('guestQr'),
                    color: BulaColors.accent,
                    icon: Icons.qr_code_rounded,
                  ),
                ],
              ],
            ),
            const Divider(color: Colors.white12, height: 20),
            for (final (i, l) in order.lines.indexed)
              InkWell(
                key: Key('line-${order.id}-$i'),
                borderRadius: BorderRadius.circular(8),
                onTap: preparing && l.readyQty < l.qty
                    ? () => repo.markLineReady(order.id, i)
                    : null,
                child: Padding(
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
                          preparing && l.readyQty > 0
                              ? '${l.readyQty}/${l.qty}'
                              : '${l.qty}',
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
                            if (l.issue != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Pill(
                                  context.t('issue_${l.issue!.name}'),
                                  color: BulaColors.alert,
                                  icon: Icons.report_rounded,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (order.status != OrderStatus.ready)
                        IconButton(
                          key: Key('issue-${order.id}-$i'),
                          tooltip: context.t('reportIssue'),
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.flag_outlined,
                            color: Colors.white38,
                          ),
                          onPressed: () => _reportIssue(context, order, i),
                        ),
                    ],
                  ),
                ),
              ),
            if (preparing)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  context.t('tapLineReady'),
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ),
            const SizedBox(height: 12),
            // Not ready yet: the kitchen may still refuse the whole ticket.
            // Food already made comes off the bill at the cashier instead.
            if (action != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  key: Key('refuse-${order.id}'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white60),
                  onPressed: () => _refuse(context, order),
                  icon: const Icon(Icons.do_not_disturb_on_outlined, size: 18),
                  label: Text(context.t('refuseOrder')),
                ),
              ),
            if (action != null)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: preparing ? BulaColors.ink : Colors.white,
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => repo.advanceOrder(order.id),
                icon: Icon(action.$2),
                label: Text(action.$1),
              )
            else
              Row(
                key: const Key('waiting-waiter'),
                children: [
                  const Icon(
                    Icons.room_service_rounded,
                    color: Color(0xFF7FD3A6),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.t('waitingWaiter'),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _reportIssue(BuildContext context, Order order, int line) async {
  final repo = context.repo;
  final reason = await showModalBottomSheet<IssueReason>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              '${c.t('reportIssue')} · ${c.b(order.lines[line].item.name)}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          for (final r in IssueReason.values)
            ListTile(
              leading: const Icon(Icons.report_rounded),
              title: Text(c.t('issue_${r.name}')),
              onTap: () => Navigator.pop(c, r),
            ),
        ],
      ),
    ),
  );
  if (reason != null) repo.reportIssue(order.id, line, reason);
}

Future<void> _refuse(BuildContext context, Order order) async {
  final repo = context.repo;
  final reason = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              '${c.t('refuseOrder')} · #${order.number}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(c.t('refuseWhy')),
          ),
          for (final r in const [
            'refuseOut',
            'refuseClosed',
            'refuseEquipment',
            'refuseDuplicate',
          ])
            ListTile(
              key: Key('refuse-reason-$r'),
              leading: const Icon(Icons.do_not_disturb_on_rounded),
              title: Text(c.t(r)),
              // Stored in English: the reason is a record, not UI text.
              onTap: () => Navigator.pop(c, tr(r, 'en')),
            ),
        ],
      ),
    ),
  );
  if (reason != null) repo.rejectOrder(order.id, reason);
}
