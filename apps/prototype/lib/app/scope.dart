import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import '../domain/restaurant_repository.dart';
import 'strings.dart';

/// Language + signed-in user for the prototype session.
class SessionState extends ChangeNotifier {
  String lang = 'en';
  String? staffId;

  void toggleLang() {
    lang = lang == 'en' ? 'am' : 'en';
    notifyListeners();
  }

  void signIn(String id) {
    staffId = id;
    notifyListeners();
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
