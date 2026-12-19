import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import '../widgets/common.dart';

/// Shared-tablet login: pick yourself, enter a 4-digit PIN, land on your
/// role's screen.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  StaffMember? who;
  String pin = '';
  bool error = false;

  void _digit(String d) {
    if (pin.length >= 4 || who == null) return;
    setState(() {
      pin += d;
      error = false;
    });
    if (pin.length == 4) {
      if (context.repo.checkPin(who!.id, pin)) {
        context.scope.session.signIn(who!.id);
        final route = switch (who!.role) {
          StaffRole.waiter => '/waiter',
          StaffRole.cashier => '/cashier',
          StaffRole.kitchen => '/kitchen',
          StaffRole.owner => '/owner',
        };
        Navigator.of(context).pushReplacementNamed(route);
      } else {
        setState(() {
          pin = '';
          error = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = context.repo.staff;
    final picker = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t('whoAreYou'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final s in staff)
              _StaffChip(
                staff: s,
                selected: who?.id == s.id,
                onTap: () => setState(() {
                  who = s;
                  pin = '';
                  error = false;
                }),
              ),
          ],
        ),
      ],
    );
    final pad = _PinPad(
      who: who,
      pin: pin,
      error: error,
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
      color: selected ? BulaColors.coffee : Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: selected ? BulaColors.coffee : const Color(0x14000000),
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
                color: selected ? BulaColors.gold : BulaColors.muted,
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
    required this.onDigit,
    required this.onDelete,
  });
  final StaffMember? who;
  final String pin;
  final bool error;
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
                        ? BulaColors.coffee
                        : (error
                              ? BulaColors.berbere.withValues(alpha: 0.3)
                              : BulaColors.sand),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 20,
            child: Text(
              error ? context.t('wrongPin') : context.t('demoPin'),
              style: TextStyle(
                fontSize: 12,
                color: error ? BulaColors.berbere : BulaColors.muted,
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
                      height: 60,
                      child: k.isEmpty
                          ? null
                          : TextButton(
                              style: TextButton.styleFrom(
                                backgroundColor: BulaColors.cream,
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
