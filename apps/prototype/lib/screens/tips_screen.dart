import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Waiter tips: per-waiter totals (cash / digital), add a tip, pay out.
class TipsScreen extends StatelessWidget {
  const TipsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final me = context.me!;
    // RBAC: a waiter sees only their own tips; cashier records tips; only
    // the owner approves a payout.
    final tips = [
      for (final t in repo.tips)
        if (me.role != StaffRole.waiter || t.waiterId == me.id) t,
    ];
    final mayRecord =
        me.role == StaffRole.cashier || me.role == StaffRole.owner;
    final mayPayOut = me.role == StaffRole.owner;
    final total = tips.fold(0, (s, t) => s + t.totalSantim);
    final cash = tips.fold(0, (s, t) => s + t.cashSantim);
    final max = tips.fold(1, (m, t) => t.totalSantim > m ? t.totalSantim : m);
    return Scaffold(
      appBar: bulaAppBar(context, context.t('tips')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          MaxWidth(
            width: 900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [BulaColors.brand, BulaColors.brandBright],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.t('tipsToday'),
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              formatBirr(total),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${context.t('cash')} ${formatBirr(cash)} · ${context.t('digital')} ${formatBirr(total - cash)}',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.volunteer_activism_rounded,
                        color: BulaColors.accent,
                        size: 54,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: BulaColors.muted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          context.t('tipRule'),
                          style: const TextStyle(color: BulaColors.muted),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                for (final t in tips)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                StaffAvatar(
                                  repo.staffById(t.waiterId)!,
                                  size: 46,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.b(
                                          repo.staffById(t.waiterId)!.name,
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16,
                                        ),
                                      ),
                                      Text(
                                        '${context.t('cash')} ${formatBirr(t.cashSantim)} · ${context.t('digital')} ${formatBirr(t.digitalSantim)}',
                                        style: const TextStyle(
                                          color: BulaColors.muted,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  formatBirr(t.totalSantim),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 18,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: t.cashSantim + 1,
                                    child: Container(
                                      height: 8,
                                      color: BulaColors.accent,
                                    ),
                                  ),
                                  Expanded(
                                    flex: t.digitalSantim + 1,
                                    child: Container(
                                      height: 8,
                                      color: BulaColors.blue,
                                    ),
                                  ),
                                  Expanded(
                                    flex: max - t.totalSantim + 1,
                                    child: Container(
                                      height: 8,
                                      color: BulaColors.tint,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                runSpacing: 8,
                                spacing: 8,
                                children: [
                                  if (mayRecord)
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _addTip(context, t.waiterId),
                                      icon: const Icon(Icons.add_rounded),
                                      label: Text(context.t('addTip')),
                                    ),

                                  if (t.paidOut)
                                    Pill(
                                      context.t('paidOut'),
                                      color: BulaColors.green,
                                      icon: Icons.check_rounded,
                                    )
                                  else if (mayPayOut)
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: BulaColors.green,
                                      ),
                                      onPressed: () =>
                                          repo.payOutTip(t.waiterId),
                                      icon: const Icon(Icons.payments_rounded),
                                      label: Text(context.t('payOut')),
                                    ),
                                ],
                              ),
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
      ),
    );
  }

  void _addTip(BuildContext context, String waiterId) {
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.t('addTip')),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final birr in [20, 50, 100, 200])
              for (final digital in [false, true])
                BulaChip(
                  icon: digital
                      ? Icons.phone_android_rounded
                      : Icons.payments_rounded,
                  label:
                      '$birr ETB · ${context.t(digital ? 'digital' : 'cash')}',
                  onTap: () {
                    context.repo.addTip(waiterId, birr * 100, digital: digital);
                    Navigator.of(d).pop();
                  },
                ),
          ],
        ),
      ),
    );
  }
}
