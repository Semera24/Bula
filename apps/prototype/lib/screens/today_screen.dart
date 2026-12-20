import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// How "My day" orders its list.
enum TodaySort { newest, oldest, table, amount, status }

/// Today's orders for [me], sorted. Waiters see their own orders; the
/// kitchen and the owner see the whole café. Only orders placed since
/// midnight on [now]'s day, so the list starts empty every morning.
List<Order> todayOrders(
  List<Order> all,
  StaffMember me,
  DateTime now, {
  TodaySort sort = TodaySort.newest,
  List<DiningTable> tables = const [],
}) {
  final start = DateTime(now.year, now.month, now.day);
  final end = start.add(const Duration(days: 1));
  final list = [
    for (final o in all)
      if (!o.placedAt.isBefore(start) &&
          o.placedAt.isBefore(end) &&
          (me.role != StaffRole.waiter || o.waiterId == me.id))
        o,
  ];
  int tableIndex(Order o) {
    final i = tables.indexWhere((t) => t.id == o.tableId);
    return i < 0 ? tables.length : i;
  }

  int newest(Order a, Order b) => b.placedAt.compareTo(a.placedAt);
  list.sort(
    (a, b) => switch (sort) {
      TodaySort.newest => newest(a, b),
      TodaySort.oldest => a.placedAt.compareTo(b.placedAt),
      TodaySort.table => _then(tableIndex(a) - tableIndex(b), newest(a, b)),
      TodaySort.amount => _then(
        BillTotals.of([b]).total - BillTotals.of([a]).total,
        newest(a, b),
      ),
      TodaySort.status => _then(a.status.index - b.status.index, newest(a, b)),
    },
  );
  return list;
}

int _then(int first, int second) => first != 0 ? first : second;

/// "My day": what this person (or, for the kitchen and the owner, the whole
/// café) did today, with totals and a sortable list.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, this.now});

  /// Fixed clock for tests; null means the real time.
  final DateTime? now;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  TodaySort sort = TodaySort.newest;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final me = context.me!;
    final now = widget.now ?? DateTime.now();
    final kitchen = me.role == StaffRole.kitchen;
    final orders = todayOrders(
      repo.orders,
      me,
      now,
      sort: sort,
      tables: repo.tables,
    );
    // The kitchen never sees prices (the hub strips money fields).
    final sorts = [
      TodaySort.newest,
      TodaySort.oldest,
      TodaySort.table,
      if (!kitchen) TodaySort.amount,
      TodaySort.status,
    ];
    final title = switch (me.role) {
      StaffRole.waiter => 'todayTitle',
      StaffRole.kitchen => 'todayKitchen',
      _ => 'todayAll',
    };
    return Scaffold(
      appBar: bulaAppBar(
        context,
        context.t(title),
        subtitle: Text(MaterialLocalizations.of(context).formatFullDate(now)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          MaxWidth(
            width: 900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Stats(orders: orders, me: me),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
                  child: Text(
                    context.t('todayFresh'),
                    style: const TextStyle(
                      color: BulaColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.sort_rounded,
                        size: 20,
                        color: BulaColors.muted,
                      ),
                      const SizedBox(width: 6),
                      for (final s in sorts)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: BulaChip(
                            key: Key('today-sort-${s.name}'),
                            label: context.t(switch (s) {
                              TodaySort.newest => 'sortNewest',
                              TodaySort.oldest => 'sortOldest',
                              TodaySort.table => 'sortTable',
                              TodaySort.amount => 'sortAmount',
                              TodaySort.status => 'sortStatus',
                            }),
                            selected: sort == s,
                            onTap: () => setState(() => sort = s),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (orders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Text(
                      context.t('todayEmpty'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: BulaColors.muted),
                    ),
                  ),
                for (final o in orders)
                  _Row(
                    order: o,
                    showMoney: !kitchen,
                    showWaiter: !kitchen && me.role != StaffRole.waiter,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.orders, required this.me});
  final List<Order> orders;
  final StaffMember me;

  @override
  Widget build(BuildContext context) {
    bool done(Order o) =>
        o.status == OrderStatus.ready ||
        o.status == OrderStatus.served ||
        o.status == OrderStatus.paid;
    final List<(String, String, Color)> items;
    if (me.role == StaffRole.kitchen) {
      final cooked = orders.where(done).toList();
      final times = [
        for (final o in cooked)
          if (o.readyAt != null) o.readyAt!.difference(o.placedAt).inMinutes,
      ];
      final avg = times.isEmpty
          ? '–'
          : context
                .t('minShort')
                .replaceFirst(
                  '{n}',
                  '${(times.fold(0, (s, v) => s + v) / times.length).round()}',
                );
      items = [
        ('todayTickets', '${orders.length}', BulaColors.brand),
        ('todayCooked', '${cooked.length}', BulaColors.green),
        (
          'todayCooking',
          '${orders.where((o) => o.status == OrderStatus.newOrder || o.status == OrderStatus.preparing).length}',
          BulaColors.accentInk,
        ),
        (
          'todayDishes',
          '${cooked.fold(0, (s, o) => s + o.lines.fold(0, (n, l) => n + l.qty))}',
          BulaColors.blue,
        ),
        ('todayAvgPrep', avg, BulaColors.muted),
      ];
    } else {
      final paid = [
        for (final o in orders)
          if (o.status == OrderStatus.paid) o,
      ];
      final served = orders
          .where(
            (o) =>
                o.status == OrderStatus.served || o.status == OrderStatus.paid,
          )
          .length;
      final repo = context.repo;
      final myTips = [
        for (final t in repo.tips)
          if (t.waiterId == me.id) t.totalSantim,
      ];
      items = [
        ('todayOrders', '${orders.length}', BulaColors.brand),
        ('todayServed', '$served', BulaColors.blue),
        ('todayPaid', '${paid.length}', BulaColors.green),
        ('todaySales', formatBirr(BillTotals.of(paid).total), BulaColors.ink),
        if (me.role == StaffRole.waiter)
          (
            'todayTips',
            formatBirr(myTips.fold(0, (s, v) => s + v)),
            BulaColors.accentInk,
          ),
      ];
    }
    return Wrap(
      key: const Key('today-stats'),
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (label, value, color) in items)
          Container(
            constraints: const BoxConstraints(minWidth: 104),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border(left: BorderSide(color: color, width: 4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.t(label),
                  style: const TextStyle(color: BulaColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    color: BulaColors.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

(String, Color) _status(OrderStatus s) => switch (s) {
  OrderStatus.newOrder => ('stNew', BulaColors.blue),
  OrderStatus.preparing => ('stPreparing', BulaColors.accentInk),
  OrderStatus.ready => ('stReady', BulaColors.alert),
  OrderStatus.served => ('stServed', BulaColors.brand),
  OrderStatus.paid => ('stPaid', BulaColors.green),
  OrderStatus.cancelled => ('stCancelled', BulaColors.muted),
};

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class _Row extends StatelessWidget {
  const _Row({
    required this.order,
    required this.showMoney,
    required this.showWaiter,
  });
  final Order order;
  final bool showMoney;
  final bool showWaiter;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final o = order;
    final (st, color) = _status(o.status);
    final waiter = repo.staffById(o.waiterId);
    final items = o.lines
        .map((l) => '${l.qty}× ${context.b(l.item.name)}')
        .join(', ');
    final prep = o.readyAt?.difference(o.placedAt).inMinutes;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        key: Key('today-row-${o.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 58,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: BulaColors.tint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _clock(o.placedAt),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: BulaColors.brand,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        repo.tableById(o.tableId).label,
                        '#${o.number}',
                        if (showWaiter && waiter != null)
                          context.b(waiter.name).split(' ').first,
                      ].join(' · '),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      items,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BulaColors.muted,
                        fontSize: 13,
                      ),
                    ),
                    if (prep != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.timer_outlined,
                              size: 14,
                              color: BulaColors.muted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context
                                  .t('minShort')
                                  .replaceFirst('{n}', '$prep'),
                              style: const TextStyle(
                                color: BulaColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (showMoney)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        formatBirr(BillTotals.of([o]).total),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  Pill(context.t(st), color: color),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
