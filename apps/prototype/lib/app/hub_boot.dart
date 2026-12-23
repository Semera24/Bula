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

  /// A staff phone that joined a café hub: opens straight away.
  paired,
}

/// The café, open on this device.
class HubOpened {
  const HubOpened(this.repo, this.personId);
  final RestaurantRepository repo;

  /// Who to sign in right after creating or joining (they just chose their
  /// PIN): the owner on the hub phone, the joined person on a staff phone.
  /// After an unlock, the café's owner.
  final String personId;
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

  /// Joins this phone to the café hub at [address] ("192.168.1.20", or
  /// with ":port") with the code the owner gave, and keeps [pin] for that
  /// person here. Throws [JoinFailed] with a strings.dart key.
  Future<HubOpened> join({
    required String address,
    required String code,
    required String pin,
    required String? Function() actor,
  });

  /// Opens a staff phone that already joined.
  Future<HubOpened> openPaired({required String? Function() actor});
}

/// Joining failed; [key] names the message in strings.dart.
class JoinFailed implements Exception {
  const JoinFailed(this.key);
  final String key;
  @override
  String toString() => 'JoinFailed($key)';
}

/// The smallest unlock phrase accepted.
const minPhraseLength = 10;
