import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import 'staff_shell.dart';
import 'bula_mark_art.dart';

/// The Bula mark: a coffee bean split like the Ge'ez letter ቡ's stroke.
/// The Bula mark: a bowl of bula with spiced butter (brand/bula_bowl.svg),
/// on a rounded tile: shiny Guangut blue, or pale blue when [light] (for
/// blue headers; the white bowl would vanish on a white tile).
class BulaMark extends StatelessWidget {
  const BulaMark({super.key, this.size = 36, this.light = false});
  final double size;
  final bool light;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Bula',
    image: true,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: light ? BulaColors.tint : null,
        gradient: light ? null : BulaColors.iconShine,
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      child: CustomPaint(painter: const _BulaMarkPainter()),
    ),
  );
}

class _BulaMarkPainter extends CustomPainter {
  const _BulaMarkPainter();

  /// Share of the 108 grid shown in the tile (same as the web icons).
  static const _zoom = 0.78;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / (108 * _zoom);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-54, -54);
    final paint = Paint()..isAntiAlias = true;
    for (final (color, path) in bulaMarkShapes) {
      canvas.drawPath(path, paint..color = color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BulaMarkPainter oldDelegate) => false;
}

class BulaWordmark extends StatelessWidget {
  const BulaWordmark({super.key, this.light = false});
  final bool light;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      BulaMark(size: 30, light: light),
      const SizedBox(width: 10),
      Text(
        'Bula',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: light ? Colors.white : BulaColors.brand,
        ),
      ),
    ],
  );
}

class LangButton extends StatelessWidget {
  const LangButton({super.key, this.light = false});
  final bool light;
  @override
  Widget build(BuildContext context) {
    final am = context.lang == 'am';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 38),
          foregroundColor: light ? Colors.white : BulaColors.brand,
          side: BorderSide(
            color: light ? Colors.white38 : const Color(0x33000000),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: context.scope.session.toggleLang,
        icon: const Icon(Icons.translate_rounded, size: 18),
        label: Text(am ? 'English' : 'አማርኛ'),
      ),
    );
  }
}

/// App bar used by every staff screen: menu (phone), mark (signed out only), title, language,
/// account.
PreferredSizeWidget bulaAppBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
  bool dark = false,
  Widget? subtitle,
}) => AppBar(
  backgroundColor: dark ? BulaColors.kitchenBg : null,
  foregroundColor: dark ? Colors.white : null,
  titleSpacing: 12,
  leading: _menuButton(context),
  // Staff tabs have no back button: the footer or sidebar moves between
  // them.
  automaticallyImplyLeading: ShellScope.maybeOf(context) == null,
  title: Row(
    children: [
      // One picture in the bar: signed in, the person's photo (account
      // menu, right) stands for them; the Bula mark only when signed out.
      if (context.me == null) ...[
        BulaMark(size: 32, light: dark),
        const SizedBox(width: 12),
      ],
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: dark ? Colors.white : null),
            ),
            if (subtitle != null)
              DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: dark ? Colors.white60 : BulaColors.muted,
                ),
                child: subtitle,
              ),
          ],
        ),
      ),
    ],
  ),
  actions: [
    ...actions,
    LangButton(light: dark),
    const AccountButton(),
    const SizedBox(width: 6),
  ],
);

class StaffAvatar extends StatelessWidget {
  const StaffAvatar(this.staff, {super.key, this.size = 40});
  final StaffMember staff;
  final double size;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: size / 2,
    backgroundColor: Color(staff.colorValue),
    child: Text(
      staff.initials,
      style: TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: size * 0.36,
      ),
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(
    this.text, {
    super.key,
    required this.color,
    this.icon,
    this.solid = false,
    this.foreground,
  });
  final String text;
  final Color color;
  final IconData? icon;
  final bool solid;

  /// Text and icon colour on a solid pill (default white; use ink on
  /// yellow).
  final Color? foreground;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: solid ? color : color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(
            icon,
            size: 14,
            color: solid ? foreground ?? Colors.white : color,
          ),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: solid ? foreground ?? Colors.white : color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
      ],
    ),
  );
}

class KpiCard extends StatelessWidget {
  const KpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.delta,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? delta;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const Spacer(),
              if (delta != null)
                Pill(
                  delta!,
                  color: BulaColors.green,
                  icon: Icons.trending_up_rounded,
                ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: BulaColors.muted, fontSize: 13),
          ),
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?trailing,
      ],
    ),
  );
}

IconData payIcon(PayMethod m) => switch (m) {
  PayMethod.telebirr => Icons.phone_android_rounded,
  PayMethod.cbeBirr => Icons.account_balance_wallet_rounded,
  PayMethod.cbeTransfer => Icons.account_balance_rounded,
  PayMethod.mpesa => Icons.smartphone_rounded,
  PayMethod.cash => Icons.payments_rounded,
};

Color payColor(PayMethod m) => switch (m) {
  PayMethod.telebirr => const Color(0xFF1F7BD8),
  PayMethod.cbeBirr => const Color(0xFF6A2C8C),
  PayMethod.cbeTransfer => const Color(0xFF8E4A9E),
  PayMethod.mpesa => const Color(0xFF2E9B48),
  PayMethod.cash => BulaColors.accent,
};

/// Offline-first status strip shown on staff screens.
class HubStatusBar extends StatelessWidget {
  const HubStatusBar({super.key, this.dark = false});
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final link = context.repo.connection;
    if (link == HubConnection.demo) return _demo(context);
    final (icon, key, color) = switch (link) {
      HubConnection.hub => (
        Icons.wifi_tethering_rounded,
        'linkHub',
        BulaColors.green,
      ),
      HubConnection.hubAlone => (
        Icons.portable_wifi_off_rounded,
        'linkHubAlone',
        BulaColors.accentInk,
      ),
      HubConnection.live => (Icons.wifi_rounded, 'linkLive', BulaColors.green),
      HubConnection.connecting => (
        Icons.wifi_find_rounded,
        'linkConnecting',
        BulaColors.accentInk,
      ),
      HubConnection.offline => (
        Icons.wifi_off_rounded,
        'linkOffline',
        BulaColors.alert,
      ),
      HubConnection.refused => (
        Icons.block_rounded,
        'linkRefused',
        BulaColors.alert,
      ),
      HubConnection.demo => (Icons.info_outline, 'linkDemo', BulaColors.muted),
    };
    return Container(
      key: Key('hub-status-${link.name}'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: dark ? BulaColors.kitchenCard : BulaColors.tint,
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.t(key),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: dark ? Colors.white70 : BulaColors.brandSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _demo(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    color: dark ? BulaColors.kitchenCard : BulaColors.tint,
    child: Row(
      children: [
        const Icon(
          Icons.wifi_tethering_rounded,
          size: 16,
          color: BulaColors.green,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            context.t('offlineOk'),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: dark ? Colors.white70 : BulaColors.brandSoft,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Icon(
          Icons.cloud_off_rounded,
          size: 16,
          color: dark ? Colors.white38 : BulaColors.muted,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            context.t('syncNote'),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: dark ? Colors.white38 : BulaColors.muted,
            ),
          ),
        ),
      ],
    ),
  );
}

void showToast(
  BuildContext context,
  String text, {
  IconData icon = Icons.check_circle_rounded,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: BulaColors.accent),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
}

/// The ☰ button that opens the staff menu, on phone staff screens (they
/// are top-level tabs; screens pushed on top are outside the shell and keep
/// their back button). Elsewhere the default.
Widget? _menuButton(BuildContext context) {
  final open = ShellScope.maybeOf(context)?.openMenu;
  if (open == null) return null;
  return IconButton(
    key: const Key('open-menu'),
    tooltip: context.t('navMore'),
    icon: const Icon(Icons.menu_rounded),
    onPressed: open,
  );
}

/// Centers content with a max width on large screens.
/// Signed-in user's menu: switch user (shared tablet) and, in demo builds
/// only, the prototype home. Signed out: demo home only.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});
  @override
  Widget build(BuildContext context) {
    final me = context.me;
    void go(String r) =>
        Navigator.of(context).pushNamedAndRemoveUntil(r, (_) => false);
    if (me == null) {
      return kDemoMode
          ? IconButton(
              tooltip: context.t('demoHome'),
              icon: const Icon(Icons.apps_rounded),
              onPressed: () => go('/demo'),
            )
          : const SizedBox(width: 8);
    }
    return PopupMenuButton<String>(
      key: const Key('account-menu'),
      tooltip: context.b(me.name),
      onSelected: (v) {
        if (v == 'switch') {
          context.scope.session.signOut();
          go('/login');
        } else {
          go('/demo');
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Text('${context.b(me.name)} · ${roleLabel(context, me.role)}'),
        ),
        PopupMenuItem(
          value: 'switch',
          child: Row(
            children: [
              const Icon(Icons.switch_account_rounded, size: 20),
              const SizedBox(width: 10),
              Text(context.t('switchUser')),
            ],
          ),
        ),
        if (kDemoMode)
          PopupMenuItem(
            value: 'home',
            child: Row(
              children: [
                const Icon(Icons.apps_rounded, size: 20),
                const SizedBox(width: 10),
                Text(context.t('demoHome')),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: StaffAvatar(me, size: 34),
      ),
    );
  }
}

class MaxWidth extends StatelessWidget {
  const MaxWidth({super.key, required this.child, this.width = 1200});
  final Widget child;
  final double width;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );
}

/// Selectable pill. Used instead of Material chips, whose label width is
/// measured too narrow by the web renderer (labels were cut off on web).
class BulaChip extends StatelessWidget {
  const BulaChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.bold = false,
  });
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final IconData? icon;
  final bool bold;
  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : BulaColors.ink;
    return Material(
      color: selected ? BulaColors.brand : Colors.white,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? BulaColors.brand : const Color(0x1F000000),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 18,
                  color: selected ? Colors.white : BulaColors.brandSoft,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontWeight: bold || selected
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
