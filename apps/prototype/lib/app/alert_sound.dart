import 'package:flutter/services.dart' show HapticFeedback;

import '../domain/models.dart';
import 'sound/sound_stub.dart'
    if (dart.library.js_interop) 'sound/sound_web.dart'
    if (dart.library.io) 'sound/sound_android.dart';
import 'strings.dart';

/// The tone file for each alert (assets/sounds/, made by
/// tools/prototype/gen_alert_sounds.py).
String alertAsset(AlertKind k) => switch (k) {
  AlertKind.newOrder => 'assets/sounds/kitchen.wav',
  AlertKind.foodReady ||
  AlertKind.kitchenIssue ||
  AlertKind.orderRejected ||
  AlertKind.tipAdded => 'assets/sounds/waiter.wav',
  AlertKind.billRequested ||
  AlertKind.paid ||
  AlertKind.approvalNeeded => 'assets/sounds/cashier.wav',
};

/// What the phone says after the tone, in the staff member's language, with
/// the English words as a fallback for a phone that has no voice for that
/// language.
typedef Spoken = ({String text, String lang, String english});

/// Table label as said aloud: "T5" → "table 5" / "ጠረጴዛ 5"; "VIP 2" stays.
String spokenTable(String label, String lang) {
  final m = RegExp(r'^T(\d+)$').firstMatch(label);
  if (m == null) return label;
  return '${tr('sayTable', lang)} ${m.group(1)}';
}

/// The sentence for [a] in [lang]: "Food is ready, table 5".
String spokenText(StaffAlert a, String tableLabel, String lang) {
  final key = switch (a.kind) {
    AlertKind.newOrder => 'sayNewOrder',
    AlertKind.foodReady => 'sayFoodReady',
    AlertKind.kitchenIssue => 'sayIssue',
    AlertKind.billRequested => 'sayBill',
    AlertKind.paid => 'sayPaid',
    AlertKind.tipAdded => 'sayTip',
    AlertKind.orderRejected => 'sayRejected',
    AlertKind.approvalNeeded => 'sayApproval',
  };
  final text = tr(key, lang)
      .replaceFirst('{t}', spokenTable(tableLabel, lang))
      .replaceFirst('{a}', '${(a.amountSantim ?? 0) ~/ 100}');
  // "table 2 is paid" starts a sentence: "Table 2 is paid".
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// Plays alert tones and speaks them. Tests replace [alertSound] with a
/// recorder.
abstract class AlertSound {
  /// Rings [kind]'s tone, then says [say] if given.
  Future<void> ring(AlertKind kind, {Spoken? say});
}

class _PlatformAlertSound implements AlertSound {
  @override
  Future<void> ring(AlertKind kind, {Spoken? say}) async {
    // Sound must never break the screen: a missing speaker, a phone without
    // a voice or a blocked autoplay just means less sound (the banner still
    // shows).
    try {
      await announce(alertAsset(kind), say);
    } catch (_) {}
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }
}

AlertSound alertSound = _PlatformAlertSound();
