import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/bill_widgets.dart';
import '../widgets/common.dart';

/// Cashier: take payment for open bills; reconcile digital payments against
/// bank/telebirr SMS (matching is simulated in the prototype).
class CashierScreen extends StatefulWidget {
  const CashierScreen({super.key});
  @override
  State<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends State<CashierScreen> {
  String? selected;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final open =
        [
          for (final t in repo.tables)
            if (repo.ordersForTable(t.id).isNotEmpty) t,
        ]..sort(
          (a, b) => (b.status == TableStatus.billRequested ? 1 : 0).compareTo(
            a.status == TableStatus.billRequested ? 1 : 0,
          ),
        );
    // A table that was just paid leaves the list, but its panel stays to
    // show the "Paid" confirmation until another bill is chosen.
    final wide = context.wide;

    final list = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final t in open)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              color: selected == t.id ? BulaColors.tint : Colors.white,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                leading: CircleAvatar(
                  backgroundColor: BulaColors.brand,
                  child: Text(
                    t.label.replaceAll('VIP ', 'V'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                title: Text(
                  '${context.t('table')} ${t.label}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${t.guests} ${context.t('guests')} · ${t.seatedMinutesAgo}′',
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatBirr(repo.dueFor(t.id) - repo.paidFor(t.id)),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (t.status == TableStatus.billRequested)
                      Pill(
                        context.t('billRequested'),
                        color: const Color(0xFF8E5BB5),
                      ),
                  ],
                ),
                onTap: () {
                  if (wide) {
                    setState(() => selected = t.id);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: bulaAppBar(
                            context,
                            '${context.t('table')} ${t.label}',
                          ),
                          body: _BillPanel(tableId: t.id),
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ),
      ],
    );

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: bulaAppBar(
          context,
          context.t('cashier'),
          subtitle: Text(context.repo.restaurantName),
        ),
        body: Column(
          children: [
            const HubStatusBar(),
            TabBar(
              labelColor: BulaColors.brand,
              indicatorColor: BulaColors.brandBright,
              tabs: [
                Tab(
                  icon: const Icon(Icons.receipt_long_rounded),
                  text: '${context.t('openBills')} (${open.length})',
                ),
                Tab(
                  icon: const Icon(Icons.fact_check_rounded),
                  text: context.t('reconcile'),
                ),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  wide
                      ? Row(
                          children: [
                            SizedBox(width: 400, child: list),
                            const VerticalDivider(width: 1),
                            Expanded(
                              child: selected == null
                                  ? Center(
                                      child: Text(
                                        context.t('chooseBill'),
                                        style: const TextStyle(
                                          color: BulaColors.muted,
                                          fontSize: 16,
                                        ),
                                      ),
                                    )
                                  : _BillPanel(
                                      key: ValueKey(selected),
                                      tableId: selected!,
                                    ),
                            ),
                          ],
                        )
                      : list,
                  const _Reconciliation(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BillPanel extends StatefulWidget {
  const _BillPanel({super.key, required this.tableId});
  final String tableId;
  @override
  State<_BillPanel> createState() => _BillPanelState();
}

class _BillPanelState extends State<_BillPanel> {
  PayMethod method = PayMethod.telebirr;
  PaymentRecord? pending;
  bool done = false;

  /// What the next payment takes: null = the whole balance.
  int? part;
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final table = repo.tableById(widget.tableId);
    final orders = repo.ordersForTable(table.id);
    // The bill is closed once the last payment covered it.
    if (done || orders.isEmpty) {
      return _Paid(amount: pending?.amountSantim ?? 0, label: table.label);
    }
    final bill = repo.billFor(table.id);
    final adjustments = repo.adjustmentsFor(table.id);
    final approved = [
      for (final a in adjustments)
        if (a.status == AdjustmentStatus.approved) a,
    ];
    final waiting = [
      for (final a in adjustments)
        if (a.status == AdjustmentStatus.pending) a,
    ];
    final due = repo.dueFor(table.id);
    final paid = repo.paidFor(table.id);
    final open = due - paid;
    final take = (part ?? open).clamp(0, open);
    // Portions of each line already asked for or taken off.
    int asked(Order o, int i) => adjustments
        .where(
          (a) =>
              a.orderId == o.id &&
              a.lineIndex == i &&
              a.status != AdjustmentStatus.rejected,
        )
        .fold(0, (s, a) => s + a.qty!);
    return MaxWidth(
      width: 620,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Row(
                    children: [
                      const BulaMark(size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          repo.restaurantName,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        '${context.t('table')} ${table.label}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const Divider(height: 26),
                  for (final o in orders)
                    for (final (i, l) in o.lines.indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 32,
                              child: Text(
                                '${l.qty}×',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(child: Text(context.b(l.item.name))),
                            Text(formatBirr(l.totalSantim)),
                            IconButton(
                              key: Key('remove-${o.id}-$i'),
                              tooltip: context.t('removeItem'),
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(
                                Icons.remove_circle_outline_rounded,
                                size: 20,
                                color: BulaColors.muted,
                              ),
                              onPressed: asked(o, i) < l.qty && pending == null
                                  ? () =>
                                        requestRemoval(context, table.id, o, i)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                  const Divider(height: 26),
                  _row(context.t('subtotal'), formatBirr(bill.subtotal)),
                  _row(
                    '${context.t('serviceLabel')} ${TaxSettings.pct(bill.tax.serviceBp)}%',
                    formatBirr(bill.service),
                  ),
                  _row(
                    '${context.t(bill.tax.pricesIncludeVat ? 'vatIncluded' : 'vatAdded')} ${TaxSettings.pct(bill.tax.vatBp)}%',
                    formatBirr(bill.vat),
                    muted: bill.tax.pricesIncludeVat,
                  ),
                  for (final a in approved)
                    _row(
                      adjustmentLabel(context, a),
                      '-${formatBirr(a.amountSantim)}',
                      key: Key('adj-row-${a.id}'),
                    ),
                  for (final a in waiting)
                    ApprovalTile(adjustment: a, dense: true),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        context.t('total'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        formatBirr(due),
                        key: const Key('bill-due'),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  if (paid > 0) ...[
                    _row(context.t('alreadyPaid'), formatBirr(paid)),
                    _row(
                      context.t('balance'),
                      formatBirr(open),
                      key: const Key('bill-balance'),
                      bold: true,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    context.t('notFiscal'),
                    key: const Key('not-fiscal'),
                    style: const TextStyle(
                      color: BulaColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('bill-discount'),
                        onPressed: open > 0 && pending == null
                            ? () => requestDiscount(context, table.id)
                            : null,
                        icon: const Icon(Icons.percent_rounded, size: 18),
                        label: Text(context.t('discount')),
                      ),
                      OutlinedButton.icon(
                        key: const Key('bill-receipt'),
                        onPressed: () => showReceipt(context, table.id),
                        icon: const Icon(Icons.receipt_rounded, size: 18),
                        label: Text(context.t('receipt')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SectionTitle(context.t('payWith')),
          if (pending == null) ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final m in PayMethod.values)
                  _MethodTile(
                    method: m,
                    selected: method == m,
                    onTap: () => setState(() => method = m),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            // Split bills: pay all, half, or any amount; then the rest.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                BulaChip(
                  key: const Key('pay-all'),
                  label: context.t('payAll'),
                  selected: part == null,
                  onTap: () => setState(() {
                    part = null;
                    _amount.clear();
                  }),
                ),
                BulaChip(
                  key: const Key('pay-half'),
                  label: context.t('payHalf'),
                  selected: part != null && part == open ~/ 2,
                  onTap: () => setState(() {
                    part = open ~/ 2;
                    _amount.text = formatBirr(part!, withUnit: false);
                  }),
                ),
                SizedBox(
                  width: 150,
                  child: TextField(
                    key: const Key('pay-amount'),
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: context.t('payAmount'),
                    ),
                    onChanged: (v) => setState(() => part = parseBirr(v)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('take-payment'),
              style: FilledButton.styleFrom(
                backgroundColor: BulaColors.green,
                minimumSize: const Size(0, 56),
              ),
              onPressed: take > 0
                  ? () {
                      final p = repo.startPayment(
                        table.id,
                        method,
                        amountSantim: take,
                      );
                      final closed = repo.ordersForTable(table.id).isEmpty;
                      setState(() {
                        part = null;
                        _amount.clear();
                        if (method == PayMethod.cash) {
                          pending = closed ? p : null;
                          done = closed;
                        } else {
                          pending = p;
                        }
                      });
                      if (method == PayMethod.cash && !closed) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.t('partPaid'))),
                        );
                      }
                    }
                  : null,
              icon: const Icon(Icons.lock_rounded),
              label: Text('${context.t('takePayment')} · ${formatBirr(take)}'),
            ),
          ] else
            Card(
              color: const Color(0xFFFFF6D6),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          payIcon(pending!.method),
                          color: payColor(pending!.method),
                          size: 30,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '${context.t('waitingSms')} · ${formatBirr(pending!.amountSantim)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      context.t('waitingSmsSub'),
                      style: const TextStyle(color: BulaColors.brandSoft),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      pending!.reference,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        color: BulaColors.muted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      key: const Key('simulate-sms'),
                      onPressed: () {
                        repo.confirmPayment(pending!.id);
                        final closed = repo.ordersForTable(table.id).isEmpty;
                        setState(() {
                          done = closed;
                          if (!closed) pending = null;
                        });
                        if (!closed) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(context.t('partPaid'))),
                          );
                        }
                      },
                      icon: const Icon(Icons.sms_rounded),
                      label: Text(context.t('simulateSms')),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(
    String a,
    String b, {
    bool muted = false,
    bool bold = false,
    Key? key,
  }) {
    final style = TextStyle(
      color: muted ? BulaColors.muted : null,
      fontSize: muted ? 12 : 14,
      fontWeight: bold ? FontWeight.w800 : null,
    );
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(a, style: style)),
          const SizedBox(width: 8),
          Text(b, style: style),
        ],
      ),
    );
  }
}

/// "120" or "120.50" typed by the cashier, in santim; null if not a number.
int? parseBirr(String v) {
  final m = RegExp(r'^\s*(\d{1,7})(?:[.,](\d{1,2}))?\s*$').firstMatch(v);
  if (m == null) return null;
  final cents = (m.group(2) ?? '').padRight(2, '0');
  return int.parse(m.group(1)!) * 100 + int.parse(cents);
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({
    required this.method,
    required this.selected,
    required this.onTap,
  });
  final PayMethod method;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 150,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: selected
            ? payColor(method).withValues(alpha: 0.1)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? payColor(method) : const Color(0x1A000000),
          width: selected ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(payIcon(method), color: payColor(method)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              payLabel(context, method),
              style: const TextStyle(fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Paid extends StatelessWidget {
  const _Paid({required this.amount, required this.label});
  final int amount;
  final String label;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.5, end: 1),
          duration: const Duration(milliseconds: 400),
          curve: Curves.elasticOut,
          builder: (_, s, child) => Transform.scale(scale: s, child: child),
          child: const CircleAvatar(
            radius: 46,
            backgroundColor: BulaColors.green,
            child: Icon(Icons.check_rounded, color: Colors.white, size: 54),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          context.t('paid'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          '${context.t('table')} $label · ${formatBirr(amount)}',
          style: const TextStyle(color: BulaColors.muted, fontSize: 16),
        ),
      ],
    ),
  );
}

class _Reconciliation extends StatelessWidget {
  const _Reconciliation();
  @override
  Widget build(BuildContext context) {
    final pays = context.repo.payments;
    int sum(PayMethod m, {bool matchedOnly = false}) => pays
        .where(
          (p) =>
              p.method == m && (!matchedOnly || p.state == MatchState.matched),
        )
        .fold(0, (s, p) => s + p.amountSantim);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MaxWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final m in PayMethod.values)
                    SizedBox(
                      width: 220,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    payIcon(m),
                                    color: payColor(m),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      payLabel(context, m),
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                formatBirr(sum(m, matchedOnly: true)),
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${context.t('expected')} ${formatBirr(sum(m))}',
                                style: const TextStyle(
                                  color: BulaColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 8),
                              LinearProgressIndicator(
                                value: sum(m) == 0
                                    ? 1
                                    : sum(m, matchedOnly: true) / sum(m),
                                color: sum(m) == sum(m, matchedOnly: true)
                                    ? BulaColors.green
                                    : BulaColors.accent,
                                backgroundColor: BulaColors.tint,
                                minHeight: 6,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              SectionTitle(context.t('today')),
              Card(
                child: Column(
                  children: [
                    for (final p in pays) ...[
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: payColor(p.method)
                              .withValues(alpha: 0.12),
                          child: Icon(
                            payIcon(p.method),
                            color: payColor(p.method),
                          ),
                        ),
                        title: Text(
                          '${formatBirr(p.amountSantim)} · ${p.tableLabel}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          p.state == MatchState.needsReview
                              ? context.t('reviewWhy')
                              : '${payLabel(context, p.method)} · ${p.reference} · ${p.minutesAgo}′',
                        ),
                        trailing: switch (p.state) {
                          MatchState.matched => Pill(
                            context.t('matched'),
                            color: BulaColors.green,
                            icon: Icons.verified_rounded,
                          ),
                          MatchState.waiting => Pill(
                            context.t('waiting'),
                            color: BulaColors.accent,
                            icon: Icons.hourglass_top_rounded,
                          ),
                          MatchState.needsReview => FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: BulaColors.alert,
                              minimumSize: const Size(0, 38),
                            ),
                            onPressed: () => context.repo.resolvePayment(p.id),
                            child: Text(context.t('resolve')),
                          ),
                        },
                      ),
                      const Divider(),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
