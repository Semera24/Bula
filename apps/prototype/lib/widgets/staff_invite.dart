import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';

/// The guest-code alphabet the join screen accepts: no 0/O/1/I/L to misread.
const inviteAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

/// A new 6-character invite code.
String newInviteCode([Random? random]) {
  final r = random ?? Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 6; i++)
      inviteAlphabet.codeUnitAt(r.nextInt(inviteAlphabet.length)),
  ]);
}

/// "Add staff": the owner names the person and picks a role, then gives
/// them a one-time invite code. They open Bula, tap "I have an invite
/// code" and choose their own PIN; nobody else ever sees it. [forName] set:
/// a new code for someone already on the team (forgot their PIN).
///
/// Prototype: the code is shown but not stored; the hub will keep it, for
/// 48 hours, once staff accounts move there.
Future<void> showAddStaff(BuildContext context, {String? forName}) async {
  final made = await showDialog<(String, StaffRole)>(
    context: context,
    builder: (_) => _AddStaffDialog(forName: forName),
  );
  if (made == null || !context.mounted) return;
  final code = newInviteCode();
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(
        Icons.vpn_key_rounded,
        color: BulaColors.brand,
        size: 34,
      ),
      title: Text(made.$1),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (forName == null)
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
                child: SelectableText(
                  code,
                  key: const Key('invite-code'),
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 8,
                    color: BulaColors.brand,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(context.t('inviteGive'), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => Clipboard.setData(ClipboardData(text: code)),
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
