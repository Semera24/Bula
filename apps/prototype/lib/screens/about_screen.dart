import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../app/about_info.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../widgets/common.dart';
import '../widgets/guangut_logo.dart';

/// About Bula: what it is, its version, and who makes it.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('about'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          MaxWidth(
            width: 560,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Container(
                    decoration: const BoxDecoration(gradient: BulaColors.shine),
                    padding: const EdgeInsets.all(22),
                    child: Row(
                      children: [
                        const BulaMark(size: 64, light: true),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Bula',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${context.t('version')} $appVersion',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(context.t('aboutBula'), style: text.bodyLarge),
                const SizedBox(height: 24),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                    child: Column(
                      children: [
                        const Center(child: GuangutLogo(width: 260)),
                        const SizedBox(height: 16),
                        _Row(
                          label: context.t('developedBy'),
                          value: developerName,
                        ),
                        _Row(
                          label: context.t('company'),
                          value: context.lang == 'am'
                              ? '$companyNameAm · $companyName'
                              : companyName,
                        ),
                        _Row(
                          key: const Key('about-email'),
                          label: context.t('contact'),
                          value: contactEmail,
                          trailing: IconButton(
                            tooltip: context.t('copy'),
                            icon: const Icon(Icons.copy_rounded, size: 20),
                            onPressed: () async {
                              await Clipboard.setData(
                                const ClipboardData(text: contactEmail),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(context.t('copied'))),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Center(
                  child: Text(
                    '© 2026 $companyName',
                    style: const TextStyle(color: BulaColors.muted),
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

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
  });
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 104,
          child: Text(label, style: const TextStyle(color: BulaColors.muted)),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
