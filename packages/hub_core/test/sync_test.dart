import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/cafe.dart';

/// Cloud stand-in: SQLite with the same business tables and sync tables the
/// PostgreSQL schema has (generated from the same spec).
class SqliteSyncDb implements SyncDb {
  SqliteSyncDb() {
    db.execute('PRAGMA foreign_keys = ON');
    for (final s in [
      ...cloudSyncDdl(Dialect.sqlite),
      ...domainDdl(Dialect.sqlite),
    ]) {
      db.execute(s);
    }
  }

  final Database db = sqlite3.open(':memory:');

  @override
  Dialect get dialect => Dialect.sqlite;

  @override
  Future<List<Map<String, Object?>>> select(
    String sql,
    List<Object?> params,
  ) async => [for (final r in db.select(sql, params)) Map.of(r)];

  @override
  Future<void> execute(String sql, List<Object?> params) async =>
      db.execute(sql, params);

  @override
  Future<void> transaction(Future<void> Function() body) async {
    db.execute('BEGIN IMMEDIATE');
    try {
      await body();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}

void main() {
  late Directory dir;
  late Cafe cafe;
  late SqliteSyncDb cloudDb;
  late CloudIngest cloud;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('bula_sync_');
    cafe = Cafe(dir, sqlite: true)..setUp();
    ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}, actor: 'w1'));
    ok(
      cafe.send('order.place', 'o1', {
        'visit_id': 'v1',
        'lines': [
          {'item_id': 'item-buna', 'qty': 2},
          {'item_id': 'item-shai', 'qty': 1},
        ],
      }, actor: 'w1'),
    );
    for (final (line, qty) in [(1, 2), (2, 1)]) {
      ok(
        cafe.send(
          'order.mark_ready',
          'o1',
          {'line_no': line, 'ready_qty': qty},
          actor: 'chef',
          device: 'kit',
        ),
      );
    }
    ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
    ok(
      cafe.send('payment.record', 'p1', {
        'visit_id': 'v1',
        'method': 'telebirr',
        'amount_santim': 12733,
        'tip_santim': 1000,
        'reference': 'TX998877',
      }, actor: 'cash'),
    );
    ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
    cloudDb = SqliteSyncDb();
    cloud = CloudIngest(cloudDb);
    await cloud.registerHub(
      tenantId: tenant,
      branchId: branch,
      hubId: 'hub-a',
      writerGeneration: 1,
    );
  });

  tearDown(() async {
    await cafe.hub.close();
    cloudDb.db.close();
    dir.deleteSync(recursive: true);
  });

  SqliteHubStore store() => cafe.hub.store as SqliteHubStore;

  Future<IngestResult> upload(List<HubEvent> events) => cloud.ingest(
    tenantId: tenant,
    branchId: branch,
    hubId: 'hub-a',
    writerGeneration: 1,
    events: events,
  );

  /// Uploads the outbox in small batches, marking each accepted batch.
  Future<void> drainOutbox({int batch = 3}) async {
    while (true) {
      final events = store().unsyncedEvents(limit: batch);
      if (events.isEmpty) return;
      final r = await upload(events);
      expect(r.status, IngestStatus.accepted, reason: r.message);
      store().markSynced(r.receivedSeq);
    }
  }

  List<Map<String, Object?>> rows(Database db, String table) => [
    for (final r in db.select('SELECT * FROM $table ORDER BY id')) Map.of(r),
  ];

  test('the cloud ends with exactly the hub rows, table by table', () async {
    await drainOutbox();
    expect(store().unsyncedSeqs(), isEmpty);
    await cafe.hub.close();
    final hubDb = sqlite3.open(cafe.dbPath);
    for (final t in domainTables) {
      final h = rows(hubDb, t.name);
      expect(h, isNotEmpty, reason: '${t.name} has data in this flow');
      expect(rows(cloudDb.db, t.name), h, reason: t.name);
    }
    final cloudPaid = cloudDb.db
        .select('SELECT sum(amount_santim) FROM payment')
        .single
        .columnAt(0);
    expect(cloudPaid, 12733);
    hubDb.close();
    cafe.open();
  });

  test('a resent batch (lost acknowledgement) changes nothing', () async {
    final events = store().unsyncedEvents();
    expect((await upload(events)).status, IngestStatus.accepted);
    final before = rows(cloudDb.db, 'payment');
    final again = await upload(events);
    expect(again.status, IngestStatus.accepted);
    expect(again.receivedSeq, events.last.seq);
    expect(rows(cloudDb.db, 'payment'), before);
    expect(
      cloudDb.db.select('SELECT count(*) FROM sync_event').single.columnAt(0),
      events.length,
    );
  });

  test('a gap is refused and nothing of the batch is kept', () async {
    final events = store().unsyncedEvents();
    final r = await upload(events.skip(2).toList());
    expect(r.status, IngestStatus.gap);
    expect(r.receivedSeq, 0);
    expect(
      cloudDb.db.select('SELECT count(*) FROM sync_event').single.columnAt(0),
      0,
    );
  });

  test(
    'a changed event with a used seq is a conflict, never overwritten',
    () async {
      final events = store().unsyncedEvents();
      expect((await upload(events)).status, IngestStatus.accepted);
      final p = events.firstWhere((e) => e.type == 'payment.recorded');
      final forged = HubEvent(
        writerGeneration: p.writerGeneration,
        seq: p.seq,
        type: p.type,
        entityId: p.entityId,
        revision: p.revision,
        data: {...p.data, 'amount_santim': 1},
        committedAt: p.committedAt,
      );
      expect((await upload([forged])).status, IngestStatus.conflict);
      expect(
        cloudDb.db
            .select("SELECT amount_santim FROM payment WHERE id = 'p1'")
            .single
            .columnAt(0),
        12733,
      );
    },
  );

  test('an old hub (lower writer generation) cannot write', () async {
    await cloud.registerHub(
      tenantId: tenant,
      branchId: branch,
      hubId: 'hub-a',
      writerGeneration: 2,
    );
    expect(
      (await upload(store().unsyncedEvents())).status,
      IngestStatus.staleWriter,
    );
    expect(
      (await cloud.ingest(
        tenantId: tenant,
        branchId: 'other',
        hubId: 'hub-a',
        writerGeneration: 1,
        events: const [],
      )).status,
      IngestStatus.unknownBranch,
    );
  });
}
