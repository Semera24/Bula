import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'command.dart';
import 'journal.dart';

/// Device roles (docs/phase0/02 §3).
enum DeviceRole { hub, pos, kitchen, paymentPhone }

/// Staff roles (docs/01 actors).
enum StaffRole { owner, manager, waiter, cashier, kitchen }

class DeviceRecord {
  DeviceRecord({
    required this.id,
    required this.tenantId,
    required this.branchId,
    required this.role,
    required this.tokenHash,
    this.revoked = false,
  });

  final String id;
  final String tenantId;
  final String branchId;
  final DeviceRole role;
  final String tokenHash;
  bool revoked;

  Map<String, Object?> toJson() => {
    'id': id,
    'tenant_id': tenantId,
    'branch_id': branchId,
    'role': role.name,
    'token_hash': tokenHash,
  };

  static DeviceRecord fromJson(Map<String, Object?> j) => DeviceRecord(
    id: j['id']! as String,
    tenantId: j['tenant_id']! as String,
    branchId: j['branch_id']! as String,
    role: DeviceRole.values.byName(j['role']! as String),
    tokenHash: j['token_hash']! as String,
  );
}

class ActorRecord {
  const ActorRecord({
    required this.id,
    required this.tenantId,
    required this.roles,
  });

  final String id;
  final String tenantId;
  final Set<StaffRole> roles;

  Map<String, Object?> toJson() => {
    'id': id,
    'tenant_id': tenantId,
    'roles': [for (final r in roles) r.name],
  };

  static ActorRecord fromJson(Map<String, Object?> j) => ActorRecord(
    id: j['id']! as String,
    tenantId: j['tenant_id']! as String,
    roles: {
      for (final r in (j['roles']! as List<Object?>))
        StaffRole.values.byName(r! as String),
    },
  );
}

/// One committed change, pushed to clients and (later) to the cloud.
/// Identity is (hubId, writerGeneration, seq): docs/phase0/02 §8.2.
class HubEvent {
  const HubEvent({
    required this.writerGeneration,
    required this.seq,
    required this.type,
    required this.entityId,
    required this.revision,
    required this.data,
    required this.committedAt,
  });

  final int writerGeneration;
  final int seq;
  final String type;
  final String entityId;
  final int revision;
  final Map<String, Object?> data;
  final String committedAt;

  Map<String, Object?> toJson() => {
    'writer_generation': writerGeneration,
    'seq': seq,
    'type': type,
    'entity_id': entityId,
    'revision': revision,
    'data': data,
    'committed_at': committedAt,
  };

  static HubEvent fromJson(Map<String, Object?> j) => HubEvent(
    writerGeneration: j['writer_generation']! as int,
    seq: j['seq']! as int,
    type: j['type']! as String,
    entityId: j['entity_id']! as String,
    revision: j['revision']! as int,
    data: (j['data']! as Map<String, Object?>),
    committedAt: j['committed_at']! as String,
  );

  /// Copy for a device role: kitchen never receives money fields
  /// (docs/phase0/02 §8.3).
  HubEvent forRole(DeviceRole role) {
    if (role != DeviceRole.kitchen) return this;
    final filtered = Map<String, Object?>.of(data)
      ..removeWhere((k, _) => k.endsWith('_santim'));
    return HubEvent(
      writerGeneration: writerGeneration,
      seq: seq,
      type: type,
      entityId: entityId,
      revision: revision,
      data: filtered,
      committedAt: committedAt,
    );
  }
}

class _Entity {
  _Entity(this.revision, this.state);
  int revision;
  Map<String, Object?> state;
}

class _StoredCommand {
  _StoredCommand(this.binding, this.result);
  final String binding;
  final CommandResult result;
}

/// Which staff roles may send which command type. Checked by the hub, never
/// only by the UI.
const Map<String, Set<StaffRole>> commandPermissions = {
  'spike.order_submit': {StaffRole.waiter, StaffRole.manager, StaffRole.owner},
  'spike.order_status': {
    StaffRole.kitchen,
    StaffRole.waiter,
    StaffRole.manager,
    StaffRole.owner,
  },
  'device.revoke': {StaffRole.manager, StaffRole.owner},
};

/// Allowed order status moves for the spike.
const Map<String, Set<String>> _transitions = {
  'submitted': {'accepted', 'rejected'},
  'accepted': {'preparing', 'ready', 'rejected'},
  'preparing': {'ready', 'rejected'},
  'ready': {'served', 'returned'},
  'served': {'returned'},
};

/// The single writer for one branch: validates and commits commands.
class Hub {
  Hub._(
    this.hubId,
    this.tenantId,
    this.branchId,
    this.writerGeneration,
    this._journal,
  );

  final String hubId;
  final String tenantId;
  final String branchId;
  final int writerGeneration;
  final Journal _journal;

  final Map<String, DeviceRecord> _devicesById = {};
  final Map<String, DeviceRecord> _devicesByTokenHash = {};
  final Map<String, ActorRecord> _actors = {};
  final Map<String, _StoredCommand> _commands = {};
  final Map<String, _Entity> _entities = {};
  final List<HubEvent> _recentEvents = [];
  final StreamController<HubEvent> _events = StreamController.broadcast();

  int _seq = 0;
  int _bootCount = 0;
  int _committedCommands = 0;
  int _duplicateReplies = 0;
  int _totalSantim = 0;
  late DateTime startedAt;

  static const int _keepEvents = 20000;

  // Durable-commit timings (journal write + fsync) of the last 2,000 commits.
  final List<int> _commitMicros = [];
  void _recordCommit(int micros) {
    _commitMicros.add(micros);
    if (_commitMicros.length > 2000) _commitMicros.removeAt(0);
  }

  double _commitPct(double p) {
    if (_commitMicros.isEmpty) return -1;
    final s = [..._commitMicros]..sort();
    return s[((s.length - 1) * p).round()] / 1000;
  }

  int get seq => _seq;
  int get bootCount => _bootCount;
  Stream<HubEvent> get events => _events.stream;

  /// Opens the hub from its journal (or creates it with [devices] and
  /// [actors] on first start). Does NOT record a boot: a boot is recorded by
  /// [recordBoot] only once the hub is genuinely serving (see LanServer.start),
  /// so a failed start (e.g. port already in use) leaves no boot record.
  static Hub open({
    required String journalPath,
    required String hubId,
    required String tenantId,
    required String branchId,
    int writerGeneration = 1,
    List<DeviceRecord> devices = const [],
    List<ActorRecord> actors = const [],
    DateTime Function() clock = DateTime.now,
  }) {
    final (journal, records) = Journal.open(journalPath);
    final hub = Hub._(hubId, tenantId, branchId, writerGeneration, journal);
    if (records.isEmpty) {
      journal.append({
        'k': 'genesis',
        'hub_id': hubId,
        'tenant_id': tenantId,
        'branch_id': branchId,
        'writer_generation': writerGeneration,
        'devices': [for (final d in devices) d.toJson()],
        'actors': [for (final a in actors) a.toJson()],
      });
      for (final d in devices) {
        hub._addDevice(d);
      }
      for (final a in actors) {
        hub._actors[a.id] = a;
      }
    } else {
      try {
        hub._replay(records);
      } catch (_) {
        journal.close();
        rethrow;
      }
    }
    hub.startedAt = clock().toUtc();
    hub._clock = clock;
    return hub;
  }

  DateTime Function() _clock = DateTime.now;
  bool _ready = false;

  /// True once [recordBoot] has run: the hub is accepting connections.
  bool get ready => _ready;

  /// Durably records that this hub process is now serving. Call once, after
  /// the server is bound and has answered a self-check.
  void recordBoot() {
    if (_ready) throw StateError('boot already recorded');
    startedAt = _clock().toUtc();
    _journal.append({'k': 'boot', 'at': startedAt.toIso8601String()});
    _bootCount++;
    _ready = true;
  }

  void _addDevice(DeviceRecord d) {
    _devicesById[d.id] = d;
    _devicesByTokenHash[d.tokenHash] = d;
  }

  void _replay(List<Map<String, Object?>> records) {
    final genesis = records.first;
    if (genesis['k'] != 'genesis' || genesis['hub_id'] != hubId) {
      throw StateError('journal belongs to another hub');
    }
    if (genesis['writer_generation'] != writerGeneration) {
      throw StateError(
        'journal is writer generation ${genesis['writer_generation']}, '
        'hub configured as $writerGeneration',
      );
    }
    for (final d in genesis['devices']! as List<Object?>) {
      _addDevice(DeviceRecord.fromJson(d! as Map<String, Object?>));
    }
    for (final a in genesis['actors']! as List<Object?>) {
      final actor = ActorRecord.fromJson(a! as Map<String, Object?>);
      _actors[actor.id] = actor;
    }
    for (final r in records.skip(1)) {
      switch (r['k']) {
        case 'boot':
          _bootCount++;
        case 'cmd':
          final result = CommandResult.fromJson(
            r['result']! as Map<String, Object?>,
          );
          _commands[r['command_id']! as String] = _StoredCommand(
            r['binding']! as String,
            result,
          );
          final event = HubEvent.fromJson(r['event']! as Map<String, Object?>);
          _applyEvent(event);
          _committedCommands++;
      }
    }
  }

  /// Resolves a bearer token to its device (or null).
  DeviceRecord? deviceForToken(String token) =>
      _devicesByTokenHash[hashToken(token)];

  static String hashToken(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  /// Validates and commits one command. [authDevice] is the device proven
  /// by the transport (bearer token / later signed challenge).
  CommandResult handle(
    CommandEnvelope cmd, {
    required DeviceRecord? authDevice,
  }) {
    // 1. Authentication, authorisation and scope come BEFORE any
    //    idempotency lookup (review correction 2).
    if (authDevice == null) {
      return const CommandResult(status: CommandStatus.unauthenticated);
    }
    final device = _devicesById[authDevice.id];
    if (device == null || device.revoked) {
      return const CommandResult(status: CommandStatus.deviceRevoked);
    }
    if (cmd.deviceId != device.id ||
        cmd.tenantId != tenantId ||
        cmd.branchId != branchId ||
        device.tenantId != tenantId ||
        device.branchId != branchId) {
      return const CommandResult(
        status: CommandStatus.forbidden,
        message: 'device, tenant or branch mismatch',
      );
    }
    final actor = _actors[cmd.actorUserId];
    final allowed = commandPermissions[cmd.type];
    if (allowed == null) {
      return CommandResult(
        status: CommandStatus.invalid,
        message: 'unknown command ${cmd.type}',
      );
    }
    if (actor == null ||
        actor.tenantId != tenantId ||
        actor.roles.intersection(allowed).isEmpty) {
      return const CommandResult(
        status: CommandStatus.forbidden,
        message: 'actor not allowed',
      );
    }
    if (device.role == DeviceRole.kitchen && cmd.type != 'spike.order_status') {
      return const CommandResult(
        status: CommandStatus.forbidden,
        message: 'kitchen device may only change item status',
      );
    }

    // 2. Idempotency, bound to who sent it and what it says.
    final binding = _binding(cmd);
    final stored = _commands[cmd.commandId];
    if (stored != null) {
      if (stored.binding != binding) {
        return const CommandResult(
          status: CommandStatus.idempotencyConflict,
          message: 'command_id already used for a different command',
        );
      }
      _duplicateReplies++;
      return stored.result.asDuplicate();
    }

    // 3. Revision and business rules.
    final entity = _entities[cmd.entityId];
    final current = entity?.revision ?? 0;
    if (cmd.expectedRevision != current) {
      return CommandResult(
        status: CommandStatus.stale,
        revision: current,
        message: 'expected revision ${cmd.expectedRevision}, is $current',
      );
    }
    final (eventType, data, error) = _decide(cmd, entity);
    if (error != null) return error;

    // 4. Commit: one journal record holds the event and the stored result.
    final now = DateTime.now().toUtc().toIso8601String();
    final event = HubEvent(
      writerGeneration: writerGeneration,
      seq: _seq + 1,
      type: eventType!,
      entityId: cmd.entityId,
      revision: current + 1,
      data: data!,
      committedAt: now,
    );
    final result = CommandResult(
      status: CommandStatus.ok,
      seq: event.seq,
      writerGeneration: writerGeneration,
      revision: event.revision,
      serverTime: now,
    );
    final commitWatch = Stopwatch()..start();
    _journal.append({
      'k': 'cmd',
      'command_id': cmd.commandId,
      'binding': binding,
      'result': result.toJson(),
      'event': event.toJson(),
    });
    _recordCommit(commitWatch.elapsedMicroseconds);
    _commands[cmd.commandId] = _StoredCommand(binding, result);
    _applyEvent(event);
    _committedCommands++;
    _events.add(event);
    return result;
  }

  (String?, Map<String, Object?>?, CommandResult?) _decide(
    CommandEnvelope cmd,
    _Entity? entity,
  ) {
    CommandResult invalid(String m) =>
        CommandResult(status: CommandStatus.invalid, message: m);
    switch (cmd.type) {
      case 'spike.order_submit':
        if (entity != null) return (null, null, invalid('order exists'));
        final total = cmd.payload['total_santim'];
        final items = cmd.payload['items'];
        if (total is! int || total < 0) {
          return (null, null, invalid('total_santim must be int >= 0'));
        }
        if (items is! List || items.isEmpty) {
          return (null, null, invalid('items required'));
        }
        return (
          'order.submitted',
          {
            'status': 'submitted',
            'table': cmd.payload['table'],
            'items': items,
            'total_santim': total,
            'actor': cmd.actorUserId,
          },
          null,
        );
      case 'spike.order_status':
        if (entity == null) return (null, null, invalid('no such order'));
        final to = cmd.payload['status'];
        final from = entity.state['status'];
        if (to is! String || !(_transitions[from]?.contains(to) ?? false)) {
          return (
            null,
            null,
            CommandResult(
              status: CommandStatus.conflictState,
              message: 'cannot go from $from to $to',
            ),
          );
        }
        return ('order.status', {'status': to, 'actor': cmd.actorUserId}, null);
      case 'device.revoke':
        final target = cmd.payload['device_id'];
        if (target is! String || !_devicesById.containsKey(target)) {
          return (null, null, invalid('unknown device'));
        }
        return ('device.revoked', {'device_id': target}, null);
    }
    return (null, null, invalid('unknown command'));
  }

  void _applyEvent(HubEvent e) {
    _seq = e.seq;
    switch (e.type) {
      case 'order.submitted':
        _entities[e.entityId] = _Entity(e.revision, Map.of(e.data));
        _totalSantim += e.data['total_santim']! as int;
      case 'order.status':
        final ent = _entities[e.entityId]!;
        ent.revision = e.revision;
        ent.state['status'] = e.data['status'];
      case 'device.revoked':
        _devicesById[e.data['device_id']! as String]?.revoked = true;
        _entities[e.entityId] = _Entity(e.revision, Map.of(e.data));
    }
    _recentEvents.add(e);
    if (_recentEvents.length > _keepEvents) {
      _recentEvents.removeRange(0, _recentEvents.length - _keepEvents);
    }
  }

  String _binding(CommandEnvelope c) => sha256
      .convert(
        utf8.encode(
          '${c.deviceId}|${c.actorUserId}|${c.tenantId}|${c.branchId}|'
          '${c.payloadHash}',
        ),
      )
      .toString();

  /// Events after [afterSeq] for catch-up, or null when they are no longer
  /// in memory (client must re-snapshot).
  List<HubEvent>? eventsAfter(int afterSeq) {
    if (afterSeq >= _seq) return const [];
    if (_recentEvents.isEmpty || _recentEvents.first.seq > afterSeq + 1) {
      return null;
    }
    return [
      for (final e in _recentEvents)
        if (e.seq > afterSeq) e,
    ];
  }

  Map<String, Object?> stats() => {
    'hub_id': hubId,
    'writer_generation': writerGeneration,
    'seq': _seq,
    'committed_commands': _committedCommands,
    'duplicate_replies_since_boot': _duplicateReplies,
    'orders': _entities.values
        .where((e) => e.state.containsKey('items'))
        .length,
    'total_santim': _totalSantim,
    'boot_count': _bootCount,
    'ready': _ready,
    'commit_ms_p50': _commitPct(0.5),
    'commit_ms_p95': _commitPct(0.95),
    'started_at': startedAt.toIso8601String(),
  };

  Future<void> close() async {
    await _events.close();
    _journal.close();
  }
}
