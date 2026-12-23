import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';
import 'cashier_screen.dart' show parseBirr;

/// Restaurant onboarding: four steps, everything editable later. In hub mode
/// (before the café is set up) a menu step is added and Finish writes the
/// tables, menu and tax to the hub.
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

  /// Hub mode, café not set up yet: Finish writes to the hub.
  late final bool writes = context.repo.needsSetup;
  final menuItems = <SetupItem>[];
  final itemName = TextEditingController();
  final itemNameAm = TextEditingController();
  final itemPrice = TextEditingController();
  String section = 'drinks';

  List<(String, IconData)> get _steps => [
    ('stepBusiness', Icons.storefront_rounded),
    ('stepTables', Icons.table_restaurant_rounded),
    if (writes) ('stepMenu', Icons.restaurant_menu_rounded),
    ('stepPayments', Icons.account_balance_wallet_rounded),
    ('stepStaff', Icons.groups_rounded),
  ];

  @override
  void dispose() {
    for (final c in [name, city, itemName, itemNameAm, itemPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String key) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(context.t(key))));

  /// Hub mode checks before leaving a step.
  bool _stepDone() {
    if (!writes) return true;
    return switch (_steps[step].$1) {
      'stepBusiness' when name.text.trim().isEmpty => _no('errName'),
      'stepTables' when tables.values.every((n) => n == 0) => _no(
        'errTablesEmpty',
      ),
      'stepMenu' when menuItems.isEmpty => _no('errMenuEmpty'),
      _ => true,
    };
  }

  bool _no(String key) {
    _say(key);
    return false;
  }

  void _addItem() {
    final en = itemName.text.trim();
    final price = parseBirr(itemPrice.text);
    if (en.isEmpty) return _say('errName');
    if (price == null || price == 0) return _say('errPrice');
    // A notice left from before would cover the Continue button.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      menuItems.add(
        SetupItem(
          section: section,
          name: Bilingual(en, itemNameAm.text.trim()),
          priceSantim: price,
        ),
      );
      itemName.clear();
      itemNameAm.clear();
      itemPrice.clear();
    });
  }

  /// Tables numbered across areas (T1, T2 …; VIP 1, VIP 2 …).
  List<SetupTable> _setupTables() {
    final out = <SetupTable>[];
    var n = 0, vip = 0;
    for (final MapEntry(key: area, value: count) in tables.entries) {
      for (var i = 0; i < count; i++) {
        out.add(
          SetupTable(
            label: area == 'vip' ? 'VIP ${++vip}' : 'T${++n}',
            area: area,
            seats: area == 'vip' ? 6 : 4,
          ),
        );
      }
    }
    return out;
  }

  void _finish() {
    final nav = Navigator.of(context);
    if (!writes) {
      nav.pushReplacementNamed('/login');
      return;
    }
    final repo = context.repo;
    repo.completeSetup(
      CafeSetup(
        name: name.text,
        area: city.text,
        tables: _setupTables(),
        menu: menuItems,
        tax: TaxSettings(
          serviceBp: service ? TaxSettings.initial.serviceBp : 0,
          vatBp: TaxSettings.initial.vatBp,
          pricesIncludeVat: TaxSettings.initial.pricesIncludeVat,
          effectiveFrom: DateTime.now(),
        ),
      ),
    );
    // A refusal is shown by the app; the owner stays here to try again.
    if (!repo.needsSetup) nav.pushNamedAndRemoveUntil('/owner', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final wide = context.wide;
    final last = _steps.length - 1;
    final form = Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Progress(
            step: step,
            labels: [for (final s in _steps) context.t(s.$1)],
            icons: [for (final s in _steps) s.$2],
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
              const SizedBox(width: 12),
              // Shrinks on a narrow phone instead of overflowing.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: const Key('setup-next'),
                    onPressed: () {
                      if (!_stepDone()) return;
                      if (step < last) {
                        setState(() => step++);
                      } else {
                        _finish();
                      }
                    },
                    icon: Icon(
                      step < last
                          ? Icons.arrow_forward_rounded
                          : Icons.check_rounded,
                    ),
                    label: Text(
                      context.t(step < last ? 'continue' : 'finish'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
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
    switch (_steps[step].$1) {
      case 'stepBusiness':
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
            // owner-only step with secure pairing (Devices & hub). In hub
            // mode this phone already is the hub.
            if (!writes)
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
      case 'stepTables':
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
      case 'stepMenu':
        return _menuStep(context, h);
      case 'stepPayments':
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

  Widget _menuStep(BuildContext context, TextStyle? h) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(context.t('menuHow'), style: h),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        children: [
          for (final k in ['drinks', 'food'])
            BulaChip(
              label: context.t(k == 'drinks' ? 'sectionDrinks' : 'sectionFood'),
              selected: section == k,
              onTap: () => setState(() => section = k),
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('setup-item-name'),
        controller: itemName,
        decoration: InputDecoration(labelText: context.t('itemName')),
      ),
      const SizedBox(height: 10),
      TextField(
        key: const Key('setup-item-am'),
        controller: itemNameAm,
        decoration: InputDecoration(labelText: context.t('itemNameAm')),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('setup-item-price'),
              controller: itemPrice,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: context.t('itemPrice')),
              onSubmitted: (_) => _addItem(),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            key: const Key('setup-item-add'),
            onPressed: _addItem,
            icon: const Icon(Icons.add_rounded),
            label: Text(context.t('addItem')),
          ),
        ],
      ),
      const SizedBox(height: 16),
      for (final (i, item) in menuItems.indexed)
        Card(
          child: ListTile(
            leading: Icon(
              item.section == 'drinks'
                  ? Icons.local_cafe_rounded
                  : Icons.restaurant_rounded,
              color: BulaColors.brandSoft,
            ),
            title: Text(
              context.b(
                item.name.am.isEmpty
                    ? Bilingual(item.name.en, item.name.en)
                    : item.name,
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(formatBirr(item.priceSantim)),
            trailing: IconButton(
              tooltip: context.t('back'),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => setState(() => menuItems.removeAt(i)),
            ),
          ),
        ),
    ],
  );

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
