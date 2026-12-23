import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../domain/restaurant_repository.dart';
import '../widgets/charts.dart';
import '../widgets/bill_widgets.dart';
import '../widgets/common.dart';
import '../widgets/food_art.dart';
import '../widgets/staff_invite.dart';

/// Sales, payment mix, top dishes, alerts and who is on shift.
class OwnerDashboardScreen extends StatelessWidget {
  const OwnerDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: bulaAppBar(
      context,
      context.t('owner'),
      subtitle: Text(context.repo.restaurantName),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: const [MaxWidth(child: OwnerOverview())],
    ),
  );
}

/// Shared by the tablet dashboard and the web admin overview.
class OwnerOverview extends StatelessWidget {
  const OwnerOverview({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final sales = repo.hourlySalesSantim.fold(0, (s, v) => s + v);
    // The demo adds a morning's worth of earlier orders and a trend.
    final orderCount = (repo.isDemo ? 86 : 0) + repo.orders.length;
    final tips = repo.tips.fold(0, (s, t) => s + t.totalSantim);
    final w = MediaQuery.sizeOf(context).width;
    final kpiCols = w >= 900 ? 4 : 2;
    final kpis = [
      KpiCard(
        label: context.t('sales'),
        value: formatBirr(sales),
        icon: Icons.trending_up_rounded,
        color: BulaColors.green,
        delta: repo.isDemo ? '+12%' : null,
      ),
      KpiCard(
        label: context.t('ordersCount'),
        value: '$orderCount',
        icon: Icons.receipt_long_rounded,
        color: BulaColors.blue,
      ),
      KpiCard(
        label: context.t('avgTicket'),
        value: formatBirr(orderCount == 0 ? 0 : sales ~/ orderCount),
        icon: Icons.local_dining_rounded,
        color: BulaColors.accent,
      ),
      KpiCard(
        label: context.t('tipsToday'),
        value: formatBirr(tips),
        icon: Icons.volunteer_activism_rounded,
        color: BulaColors.alert,
      ),
    ];
    final chart = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('salesByHour'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${context.t(context.repo.isDemo ? 'todaySoFar' : 'todaySoFarReal')} · ${context.t('birrAxis')}',
              style: const TextStyle(color: BulaColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            HourlyBars(values: repo.hourlySalesSantim),
          ],
        ),
      ),
    );
    final mix = _PaymentMix(repo: repo);
    final wide = w >= 900;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Rows sized by content (a fixed grid cell height either clips the
        // card or leaves empty space, depending on font metrics).
        for (var r = 0; r < kpis.length; r += kpiCols) ...[
          if (r > 0) const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = r; c < r + kpiCols; c++) ...[
                if (c > r) const SizedBox(width: 12),
                Expanded(
                  child: c < kpis.length ? kpis[c] : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (wide)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: chart),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: mix),
              ],
            ),
          )
        else ...[
          chart,
          const SizedBox(height: 12),
          mix,
        ],
        const SizedBox(height: 12),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(child: _TopDishes()),
              const SizedBox(width: 12),
              const Expanded(child: _Alerts()),
              const SizedBox(width: 12),
              const Expanded(child: _OnShift()),
            ],
          )
        else ...const [
          _Alerts(),
          SizedBox(height: 12),
          _TopDishes(),
          SizedBox(height: 12),
          _OnShift(),
        ],
      ],
    );
  }
}

class _PaymentMix extends StatelessWidget {
  const _PaymentMix({required this.repo});
  final RestaurantRepository repo;
  @override
  Widget build(BuildContext context) {
    final by = <PayMethod, int>{};
    for (final p in repo.payments) {
      by[p.method] = (by[p.method] ?? 0) + p.amountSantim;
    }
    final entries = by.entries.toList();
    // Largest remainder: legend sums to exactly 100 and the centre figure is
    // the sum of the same rounded legend values (QA-011).
    final pct = wholePercents([for (final e in entries) e.value]);
    var digital = 0;
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].key != PayMethod.cash) digital += pct[i];
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('paymentMix'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              context.t(context.repo.isDemo ? 'todaySoFar' : 'todaySoFarReal'),
              style: const TextStyle(color: BulaColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Donut(
                  slices: [
                    for (final e in by.entries) (payColor(e.key), e.value),
                  ],
                  center: Text(
                    '$digital%\n${context.t('digital')}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, e) in entries.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: payColor(e.key),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  payLabel(context, e.key),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '${pct[i]}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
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

class _TopDishes extends StatelessWidget {
  const _TopDishes();
  @override
  Widget build(BuildContext context) {
    final menu = context.repo.menu;
    final counts = <String, int>{
      // Earlier sales, in the demo only.
      if (context.repo.isDemo) ...{
        'm-kitfo': 31,
        'm-beyaynetu': 27,
        'm-doro': 22,
        'm-buna': 64,
        'm-shiro': 25,
      },
    };
    for (final o in context.repo.orders) {
      for (final l in o.lines) {
        counts[l.item.id] = (counts[l.item.id] ?? 0) + l.qty;
      }
    }
    final onMenu = {for (final m in menu) m.id};
    final top = counts.entries.where((e) => onMenu.contains(e.key)).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('topDishes'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            for (final e in top.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: FoodArt(
                        menu.firstWhere((m) => m.id == e.key).art,
                        radius: 10,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.b(menu.firstWhere((m) => m.id == e.key).name),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${e.value}×',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Alerts extends StatelessWidget {
  const _Alerts();
  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final low = repo.stock.where((s) => s.low).toList();
    final review = repo.payments
        .where((p) => p.state == MatchState.needsReview)
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('alerts'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            // Bill adjustments waiting for the owner (four-eyes rule).
            if (repo.pendingAdjustments.isNotEmpty) ...[
              Text(
                context.t('approvals'),
                key: const Key('owner-approvals'),
                style: const TextStyle(
                  color: BulaColors.accentInk,
                  fontWeight: FontWeight.w800,
                ),
              ),
              for (final a in repo.pendingAdjustments)
                ApprovalTile(adjustment: a),
              const Divider(),
            ],
            for (final p in review)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1FD9433B),
                  child: Icon(
                    Icons.sms_failed_rounded,
                    color: BulaColors.alert,
                  ),
                ),
                title: Text(
                  context.t('unmatchedAlert'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${p.tableLabel} · ${formatBirr(p.amountSantim)}',
                ),
                onTap: () => Navigator.of(context).pushNamed('/cashier'),
              ),
            for (final s in low)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0x2EFFC20E),
                  child: Icon(
                    Icons.inventory_2_rounded,
                    color: BulaColors.accent,
                  ),
                ),
                title: Text(
                  '${context.t('lowStockAlert')}: ${context.b(s.name)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${formatQty(s.onHand)} / ${formatQty(s.par)} ${context.b(s.unit)}',
                ),
                onTap: () => Navigator.of(context).pushNamed('/supplies'),
              ),
          ],
        ),
      ),
    );
  }
}

class _OnShift extends StatelessWidget {
  const _OnShift();
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.t('onShift'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                key: const Key('dash-add-staff'),
                onPressed: () => showAddStaff(context),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(context.t('addStaff')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final s in context.repo.staff.where(
            (s) => s.role != StaffRole.owner,
          ))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: StaffAvatar(s, size: 38),
              title: Text(
                context.b(s.name),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(roleLabel(context, s.role)),
              trailing: const Icon(
                Icons.circle,
                color: BulaColors.green,
                size: 12,
              ),
            ),
        ],
      ),
    ),
  );
}
