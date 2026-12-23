// How the hub-backed store reaches the café hub.
//
// Stage 2a has one kind: [LocalHubPort], for the device that runs the hub
// itself (and for tests). Commands are decided at once, so the screens'
// synchronous actions see the result immediately. Devices that reach the
// hub over Wi-Fi get their own port in stage 2b.
import 'package:hub_core/hub_core.dart';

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
  DateTime now() => _clock();
}
