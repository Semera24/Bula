import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Restaurant onboarding: four steps, everything editable later.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int step = 0;
  String type = 'both';
  bool service = true;
  final tables = {'indoor': 8, 'terrace': 5, 'vip': 2};
  final pays = {
    PayMethod.telebirr,
    PayMethod.cbeBirr,
    PayMethod.cbeTransfer,
    PayMethod.cash,
  };
  late final name = TextEditingController(text: context.repo.restaurantName);
  late final city = TextEditingController(
    text: context.b(context.repo.restaurantArea),
  );

  static const _steps = [
    'stepBusiness',
    'stepTables',
    'stepPayments',
    'stepStaff',
  ];
  static const _icons = [
    Icons.storefront_rounded,
    Icons.table_restaurant_rounded,
    Icons.account_balance_wallet_rounded,
    Icons.groups_rounded,
  ];

  @override
  void dispose() {
    name.dispose();
    city.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = context.wide;
    final form = Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Progress(
            step: step,
            labels: [for (final s in _steps) context.t(s)],
            icons: _icons,
          ),
          const SizedBox(height: 26),
          Expanded(child: SingleChildScrollView(child: _body(context))),
          const SizedBox(height: 16),
          Row(
            children: [
              if (step > 0)
                OutlinedButton(
                  onPressed: () => setState(() => step--),
                  child: Text(context.t('back')),
                ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () {
                  if (step < 3) {
                    setState(() => step++);
                  } else {
                    Navigator.of(context).pushReplacementNamed('/login');
                  }
                },
                icon: Icon(
                  step < 3 ? Icons.arrow_forward_rounded : Icons.check_rounded,
                ),
                label: Text(context.t(step < 3 ? 'continue' : 'finish')),
              ),
            ],
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: 380,
                color: BulaColors.brand,
                padding: const EdgeInsets.all(32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const BulaWordmark(light: true),
                    const Spacer(),
                    Text(
                      context.t('setupTitle'),
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      context.t('setupSub'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 16,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      context.t('appTagline'),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                    child: Row(
                      children: [
                        if (!wide) const BulaWordmark(),
                        const Spacer(),
                        const LangButton(),
                        IconButton(
                          tooltip: context.t('back'),
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            final nav = Navigator.of(context);
                            if (nav.canPop()) {
                              nav.pop();
                            } else {
                              nav.pushNamedAndRemoveUntil('/', (_) => false);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: MaxWidth(width: 720, child: form)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final h = Theme.of(context).textTheme.headlineSmall;
    switch (step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('setupTitle'), style: h),
            const SizedBox(height: 20),
            TextField(
              controller: name,
              decoration: InputDecoration(
                labelText: context.t('restaurantName'),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: city,
              decoration: InputDecoration(labelText: context.t('city')),
            ),
            const SizedBox(height: 18),
            Text(
              context.t('type'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in ['café', 'restaurant', 'both'])
                  BulaChip(
                    label: context.t(k),
                    selected: type == k,
                    onTap: () => setState(() => type = k),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            // QA-004: no casual hub switch. Making a device the hub is an
            // owner-only step with secure pairing (Devices & hub).
            Card(
              child: ListTile(
                key: const Key('hub-setup-info'),
                leading: const Icon(
                  Icons.router_rounded,
                  color: BulaColors.green,
                ),
                title: Text(context.t('hubDevice')),
                subtitle: Text(context.t('hubSetupLater')),
              ),
            ),
          ],
        );
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('tablesHow'), style: h),
            const SizedBox(height: 16),
            for (final area in tables.keys)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.chair_alt_rounded,
                          color: BulaColors.brandSoft,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.b(_area(area)),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        IconButton.outlined(
                          onPressed: () => setState(
                            () =>
                                tables[area] = (tables[area]! - 1).clamp(0, 60),
                          ),
                          icon: const Icon(Icons.remove_rounded),
                        ),
                        SizedBox(
                          width: 46,
                          child: Text(
                            '${tables[area]}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton.filled(
                          onPressed: () =>
                              setState(() => tables[area] = tables[area]! + 1),
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Card(
              child: SwitchListTile(
                value: service,
                onChanged: (v) => setState(() => service = v),
                title: Text(context.t('serviceCharge')),
                secondary: const Icon(Icons.percent_rounded),
              ),
            ),
          ],
        );
      case 2:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('paymentsHow'), style: h),
            const SizedBox(height: 16),
            for (final m in PayMethod.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: CheckboxListTile(
                    value: pays.contains(m),
                    onChanged: (v) =>
                        setState(() => v! ? pays.add(m) : pays.remove(m)),
                    secondary: CircleAvatar(
                      backgroundColor: payColor(m).withValues(alpha: 0.14),
                      child: Icon(payIcon(m), color: payColor(m)),
                    ),
                    title: Text(
                      payLabel(context, m),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
          ],
        );
      default:
        final staff = context.repo.staff;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('staffHow'), style: h),
            const SizedBox(height: 16),
            for (final s in staff)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    leading: StaffAvatar(s),
                    title: Text(
                      context.b(s.name),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(roleLabel(context, s.role)),
                    trailing: const Icon(
                      Icons.check_circle_rounded,
                      color: BulaColors.green,
                    ),
                  ),
                ),
              ),
          ],
        );
    }
  }

  Bilingual _area(String id) => switch (id) {
    'indoor' => const Bilingual('Indoor', 'ውስጥ'),
    'terrace' => const Bilingual('Terrace', 'በረንዳ'),
    _ => const Bilingual('VIP', 'ቪአይፒ'),
  };
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.step,
    required this.labels,
    required this.icons,
  });
  final int step;
  final List<String> labels;
  final List<IconData> icons;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < labels.length; i++) ...[
        Expanded(
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: i <= step ? BulaColors.brand : BulaColors.tint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  i < step ? Icons.check_rounded : icons[i],
                  color: i <= step ? BulaColors.accent : BulaColors.muted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                labels[i],
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: i == step ? FontWeight.w800 : FontWeight.w500,
                  color: i <= step ? BulaColors.ink : BulaColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}
