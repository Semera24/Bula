import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

Color tableColor(TableStatus s) => switch (s) {
  TableStatus.free => BulaColors.green,
  TableStatus.seated => BulaColors.blue,
  TableStatus.ordered => BulaColors.accent,
  TableStatus.ready => BulaColors.alert,
  TableStatus.billRequested => const Color(0xFF8E5BB5),
};

String tableStatusLabel(BuildContext c, TableStatus s) => c.t(switch (s) {
  TableStatus.free => 'free',
  TableStatus.seated => 'seated',
  TableStatus.ordered => 'ordered',
  TableStatus.ready => 'readyToServe',
  TableStatus.billRequested => 'billRequested',
});

/// Waiter dashboard: floor by area, ready-food alerts, one tap to act.
class WaiterScreen extends StatefulWidget {
  const WaiterScreen({super.key});
  @override
  State<WaiterScreen> createState() => _WaiterScreenState();
}

class _WaiterScreenState extends State<WaiterScreen> {
  String area = 'indoor';
  bool mineOnly = false;
  TableSort sort = TableSort.number;

  // The route guard guarantees a signed-in user here.
  String get me => context.scope.session.staffId!;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final waiter = context.me!;
    final ready = [
      for (final o in repo.orders)
        if (o.status == OrderStatus.ready && o.waiterId == waiter.id) o,
    ];
    // Kitchen-reported problems on this waiter's open orders (QA-008).
    final issues = [
      for (final o in repo.orders)
        if (o.waiterId == waiter.id &&
            o.status != OrderStatus.served &&
            o.status != OrderStatus.paid)
          for (final l in o.lines)
            if (l.issue != null) (o, l),
    ];
    final tables = sortTables([
      for (final t in repo.tables)
        if (t.area == area && (!mineOnly || t.waiterId == waiter.id)) t,
    ], sort);
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1100
        ? 6
        : w >= 800
        ? 5
        : w >= 560
        ? 4
        : 2;
    return Scaffold(
      appBar: bulaAppBar(
        context,
        '${context.t('goodMorning')}, ${context.b(waiter.name).split(' ').first}',
        // Sign-out / switch user lives in the shared account menu.
        subtitle: Text(context.t('waiter')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: BulaColors.brand,
        foregroundColor: Colors.white,
        onPressed: () => Navigator.of(context).pushNamed('/pos'),
        icon: const Icon(Icons.add_rounded),
        label: Text(context.t('newOrder')),
      ),
      body: Column(
        children: [
          const HubStatusBar(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              children: [
                for (final (o, l) in issues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      key: Key('issue-alert-${o.id}'),
                      color: BulaColors.alert.withValues(alpha: 0.08),
                      child: ListTile(
                        leading: const Icon(
                          Icons.report_rounded,
                          color: BulaColors.alert,
                        ),
                        title: Text(
                          '${repo.tableById(o.tableId).label} · #${o.number} · ${context.b(l.item.name)}',
                        ),
                        subtitle: Text(
                          '${context.t('kitchenSays')}: ${context.t('issue_${l.issue!.name}')}',
                        ),
                      ),
                    ),
                  ),
                for (final o in ready)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ReadyBanner(order: o),
                  ),
                _Summary(tables: repo.tables),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final a in repo.areas)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: BulaChip(
                                  label: context.b(_areaName(a)),
                                  selected: area == a,
                                  bold: true,
                                  onTap: () => setState(() => area = a),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    BulaChip(
                      icon: Icons.person_rounded,
                      label: context.t('myTables'),
                      selected: mineOnly,
                      onTap: () => setState(() => mineOnly = !mineOnly),
                    ),
                    PopupMenuButton<TableSort>(
                      key: const Key('waiter-sort'),
                      tooltip: context.t('sortBy'),
                      icon: Icon(
                        Icons.sort_rounded,
                        color: sort == TableSort.number
                            ? BulaColors.ink
                            : BulaColors.brand,
                      ),
                      initialValue: sort,
                      onSelected: (v) => setState(() => sort = v),
                      itemBuilder: (_) => [
                        for (final s in TableSort.values)
                          PopupMenuItem(
                            key: Key('waiter-sort-${s.name}'),
                            value: s,
                            child: Text(
                              context.t(switch (s) {
                                TableSort.number => 'sortTable',
                                TableSort.status => 'sortStatus',
                                TableSort.waiting => 'sortWaiting',
                              }),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.05,
                  children: [
                    for (final t in tables) _TableTile(table: t, me: waiter.id),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How the waiter's floor is ordered.
enum TableSort { number, status, waiting }

/// [tables] in floor order (number), most urgent first (status: food ready,
/// bill asked, ordered, seated, free), or seated longest first (waiting).
List<DiningTable> sortTables(List<DiningTable> tables, TableSort sort) {
  int urgency(TableStatus s) => switch (s) {
    TableStatus.ready => 0,
    TableStatus.billRequested => 1,
    TableStatus.ordered => 2,
    TableStatus.seated => 3,
    TableStatus.free => 4,
  };
  final floor = {for (var i = 0; i < tables.length; i++) tables[i].id: i};
  return [...tables]..sort((a, b) {
    final first = switch (sort) {
      TableSort.number => 0,
      TableSort.status => urgency(a.status) - urgency(b.status),
      TableSort.waiting =>
        (b.status == TableStatus.free ? -1 : b.seatedMinutesAgo) -
            (a.status == TableStatus.free ? -1 : a.seatedMinutesAgo),
    };
    return first != 0 ? first : floor[a.id]! - floor[b.id]!;
  });
}

Bilingual _areaName(String a) => switch (a) {
  'indoor' => const Bilingual('Indoor', 'ውስጥ'),
  'terrace' => const Bilingual('Terrace', 'በረንዳ'),
  'vip' => const Bilingual('VIP', 'ቪአይፒ'),
  // An area the owner named: shown as typed.
  _ => Bilingual(a, a),
};

class _Summary extends StatelessWidget {
  const _Summary({required this.tables});
  final List<DiningTable> tables;
  @override
  Widget build(BuildContext context) {
    int n(TableStatus s) => tables.where((t) => t.status == s).length;
    final items = [
      (TableStatus.free, n(TableStatus.free)),
      (TableStatus.ordered, n(TableStatus.ordered) + n(TableStatus.seated)),
      (TableStatus.ready, n(TableStatus.ready)),
      (TableStatus.billRequested, n(TableStatus.billRequested)),
    ];
    return Row(
      children: [
        for (final (s, count) in items)
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border(
                  left: BorderSide(color: tableColor(s), width: 4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    tableStatusLabel(context, s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: BulaColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ReadyBanner extends StatelessWidget {
  const _ReadyBanner({required this.order});
  final Order order;
  @override
  Widget build(BuildContext context) {
    final t = context.repo.tableById(order.tableId);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [BulaColors.alert, Color(0xFFE0663F)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(Icons.room_service_rounded, color: Colors.white, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${t.label} · #${order.number} ${context.t('readyBanner')}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: BulaColors.alert,
              minimumSize: const Size(0, 40),
            ),
            onPressed: () {
              context.repo.advanceOrder(order.id);
              showToast(context, '${t.label} · ${context.t('served')}');
            },
            child: Text(context.t('markServed')),
          ),
        ],
      ),
    );
  }
}

class _TableTile extends StatelessWidget {
  const _TableTile({required this.table, required this.me});
  final DiningTable table;
  final String me;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final color = tableColor(table.status);
    final bill = repo.billFor(table.id);
    // QA-001: other waiters' tables show occupancy only, never amounts.
    final detail = canSeeTableDetails(context.me, table);
    final waiter = table.waiterId == null
        ? null
        : repo.staffById(table.waiterId!);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _sheet(context),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.55), width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    table.label,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (waiter != null) StaffAvatar(waiter, size: 26),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Icon(
                    Icons.person_rounded,
                    size: 15,
                    color: BulaColors.muted,
                  ),
                  Text(
                    table.status == TableStatus.free
                        ? ' ${table.seats}'
                        : ' ${table.guests}/${table.seats}',
                    style: const TextStyle(
                      color: BulaColors.muted,
                      fontSize: 13,
                    ),
                  ),
                  if (table.status != TableStatus.free) ...[
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.schedule_rounded,
                      size: 15,
                      color: BulaColors.muted,
                    ),
                    Text(
                      ' ${table.seatedMinutesAgo}′',
                      style: const TextStyle(
                        color: BulaColors.muted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
              const Spacer(),
              if (detail && bill.total > 0)
                Text(
                  formatBirr(bill.total),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              const SizedBox(height: 6),
              Pill(
                tableStatusLabel(context, table.status),
                color: color,
                solid: table.status == TableStatus.ready,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _sheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: BulaColors.canvas,
      builder: (sheet) {
        final repo = context.repo;
        final viewer = context.me;
        final detail = canSeeTableDetails(viewer, table);
        final mayOrder = canOrderFor(viewer, table);
        final orders = detail ? repo.ordersForTable(table.id) : <Order>[];
        final bill = repo.billFor(table.id);
        final assigned = table.waiterId == null
            ? null
            : repo.staffById(table.waiterId!);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '${context.t('table')} ${table.label}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Spacer(),
                    Pill(
                      tableStatusLabel(context, table.status),
                      color: tableColor(table.status),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!detail)
                  Row(
                    key: const Key('occupancy-only'),
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        color: BulaColors.muted,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context
                              .t('assignedToOther')
                              .replaceFirst(
                                '{name}',
                                assigned == null
                                    ? '—'
                                    : context.b(assigned.name),
                              ),
                          style: const TextStyle(color: BulaColors.muted),
                        ),
                      ),
                    ],
                  ),
                for (final o in orders)
                  for (final l in o.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Text(
                            '${l.qty}×  ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Expanded(child: Text(context.b(l.item.name))),
                          Text(formatBirr(l.totalSantim)),
                        ],
                      ),
                    ),
                if (orders.isNotEmpty) ...[
                  const Divider(height: 20),
                  Row(
                    children: [
                      Text(
                        context.t('total'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      Text(
                        formatBirr(bill.total),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                if (!mayOrder)
                  const SizedBox.shrink()
                else if (table.status == TableStatus.free)
                  FilledButton.icon(
                    onPressed: () {
                      repo.seatTable(table.id, 2, me);
                      Navigator.of(sheet).pop();
                      Navigator.of(context)
                          .pushNamed('/pos', arguments: table.id);
                    },
                    icon: const Icon(Icons.event_seat_rounded),
                    label: Text(context.t('seatGuests')),
                  )
                else ...[
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      Navigator.of(context)
                          .pushNamed('/pos', arguments: table.id);
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: Text(context.t('newOrder')),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: table.status == TableStatus.billRequested
                        ? null
                        : () {
                            repo.requestBill(table.id);
                            Navigator.of(sheet).pop();
                            showToast(
                              context,
                              '${table.label} · ${context.t('billRequested')}',
                            );
                          },
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: Text(context.t('requestBill')),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
