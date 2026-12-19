import 'package:flutter/services.dart' show HapticFeedback;

import '../domain/models.dart';
import 'sound/sound_stub.dart'
    if (dart.library.js_interop) 'sound/sound_web.dart'
    if (dart.library.io) 'sound/sound_android.dart';

/// The tone file for each alert (assets/sounds/, made by
/// tools/prototype/gen_alert_sounds.py).
String alertAsset(AlertKind k) => switch (k) {
  AlertKind.newOrder => 'assets/sounds/kitchen.wav',
  AlertKind.foodReady || AlertKind.kitchenIssue => 'assets/sounds/waiter.wav',
  AlertKind.billRequested => 'assets/sounds/cashier.wav',
};

/// Plays alert tones. Tests replace [alertSound] with a recorder.
abstract class AlertSound {
  Future<void> ring(AlertKind kind);
}

class _PlatformAlertSound implements AlertSound {
  @override
  Future<void> ring(AlertKind kind) async {
    // Sound must never break the screen: a missing speaker or a blocked
    // autoplay just means no sound (the banner still shows).
    try {
      await playAsset(alertAsset(kind));
    } catch (_) {}
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }
}

AlertSound alertSound = _PlatformAlertSound();
