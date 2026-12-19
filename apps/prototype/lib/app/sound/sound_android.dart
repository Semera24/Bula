import 'dart:io' show Platform;

import 'package:flutter/services.dart' show MethodChannel;

const _channel = MethodChannel('bula/alert_sound');

/// Android: MainActivity plays the bundled asset on the notification sound
/// stream (follows the phone's notification volume and silent mode).
Future<void> playAsset(String asset) async {
  if (!Platform.isAndroid) return;
  await _channel.invokeMethod<void>('play', {'asset': asset});
}
