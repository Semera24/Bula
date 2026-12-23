// What differs between the café hub phone and a staff phone, for the
// store: who makes join codes, where people's PINs are kept, and how this
// phone reaches the café's records (stage 3, D-44).
import 'package:hub_core/hub_core.dart' show JoinCode;

import '../domain/models.dart';

abstract interface class HubSide {
  HubConnection get connection;

  /// True on the café hub phone: only it makes join codes.
  bool get makesCodes;

  /// A new code for [staffId] (hub phone), or null.
  JoinCode? issueCode(String staffId);

  /// Where new phones find the hub ("192.168.1.20"); empty elsewhere.
  List<String> get addresses;

  /// Uses a code typed on this phone: (staff id, name). Throws
  /// JoinException when the hub says no, or a network error.
  Future<(String, String)> redeem(String code);

  /// Keeps [pin] for [staffId] on this phone (D-42).
  void savePin(String staffId, String pin);

  /// Stops serving or following the hub and closes its files.
  Future<void> close();
}
