import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import 'common.dart';
import 'food_art.dart';

IconData categoryIcon(String id) => switch (id) {
  'breakfast' => Icons.egg_alt_rounded,
  'mains' => Icons.dinner_dining_rounded,
  'fasting' => Icons.eco_rounded,
  'hot' => Icons.coffee_rounded,
  'cold' => Icons.local_drink_rounded,
  _ => Icons.restaurant_rounded,
};

class DishCard extends StatelessWidget {
  const DishCard({
    super.key,
    required this.item,
    required this.qty,
    required this.onAdd,
    this.showDescription = false,
  });
  final MenuItem item;
  final int qty;
  final VoidCallback onAdd;
  final bool showDescription;

  @override
  Widget build(BuildContext context) {
    final off = !item.available;
    return Opacity(
      opacity: off ? 0.5 : 1,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: off ? null : onAdd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FoodArt(item.art, radius: 0),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Wrap(
                        spacing: 4,
                        children: [
                          if (item.popular)
                            const _Tag(
                              icon: Icons.local_fire_department_rounded,
                              color: BulaColors.berbere,
                            ),
                          if (item.fasting)
                            const _Tag(
                              icon: Icons.eco_rounded,
                              color: BulaColors.green,
                            ),
                          if (item.spicy)
                            const _Tag(
                              icon: Icons.whatshot_rounded,
                              color: Color(0xFFB8361F),
                            ),
                        ],
                      ),
                    ),
                    if (qty > 0)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: BulaColors.gold,
                          child: Text(
                            '$qty',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: BulaColors.ink,
                            ),
                          ),
                        ),
                      ),
                    if (off)
                      Center(
                        child: Pill(
                          context.t('soldOut'),
                          color: BulaColors.ink,
                          solid: true,
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.b(item.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (showDescription)
                      Text(
                        context.b(item.description),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: BulaColors.muted,
                          height: 1.3,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            formatBirr(item.priceSantim),
                            style: const TextStyle(
                              color: BulaColors.berbere,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: BulaColors.coffee,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.all(4),
                          child: const Icon(
                            Icons.add_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.color});
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(5),
    decoration: const BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 14, color: color),
  );
}

/// Horizontal category selector used by POS and the guest menu.
class CategoryBar extends StatelessWidget {
  const CategoryBar({
    super.key,
    required this.selected,
    required this.onSelect,
  });
  final String? selected;
  final ValueChanged<String?> onSelect;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        for (final c in [null, ...context.repo.categories])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: BulaChip(
              icon: c == null
                  ? Icons.restaurant_menu_rounded
                  : categoryIcon(c.id),
              label: c == null ? context.t('menu') : context.b(c.name),
              selected: selected == c?.id,
              bold: true,
              onTap: () => onSelect(c?.id),
            ),
          ),
      ],
    ),
  );
}
