import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'authz.dart';
import 'command.dart';
import 'domain.dart';
import 'domain_commands.dart';
import 'schema.dart';
import 'store.dart';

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
    final filtered = _withoutMoney(data);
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

/// [m] without `*_santim` keys, at any depth (order lines carry prices).
Map<String, Object?> _withoutMoney(Map<String, Object?> m) => {
  for (final e in m.entries)
    if (!e.key.endsWith('_santim'))
      e.key: switch (e.value) {
        final Map<String, Object?> v => _withoutMoney(v),
        final List<Object?> l => [
          for (final x in l) x is Map<String, Object?> ? _withoutMoney(x) : x,
        ],
        final v => v,
      },
};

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

/// The [Perm] a command needs, or null when the command (or the requested
/// status) is unknown, which is denied. Checked by the hub, never only by
/// the UI.
Perm? permForCommand(String type, Map<String, Object?> payload) {
  switch (type) {
    case 'spike.order_submit':
      return Perm.createOrder;
    case 'spike.order_status':
      return switch (payload['status']) {
        'accepted' || 'preparing' || 'ready' || 'rejected' => Perm.kitchenPrep,
        'served' => Perm.confirmServed,
        'returned' => Perm.approveRefundVoid,
        _ => null,
      };
    case 'device.revoke':
      return Perm.pairRevokeDevices;
    case 'staff.set_roles':
      return Perm.manageStaff;
  }
  return domainCommandPerms[type];
}

/// One authorization denial. Holds no payloads, tokens or secrets.
class AuditEntry {
  const AuditEntry({
    required this.at,
    required this.actorId,
    required this.deviceId,
    required this.action,
    required this.perm,
    required this.outcome,
    required this.reason,
  });

  final String at;
  final String actorId;
  final String deviceId;

  /// Command type.
  final String action;

  /// [Perm] name, or null when the command maps to none.
  final String? perm;

  /// [CommandStatus] name returned to the caller.
  final String outcome;
  final String reason;

  Map<String, Object?> toJson() => {
    'at': at,
    'actor_id': actorId,
    'device_id': deviceId,
    'action': action,
    'perm': perm,
    'outcome': outcome,
    'reason': reason,
  };

  static AuditEntry fromJson(Map<String, Object?> j) => AuditEntry(
    at: j['at']! as String,
    actorId: j['actor_id']! as String,
    deviceId: j['device_id']! as String,
    action: j['action']! as String,
    perm: j['perm'] as String?,
    outcome: j['outcome']! as String,
    reason: j['reason']! as String,
  );
}

/// Copy of [e] as a viewer may see it, or null when they may not see it.
///
/// [deviceRole] is the authenticated device. [viewer] is the signed-in staff
/// actor; null means a device-only stream (LAN streams today authenticate
/// devices only, so per-actor scoping needs staff sessions, BULA-105).
/// [orderOwnerActorId] is the actor who submitted the order the event is
/// about (for `order.status` events the event's own `actor` is whoever
/// changed the status, not the owner).
HubEvent? scopeEventFor(
  HubEvent e, {
  required DeviceRole deviceRole,
  ActorRecord? viewer,
  String? orderOwnerActorId,
}) {
  final isOrder = e.type.startsWith('order.');
  // Menu, floor plan and tax rates: needed by every staff screen, no secrets.
  final isCatalog = const {
    'menu_category',
    'menu_item',
    'dining_table',
    'tax_setting',
  }.contains(e.type.split('.').first);
  switch (deviceRole) {
    case DeviceRole.kitchen:
    case DeviceRole.display:
      // Kitchen scope: orders only, never money.
      return isOrder ? e.forRole(DeviceRole.kitchen) : null;
    case DeviceRole.paymentPhone:
      return null; // submit-only device
    case DeviceRole.hub:
    case DeviceRole.pos:
      if (viewer == null || isCatalog) return e;
  }
  final isVisit = e.type.startsWith('visit.');
  if (!isOrder && !isVisit) {
    final perm = e.type.startsWith('device.')
        ? Perm.pairRevokeDevices
        : e.type.startsWith('staff.')
        ? Perm.manageStaff
        : e.type.startsWith('payment.')
        ? Perm.takePayment
        : null;
    if (perm == null) return null;
    return effectiveGrant(viewer, perm) == Grant.allow ? e : null;
  }
  final owner =
      orderOwnerActorId ??
      e.data['actor'] ??
      e.data['placed_by'] ??
      e.data['opened_by'];
  final session = effectiveGrant(viewer, Perm.viewEditSession);
  if (session == Grant.allow ||
      (session == Grant.own && owner is String && owner == viewer.id)) {
    return e;
  }
  if (effectiveGrant(viewer, Perm.viewTableOccupancy) != Grant.allow) {
    return null;
  }
  // Occupancy only: status and table (entity id is on the event itself).
  return HubEvent(
    writerGeneration: e.writerGeneration,
    seq: e.seq,
    type: e.type,
    entityId: e.entityId,
    revision: e.revision,
    data: {
      for (final k in const ['status', 'table', 'table_id'])
        if (e.data.containsKey(k)) k: e.data[k],
    },
    committedAt: e.committedAt,
  );
}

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

  /// The storage this hub writes to.
  HubStore get store => _journal;

  final String hubId;
  final String tenantId;
  final String branchId;
  final int writerGeneration;
  final HubStore _journal;

  final Map<String, DeviceRecord> _devicesById = {};
  final Map<String, DeviceRecord> _devicesByTokenHash = {};
  final Map<String, ActorRecord> _actors = {};
  final Map<String, _StoredCommand> _commands = {};
  final Map<String, _Entity> _entities = {};
  final List<HubEvent> _recentEvents = [];
  final List<AuditEntry> _audit = [];
  final StreamController<HubEvent> _events = StreamController.broadcast();

  int _seq = 0;
  int _bootCount = 0;
  int _committedCommands = 0;
  int _duplicateReplies = 0;
  int _totalSantim = 0;
  late DateTime startedAt;

  static const int _keepEvents = 20000;

  /// How many audit entries are kept in memory (all are in the journal).
  static const int keepAudit = 1000;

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

  /// Recent authorization denials, oldest first (read-only view).
  List<AuditEntry> get auditLog => List.unmodifiable(_audit);

  /// The current record of [actorId], or null.
  ActorRecord? actor(String actorId) => _actors[actorId];

  void _keepAuditEntry(AuditEntry a) {
    _audit.add(a);
    if (_audit.length > keepAudit) {
      _audit.removeRange(0, _audit.length - keepAudit);
    }
  }

  /// Opens the hub from its journal (or creates it with [devices] and
  /// [actors] on first start). Does NOT record a boot: a boot is recorded by
  /// [recordBoot] only once the hub is genuinely serving (see LanServer.start),
  /// so a failed start (e.g. port already in use) leaves no boot record.
  ///
  /// Storage is [store] when given (BULA-104: `SqliteHubStore`), otherwise
  /// the spike JSON journal at [journalPath].
  static Hub open({
    String? journalPath,
    HubStore? store,
    required String hubId,
    required String tenantId,
    required String branchId,
    int writerGeneration = 1,
    List<DeviceRecord> devices = const [],
    List<ActorRecord> actors = const [],
    DateTime Function() clock = DateTime.now,
  }) {
    if ((store == null) == (journalPath == null)) {
      throw ArgumentError('give exactly one of store or journalPath');
    }
    final journal = store ?? JournalHubStore.open(journalPath!);
    final List<Map<String, Object?>> records;
    try {
      records = journal.load();
    } catch (_) {
      journal.close();
      rethrow;
    }
    final hub = Hub._(hubId, tenantId, branchId, writerGeneration, journal)
      .._clock = clock;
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
      hub._seedRegistry(devices, actors);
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

  /// Records the genesis devices and staff as events, so they become rows
  /// in the `device` and `staff_*` tables and reach the cloud by sync.
  void _seedRegistry(List<DeviceRecord> devices, List<ActorRecord> actors) {
    final ids = {for (final d in devices) d.id};
    for (final a in actors) {
      if (ids.contains(a.id)) {
        throw ArgumentError('id ${a.id} is both a device and a staff member');
      }
    }
    for (final d in devices) {
      _commitSystem('device.paired', d.id, {
        'label': d.label ?? d.id,
        'role': d.role.name,
        'revoked': d.revoked,
      });
    }
    for (final a in actors) {
      _commitSystem('staff.enrolled', a.id, {
        'name': a.name ?? a.id,
        'active': true,
        'roles': [for (final r in a.roles) r.name],
        'delegations': [for (final p in a.delegations) p.name],
      });
    }
  }

  /// Commits an event the hub makes itself (no device command).
  void _commitSystem(String type, String entityId, Map<String, Object?> data) {
    final now = _clock().toUtc().toIso8601String();
    final event = HubEvent(
      writerGeneration: writerGeneration,
      seq: _seq + 1,
      type: type,
      entityId: entityId,
      revision: (_entities[entityId]?.revision ?? 0) + 1,
      data: data,
      committedAt: now,
    );
    final result = CommandResult(
      status: CommandStatus.ok,
      seq: event.seq,
      writerGeneration: writerGeneration,
      revision: event.revision,
      serverTime: now,
    );
    final commandId = 'system:$type:$entityId:${event.revision}';
    _journal.append({
      'k': 'cmd',
      'command_id': commandId,
      'binding': 'system',
      'result': result.toJson(),
      'event': event.toJson(),
    });
    _commands[commandId] = _StoredCommand('system', result);
    _applyEvent(event);
    _events.add(event);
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
        case 'device':
          _addDevice(
            DeviceRecord.fromJson(r['device']! as Map<String, Object?>),
          );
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
          // Device commands only; hub-made (genesis) events are not counted.
          if (r['binding'] != 'system') _committedCommands++;
        case 'audit':
          // Denials: kept for the audit view, never change state or seq.
          _keepAuditEntry(
            AuditEntry.fromJson(r['entry']! as Map<String, Object?>),
          );
      }
    }
  }

  /// Adds a phone that joined after genesis (stage 3, D-44). Its record,
  /// with the token hash, is kept by the store outside the events; the
  /// event `device.paired` (label and role only) goes to the registry and
  /// the cloud like a genesis device's.
  void pairDevice(DeviceRecord d) {
    if (_devicesById.containsKey(d.id) || _actors.containsKey(d.id)) {
      throw ArgumentError('id ${d.id} already in use');
    }
    if (_devicesByTokenHash.containsKey(d.tokenHash)) {
      throw ArgumentError('token already in use');
    }
    if (d.tenantId != tenantId || d.branchId != branchId) {
      throw ArgumentError('device belongs to another café');
    }
    _journal.append({'k': 'device', 'device': d.toJson()});
    _addDevice(d);
    _commitSystem('device.paired', d.id, {
      'label': d.label ?? d.id,
      'role': d.role.name,
      'revoked': d.revoked,
    });
  }

  /// The device with [id] (or null). For the hub phone's own screens, which
  /// talk to the hub in-process and hold no token.
  DeviceRecord? deviceById(String id) => _devicesById[id];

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
    //    Every denial is audited (no payloads, tokens or secrets).
    final perm = permForCommand(cmd.type, cmd.payload);
    CommandResult deny(CommandStatus status, String reason) {
      _recordDenial(cmd, perm, status, reason);
      return CommandResult(status: status, message: reason);
    }

    if (authDevice == null) {
      return deny(CommandStatus.unauthenticated, 'unauthenticated');
    }
    final device = _devicesById[authDevice.id];
    if (device == null || device.revoked) {
      return deny(CommandStatus.deviceRevoked, 'device_revoked');
    }
    if (cmd.deviceId != device.id ||
        cmd.tenantId != tenantId ||
        cmd.branchId != branchId ||
        device.tenantId != tenantId ||
        device.branchId != branchId) {
      return deny(CommandStatus.forbidden, 'device_tenant_or_branch_mismatch');
    }
    if (perm == null) {
      return deny(CommandStatus.forbidden, 'unknown_command_or_action');
    }
    final actor = _actors[cmd.actorUserId];
    if (actor != null && _entities[actor.id]?.state['active'] == false) {
      return deny(CommandStatus.forbidden, 'staff_inactive');
    }
    final entity = _entities[cmd.entityId];
    // Resource owner for O (own only) grants: a new order is created by and
    // attributed to the sender; a status change is on the submitter's order.
    final owner = switch (cmd.type) {
      'spike.order_submit' => cmd.actorUserId,
      'spike.order_status' => entity?.state['actor'] as String?,
      _ => domainResourceOwner(cmd.type, cmd.actorUserId, entity?.state),
    };
    final decision = authorize(
      actor: actor,
      device: device,
      perm: perm,
      tenantId: tenantId,
      resourceOwnerActorId: owner,
    );
    if (!decision.allowed) {
      return deny(CommandStatus.forbidden, decision.reason);
    }
    if (cmd.type == 'staff.set_roles') {
      final (reason, invalid) = _checkSetRoles(cmd, actor!);
      if (invalid != null) return invalid;
      if (reason != null) return deny(CommandStatus.forbidden, reason);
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
    final current = entity?.revision ?? 0;
    if (cmd.expectedRevision != current) {
      return CommandResult(
        status: CommandStatus.stale,
        revision: current,
        message: 'expected revision ${cmd.expectedRevision}, is $current',
      );
    }
    final now = _clock().toUtc().toIso8601String();
    final (eventType, data, error) = _decide(cmd, entity, now);
    if (error != null) return error;

    // 4. Commit: one journal record holds the event and the stored result.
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
    String now,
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
        if (target != cmd.entityId) {
          return (null, null, invalid('entity_id must be the device_id'));
        }
        return ('device.revoked', {'device_id': target}, null);
      case 'staff.set_roles':
        // Shape and ceiling were checked before the idempotency lookup.
        final (target, roles, delegations) = _parseSetRoles(cmd)!;
        return (
          'staff.roles_set',
          {
            'actor_id': target,
            'roles': [for (final r in roles) r.name],
            'delegations': [for (final p in delegations) p.name],
            'by': cmd.actorUserId,
          },
          null,
        );
    }
    if (domainCommandPerms.containsKey(cmd.type)) {
      return decideDomain(cmd, entity?.state, _view, now, _newVisitCode);
    }
    return (null, null, invalid('unknown command'));
  }

  /// Read-only view of the business entities (receipts, reports).
  DomainView get domainView => _view;

  late final DomainView _view = DomainView(
    stateOf: (id) => _entities[id]?.state,
    idsOf: (table) => _domainIds[table] ?? const <String>{},
  );

  /// Ids of business entities per table (insertion order).
  final Map<String, Set<String>> _domainIds = {
    for (final t in domainTables) t.name: <String>{},
  };

  static final _rng = Random.secure();

  /// Visit code for the guest QR: 6 characters, no 0/O/1/I/L.
  static String _newVisitCode() {
    const alphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
    return String.fromCharCodes([
      for (var i = 0; i < 6; i++)
        alphabet.codeUnitAt(_rng.nextInt(alphabet.length)),
    ]);
  }

  /// Parses a `staff.set_roles` payload, or null when malformed.
  (String, Set<StaffRole>, Set<Perm>)? _parseSetRoles(CommandEnvelope cmd) {
    final target = cmd.payload['actor_id'];
    final roles = cmd.payload['roles'];
    final delegations = cmd.payload['delegations'] ?? const <Object?>[];
    if (target is! String || roles is! List || delegations is! List) {
      return null;
    }
    final roleSet = <StaffRole>{};
    for (final r in roles) {
      final role = StaffRole.values.where((v) => v.name == r).firstOrNull;
      if (role == null) return null;
      roleSet.add(role);
    }
    final permSet = <Perm>{};
    for (final p in delegations) {
      final perm = Perm.values.where((v) => v.name == p).firstOrNull;
      if (perm == null) return null;
      permSet.add(perm);
    }
    return (target, roleSet, permSet);
  }

  /// Ceiling rules for `staff.set_roles`, on top of [Perm.manageStaff]:
  /// nobody changes their own roles; nobody newly grants a role or delegation
  /// they do not hold themselves (an owner may grant any role); only an
  /// owner grants owner or changes an owner. Returns (denial reason, invalid result).
  (String?, CommandResult?) _checkSetRoles(
    CommandEnvelope cmd,
    ActorRecord granter,
  ) {
    final parsed = _parseSetRoles(cmd);
    if (parsed == null) {
      return (
        null,
        const CommandResult(
          status: CommandStatus.invalid,
          message: 'actor_id, roles and delegations must name known values',
        ),
      );
    }
    final (targetId, roles, delegations) = parsed;
    if (cmd.entityId != targetId) {
      return (
        null,
        const CommandResult(
          status: CommandStatus.invalid,
          message: 'entity_id must be the target actor_id',
        ),
      );
    }
    if (targetId == granter.id) return ('self_role_change', null);
    final target = _actors[targetId];
    if (target == null) {
      return (
        null,
        const CommandResult(
          status: CommandStatus.invalid,
          message: 'unknown actor',
        ),
      );
    }
    if (target.tenantId != tenantId) return ('actor_tenant_mismatch', null);
    if (roles.contains(StaffRole.owner) &&
        !granter.roles.contains(StaffRole.owner)) {
      return ('only_owner_grants_owner', null);
    }
    if (target.roles.contains(StaffRole.owner) &&
        !granter.roles.contains(StaffRole.owner)) {
      return ('only_owner_changes_owner', null);
    }
    // Only what is newly granted is checked against the ceiling: keeping or
    // removing an existing role or delegation is not a grant. The owner sits
    // above every role, so an owner may grant any of them (that is how a
    // café owner enrols a new waiter or cashier).
    if (!granter.roles.contains(StaffRole.owner) &&
        !granter.roles.containsAll(roles.difference(target.roles))) {
      return ('role_above_ceiling', null);
    }
    for (final p in delegations.difference(target.delegations)) {
      if (effectiveGrant(granter, p) != Grant.allow) {
        return ('delegation_above_ceiling', null);
      }
    }
    return (null, null);
  }

  void _recordDenial(
    CommandEnvelope cmd,
    Perm? perm,
    CommandStatus status,
    String reason,
  ) {
    final entry = AuditEntry(
      at: _clock().toUtc().toIso8601String(),
      actorId: cmd.actorUserId,
      deviceId: cmd.deviceId,
      action: cmd.type,
      perm: perm?.name,
      outcome: status.name,
      reason: reason,
    );
    _journal.append({'k': 'audit', 'entry': entry.toJson()});
    _keepAuditEntry(entry);
  }

  void _applyEvent(HubEvent e) {
    _seq = e.seq;
    switch (e.type) {
      case 'order.submitted':
        _totalSantim += e.data['total_santim']! as int;
      case 'device.revoked':
        _devicesById[e.data['device_id']! as String]?.revoked = true;
      case 'staff.roles_set':
        final id = e.data['actor_id']! as String;
        final old = _actors[id]!;
        _actors[id] = ActorRecord.fromJson({
          'id': id,
          'tenant_id': old.tenantId,
          'roles': e.data['roles'],
          'delegations': e.data['delegations'],
          'name': ?old.name,
        });
      case 'staff.enrolled':
        _actors[e.entityId] ??= ActorRecord.fromJson({
          'id': e.entityId,
          'tenant_id': tenantId,
          'roles': e.data['roles'],
          'delegations': e.data['delegations'],
          'name': e.data['name'],
        });
    }
    if (isDomainEvent(e.type)) {
      _domainIds[domainTableFor(e.type)]!.add(e.entityId);
    }
    // Same projection rule as the SQLite `entity` table (store.dart).
    _entities[e.entityId] = _Entity(
      e.revision,
      projectEntity(_entities[e.entityId]?.state, e.type, e.data),
    );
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

  /// Current revision of an entity (0 when it does not exist): what a
  /// device sends as `expected_revision` to change it.
  int revisionOf(String entityId) => _entities[entityId]?.revision ?? 0;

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

  /// The business state a device of [role] may see, as of [seq]: what it
  /// loads before following the event stream from that seq (`/v1/snapshot`,
  /// then `/v1/stream?after_seq=<seq>`). Scoped like the stream: the
  /// kitchen gets orders only and never money; the payment phone gets
  /// nothing; counter devices get every business entity.
  Map<String, Object?> snapshotFor(DeviceRole role) {
    final entities = <Map<String, Object?>>[];
    for (final MapEntry(key: table, value: ids) in _domainIds.entries) {
      for (final id in ids) {
        final e = _entities[id];
        if (e == null) continue;
        final Map<String, Object?> state;
        switch (role) {
          case DeviceRole.kitchen:
          case DeviceRole.display:
            if (table != 'customer_order') continue;
            state = _withoutMoney(e.state);
          case DeviceRole.paymentPhone:
            continue;
          case DeviceRole.hub:
          case DeviceRole.pos:
            state = e.state;
        }
        entities.add({
          'table': table,
          'id': id,
          'revision': e.revision,
          'state': state,
        });
      }
    }
    return {
      'hub_id': hubId,
      'writer_generation': writerGeneration,
      'seq': _seq,
      'entities': entities,
    };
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
