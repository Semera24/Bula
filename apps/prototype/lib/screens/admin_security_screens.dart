// Owner web admin: Roles & permissions, Devices & hub, Backup & recovery
// (review 03: QA-001, QA-002, QA-004). These screens show only what is true
// today. Pairing, backup and restore are not built yet; the screens say so
// instead of showing invented status.
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Mirror of the hub's rule table (packages/hub_core/lib/src/authz.dart,
/// docs/RBAC_AND_PERMISSION_MATRIX.md). The hub enforces it; this only shows
/// it. Y allowed · D only with a delegation · O own tables/records only ·
/// – denied.
const _roles = [
  'Owner',
  'Manager',
  'Cashier',
  'Waiter',
  'Kitchen',
  'Storekeeper',
  'Accountant',
];
const _matrix = <(String, String, List<String>)>[
  (
    'Full financial reports',
    'ሙሉ የገንዘብ ሪፖርቶች',
    ['Y', 'D', '–', '–', '–', '–', 'D'],
  ),
  ('Menu and prices', 'ሜኑ እና ዋጋ', ['Y', 'D', '–', '–', '–', '–', '–']),
  (
    'Staff and permissions',
    'ሰራተኞች እና ፈቃዶች',
    ['Y', 'D', '–', '–', '–', '–', '–'],
  ),
  ('Create orders', 'ትዕዛዝ መፍጠር', ['Y', 'Y', 'D', 'O', '–', '–', '–']),
  ('See table occupancy', 'የጠረጴዛ መያዝ ማየት', ['Y', 'Y', 'Y', 'Y', '–', '–', '–']),
  (
    'View / edit a table visit',
    'የጠረጴዛ ጉብኝት ማየት/ማስተካከል',
    ['Y', 'Y', 'Y', 'O', '–', '–', '–'],
  ),
  ('Kitchen preparation', 'የወጥ ቤት ዝግጅት', ['Y', 'Y', '–', '–', 'Y', '–', '–']),
  ('Confirm served', 'መቅረቡን ማረጋገጥ', ['Y', 'Y', '–', 'O', '–', '–', '–']),
  (
    'Take payments, confirm SMS match',
    'ክፍያ መቀበል፣ የኤስኤምኤስ ማዛመድ',
    ['Y', 'D', 'Y', '–', '–', '–', '–'],
  ),
  (
    'Approve refunds / voids',
    'ተመላሽ/ስረዛ ማጽደቅ',
    ['Y', 'D', '–', '–', '–', '–', '–'],
  ),
  ('View tips', 'ጉርሻ ማየት', ['Y', 'D', 'D', 'O', '–', '–', 'D']),
  ('Approve tip payout', 'የጉርሻ ክፍያ ማጽደቅ', ['Y', 'D', '–', '–', '–', '–', '–']),
  ('Receive supplies', 'አቅርቦት መቀበል', ['Y', 'Y', '–', '–', 'D', 'Y', '–']),
  ('Enter expenses', 'ወጪ መመዝገብ', ['Y', 'Y', 'D', '–', '–', 'D', 'D']),
  (
    'Export financial reports',
    'የገንዘብ ሪፖርት መላክ',
    ['Y', 'D', '–', '–', '–', '–', 'D'],
  ),
  (
    'Payment account settings',
    'የክፍያ ሂሳብ ቅንብሮች',
    ['Y', '–', '–', '–', '–', '–', '–'],
  ),
  ('Backup / restore', 'ምትኬ / መመለስ', ['Y', '–', '–', '–', '–', '–', '–']),
  (
    'Pair / revoke devices',
    'መሣሪያ ማጣመር/መሻር',
    ['Y', 'D', '–', '–', '–', '–', '–'],
  ),
  ('Audit log', 'የኦዲት መዝገብ', ['Y', 'D', '–', '–', '–', '–', 'D']),
];

Color _cellColor(String v) => switch (v) {
  'Y' => BulaColors.green,
  'D' => BulaColors.gold,
  'O' => BulaColors.blue,
  _ => BulaColors.muted,
};

class RolesAdmin extends StatelessWidget {
  const RolesAdmin({super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Notice(
        icon: Icons.verified_user_rounded,
        color: BulaColors.blue,
        text: context.t('rbacNotice'),
      ),
      const SizedBox(height: 12),
      Card(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(16),
          child: DataTable(
            key: const Key('rbac-table'),
            headingRowHeight: 40,
            dataRowMinHeight: 36,
            dataRowMaxHeight: 44,
            columnSpacing: 18,
            columns: [
              DataColumn(label: Text(context.t('action'))),
              for (final r in _roles) DataColumn(label: Text(r)),
            ],
            rows: [
              for (final (en, am, cells) in _matrix)
                DataRow(
                  cells: [
                    DataCell(Text(context.lang == 'am' ? am : en)),
                    for (final c in cells)
                      DataCell(
                        Text(
                          c,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _cellColor(c),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        context.t('rbacLegend'),
        style: const TextStyle(color: BulaColors.muted, fontSize: 12),
      ),
    ],
  );
}

class DevicesAdmin extends StatelessWidget {
  const DevicesAdmin({super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Notice(
        icon: Icons.info_outline_rounded,
        color: BulaColors.gold,
        text: context.t('devicesNotBuilt'),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle(context.t('pairedDevices')),
              Text(
                context.t('noPairedDevices'),
                key: const Key('no-devices'),
                style: const TextStyle(color: BulaColors.muted),
              ),
              const SizedBox(height: 14),
              SectionTitle(context.t('connectionStates')),
              for (final (icon, k) in const [
                (Icons.wifi_rounded, 'stateLan'),
                (Icons.cloud_off_rounded, 'stateWan'),
                (Icons.error_outline_rounded, 'stateHubDown'),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: BulaColors.coffeeSoft),
                  title: Text(context.t(k)),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: Text(context.t('pairDevice')),
                  ),
                  OutlinedButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: Text(context.t('replaceHub')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class BackupAdmin extends StatelessWidget {
  const BackupAdmin({super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Notice(
        icon: Icons.warning_amber_rounded,
        color: BulaColors.berbere,
        text: context.t('backupNever'),
        key: const Key('backup-never'),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (k, v) in [
                ('lastLocalBackup', context.t('never')),
                ('lastOffDevice', context.t('never')),
                ('recoveryDrill', context.t('notTested')),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(context.t(k))),
                      Text(
                        v,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: BulaColors.berbere,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                context.t('backupPlan'),
                style: const TextStyle(color: BulaColors.muted),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.backup_rounded),
                    label: Text(context.t('backupNow')),
                  ),
                  OutlinedButton.icon(
                    onPressed: null,
                    icon: const Icon(Icons.restore_rounded),
                    label: Text(context.t('restoreBackup')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// "10" → 1000 bp, "7.5" → 750 bp, "7.25" → 725 bp. No floating point.
/// Returns null for anything else or above [maxBp].
int? parsePercentBp(String text, {int maxBp = 5000}) {
  final m = RegExp(r'^\s*(\d{1,2})(?:\.(\d{1,2}))?\s*$').firstMatch(text);
  if (m == null) return null;
  final frac = (m.group(2) ?? '').padRight(2, '0');
  final bp = int.parse(m.group(1)!) * 100 + int.parse(frac);
  return bp > maxBp ? null : bp;
}

/// Service charge and VAT (QA-006). Changes apply to new orders only; every
/// order keeps the snapshot it was taken with. Bula is not a fiscal device.
class TaxSettingsAdmin extends StatefulWidget {
  const TaxSettingsAdmin({super.key});
  @override
  State<TaxSettingsAdmin> createState() => _TaxSettingsAdminState();
}

class _TaxSettingsAdminState extends State<TaxSettingsAdmin> {
  final service = TextEditingController();
  final vat = TextEditingController();
  bool include = true;
  bool _loaded = false;
  String? error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final s = context.repo.taxSettings;
    service.text = TaxSettings.pct(s.serviceBp);
    vat.text = TaxSettings.pct(s.vatBp);
    include = s.pricesIncludeVat;
  }

  @override
  void dispose() {
    service.dispose();
    vat.dispose();
    super.dispose();
  }

  void _save() {
    final sv = parsePercentBp(service.text, maxBp: 3000);
    final vt = parsePercentBp(vat.text, maxBp: 3000);
    if (sv == null || vt == null) {
      setState(() => error = context.t('percentInvalid'));
      return;
    }
    context.repo.setTaxSettings(
      TaxSettings(
        serviceBp: sv,
        vatBp: vt,
        pricesIncludeVat: include,
        effectiveFrom: DateTime.now(),
      ),
    );
    setState(() => error = null);
    showToast(context, context.t('taxSaved'));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.repo.taxSettings;
    final d = s.effectiveFrom;
    final since =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Notice(
          icon: Icons.receipt_long_rounded,
          color: BulaColors.gold,
          text: context.t('notFiscalLong'),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle(context.t('taxAndService')),
                Text(
                  '${context.t('effectiveSince')}: $since',
                  key: const Key('tax-since'),
                  style: const TextStyle(color: BulaColors.muted),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 200,
                      child: TextField(
                        key: const Key('service-pct'),
                        controller: service,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: context.t('serviceLabel'),
                          suffixText: '%',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 200,
                      child: TextField(
                        key: const Key('vat-pct'),
                        controller: vat,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: context.t('vatLabel'),
                          suffixText: '%',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const Key('prices-include-vat'),
                  contentPadding: EdgeInsets.zero,
                  value: include,
                  onChanged: (v) => setState(() => include = v),
                  title: Text(context.t('pricesIncludeVat')),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: const TextStyle(color: BulaColors.berbere),
                  ),
                const SizedBox(height: 8),
                Text(
                  context.t('appliesNewOrders'),
                  style: const TextStyle(color: BulaColors.muted),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('save-tax'),
                  onPressed: _save,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(context.t('save')),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });
  final IconData icon;
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
