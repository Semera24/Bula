// Hub mode, before the screens: the owner creates the café hub on this
// phone, or unlocks it after a restart (D-16, D-43). There is no repository
// yet, so these screens take the session and strings directly.
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import '../app/hub_boot.dart';
import '../app/scope.dart';
import '../app/strings.dart';
import '../app/theme.dart';
import '../domain/models.dart' show isHubJoinCode;
import 'register_screen.dart' show weakPin;

/// The café is open: show [route]; [signIn] the person who just chose
/// their PIN (the owner after creating the café).
typedef OnHubOpened = void Function(
  HubOpened o, {
  required String route,
  bool signIn,
});

class HubGateApp extends StatefulWidget {
  const HubGateApp({
    super.key,
    required this.boot,
    required this.session,
    required this.onOpened,
  });
  final HubBoot boot;
  final SessionState session;
  final OnHubOpened onOpened;

  @override
  State<HubGateApp> createState() => _HubGateAppState();
}

class _HubGateAppState extends State<HubGateApp> {
  late final Future<HubBootState> _state = widget.boot.check();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Bula',
    debugShowCheckedModeBanner: false,
    theme: bulaTheme(),
    locale: Locale(widget.session.lang),
    supportedLocales: const [Locale('en'), Locale('am')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: FutureBuilder(
      future: _state,
      builder: (context, snap) {
        String t(String k) => tr(k, widget.session.lang);
        if (snap.hasError) {
          return _Page(
            session: widget.session,
            title: t('hubUnlockTitle'),
            intro: t('hubFailed').replaceAll('{e}', _short(snap.error)),
            icon: Icons.error_outline_rounded,
            children: const [],
          );
        }
        return switch (snap.data) {
          null => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          HubBootState.fresh => HubChooseScreen(
            boot: widget.boot,
            session: widget.session,
            onOpened: widget.onOpened,
          ),
          HubBootState.paired => _OpenPaired(
            boot: widget.boot,
            session: widget.session,
            onOpened: widget.onOpened,
          ),
          HubBootState.locked => HubUnlockScreen(
            boot: widget.boot,
            session: widget.session,
            onOpened: widget.onOpened,
          ),
        };
      },
    ),
  );
}

String _short(Object? e) {
  final s = '$e';
  return s.length > 140 ? '${s.substring(0, 140)}…' : s;
}

/// First start: is this the café's main phone (the hub) or a staff phone?
class HubChooseScreen extends StatelessWidget {
  const HubChooseScreen({
    super.key,
    required this.boot,
    required this.session,
    required this.onOpened,
  });
  final HubBoot boot;
  final SessionState session;
  final OnHubOpened onOpened;

  @override
  Widget build(BuildContext context) {
    String t(String k) => tr(k, session.lang);
    Widget choice(
      String key,
      IconData icon,
      String title,
      String sub,
      Widget next,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: ListTile(
          key: Key(key),
          contentPadding: const EdgeInsets.all(14),
          leading: Icon(icon, color: BulaColors.brand, size: 34),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(sub),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => next)),
        ),
      ),
    );
    return _Page(
      session: session,
      title: t('gateTitle'),
      intro: t('gateSub'),
      icon: Icons.storefront_rounded,
      children: [
        choice(
          'gate-hub',
          Icons.router_rounded,
          t('gateHub'),
          t('gateHubSub'),
          HubCreateScreen(boot: boot, session: session, onOpened: onOpened),
        ),
        choice(
          'gate-join',
          Icons.phone_android_rounded,
          t('gateJoin'),
          t('gateJoinSub'),
          HubJoinScreen(boot: boot, session: session, onOpened: onOpened),
        ),
      ],
    );
  }
}

/// A staff phone joins the café hub: its address, the owner's code, and
/// this person's own PIN.
class HubJoinScreen extends StatefulWidget {
  const HubJoinScreen({
    super.key,
    required this.boot,
    required this.session,
    required this.onOpened,
  });
  final HubBoot boot;
  final SessionState session;
  final OnHubOpened onOpened;

  @override
  State<HubJoinScreen> createState() => _HubJoinScreenState();
}

class _HubJoinScreenState extends State<HubJoinScreen> {
  final form = GlobalKey<FormState>();
  final address = TextEditingController();
  final code = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  var busy = false;
  String? error;

  String t(String k) => tr(k, widget.session.lang);

  @override
  void dispose() {
    for (final c in [address, code, pin, pin2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _join() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final o = await widget.boot.join(
        address: address.text,
        code: code.text,
        pin: pin.text,
        actor: () => widget.session.staffId,
      );
      widget.onOpened(o, route: '/login');
    } on JoinFailed catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = t(e.key);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = t('hubFailed').replaceAll('{e}', _short(e));
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    session: widget.session,
    title: t('gateJoin'),
    intro: t('gateJoinSub'),
    icon: Icons.phone_android_rounded,
    children: [
      Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(
              'join-address',
              address,
              t('hubAddress'),
              (v) =>
                  RegExp(r'^[0-9A-Za-z.\-]+(:\d{1,5})?$')
                      .hasMatch((v ?? '').trim())
                  ? null
                  : t('errHubAddress'),
              keyboard: TextInputType.url,
            ),
            _field(
              'join-hub-code',
              code,
              t('joinCodeLabel'),
              (v) => isHubJoinCode(v ?? '') ? null : t('errJoinCode'),
              caps: true,
            ),
            _field(
              'join-hub-pin',
              pin,
              t('newPin'),
              (v) => weakPin(v ?? '') ? t('errPin') : null,
              pinField: true,
            ),
            _field(
              'join-hub-pin2',
              pin2,
              t('newPinAgain'),
              (v) => v == pin.text ? null : t('errPinMatch'),
              pinField: true,
            ),
            if (error != null) _Error(error!),
            FilledButton.icon(
              key: const Key('join-hub'),
              onPressed: busy ? null : _join,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login_rounded),
              label: Text(t(busy ? 'joining' : 'joinBtn')),
            ),
          ],
        ),
      ),
    ],
  );
}

/// A staff phone that joined before: opens at once (sign-in next).
class _OpenPaired extends StatefulWidget {
  const _OpenPaired({
    required this.boot,
    required this.session,
    required this.onOpened,
  });
  final HubBoot boot;
  final SessionState session;
  final OnHubOpened onOpened;
  @override
  State<_OpenPaired> createState() => _OpenPairedState();
}

class _OpenPairedState extends State<_OpenPaired> {
  String? error;

  @override
  void initState() {
    super.initState();
    widget.boot
        .openPaired(actor: () => widget.session.staffId)
        .then(
          (o) => widget.onOpened(o, route: '/login'),
          onError: (Object e) {
            if (mounted) {
              setState(
                () => error = tr(
                  'hubFailed',
                  widget.session.lang,
                ).replaceAll('{e}', _short(e)),
              );
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) => error == null
      ? const Scaffold(body: Center(child: CircularProgressIndicator()))
      : _Page(
          session: widget.session,
          title: tr('gateJoin', widget.session.lang),
          intro: error!,
          icon: Icons.error_outline_rounded,
          children: const [],
        );
}

/// First start: the owner, the café and the unlock phrase.
class HubCreateScreen extends StatefulWidget {
  const HubCreateScreen({
    super.key,
    required this.boot,
    required this.session,
    required this.onOpened,
  });
  final HubBoot boot;
  final SessionState session;
  final OnHubOpened onOpened;

  @override
  State<HubCreateScreen> createState() => _HubCreateScreenState();
}

class _HubCreateScreenState extends State<HubCreateScreen> {
  final form = GlobalKey<FormState>();
  final owner = TextEditingController();
  final cafe = TextEditingController();
  final area = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  final phrase = TextEditingController();
  final phrase2 = TextEditingController();
  var busy = false;
  String? error;

  String t(String k) => tr(k, widget.session.lang);

  @override
  void dispose() {
    for (final c in [owner, cafe, area, pin, pin2, phrase, phrase2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _create() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final o = await widget.boot.create(
        actor: () => widget.session.staffId,
        ownerName: owner.text,
        pin: pin.text,
        phrase: phrase.text,
        cafeName: cafe.text,
        area: area.text,
      );
      widget.onOpened(o, route: '/onboarding', signIn: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = t('hubFailed').replaceAll('{e}', _short(e));
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    String? required(String? v) =>
        (v ?? '').trim().isEmpty ? t('errName') : null;
    return _Page(
      session: widget.session,
      title: t('hubCreateTitle'),
      intro: t('hubCreateSub'),
      icon: Icons.lock_outline_rounded,
      children: [
        Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field('hub-owner', owner, t('ownerName'), required),
              _field('hub-cafe', cafe, t('restaurantName'), required),
              _field('hub-area', area, t('city'), required),
              _field(
                'hub-pin',
                pin,
                t('newPin'),
                (v) => weakPin(v ?? '') ? t('errPin') : null,
                pinField: true,
              ),
              _field(
                'hub-pin2',
                pin2,
                t('newPinAgain'),
                (v) => v == pin.text ? null : t('errPinMatch'),
                pinField: true,
              ),
              _field(
                'hub-phrase',
                phrase,
                t('unlockPhrase'),
                (v) => (v ?? '').length < minPhraseLength
                    ? t('errPhraseShort')
                    : null,
                secret: true,
              ),
              _field(
                'hub-phrase2',
                phrase2,
                t('unlockPhrase2'),
                (v) => v == phrase.text ? null : t('errPhrase'),
                secret: true,
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: BulaColors.accent.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  t('unlockPhraseWarn'),
                  style: const TextStyle(height: 1.4),
                ),
              ),
              const SizedBox(height: 16),
              if (error != null) _Error(error!),
              FilledButton.icon(
                key: const Key('hub-create'),
                onPressed: busy ? null : _create,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(t(busy ? 'hubWorking' : 'hubCreate')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// After a restart: the owner's unlock phrase opens the hub.
class HubUnlockScreen extends StatefulWidget {
  const HubUnlockScreen({
    super.key,
    required this.boot,
    required this.session,
    required this.onOpened,
  });
  final HubBoot boot;
  final SessionState session;
  final OnHubOpened onOpened;

  @override
  State<HubUnlockScreen> createState() => _HubUnlockScreenState();
}

class _HubUnlockScreenState extends State<HubUnlockScreen> {
  final phrase = TextEditingController();
  var busy = false;
  String? error;

  String t(String k) => tr(k, widget.session.lang);

  @override
  void dispose() {
    phrase.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (phrase.text.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final o = await widget.boot.unlock(
        phrase.text,
        actor: () => widget.session.staffId,
      );
      if (o != null) {
        phrase.clear();
        widget.onOpened(o, route: o.repo.needsSetup ? '/onboarding' : '/login');
        return;
      }
      if (mounted) {
        setState(() {
          busy = false;
          error = t('wrongPhrase');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = t('hubFailed').replaceAll('{e}', _short(e));
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    session: widget.session,
    title: t('hubUnlockTitle'),
    intro: t('hubUnlockSub'),
    icon: Icons.lock_open_rounded,
    children: [
      _field(
        'hub-unlock-phrase',
        phrase,
        t('unlockPhrase'),
        null,
        secret: true,
        onSubmitted: (_) => busy ? null : _unlock(),
      ),
      if (error != null) _Error(error!),
      FilledButton.icon(
        key: const Key('hub-unlock'),
        onPressed: busy ? null : _unlock,
        icon: busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.lock_open_rounded),
        label: Text(t(busy ? 'unlocking' : 'unlock')),
      ),
    ],
  );
}

Widget _field(
  String key,
  TextEditingController c,
  String label,
  FormFieldValidator<String>? validator, {
  bool pinField = false,
  bool secret = false,
  bool caps = false,
  TextInputType? keyboard,
  ValueChanged<String>? onSubmitted,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: TextFormField(
    key: Key(key),
    controller: c,
    obscureText: pinField || secret,
    keyboardType: pinField ? TextInputType.number : keyboard,
    textCapitalization: caps
        ? TextCapitalization.characters
        : TextCapitalization.none,
    maxLength: pinField ? 4 : null,
    inputFormatters: pinField ? [FilteringTextInputFormatter.digitsOnly] : null,
    enableSuggestions: !(pinField || secret),
    autocorrect: !(pinField || secret),
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: validator,
    onFieldSubmitted: onSubmitted,
  ),
);

class _Error extends StatelessWidget {
  const _Error(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      key: const Key('hub-error'),
      style: TextStyle(
        color: Theme.of(context).colorScheme.error,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Brand header, intro line, then a card with the form.
class _Page extends StatelessWidget {
  const _Page({
    required this.session,
    required this.title,
    required this.intro,
    required this.icon,
    required this.children,
  });
  final SessionState session;
  final String title;
  final String intro;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: BulaColors.brand,
      foregroundColor: Colors.white,
      flexibleSpace: const DecoratedBox(
        decoration: BoxDecoration(gradient: BulaColors.shine),
      ),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      actions: [
        TextButton(
          onPressed: session.toggleLang,
          child: Text(
            session.lang == 'am' ? 'English' : 'አማርኛ',
            style: const TextStyle(color: Colors.white),
          ),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: BulaColors.brand, size: 32),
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
