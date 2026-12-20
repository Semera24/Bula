import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import '../domain/restaurant_repository.dart';
import 'strings.dart';

/// Language + signed-in user for the prototype session.
///
/// Shared tablet rules (QA-003): signing out or switching user clears the
/// signed-in user; after [idleLimit] without a touch the session locks and
/// [onLocked] sends the app back to sign-in.
class SessionState extends ChangeNotifier {
  SessionState({this.idleLimit = const Duration(minutes: 3)});

  final Duration idleLimit;
  String lang = 'en';
  String? staffId;
  VoidCallback? onLocked;
  Timer? _idle;

  /// Tablet sidebar expanded (true) or icons only; kept across screens.
  bool sidebarOpen = true;

  /// Alert tones on this device (the banner shows either way).
  bool alertSounds = true;

  void toggleAlertSounds() {
    alertSounds = !alertSounds;
    notifyListeners();
  }

  /// After the tone, the phone says what happened ("Food is ready, table
  /// 5"), for staff with the phone in a pocket or on headphones.
  bool alertVoice = true;

  void toggleAlertVoice() {
    alertVoice = !alertVoice;
    notifyListeners();
  }

  void toggleSidebar() {
    sidebarOpen = !sidebarOpen;
    notifyListeners();
  }

  void toggleLang() {
    lang = lang == 'en' ? 'am' : 'en';
    notifyListeners();
  }

  void signIn(String id) {
    staffId = id;
    touch();
    notifyListeners();
  }

  void signOut() {
    _idle?.cancel();
    staffId = null;
    notifyListeners();
  }

  /// Any touch while signed in restarts the inactivity timer.
  void touch() {
    if (staffId == null) return;
    _idle?.cancel();
    _idle = Timer(idleLimit, () {
      signOut();
      onLocked?.call();
    });
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }
}

/// Gives every screen the repository (interface only) and the session.
class AppScope extends InheritedNotifier<Listenable> {
  AppScope({
    super.key,
    required this.repo,
    required this.session,
    required super.child,
  }) : super(notifier: Listenable.merge([repo, session]));

  final RestaurantRepository repo;
  final SessionState session;

  static AppScope of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<AppScope>()!;
}

extension BulaContext on BuildContext {
  AppScope get scope => AppScope.of(this);
  RestaurantRepository get repo => scope.repo;
  String get lang => scope.session.lang;
  String t(String key) => tr(key, lang);
  String b(Bilingual v) => v.of(lang);
  bool get wide => MediaQuery.sizeOf(this).width >= 900;
  bool get medium => MediaQuery.sizeOf(this).width >= 600;
  StaffMember? get me {
    final id = scope.session.staffId;
    return id == null ? null : repo.staffById(id);
  }
}

String payLabel(BuildContext c, PayMethod m) => c.t(switch (m) {
  PayMethod.telebirr => 'pTelebirr',
  PayMethod.cbeBirr => 'pCbeBirr',
  PayMethod.cbeTransfer => 'pCbeTransfer',
  PayMethod.mpesa => 'pMpesa',
  PayMethod.cash => 'pCash',
});

String roleLabel(BuildContext c, StaffRole r) => c.t(switch (r) {
  StaffRole.waiter => 'rWaiter',
  StaffRole.cashier => 'rCashier',
  StaffRole.kitchen => 'rKitchen',
  StaffRole.owner => 'rOwner',
});
