import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import 'admin_security_screens.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';
import '../widgets/dish_card.dart';
import '../widgets/food_art.dart';
import '../widgets/staff_invite.dart';
import 'owner_dashboard_screen.dart';
import 'waiter_screen.dart' show tableColor, tableStatusLabel;

/// Owner web administration: overview, menu, tables & QR, staff, payments.
class AdminWebScreen extends StatefulWidget {
  const AdminWebScreen({super.key});
  @override
  State<AdminWebScreen> createState() => _AdminWebScreenState();
}

class _AdminWebScreenState extends State<AdminWebScreen> {
  int section = 0;
  bool _opened = false;

  // `/admin?section=backupNav` opens a section directly (deep links,
  // screenshots). Unknown names fall back to the overview.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    final name = ModalRoute.of(context)?.settings.name;
    final want = name == null
        ? null
        : Uri.parse(name).queryParameters['section'];
    final i = _nav.indexWhere((n) => n.$1 == want);
    if (i >= 0) section = i;
  }

  static const _nav = [
    ('overview', Icons.space_dashboard_rounded),
    ('menu', Icons.restaurant_menu_rounded),
    ('tablesNav', Icons.qr_code_2_rounded),
    ('staffNav', Icons.badge_rounded),
    ('paymentsNav', Icons.account_balance_rounded),
    ('rolesNav', Icons.admin_panel_settings_rounded),
    ('devicesNav', Icons.devices_rounded),
    ('backupNav', Icons.backup_rounded),
    ('reports', Icons.bar_chart_rounded),
    ('settings', Icons.settings_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = context.wide;
    final side = _Sidebar(
      items: [for (final (k, i) in _nav) (context.t(k), i)],
      selected: section,
      onSelect: (i) {
        setState(() => section = i);
        if (!wide) Navigator.of(context).maybePop();
      },
    );
    final body = switch (section) {
      0 => const OwnerOverview(),
      1 => const _MenuAdmin(),
      2 => const _TablesAdmin(),
      3 => const _StaffAdmin(),
      4 => const _PaymentsAdmin(),
      5 => const RolesAdmin(),
      6 => const DevicesAdmin(),
      7 => const BackupAdmin(),
      9 => const TaxSettingsAdmin(),
      _ => _Soon(title: context.t(_nav[section].$1)),
    };
    return Scaffold(
      backgroundColor: BulaColors.canvas,
      drawer: wide ? null : Drawer(child: side),
      appBar: wide
          ? null
          : AppBar(
              title: Text(context.t(_nav[section].$1)),
              actions: const [LangButton(), SizedBox(width: 8)],
            ),
      body: Row(
        children: [
          if (wide) SizedBox(width: 260, child: side),
          Expanded(
            child: ListView(
              // Explicit padding drops ListView's own safe-area inset, so add
              // the status-bar inset back when there is no app bar (wide).
              padding:
                  EdgeInsets.all(wide ? 28 : 16) +
                  EdgeInsets.only(
                    top: wide ? MediaQuery.paddingOf(context).top : 0,
                  ),
              children: [
                if (wide)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.t(_nav[section].$1),
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                              Text(
                                '${context.repo.restaurantName} · ${context.b(context.repo.restaurantArea)}',
                                style: const TextStyle(color: BulaColors.muted),
                              ),
                            ],
                          ),
                        ),

                        Pill(
                          context.t('demoNotice'),
                          color: BulaColors.accent,
                          icon: Icons.science_rounded,
                        ),
                        const SizedBox(width: 10),
                        const LangButton(),
                        const SizedBox(width: 6),
                        StaffAvatar(context.repo.staff.last, size: 38),
                      ],
                    ),
                  ),
                MaxWidth(width: 1280, child: body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.items,
    required this.selected,
    required this.onSelect,
  });
  final List<(String, IconData)> items;
  final int selected;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) => Container(
    color: BulaColors.brand,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 22, 22, 26),
            child: BulaWordmark(light: true),
          ),
          // Scrolls when the owner sections outgrow a short window.
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 2,
                      ),
                      child: Material(
                        color: i == selected
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Icon(
                            items[i].$2,
                            color: i == selected
                                ? BulaColors.accent
                                : Colors.white60,
                          ),
                          title: Text(
                            items[i].$1,
                            style: TextStyle(
                              color: i == selected
                                  ? Colors.white
                                  : Colors.white70,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => onSelect(i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_done_rounded,
                  color: Color(0xFF7FD3A6),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.t('offlineOk'),
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          // Back to the staff app (the owner's dashboard with its sidebar).
          TextButton.icon(
            key: const Key('admin-back-to-app'),
            onPressed: () =>
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/owner', (_) => false),
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white70),
            label: Text(
              context.t('navDashboard'),
              style: const TextStyle(color: Colors.white70),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    ),
  );
}

class _MenuAdmin extends StatelessWidget {
  const _MenuAdmin();
  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return Card(
      child: Column(
        children: [
          for (final c in repo.categories) ...[
            Container(
              color: BulaColors.tint,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                children: [
                  Icon(categoryIcon(c.id), color: BulaColors.brand, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    context.b(c.name),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
            for (final m in repo.menu.where((m) => m.categoryId == c.id))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: FoodArt(m.art, radius: 12),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m.name.en} · ${m.name.am}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            context.b(m.description),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: BulaColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (context.medium) ...[
                      if (m.fasting)
                        Pill(context.t('fasting'), color: BulaColors.green),
                      const SizedBox(width: 12),
                    ],
                    InkWell(
                      onTap: () => _editPrice(context, m),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            Text(
                              formatBirr(m.priceSantim),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.edit_rounded,
                              size: 16,
                              color: BulaColors.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Switch(
                      value: m.available,
                      activeTrackColor: BulaColors.green,
                      onChanged: (v) => repo.setItemAvailable(m.id, v),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  void _editPrice(BuildContext context, MenuItem m) {
    final c = TextEditingController(text: '${m.priceSantim ~/ 100}');
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${context.t('price')} · ${context.b(m.name)}'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: context.t('amount')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(),
            child: Text(context.t('cancel')),
          ),
          FilledButton(
            onPressed: () {
              final birr = int.tryParse(c.text.trim());
              if (birr != null && birr > 0) {
                context.repo.setItemPrice(m.id, birr * 100);
              }
              Navigator.of(d).pop();
            },
            child: Text(context.t('save')),
          ),
        ],
      ),
    );
  }
}

class _TablesAdmin extends StatelessWidget {
  const _TablesAdmin();
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1300
        ? 6
        : w >= 900
        ? 4
        : 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => showToast(context, context.t('demoNotice')),
            icon: const Icon(Icons.download_rounded),
            label: Text(context.t('printQr')),
          ),
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.82,
          children: [
            for (final t in context.repo.tables)
              Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () =>
                      Navigator.of(context).pushNamed('/menu?table=${t.id}'),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Expanded(
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: CustomPaint(
                              painter: _QrPreview(t.id.hashCode),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${context.t('table')} ${t.label}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Pill(
                          tableStatusLabel(context, t.status),
                          color: tableColor(t.status),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Decorative QR-like preview (not a scannable code; real codes come later).
class _QrPreview extends CustomPainter {
  _QrPreview(this.seed);
  final int seed;
  @override
  void paint(Canvas canvas, Size size) {
    const n = 21;
    final cell = size.width / n;
    final rnd = math.Random(seed);
    final p = Paint()..color = BulaColors.ink;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final finder =
            (x < 7 && y < 7) || (x > 13 && y < 7) || (x < 7 && y > 13);
        if (finder) continue;
        if (rnd.nextDouble() < 0.45) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), p);
        }
      }
    }
    for (final o in [Offset.zero, Offset(14 * cell, 0), Offset(0, 14 * cell)]) {
      canvas.drawRect(o & Size(7 * cell, 7 * cell), p);
      canvas.drawRect(
        (o + Offset(cell, cell)) & Size(5 * cell, 5 * cell),
        Paint()..color = Colors.white,
      );
      canvas.drawRect(
        (o + Offset(2 * cell, 2 * cell)) & Size(3 * cell, 3 * cell),
        Paint()..color = BulaColors.alert,
      );
    }
  }

  @override
  bool shouldRepaint(_QrPreview old) => old.seed != seed;
}

class _StaffAdmin extends StatelessWidget {
  const _StaffAdmin();
  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${context.repo.staff.length} · ${context.t('staffNav')}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              FilledButton.icon(
                key: const Key('add-staff'),
                onPressed: () => showAddStaff(context),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(context.t('addStaff')),
              ),
            ],
          ),
        ),
        const Divider(),
        for (final s in context.repo.staff) ...[
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 6,
            ),
            leading: StaffAvatar(s, size: 44),
            title: Text(
              '${s.name.en} · ${s.name.am}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(roleLabel(context, s.role)),
            trailing: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Pill(context.t('onShift'), color: BulaColors.green),
                if (s.role != StaffRole.owner)
                  IconButton(
                    tooltip: context.t('resetPin'),
                    onPressed: () =>
                        showAddStaff(context, forName: context.b(s.name)),
                    icon: const Icon(Icons.pin_rounded),
                  ),
              ],
            ),
          ),
          const Divider(),
        ],
      ],
    ),
  );
}

class _PaymentsAdmin extends StatelessWidget {
  const _PaymentsAdmin();
  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        for (final p in context.repo.payments) ...[
          ListTile(
            leading: CircleAvatar(
              backgroundColor: payColor(p.method).withValues(alpha: 0.12),
              child: Icon(payIcon(p.method), color: payColor(p.method)),
            ),
            title: Text(
              '${formatBirr(p.amountSantim)} · ${context.t('table')} ${p.tableLabel}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('${payLabel(context, p.method)} · ${p.reference}'),
            trailing: switch (p.state) {
              MatchState.matched => Pill(
                context.t('matched'),
                color: BulaColors.green,
              ),
              MatchState.waiting => Pill(
                context.t('waiting'),
                color: BulaColors.accent,
              ),
              MatchState.needsReview => Pill(
                context.t('review'),
                color: BulaColors.alert,
              ),
            },
          ),
          const Divider(),
        ],
      ],
    ),
  );
}

class _Soon extends StatelessWidget {
  const _Soon({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        children: [
          const Icon(
            Icons.construction_rounded,
            size: 48,
            color: BulaColors.accent,
          ),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text(
            'Planned for a later prototype round.',
            style: TextStyle(color: BulaColors.muted),
          ),
        ],
      ),
    ),
  );
}
