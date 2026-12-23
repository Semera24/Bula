/// A device's copy of the hub's business state (app ↔ hub wiring, stage 1).
///
/// The device loads `/v1/snapshot` once, then applies the events of
/// `/v1/stream` with the same pure rule the hub and the cloud use
/// ([projectEntity]), so all three hold the same state for what the device
/// may see. Pure Dart: no I/O, so it is tested without a network.
library;

import 'domain.dart';
import 'hub.dart';
import 'store.dart';

/// One business entity as the device sees it.
class MirrorEntity {
  const MirrorEntity({
    required this.table,
    required this.id,
    required this.revision,
    required this.state,
  });

  /// Business table, e.g. `menu_item`, `customer_order` (see
  /// [domainTableFor]).
  final String table;
  final String id;

  /// What the device sends as `expected_revision` to change it.
  final int revision;
  final Map<String, Object?> state;
}

/// The mirror can no longer follow the stream and must load a new
/// snapshot: another hub took over (writer generation changed), or an event
/// needs an entity the device never saw.
class MirrorReset implements Exception {
  const MirrorReset(this.reason);
  final String reason;
  @override
  String toString() => 'MirrorReset: $reason';
}

class HubMirror {
  /// Last hub sequence number applied (0: nothing loaded yet).
  int get seq => _seq;
  int _seq = 0;

  String? get hubId => _hubId;
  String? _hubId;
  int? get writerGeneration => _generation;
  int? _generation;

  /// True once a snapshot was loaded.
  bool get loaded => _hubId != null;

  final Map<String, Map<String, MirrorEntity>> _tables = {};

  /// Replaces everything with a `/v1/snapshot` answer.
  void loadSnapshot(Map<String, Object?> json) {
    final entities = json['entities'];
    final seq = json['seq'];
    final hubId = json['hub_id'];
    final generation = json['writer_generation'];
    if (entities is! List ||
        seq is! int ||
        hubId is! String ||
        generation is! int) {
      throw const FormatException('not a hub snapshot');
    }
    final tables = <String, Map<String, MirrorEntity>>{};
    for (final raw in entities) {
      if (raw is! Map<String, Object?>) {
        throw const FormatException('bad snapshot entity');
      }
      final table = raw['table'], id = raw['id'];
      final revision = raw['revision'], state = raw['state'];
      if (table is! String ||
          id is! String ||
          revision is! int ||
          state is! Map<String, Object?>) {
        throw const FormatException('bad snapshot entity');
      }
      (tables[table] ??= {})[id] = MirrorEntity(
        table: table,
        id: id,
        revision: revision,
        state: state,
      );
    }
    _tables
      ..clear()
      ..addAll(tables);
    _seq = seq;
    _hubId = hubId;
    _generation = generation;
  }

  /// Applies one streamed event. False when it changes nothing here (an
  /// event already applied, or one with no business state). Throws
  /// [MirrorReset] when a new snapshot is needed.
  bool apply(HubEvent e) {
    if (!loaded) throw const MirrorReset('no snapshot loaded');
    if (e.writerGeneration != _generation) {
      throw const MirrorReset('another hub writer took over');
    }
    if (e.seq <= _seq) return false;
    _seq = e.seq;
    if (!isDomainEvent(e.type)) return false;
    final table = domainTableFor(e.type);
    final rows = _tables[table] ??= {};
    final Map<String, Object?> state;
    try {
      state = projectEntity(rows[e.entityId]?.state, e.type, e.data);
    } on StateError {
      throw MirrorReset('${e.type} for an entity this device never saw');
    }
    rows[e.entityId] = MirrorEntity(
      table: table,
      id: e.entityId,
      revision: e.revision,
      state: state,
    );
    return true;
  }

  /// Entities of [table], in the order the hub first saw them.
  Iterable<MirrorEntity> rows(String table) =>
      _tables[table]?.values ?? const [];

  MirrorEntity? byId(String table, String id) => _tables[table]?[id];

  /// Current revision of [id] in any table (0 when unknown): the
  /// `expected_revision` for a command that changes it.
  /// The entity [id] in any table, or null.
  MirrorEntity? find(String id) {
    for (final t in _tables.values) {
      final e = t[id];
      if (e != null) return e;
    }
    return null;
  }

  int revisionOf(String id) {
    for (final t in _tables.values) {
      final e = t[id];
      if (e != null) return e.revision;
    }
    return 0;
  }

  /// Everything, as a snapshot would give it (tests compare the two).
  Map<String, Object?> toSnapshot() => {
    'hub_id': _hubId,
    'writer_generation': _generation,
    'seq': _seq,
    'entities': [
      for (final t in _tables.entries)
        for (final e in t.value.values)
          {
            'table': e.table,
            'id': e.id,
            'revision': e.revision,
            'state': e.state,
          },
    ],
  };
}
