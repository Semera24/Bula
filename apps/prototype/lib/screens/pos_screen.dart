import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';
import '../widgets/dish_card.dart';
import '../widgets/food_art.dart';

/// POS: pick table, tap dishes, adjust, send to kitchen.
/// Tablet: menu + order side by side. Phone: order in a bottom bar/sheet.
class PosScreen extends StatefulWidget {
  const PosScreen({super.key});
  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  String? category;
  String query = '';
  String? tableId;
  final Map<String, OrderLine> cart = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    // QA-001: only tables this user may order for (own or free).
    final mine = [
      for (final t in context.repo.tables)
        if (canOrderFor(context.me, t)) t,
    ];
    final requested = arg is String
        ? mine.where((t) => t.id == arg).firstOrNull
        : null;
    tableId ??=
        (requested ??
                mine.where((t) => t.status != TableStatus.free).firstOrNull ??
                mine.first)
            .id;
  }

  int get count => cart.values.fold(0, (s, l) => s + l.qty);
  int get subtotal => cart.values.fold(0, (s, l) => s + l.totalSantim);

  void add(MenuItem m) => setState(() {
    cart.update(m.id, (l) => l..qty += 1, ifAbsent: () => OrderLine(m, 1));
  });

  void change(String id, int d) => setState(() {
    final l = cart[id]!;
    l.qty += d;
    if (l.qty <= 0) cart.remove(id);
  });

  void send() {
    if (cart.isEmpty) return;
    final repo = context.repo;
    final me = context.scope.session.staffId!;
    final t = repo.tableById(tableId!);
    final o = repo.submitOrder(
      tableId: t.id,
      waiterId: t.waiterId ?? me,
      lines: [
        for (final l in cart.values) OrderLine(l.item, l.qty, note: l.note),
      ],
    );
    setState(cart.clear);
    showToast(
      context,
      '#${o.number} · ${t.label} · ${context.t('sentKitchen')}',
      icon: Icons.soup_kitchen_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final items = [
      for (final m in repo.menu)
        if ((category == null || m.categoryId == category) &&
            (query.isEmpty ||
                m.name.en.toLowerCase().contains(query.toLowerCase()) ||
                m.name.am.contains(query)))
          m,
    ];
    final wide = context.wide;
    final w = MediaQuery.sizeOf(context).width - (wide ? 380 : 0);
    final cols = (w / 190).floor().clamp(2, 6);
    final table = repo.tableById(tableId!);

    final menu = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => query = v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: context.t('search'),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _TablePicker(
                value: table,
                onChanged: (id) => setState(() => tableId = id),
              ),
            ],
          ),
        ),
        CategoryBar(
          selected: category,
          onSelect: (c) => setState(() => category = c),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.fromLTRB(16, 4, 16, wide ? 16 : 110),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.86,
            ),
            itemCount: items.length,
            itemBuilder: (_, i) => DishCard(
              item: items[i],
              qty: cart[items[i].id]?.qty ?? 0,
              onAdd: () => add(items[i]),
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: bulaAppBar(
        context,
        context.t('pos'),
        subtitle: Text('${context.t('table')} ${table.label}'),
      ),
      body: Column(
        children: [
          const HubStatusBar(),
          Expanded(
            child: wide
                ? Row(
                    children: [
                      Expanded(child: menu),
                      SizedBox(
                        width: 380,
                        child: _CartPanel(
                          table: table,
                          cart: cart,
                          onChange: change,
                          onSend: send,
                          onNote: (id, n) => setState(() => cart[id]!.note = n),
                        ),
                      ),
                    ],
                  )
                : menu,
          ),
        ],
      ),
      bottomSheet: wide || cart.isEmpty
          ? null
          : _PhoneCartBar(
              count: count,
              subtotal: subtotal,
              onOpen: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                backgroundColor: BulaColors.canvas,
                builder: (_) => StatefulBuilder(
                  builder: (sheetCtx, setSheet) => SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.75,
                    child: _CartPanel(
                      table: table,
                      cart: cart,
                      onChange: (id, d) {
                        change(id, d);
                        setSheet(() {});
                      },
                      onNote: (id, n) => cart[id]!.note = n,
                      onSend: () {
                        Navigator.of(sheetCtx).pop();
                        send();
                      },
                    ),
                  ),
                ),
              ),
              onSend: send,
            ),
    );
  }
}

class _TablePicker extends StatelessWidget {
  const _TablePicker({required this.value, required this.onChanged});
  final DiningTable value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final t in context.repo.tables)
        if (canOrderFor(context.me, t))
          PopupMenuItem(
            value: t.id,
            child: Text('${context.t('table')} ${t.label}'),
          ),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: BulaColors.brand,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.table_restaurant_rounded,
            color: BulaColors.accent,
            size: 18,
          ),
          const SizedBox(width: 6),
          Text(
            value.label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Icon(Icons.expand_more_rounded, color: Colors.white70),
        ],
      ),
    ),
  );
}

class _CartPanel extends StatelessWidget {
  const _CartPanel({
    required this.table,
    required this.cart,
    required this.onChange,
    required this.onSend,
    required this.onNote,
  });
  final DiningTable table;
  final Map<String, OrderLine> cart;
  final void Function(String, int) onChange;
  final void Function(String, String) onNote;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final sub = cart.values.fold(0, (s, l) => s + l.totalSantim);
    final service = sub * 10 ~/ 100;
    final total = sub + service;
    return Container(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${context.t('order')} · ${table.label}',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Pill(
                  '${table.guests} ${context.t('guests')}',
                  color: BulaColors.blue,
                  icon: Icons.person_rounded,
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: cart.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.touch_app_rounded,
                          size: 46,
                          color: BulaColors.tint,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.t('emptyCart'),
                          style: const TextStyle(color: BulaColors.muted),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    children: [
                      for (final l in cart.values)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 48,
                                height: 48,
                                child: FoodArt(l.item.art, radius: 12),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.b(l.item.name),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      formatBirr(l.totalSantim),
                                      style: const TextStyle(
                                        color: BulaColors.muted,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _QtyButton(
                                icon: Icons.remove_rounded,
                                onTap: () => onChange(l.item.id, -1),
                              ),
                              SizedBox(
                                width: 30,
                                child: Text(
                                  '${l.qty}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              _QtyButton(
                                icon: Icons.add_rounded,
                                onTap: () => onChange(l.item.id, 1),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: const BoxDecoration(color: BulaColors.canvas),
            child: Column(
              children: [
                _Line(context.t('subtotal'), formatBirr(sub)),
                _Line(context.t('service'), formatBirr(service)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      context.t('total'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.t('vatIncl'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: BulaColors.muted,
                        ),
                      ),
                    ),
                    Text(
                      formatBirr(total),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: BulaColors.brand,
                    ),
                    onPressed: cart.isEmpty ? null : onSend,
                    icon: const Icon(Icons.send_rounded),
                    label: Text(context.t('sendKitchen')),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.a, this.b);
  final String a;
  final String b;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Text(a, style: const TextStyle(color: BulaColors.muted)),
        const Spacer(),
        Text(b),
      ],
    ),
  );
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: BulaColors.tint,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 18),
      ),
    ),
  );
}

class _PhoneCartBar extends StatelessWidget {
  const _PhoneCartBar({
    required this.count,
    required this.subtotal,
    required this.onOpen,
    required this.onSend,
  });
  final int count;
  final int subtotal;
  final VoidCallback onOpen;
  final VoidCallback onSend;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      decoration: BoxDecoration(
        color: BulaColors.brand,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          InkWell(
            onTap: onOpen,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: BulaColors.accent,
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: BulaColors.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  formatBirr(subtotal),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const Icon(Icons.expand_less_rounded, color: Colors.white70),
              ],
            ),
          ),
          const Spacer(),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: BulaColors.brand,
              minimumSize: const Size(0, 44),
            ),
            onPressed: onSend,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(context.t('sendKitchen')),
          ),
        ],
      ),
    ),
  );
}
