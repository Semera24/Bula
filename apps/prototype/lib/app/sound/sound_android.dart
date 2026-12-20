import 'dart:io' show Platform;

import 'package:flutter/services.dart' show MethodChannel;

import '../alert_sound.dart' show Spoken;

const _channel = MethodChannel('bula/alert_sound');

/// Android: MainActivity plays the bundled tone on the notification sound
/// stream (follows the phone's notification volume and silent mode, and goes
/// to headphones when they are plugged in), then speaks [say] with the
/// phone's own text-to-speech voice. Works offline once the phone has the
/// voice data.
Future<void> announce(String asset, Spoken? say) async {
  if (!Platform.isAndroid) return;
  await _channel.invokeMethod<void>('play', {
    'asset': asset,
    if (say != null) ...{
      'text': say.text,
      'lang': say.lang,
      'english': say.english,
    },
  });
}
