import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../widgets/common.dart';

/// Shown when a signed-in user opens a screen their role may not use
/// (QA-001). Nothing of the target screen is built or loaded.
class AccessDeniedScreen extends StatelessWidget {
  const AccessDeniedScreen({super.key, required this.route});
  final String route;

  @override
  Widget build(BuildContext context) {
    final me = context.me;
    return Scaffold(
      appBar: bulaAppBar(context, context.t('accessDenied')),
      body: Center(
        child: MaxWidth(
          width: 460,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: BulaColors.berbere.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    size: 40,
                    color: BulaColors.berbere,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  context.t('accessDenied'),
                  key: const Key('access-denied'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  context
                      .t('accessDeniedBody')
                      .replaceFirst(
                        '{role}',
                        me == null ? '—' : roleLabel(context, me.role),
                      ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: BulaColors.muted),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    if (me != null)
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context)
                            .pushNamedAndRemoveUntil(
                              homeFor(me.role),
                              (_) => false,
                            ),
                        icon: const Icon(Icons.home_rounded),
                        label: Text(context.t('myScreen')),
                      ),
                    OutlinedButton.icon(
                      onPressed: () {
                        context.scope.session.signOut();
                        Navigator.of(context)
                            .pushNamedAndRemoveUntil('/login', (_) => false);
                      },
                      icon: const Icon(Icons.switch_account_rounded),
                      label: Text(context.t('switchUser')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
