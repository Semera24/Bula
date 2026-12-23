import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';

export '../domain/models.dart' show inviteAlphabet, newInviteCode;

/// "Add staff": the owner names the person and picks a role, then gives
/// them a one-time code. They open Bula, tap "I have an invite code" (or,
/// on a new phone in hub mode, "Join a café") and choose their own PIN;
/// nobody else ever sees it. [forStaff] set: a new code for someone already
/// on the team (a new phone, or they forgot their PIN).
///
/// The code comes from the repository: in hub mode the café hub keeps it
/// (12 letters, once, 10 minutes); the demo makes a 6-letter one it does
/// not keep.
Future<void> showAddStaff(BuildContext context, {StaffMember? forStaff}) async {
  final made = await showDialog<(String, StaffRole)>(
    context: context,
    builder: (_) => _AddStaffDialog(
      forName: forStaff == null ? null : context.b(forStaff.name),
    ),
  );
  if (made == null || !context.mounted) return;
  final repo = context.repo;
  final invite = forStaff == null
      ? repo.addStaff(made.$1, made.$2)
      : repo.newInvite(forStaff.id);
  // Refused: the app shows the reason.
  if (invite == null || !context.mounted) return;
  final hub = invite.hubAddresses.isNotEmpty;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(
        Icons.vpn_key_rounded,
        color: BulaColors.brand,
        size: 34,
      ),
      title: Text(invite.staffName),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (forStaff == null)
                Text(
                  roleLabel(context, made.$2),
                  style: const TextStyle(color: BulaColors.muted),
                ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 18,
                ),
                decoration: BoxDecoration(
                  color: BulaColors.brand.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SelectableText(
                    invite.code,
                    key: const Key('invite-code'),
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: hub ? 3 : 8,
                      color: BulaColors.brand,
                    ),
                  ),
                ),
              ),
              if (hub) ...[
                const SizedBox(height: 12),
                Text(
                  context.t('hubAddress'),
                  style: const TextStyle(color: BulaColors.muted),
                ),
                for (final a in invite.hubAddresses)
                  SelectableText(
                    a,
                    key: Key('invite-address-$a'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              Text(
                context.t(switch (repo.connection) {
                  HubConnection.demo => 'inviteGive',
                  _ when hub => 'inviteGiveHub',
                  _ => 'inviteGiveAlone',
                }),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => Clipboard.setData(ClipboardData(text: invite.code)),
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: Text(context.t('copy')),
        ),
        FilledButton(
          key: const Key('invite-done'),
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(context.t('gotIt')),
        ),
      ],
    ),
  );
}

/// Name and role. Owns its text field, so it is freed with the dialog.
class _AddStaffDialog extends StatefulWidget {
  const _AddStaffDialog({this.forName});
  final String? forName;
  @override
  State<_AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends State<_AddStaffDialog> {
  late final name = TextEditingController(text: widget.forName ?? '');
  final form = GlobalKey<FormState>();
  var role = StaffRole.waiter;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fresh = widget.forName == null;
    return AlertDialog(
      title: Text(context.t(fresh ? 'addStaff' : 'newInvite')),
      content: Form(
        key: form,
        child: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t('addStaffHint'),
                  style: const TextStyle(color: BulaColors.muted),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('invite-name'),
                  controller: name,
                  enabled: fresh,
                  autofocus: fresh,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: context.t('staffName'),
                    counterText: '',
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? context.t('errStaffName')
                      : null,
                ),
                if (fresh) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<StaffRole>(
                    key: const Key('invite-role'),
                    initialValue: role,
                    decoration: InputDecoration(labelText: context.t('role')),
                    items: [
                      for (final r in StaffRole.values)
                        if (r != StaffRole.owner)
                          DropdownMenuItem(
                            value: r,
                            child: Text(roleLabel(context, r)),
                          ),
                    ],
                    onChanged: (r) => setState(() => role = r ?? role),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('cancel')),
        ),
        FilledButton.icon(
          key: const Key('invite-make'),
          icon: const Icon(Icons.vpn_key_rounded, size: 18),
          onPressed: () {
            if (!form.currentState!.validate()) return;
            Navigator.of(context).pop((name.text.trim(), role));
          },
          label: Text(context.t('makeInvite')),
        ),
      ],
    );
  }
}
