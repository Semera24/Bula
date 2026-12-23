// A staff phone's way to the café hub over Wi-Fi (stage 3).
//
// Reads come from the phone's copy of the café (HubMirror, kept current by
// HubLink). A change is decided here first, with the hub's own rules
// (decideDomain) on that copy, so the screen answers at once; the guessed
// result is laid over the copy until the hub's event arrives. Commands go
// to the hub one at a time, in the order they were made (an order needs its
// table opened first). If the hub refuses one, the guess is dropped and the
// screens are told why ([lateRefusals]). Without a live connection nothing
// is guessed: the change is refused at once ("Not connected"), so nothing
// is shown that the hub never got.
import 'dart:async';

import 'package:hub_core/hub_core.dart';

import 'hub_port.dart';

class _Guess {
  _Guess(this.table, this.revision, this.state);
  final String table;
  final int revision;
  final Map<String, Object?> state;
}

class RemoteHubPort implements HubPort {
  RemoteHubPort(
    this.link, {
    required this.tenantId,
    required this.branchId,
    required this.deviceId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _sub = link.changes.listen((_) {
      _prune();
      if (!_changed.isClosed) _changed.add(null);
    });
  }

  final HubLink link;
  @override
  final String tenantId;
  @override
  final String branchId;
  @override
  final String deviceId;
  final DateTime Function() _clock;
  late final StreamSubscription<void> _sub;
  final _guesses = <String, _Guess>{};
  final _changed = StreamController<void>.broadcast();
  final _late = StreamController<LateRefusal>.broadcast();
  Future<void> _queue = Future.value();

  /// Commands sent and not yet answered.
  int get waiting => _waiting;
  var _waiting = 0;

  HubMirror get _m => link.mirror;

  Map<String, Object?>? _stateOf(String id) =>
      _guesses[id]?.state ?? _m.find(id)?.state;

  @override
  DomainView get view => DomainView(
    stateOf: _stateOf,
    idsOf: (table) => {
      for (final e in _m.rows(table)) e.id,
      for (final MapEntry(:key, :value) in _guesses.entries)
        if (value.table == table) key,
    },
  );

  @override
  int revisionOf(String entityId) =>
      _guesses[entityId]?.revision ?? _m.revisionOf(entityId);

  /// Drops guesses the copy has caught up with.
  void _prune() =>
      _guesses.removeWhere((id, g) => _m.revisionOf(id) >= g.revision);

  @override
  CommandResult submit(CommandEnvelope cmd) {
    if (link.state != LinkState.live) {
      return const CommandResult(
        status: CommandStatus.conflictState,
        message: 'Not connected to the café hub. Check the Wi-Fi.',
      );
    }
    final current = revisionOf(cmd.entityId);
    if (cmd.expectedRevision != current) {
      return CommandResult(
        status: CommandStatus.stale,
        revision: current,
        message: 'Changed meanwhile; try again.',
      );
    }
    if (domainCommandPerms.containsKey(cmd.type)) {
      final (type, data, error) = decideDomain(
        cmd,
        _stateOf(cmd.entityId),
        view,
        now().toUtc().toIso8601String(),
        () => '…',
      );
      if (error != null) return error;
      _guesses[cmd.entityId] = _Guess(
        domainTableFor(type!),
        current + 1,
        projectEntity(_stateOf(cmd.entityId), type, data!),
      );
    }
    _waiting++;
    _queue = _queue.then((_) => _deliver(cmd));
    return CommandResult(status: CommandStatus.ok, revision: current + 1);
  }

  Future<void> _deliver(CommandEnvelope cmd) async {
    CommandResult r;
    try {
      r = await link.send(cmd);
    } on Object {
      r = const CommandResult(
        status: CommandStatus.conflictState,
        // The hub may still have saved it (a lost reply); if so, its event
        // brings it back on the screen.
        message: 'The café hub did not answer. Check whether it was saved.',
      );
    }
    _waiting--;
    if (r.status == CommandStatus.ok || r.status == CommandStatus.duplicate) {
      _prune();
      return;
    }
    _guesses.remove(cmd.entityId);
    if (!_late.isClosed) _late.add(LateRefusal(cmd, r));
    if (!_changed.isClosed) _changed.add(null);
  }

  /// Waits until every command sent so far has its answer (tests).
  Future<void> settled() => _queue;

  @override
  Stream<HubEvent> get events => link.events;
  @override
  Stream<void> get changed => _changed.stream;
  @override
  Stream<LateRefusal> get lateRefusals => _late.stream;
  @override
  DateTime now() => _clock();

  Future<void> dispose() async {
    await _sub.cancel();
    await _changed.close();
    await _late.close();
  }
}
