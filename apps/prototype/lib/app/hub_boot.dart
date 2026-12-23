// Hub mode start-up, as the app sees it (no hub_core types here, so the web
// build can import this file). The implementation is lib/hub/hub_boot_io.dart
// on phones and desktops, lib/app/hub_boot_none.dart on the web.
import '../domain/restaurant_repository.dart';

/// Where this device stands at start.
enum HubBootState {
  /// No hub on this device yet: the owner creates the café.
  fresh,

  /// A hub is here, locked: the owner types the unlock phrase (D-16).
  locked,
}

/// The café hub, open on this device.
class HubOpened {
  const HubOpened(this.repo, this.ownerId);
  final RestaurantRepository repo;

  /// The owner who created the café (signed in right after creating it).
  final String ownerId;
}

/// Creates or unlocks the hub that runs on this device.
abstract interface class HubBoot {
  Future<HubBootState> check();

  /// Creates the café: a new encrypted hub, its owner and this device. The
  /// owner's PIN stays on this device (D-42); the unlock phrase is never
  /// stored (D-43).
  ///
  /// [actor] is the signed-in staff member, in whose name the screens send.
  Future<HubOpened> create({
    required String? Function() actor,
    required String ownerName,
    required String pin,
    required String phrase,
    required String cafeName,
    required String area,
  });

  /// Opens the hub after a restart. Null when the phrase is wrong.
  Future<HubOpened?> unlock(String phrase, {required String? Function() actor});
}

/// The smallest unlock phrase accepted.
const minPhraseLength = 10;
