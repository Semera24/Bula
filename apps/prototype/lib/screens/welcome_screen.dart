import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../widgets/common.dart';

/// First screen of the app: staff sign in, register a new café, or join
/// with an invite code. Staff never sign up on their own: the owner adds
/// them and gives them a one-time invite code.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    final wide = context.medium;
    final brand = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        BulaMark(size: wide ? 112 : 92, light: true),
        const SizedBox(height: 18),
        const Text(
          'Bula',
          style: TextStyle(
            color: Colors.white,
            fontSize: 44,
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          context.t('appTagline'),
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          context.repo.restaurantName,
          // Yellow on blue is readable only large and bold (4:1).
          style: const TextStyle(
            color: BulaColors.accent,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Choice(
          key: const Key('welcome-signin'),
          primary: true,
          icon: Icons.pin_rounded,
          title: context.t('staffSignIn'),
          hint: context.t('staffSignInHint'),
          onTap: () => nav.pushNamed('/login'),
        ),
        const SizedBox(height: 12),
        _Choice(
          key: const Key('welcome-register'),
          icon: Icons.storefront_rounded,
          title: context.t('registerCafe'),
          hint: context.t('registerCafeHint'),
          onTap: () => nav.pushNamed('/register'),
        ),
        const SizedBox(height: 12),
        _Choice(
          key: const Key('welcome-join'),
          icon: Icons.vpn_key_rounded,
          title: context.t('haveInvite'),
          hint: context.t('haveInviteHint'),
          onTap: () => nav.pushNamed('/join'),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (kDemoMode)
              TextButton.icon(
                key: const Key('welcome-demo'),
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => nav.pushNamed('/demo'),
                icon: const Icon(Icons.apps_rounded, size: 18),
                label: Text(context.t('demoTour')),
              ),
            TextButton.icon(
              key: const Key('welcome-about'),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () => nav.pushNamed('/about'),
              icon: const Icon(Icons.info_outline_rounded, size: 18),
              label: Text(context.t('madeBy')),
            ),
          ],
        ),
      ],
    );
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: BulaColors.shine),
        child: SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [LangButton(light: true)],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 920 : 460),
                      child: wide
                          ? Row(
                              children: [
                                Expanded(child: brand),
                                const SizedBox(width: 48),
                                Expanded(child: actions),
                              ],
                            )
                          : Column(
                              children: [
                                brand,
                                const SizedBox(height: 32),
                                actions,
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A large choice card: yellow for the main action, white for the others.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
    this.primary = false,
  });
  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Material(
    color: primary ? BulaColors.accent : Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: primary ? Colors.white : BulaColors.tint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: BulaColors.brand),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: BulaColors.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hint,
                    style: TextStyle(
                      color: primary
                          ? const Color(0xFF4A3B00)
                          : BulaColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: BulaColors.ink),
          ],
        ),
      ),
    ),
  );
}
