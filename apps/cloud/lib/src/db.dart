/// PostgreSQL access for requests: every business query runs inside a
/// transaction that first sets `bula.tenant_id`, so row-level security
/// limits it to that tenant (the API role cannot bypass it).
library;

import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

/// Runs [body] in one transaction scoped to [tenantId].
Future<R> inTenant<R>(
  SessionExecutor pool,
  String tenantId,
  Future<R> Function(TxSession tx) body,
) => pool.runTx((tx) async {
  await tx.execute(
    r"SELECT set_config('bula.tenant_id', $1, true)",
    parameters: [tenantId],
  );
  return body(tx);
});

/// Rows as column maps.
Future<List<Map<String, Object?>>> rows(
  Session s,
  String sql, [
  List<Object?> parameters = const [],
]) async {
  final r = await s.execute(sql, parameters: parameters);
  return [for (final row in r) row.toColumnMap().cast<String, Object?>()];
}

/// hub_core's [SyncDb] over one tenant-scoped transaction, for
/// [CloudIngest]. Use once per request: [transaction] opens the
/// transaction, and [select] and [execute] are valid only inside it.
class TenantSyncDb implements SyncDb {
  TenantSyncDb(this.pool, this.tenantId);
  final Pool<Object?> pool;
  final String tenantId;
  TxSession? _tx;

  @override
  Dialect get dialect => Dialect.postgres;

  TxSession get _session =>
      _tx ?? (throw StateError('TenantSyncDb used outside transaction()'));

  @override
  Future<List<Map<String, Object?>>> select(String sql, List<Object?> params) =>
      rows(_session, sql, params);

  @override
  Future<void> execute(String sql, List<Object?> params) async {
    await _session.execute(sql, parameters: params, ignoreRows: true);
  }

  @override
  Future<void> transaction(Future<void> Function() body) {
    if (_tx != null) throw StateError('nested transaction');
    return inTenant(pool, tenantId, (tx) async {
      _tx = tx;
      try {
        await body();
      } finally {
        _tx = null;
      }
    });
  }
}
