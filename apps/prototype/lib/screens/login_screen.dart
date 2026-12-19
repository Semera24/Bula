import 'package:material_ui/material_ui.dart';

import '../app/access.dart';
import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Shared-tablet login: pick yourself, enter your own 4-digit PIN, land on
/// your role's screen (or the screen you were sent from, if allowed).
/// No PIN is ever shown here (QA-003); wrong PINs are limited by the
/// repository (5 tries, then locked for 30 s).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.next});

  /// Route to continue to after sign-in, if the role may open it.
  final String? next;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  StaffMember? who;
  String pin = '';
  bool error = false;
  String? message;

  void _digit(String d) {
    if (pin.length >= 4 || who == null) return;
    setState(() {
      pin += d;
      error = false;
      message = null;
    });
    if (pin.length == 4) {
      final r = context.repo.checkPin(who!.id, pin);
      if (r.ok) {
        context.scope.session.signIn(who!.id);
        final next = widget.next;
        final route =
            next != null &&
                accessFor(Uri.parse(next).path, who) == RouteAccess.allowed
            ? next
            : homeFor(who!.role);
        Navigator.of(context).pushNamedAndRemoveUntil(route, (_) => false);
      } else {
        setState(() {
          pin = '';
          error = true;
          message = r.lockedFor != null
              ? context
                    .t('pinLocked')
                    .replaceFirst('{s}', '${r.lockedFor!.inSeconds}')
              : context
                    .t('wrongPinLeft')
                    .replaceFirst('{n}', '${r.attemptsLeft}');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = context.repo.staff;
    final chips = [
      for (final s in staff)
        _StaffChip(
          staff: s,
          selected: who?.id == s.id,
          onTap: () => setState(() {
            who = s;
            pin = '';
            error = false;
            message = null;
          }),
        ),
    ];
    final picker = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t('whoAreYou'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 18),
        // Phones: one scrolling row, so the PIN pad stays on screen.
        if (context.medium)
          Wrap(spacing: 12, runSpacing: 12, children: chips)
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in chips)
                  Padding(padding: const EdgeInsets.only(right: 10), child: c),
              ],
            ),
          ),
        const SizedBox(height: 10),
        TextButton.icon(
          key: const Key('login-join'),
          onPressed: () => Navigator.of(context).pushNamed('/join'),
          icon: const Icon(Icons.vpn_key_rounded, size: 18),
          label: Text(context.t('newStaff')),
        ),
      ],
    );
    final pad = _PinPad(
      who: who,
      pin: pin,
      error: error,
      message: message,
      onDigit: _digit,
      onDelete: () => setState(
        () => pin = pin.isEmpty ? '' : pin.substring(0, pin.length - 1),
      ),
    );
    return Scaffold(
      appBar: bulaAppBar(
        context,
        context.t('login'),
        subtitle: Text(context.repo.restaurantName),
      ),
      body: SafeArea(
        child: context.medium
            ? Padding(
                padding: const EdgeInsets.all(28),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(child: picker),
                    ),
                    const SizedBox(width: 28),
                    Expanded(flex: 2, child: pad),
                  ],
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [picker, const SizedBox(height: 24), pad],
              ),
      ),
    );
  }
}

class _StaffChip extends StatelessWidget {
  const _StaffChip({
    required this.staff,
    required this.selected,
    required this.onTap,
  });
  final StaffMember staff;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    width: 104,
    decoration: BoxDecoration(
      color: selected ? BulaColors.brand : Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: selected ? BulaColors.brand : const Color(0x14000000),
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Column(
          children: [
            StaffAvatar(staff, size: 48),
            const SizedBox(height: 10),
            Text(
              // Given name and father's name on separate lines: even tiles.
              context.b(staff.name).replaceFirst(' ', '\n'),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : BulaColors.ink,
              ),
            ),
            Text(
              roleLabel(context, staff.role),
              style: TextStyle(
                fontSize: 12,
                color: selected ? BulaColors.accent : BulaColors.muted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PinPad extends StatelessWidget {
  const _PinPad({
    required this.who,
    required this.pin,
    required this.error,
    required this.message,
    required this.onDigit,
    required this.onDelete,
  });
  final StaffMember? who;
  final String pin;
  final bool error;
  final String? message;
  final ValueChanged<String> onDigit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (who != null)
            StaffAvatar(who!, size: 48)
          else
            const BulaMark(size: 48),
          const SizedBox(height: 12),
          Text(
            context.t('enterPin'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 4; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < pin.length
                        ? BulaColors.brand
                        : (error
                              ? BulaColors.alert.withValues(alpha: 0.3)
                              : BulaColors.tint),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: Text(
              message ?? context.t('pinHelp'),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontSize: 12,
                color: error ? BulaColors.alert : BulaColors.muted,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['', '0', '<'],
          ])
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final k in row)
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: SizedBox(
                      width: 72,
                      height: 56,
                      child: k.isEmpty
                          ? null
                          : TextButton(
                              style: TextButton.styleFrom(
                                backgroundColor: BulaColors.canvas,
                                foregroundColor: BulaColors.ink,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              onPressed: who == null
                                  ? null
                                  : () => k == '<' ? onDelete() : onDigit(k),
                              child: k == '<'
                                  ? const Icon(Icons.backspace_outlined)
                                  : Text(
                                      k,
                                      style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}
