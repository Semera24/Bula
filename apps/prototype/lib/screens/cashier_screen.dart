import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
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
    if (selected != null && !open.any((t) => t.id == selected)) selected = null;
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
                      formatBirr(repo.billFor(t.id).total),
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

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final table = repo.tableById(widget.tableId);
    if (done) {
      return _Paid(amount: pending?.amountSantim ?? 0, label: table.label);
    }
    final orders = repo.ordersForTable(table.id);
    final bill = repo.billFor(table.id);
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
                    for (final l in o.lines)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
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
                        formatBirr(bill.total),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.t('notFiscal'),
                    key: const Key('not-fiscal'),
                    style: const TextStyle(
                      color: BulaColors.muted,
                      fontSize: 12,
                    ),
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
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: BulaColors.green,
                minimumSize: const Size(0, 56),
              ),
              onPressed: () {
                final p = repo.startPayment(table.id, method);
                setState(() {
                  pending = p;
                  done = method == PayMethod.cash;
                });
              },
              icon: const Icon(Icons.lock_rounded),
              label: Text(
                '${context.t('takePayment')} · ${formatBirr(bill.total)}',
              ),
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
                            context.t('waitingSms'),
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
                      onPressed: () {
                        repo.confirmPayment(pending!.id);
                        setState(() => done = true);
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

  Widget _row(String a, String b, {bool muted = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Text(
          a,
          style: TextStyle(
            color: muted ? BulaColors.muted : null,
            fontSize: muted ? 12 : 14,
          ),
        ),
        const Spacer(),
        Text(
          b,
          style: TextStyle(
            color: muted ? BulaColors.muted : null,
            fontSize: muted ? 12 : 14,
          ),
        ),
      ],
    ),
  );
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
                                  Text(
                                    payLabel(context, m),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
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
