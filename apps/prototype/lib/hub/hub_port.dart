// How the hub-backed store reaches the café hub.
//
// [LocalHubPort]: the hub runs in this process (the café hub phone, and
// tests); commands are decided at once. [RemoteHubPort] (remote_port.dart):
// a staff phone over Wi-Fi; commands are decided on the phone first, shown
// at once, and taken back if the hub refuses them ([lateRefusals]).
import 'package:hub_core/hub_core.dart';

/// A change the screens were told was done, that the hub then refused.
class LateRefusal {
  const LateRefusal(this.cmd, this.result);
  final CommandEnvelope cmd;
  final CommandResult result;
}

abstract interface class HubPort {
  String get tenantId;
  String get branchId;

  /// This device, as the hub knows it.
  String get deviceId;

  /// Current business state (the hub's own view on the hub device).
  DomainView get view;

  /// Revision of [entityId] (0 when it does not exist).
  int revisionOf(String entityId);

  /// Decides [cmd] on the hub and returns its answer.
  CommandResult submit(CommandEnvelope cmd);

  /// Every committed change, as it happens.
  Stream<HubEvent> get events;

  /// Changes with no event: a fresh copy loaded, the connection changed, or
  /// a guess taken back.
  Stream<void> get changed;

  /// Changes taken back because the hub refused them after all.
  Stream<LateRefusal> get lateRefusals;

  /// The hub's clock.
  DateTime now();
}

/// The hub runs in this process: the café's hub phone, or a test.
class LocalHubPort implements HubPort {
  LocalHubPort(this.hub, this.device, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Hub hub;
  final DeviceRecord device;
  final DateTime Function() _clock;

  @override
  String get tenantId => hub.tenantId;
  @override
  String get branchId => hub.branchId;
  @override
  String get deviceId => device.id;
  @override
  DomainView get view => hub.domainView;
  @override
  int revisionOf(String entityId) => hub.revisionOf(entityId);
  @override
  CommandResult submit(CommandEnvelope cmd) =>
      hub.handle(cmd, authDevice: device);
  @override
  Stream<HubEvent> get events => hub.events;
  @override
  Stream<void> get changed => const Stream.empty();
  @override
  Stream<LateRefusal> get lateRefusals => const Stream.empty();
  @override
  DateTime now() => _clock();
}
