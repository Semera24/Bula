import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Kitchen supplies (stock levels, receive deliveries) and expenses.
class SuppliesScreen extends StatelessWidget {
  const SuppliesScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: bulaAppBar(context, context.t('supplies')),
      floatingActionButton: Builder(
        builder: (c) => FloatingActionButton.extended(
          backgroundColor: BulaColors.berbere,
          foregroundColor: Colors.white,
          onPressed: () => _addExpense(c),
          icon: const Icon(Icons.add_card_rounded),
          label: Text(context.t('addExpense')),
        ),
      ),
      body: Column(
        children: [
          TabBar(
            labelColor: BulaColors.coffee,
            indicatorColor: BulaColors.berbere,
            tabs: [
              Tab(
                icon: const Icon(Icons.inventory_2_rounded),
                text: context.t('stock'),
              ),
              Tab(
                icon: const Icon(Icons.request_quote_rounded),
                text: context.t('expenses'),
              ),
            ],
          ),
          const Expanded(child: TabBarView(children: [_Stock(), _Expenses()])),
        ],
      ),
    ),
  );

  void _addExpense(BuildContext context) {
    final amount = TextEditingController();
    final supplier = TextEditingController();
    var cat = 0;
    var method = PayMethod.cash;
    const cats = [
      Bilingual('Vegetables', 'አትክልት'),
      Bilingual('Meat', 'ስጋ'),
      Bilingual('Spices', 'ቅመማ ቅመም'),
      Bilingual('Injera supply', 'የእንጀራ አቅርቦት'),
      Bilingual('Gas & charcoal', 'ጋዝና ከሰል'),
    ];
    showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(context.t('addExpense')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.t('amount'),
                    prefixIcon: const Icon(Icons.payments_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: supplier,
                  decoration: InputDecoration(
                    labelText: context.t('supplier'),
                    prefixIcon: const Icon(Icons.store_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.t('category'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < cats.length; i++)
                      BulaChip(
                        label: context.b(cats[i]),
                        selected: cat == i,
                        onTap: () => set(() => cat = i),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in [
                      PayMethod.cash,
                      PayMethod.telebirr,
                      PayMethod.cbeTransfer,
                    ])
                      BulaChip(
                        icon: payIcon(m),
                        label: payLabel(context, m),
                        selected: method == m,
                        onTap: () => set(() => method = m),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(d).pop(),
              child: Text(context.t('cancel')),
            ),
            FilledButton(
              onPressed: () {
                // Parse whole birr and optional santim without floating point.
                final parts = amount.text.trim().split('.');
                final birr = int.tryParse(parts.first.replaceAll(',', '')) ?? 0;
                final cents = parts.length > 1
                    ? int.tryParse(parts[1].padRight(2, '0').substring(0, 2)) ??
                          0
                    : 0;
                final santim = birr * 100 + cents;
                if (santim <= 0) return;
                context.repo.addExpense(
                  Expense(
                    id: 'e${DateTime.now().microsecondsSinceEpoch}',
                    category: cats[cat],
                    supplier: supplier.text.trim().isEmpty
                        ? '—'
                        : supplier.text.trim(),
                    amountSantim: santim,
                    method: method,
                    daysAgo: 0,
                  ),
                );
                Navigator.of(d).pop();
                showToast(
                  context,
                  '${context.t('expenses')} · ${formatBirr(santim)}',
                );
              },
              child: Text(context.t('save')),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stock extends StatelessWidget {
  const _Stock();
  @override
  Widget build(BuildContext context) {
    final stock = context.repo.stock;
    final low = stock.where((s) => s.low).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        MaxWidth(
          width: 900,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (low.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: BulaColors.berbere.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: BulaColors.berbere.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: BulaColors.berbere,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${context.t('lowStockAlert')}: ${low.map((s) => context.b(s.name)).join(', ')}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: BulaColors.berbere,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              for (final s in stock)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        context.b(s.name),
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (s.low)
                                      Pill(
                                        context.t('low'),
                                        color: BulaColors.berbere,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                LinearProgressIndicator(
                                  value: s.level,
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(8),
                                  backgroundColor: BulaColors.sand,
                                  color: s.low
                                      ? BulaColors.berbere
                                      : s.level < 0.6
                                      ? BulaColors.gold
                                      : BulaColors.green,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${formatQty(s.onHand)} / ${formatQty(s.par)} ${context.b(s.unit)}',
                                  style: const TextStyle(
                                    color: BulaColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () {
                              context.repo.receiveStock(
                                s.id,
                                (s.par - s.onHand).clamp(0, s.par).toDouble(),
                              );
                              showToast(
                                context,
                                '${context.b(s.name)} · ${context.t('receive')}',
                              );
                            },
                            icon: const Icon(
                              Icons.local_shipping_rounded,
                              size: 18,
                            ),
                            label: Text(context.t('receive')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Expenses extends StatelessWidget {
  const _Expenses();
  @override
  Widget build(BuildContext context) {
    final ex = context.repo.expenses;
    final week = ex.fold(0, (s, e) => s + e.amountSantim);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        MaxWidth(
          width: 900,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KpiCard(
                label: '${context.t('expenses')} · ${context.t('weekSales')}',
                value: formatBirr(week),
                icon: Icons.request_quote_rounded,
                color: BulaColors.berbere,
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    for (final e in ex) ...[
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: payColor(e.method)
                              .withValues(alpha: 0.12),
                          child: Icon(
                            payIcon(e.method),
                            color: payColor(e.method),
                            size: 20,
                          ),
                        ),
                        title: Text(
                          context.b(e.category),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${e.supplier} · ${payLabel(context, e.method)} · ${e.daysAgo == 0 ? context.t('today') : '-${e.daysAgo}d'}',
                        ),
                        trailing: Text(
                          formatBirr(e.amountSantim),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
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
