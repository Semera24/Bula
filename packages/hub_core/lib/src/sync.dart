/// Cloud side of hub → cloud sync (BULA-403 core). The hub uploads its
/// events in `seq` order; the cloud stores each one and projects it into
/// the same business tables with the same rules as the hub (domain.dart),
/// so the cloud's rows equal the hub's rows. Transport (HTTPS, auth) is
/// separate; this is the part that decides what is written.
library;

import 'dart:convert';

import 'command.dart';
import 'domain.dart';
import 'hub.dart';
import 'schema.dart';
import 'store.dart';

/// The database the cloud writes to. PostgreSQL in production; tests use
/// SQLite with the same business tables.
abstract interface class SyncDb {
  Dialect get dialect;
  Future<List<Map<String, Object?>>> select(String sql, List<Object?> params);
  Future<void> execute(String sql, List<Object?> params);

  /// Runs [body] in one transaction: all of it commits or none (rolled back
  /// when [body] throws).
  Future<void> transaction(Future<void> Function() body);
}

enum IngestStatus {
  /// Stored (or already stored, identical).
  accepted,

  /// The batch does not start right after what the cloud has: resend from
  /// [IngestResult.receivedSeq] + 1.
  gap,

  /// An event with this seq is stored with different content. Never
  /// overwritten: needs investigation (BULA-503 recovery).
  conflict,

  /// The sender's writer generation is older than the branch's current hub.
  staleWriter,

  /// The branch was not registered with the cloud.
  unknownBranch,
}

class IngestResult {
  const IngestResult(this.status, this.receivedSeq, [this.message = '']);
  final IngestStatus status;

  /// Highest seq the cloud holds for the branch after this call.
  final int receivedSeq;
  final String message;
}

/// Applies hub event batches to the cloud database.
class CloudIngest {
  CloudIngest(this.db);
  final SyncDb db;

  bool get _pg => db.dialect == Dialect.postgres;

  /// `?` placeholders → `$1, $2, ...` for PostgreSQL.
  String _q(String sql) {
    if (!_pg) return sql;
    var n = 0;
    return sql.replaceAllMapped('?', (_) => '\$${++n}');
  }

  /// Registers the hub that writes for a branch (pairing, BULA-403/503).
  /// A higher [writerGeneration] replaces the previous hub (failover).
  Future<void> registerHub({
    required String tenantId,
    required String branchId,
    required String hubId,
    required int writerGeneration,
  }) => db.execute(
    _q(
      'INSERT INTO branch_hub (tenant_id, branch_id, hub_id, '
      'writer_generation) VALUES (?, ?, ?, ?) ON CONFLICT (tenant_id, '
      'branch_id) DO UPDATE SET hub_id = excluded.hub_id, writer_generation '
      '= excluded.writer_generation WHERE branch_hub.writer_generation < '
      'excluded.writer_generation',
    ),
    [tenantId, branchId, hubId, writerGeneration],
  );

  Future<IngestResult> ingest({
    required String tenantId,
    required String branchId,
    required String hubId,
    required int writerGeneration,
    required List<HubEvent> events,
  }) async {
    late IngestResult result;
    var start = 0;
    try {
      await db.transaction(() async {
        final hub = (await db.select(
          _q(
            'SELECT hub_id, writer_generation, received_seq FROM branch_hub '
            'WHERE tenant_id = ? AND branch_id = ?'
            '${_pg ? ' FOR UPDATE' : ''}',
          ),
          [tenantId, branchId],
        )).firstOrNull;
        if (hub == null) {
          result = const IngestResult(IngestStatus.unknownBranch, 0);
          return;
        }
        var received = start = hub['received_seq']! as int;
        if (hub['hub_id'] != hubId ||
            (hub['writer_generation']! as int) > writerGeneration) {
          result = IngestResult(IngestStatus.staleWriter, received);
          return;
        }
        for (final e in events) {
          if (e.seq <= received) {
            // Resent after a lost acknowledgement: must be identical.
            final stored = (await db.select(
              _q(
                'SELECT type, entity_id, revision, data FROM sync_event '
                'WHERE tenant_id = ? AND branch_id = ? AND seq = ?',
              ),
              [tenantId, branchId, e.seq],
            )).single;
            final same =
                stored['type'] == e.type &&
                stored['entity_id'] == e.entityId &&
                stored['revision'] == e.revision &&
                _sameJson(stored['data'], e.data);
            if (!same) {
              result = IngestResult(
                IngestStatus.conflict,
                start,
                'seq ${e.seq} differs from the stored event',
              );
              throw const _Abort();
            }
            continue;
          }
          if (e.seq != received + 1) {
            result = IngestResult(
              IngestStatus.gap,
              start,
              'expected seq ${received + 1}, got ${e.seq}',
            );
            throw const _Abort();
          }
          await _apply(tenantId, branchId, hubId, e);
          received = e.seq;
        }
        await db.execute(
          _q(
            'UPDATE branch_hub SET received_seq = ? '
            'WHERE tenant_id = ? AND branch_id = ?',
          ),
          [received, tenantId, branchId],
        );
        result = IngestResult(IngestStatus.accepted, received);
      });
    } on _Abort {
      // Rolled back; [result] says why.
    }
    return result;
  }

  /// Same content, whatever the key order: PostgreSQL JSONB reorders keys.
  static bool _sameJson(Object? stored, Map<String, Object?> data) {
    final s = stored is String ? jsonDecode(stored) : stored;
    return canonicalJson(s) == canonicalJson(data);
  }

  Future<void> _apply(
    String tenantId,
    String branchId,
    String hubId,
    HubEvent e,
  ) async {
    await db.execute(
      _q(
        'INSERT INTO sync_event (tenant_id, branch_id, seq, hub_id, '
        'writer_generation, type, entity_id, revision, data, committed_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ${_pg ? 'CAST(? AS JSONB)' : '?'}, '
        '${_pg ? 'CAST(? AS TIMESTAMPTZ)' : '?'})',
      ),
      [
        tenantId,
        branchId,
        e.seq,
        hubId,
        e.writerGeneration,
        e.type,
        e.entityId,
        e.revision,
        jsonEncode(e.data),
        e.committedAt,
      ],
    );
    final prev = (await db.select(
      _q(
        'SELECT revision, state FROM sync_entity '
        'WHERE tenant_id = ? AND id = ?',
      ),
      [tenantId, e.entityId],
    )).firstOrNull;
    final prevRevision = (prev?['revision'] as int?) ?? 0;
    if (e.revision != prevRevision + 1) {
      throw StateError(
        'entity ${e.entityId}: revision ${e.revision} after $prevRevision',
      );
    }
    final prevState = switch (prev?['state']) {
      final String s => jsonDecode(s) as Map<String, Object?>,
      final Map<String, Object?> m => m,
      _ => null,
    };
    final state = projectEntity(prevState, e.type, e.data);
    await db.execute(
      _q(
        'INSERT INTO sync_entity (tenant_id, branch_id, id, revision, state, '
        'last_seq) VALUES (?, ?, ?, ?, ${_pg ? 'CAST(? AS JSONB)' : '?'}, ?) '
        'ON CONFLICT (tenant_id, id) DO UPDATE SET revision = '
        'excluded.revision, state = excluded.state, last_seq = '
        'excluded.last_seq',
      ),
      [tenantId, branchId, e.entityId, e.revision, jsonEncode(state), e.seq],
    );
    if (!isDomainEvent(e.type)) return;
    for (final row in domainRows(e.type, e.entityId, state)) {
      final full = storedRow(
        row,
        tenantId: tenantId,
        branchId: branchId,
        revision: e.revision,
        seq: e.seq,
        at: e.committedAt,
      );
      final spec = tableSpec(row.table);
      final types = {for (final c in spec.allCols) c.name: c.type};
      final cols = full.keys.toList();
      String ph(String c) =>
          _pg && types[c] == ColType.ts ? 'CAST(? AS TIMESTAMPTZ)' : '?';
      await db.execute(
        _q(
          'INSERT INTO ${row.table} (${cols.join(', ')}) '
          'VALUES (${cols.map(ph).join(', ')}) '
          'ON CONFLICT (tenant_id, id) DO UPDATE SET '
          '${[for (final c in cols)
            if (c != 'tenant_id' && c != 'id') '$c = excluded.$c'].join(', ')}',
        ),
        [
          for (final v in full.values)
            if (!_pg && v is bool) (v ? 1 : 0) else v,
        ],
      );
    }
  }
}

class _Abort implements Exception {
  const _Abort();
}
