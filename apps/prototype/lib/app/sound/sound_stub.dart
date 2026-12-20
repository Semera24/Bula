import '../alert_sound.dart' show Spoken;

/// Platforms without a player: no sound.
Future<void> announce(String asset, Spoken? say) async {}
