import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/theme.dart';
import '../domain/models.dart' show isHubJoinCode;
import '../widgets/common.dart';

/// Ethiopian mobile number: 09…/07…, or the same with +251 / 251.
final _phone = RegExp(r'^(?:\+?251|0)[79]\d{8}$');
final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Invite codes use the guest-code alphabet: no 0/O/1/I/L to misread.
final _invite = RegExp(r'^[2-9A-HJKMNP-Z]{6}$');

/// PINs that are too easy to guess: one digit repeated, or a run up or
/// down (1234, 4321, 0987 …).
bool weakPin(String p) {
  if (!RegExp(r'^\d{4}$').hasMatch(p)) return true;
  final d = p.codeUnits.map((c) => c - 48).toList();
  bool step(int s) =>
      [for (var i = 1; i < 4; i++) (d[i] - d[i - 1]) % 10]
          .every((x) => x == s % 10);
  return step(0) || step(1) || step(-1);
}

/// Owner sign-up: creates the café and its owner. Staff never sign up here;
/// the owner adds them and gives each a one-time invite code ([JoinScreen]).
///
/// Prototype: validates and moves on to café setup; nothing is sent or
/// saved. In the real app the number is confirmed with an SMS code and the
/// account is created by the cloud API (BULA-403).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final name = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final cafe = TextEditingController();
  final city = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  bool agree = false;
  bool agreeError = false;

  @override
  void dispose() {
    for (final c in [name, phone, email, cafe, city, pin, pin2]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      (v ?? '').trim().isEmpty ? context.t('errRequired') : null;

  void _submit() {
    final ok = _form.currentState!.validate();
    setState(() => agreeError = !agree);
    if (!ok || !agree) return;
    // Clear the PINs at once: they are never kept on this screen.
    pin.clear();
    pin2.clear();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.t('regDone'))));
    Navigator.of(context).pushReplacementNamed('/onboarding');
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: context.t('regTitle'),
    intro: context.t('regIntro'),
    icon: Icons.storefront_rounded,
    formKey: _form,
    fields: [
      TextFormField(
        key: const Key('reg-name'),
        controller: name,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: context.t('ownerName')),
        validator: _required,
      ),
      TextFormField(
        key: const Key('reg-phone'),
        controller: phone,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(
          labelText: context.t('phone'),
          hintText: context.t('phoneHint'),
          helperText: context.t('regLater'),
          helperMaxLines: 2,
        ),
        validator: (v) =>
            _phone.hasMatch((v ?? '').replaceAll(RegExp(r'[\s-]'), ''))
            ? null
            : context.t('errPhone'),
      ),
      TextFormField(
        key: const Key('reg-email'),
        controller: email,
        keyboardType: TextInputType.emailAddress,
        decoration: InputDecoration(labelText: context.t('emailOpt')),
        validator: (v) {
          final s = (v ?? '').trim();
          return s.isEmpty || _email.hasMatch(s) ? null : context.t('errEmail');
        },
      ),
      TextFormField(
        key: const Key('reg-cafe'),
        controller: cafe,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: context.t('cafeName')),
        validator: _required,
      ),
      TextFormField(
        key: const Key('reg-city'),
        controller: city,
        decoration: InputDecoration(labelText: context.t('city')),
        validator: _required,
      ),
      _PinField(
        fieldKey: const Key('reg-pin'),
        controller: pin,
        label: context.t('newPin'),
        validator: (v) => weakPin(v ?? '') ? context.t('errPin') : null,
      ),
      _PinField(
        fieldKey: const Key('reg-pin2'),
        controller: pin2,
        label: context.t('newPinAgain'),
        validator: (v) => v == pin.text ? null : context.t('errPinMatch'),
      ),
      CheckboxListTile(
        key: const Key('reg-agree'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: agree,
        onChanged: (v) => setState(() {
          agree = v ?? false;
          agreeError = false;
        }),
        title: Text(context.t('agree')),
        subtitle: agreeError
            ? Text(
                context.t('errAgree'),
                style: const TextStyle(color: BulaColors.alert),
              )
            : null,
      ),
    ],
    action: FilledButton(
      key: const Key('reg-submit'),
      onPressed: _submit,
      child: Text(context.t('createCafe')),
    ),
  );
}

/// New staff member: invite code from the owner or manager, then their own
/// PIN. Demo: validates and goes to sign-in; nothing is saved. Hub mode: a
/// person joins on a phone already in the café (or on the hub phone); the
/// hub checks the code and the PIN stays on this phone (D-42, D-44).
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final _form = GlobalKey<FormState>();
  final code = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();

  @override
  void dispose() {
    for (final c in [code, pin, pin2]) {
      c.dispose();
    }
    super.dispose();
  }

  var _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final repo = context.repo;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await repo.joinHere(code.text.trim(), pin.text);
    if (!mounted) return;
    pin.clear();
    pin2.clear();
    if (!r.ok) {
      setState(() {
        _busy = false;
        _error = context.t(r.problem!);
      });
      return;
    }
    final done = repo.isDemo
        ? context.t('joinDone')
        : context.t('joinedHello').replaceAll('{name}', r.staffName!);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    Navigator.of(context).pushReplacementNamed('/login');
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: context.t('joinTitle'),
    intro: context.t('joinIntro'),
    icon: Icons.vpn_key_rounded,
    formKey: _form,
    fields: [
      TextFormField(
        key: const Key('join-code'),
        controller: code,
        textCapitalization: TextCapitalization.characters,
        maxLength: context.repo.isDemo ? 6 : 14,
        style: const TextStyle(
          letterSpacing: 6,
          fontWeight: FontWeight.w800,
          fontSize: 20,
        ),
        decoration: InputDecoration(labelText: context.t('inviteCode')),
        validator: (v) => context.repo.isDemo
            ? (_invite.hasMatch((v ?? '').trim().toUpperCase())
                  ? null
                  : context.t('errInvite'))
            : (isHubJoinCode(v ?? '') ? null : context.t('errJoinCode')),
      ),
      _PinField(
        fieldKey: const Key('join-pin'),
        controller: pin,
        label: context.t('newPin'),
        validator: (v) => weakPin(v ?? '') ? context.t('errPin') : null,
      ),
      _PinField(
        fieldKey: const Key('join-pin2'),
        controller: pin2,
        label: context.t('newPinAgain'),
        validator: (v) => v == pin.text ? null : context.t('errPinMatch'),
      ),
      if (_error != null)
        Text(
          _error!,
          key: const Key('join-error'),
          style: TextStyle(
            color: Theme.of(context).colorScheme.error,
            fontWeight: FontWeight.w700,
          ),
        ),
    ],
    action: FilledButton(
      key: const Key('join-submit'),
      onPressed: _busy ? null : _submit,
      child: Text(context.t(_busy ? 'joining' : 'joinBtn')),
    ),
  );
}

/// A hidden 4-digit PIN entry.
class _PinField extends StatelessWidget {
  const _PinField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.validator,
  });
  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String> validator;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: fieldKey,
    controller: controller,
    obscureText: true,
    keyboardType: TextInputType.number,
    maxLength: 4,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    enableSuggestions: false,
    autocorrect: false,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: validator,
  );
}

/// Shared layout: blue header with the title, then a white form card.
class _FormPage extends StatelessWidget {
  const _FormPage({
    required this.title,
    required this.intro,
    required this.icon,
    required this.formKey,
    required this.fields,
    required this.action,
  });
  final String title;
  final String intro;
  final IconData icon;
  final GlobalKey<FormState> formKey;
  final List<Widget> fields;
  final Widget action;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: BulaColors.brand,
      foregroundColor: Colors.white,
      flexibleSpace: const DecoratedBox(
        decoration: BoxDecoration(gradient: BulaColors.shine),
      ),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      actions: const [LangButton(light: true), SizedBox(width: 8)],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          MaxWidth(
            width: 560,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: BulaColors.accent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(icon, color: BulaColors.ink),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        intro,
                        style: const TextStyle(fontSize: 15, height: 1.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Form(
                      key: formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final f in fields) ...[
                            f,
                            const SizedBox(height: 14),
                          ],
                          action,
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Pill(
                    context.t('demoNotice'),
                    color: BulaColors.accentInk,
                    icon: Icons.science_rounded,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
