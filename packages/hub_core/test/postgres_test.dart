// Runs the generated cloud schema and the cloud ingest on a real local
// PostgreSQL. Skips when `.env.postgres-dev` or psql is missing.
// Setup: docs/DATABASE_AND_SYNC.md "Local PostgreSQL".
import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/cafe.dart';
import 'support/psql.dart';

const testDb = 'bula_test';
const schemaFiles = [
  '../../db/postgres/0001_bula_cloud.sql',
  '../../db/postgres/0002_staff_rbac.sql',
  '../../db/postgres/0003_kitchen_bills.sql',
];

/// Every tenant table, for TRUNCATE between tests.
final tenantTables = [
  'branch_hub',
  'sync_event',
  'sync_entity',
  for (final t in domainTables.reversed) t.name,
].join(', ');

void main() {
  final env = PgEnv.load();
  if (env == null) {
    test('PostgreSQL', () {}, skip: 'no .env.postgres-dev or psql');
    return;
  }

  Future<String> admin(String sql, {String db = testDb}) =>
      env.run(database: db, sql: sql);

  setUpAll(() async {
    await admin('DROP DATABASE IF EXISTS $testDb WITH (FORCE)', db: 'postgres');
    await admin('CREATE DATABASE $testDb', db: 'postgres');
    final user = env.values['BULA_API_USER']!;
    final pw = env.values['BULA_API_PASSWORD']!.replaceAll("'", "''");
    await admin(
      "DO \$\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = "
      "'$user') THEN CREATE ROLE $user LOGIN NOSUPERUSER NOBYPASSRLS; "
      "END IF; END \$\$",
      db: 'postgres',
    );
    await admin("ALTER ROLE $user PASSWORD '$pw'", db: 'postgres');
    for (final f in schemaFiles) {
      await env.run(database: testDb, file: f);
    }
    await admin(
      'GRANT USAGE ON SCHEMA public TO $user; '
      'GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO $user; '
      'REVOKE INSERT, UPDATE ON rbac_grant, device_ceiling FROM $user',
    );
    await admin(
      "INSERT INTO tenant (id, name, status) VALUES "
      "('$tenant', 'Cafe A', 'trial'), ('tenant-b', 'Cafe B', 'trial'); "
      "INSERT INTO branch (tenant_id, id, name) VALUES "
      "('$tenant', '$branch', 'Main'), ('tenant-b', 'branch-b', 'Main')",
    );
  });

  test('schema applied: every tenant table forces row-level security', () async {
    final out = await admin(
      "SELECT relname FROM pg_class WHERE relkind = 'r' AND relnamespace = "
      "'public'::regnamespace AND NOT (relrowsecurity AND relforcerowsecurity) "
      "ORDER BY relname",
    );
    expect(out.trim().split(RegExp(r'\r?\n')), [
      'device_ceiling',
      'rbac_grant',
      'schema_version',
      'tenant',
    ]);
    final v = await admin('SELECT domain_version FROM schema_version');
    expect(v.trim(), '$domainSchemaVersion');
  });

  group('with a café flow', () {
    late Directory dir;
    late Cafe cafe;
    late PsqlSyncDb api;
    late CloudIngest cloud;

    setUp(() async {
      await admin('TRUNCATE $tenantTables');
      dir = Directory.systemTemp.createTempSync('bula_pg_');
      cafe = Cafe(dir, sqlite: true)..setUp();
      runCafeFlow(cafe);
      api = await PsqlSyncDb.open(env, database: testDb, api: true);
      await api.send("SET bula.tenant_id = '$tenant'");
      cloud = CloudIngest(api);
      await cloud.registerHub(
        tenantId: tenant,
        branchId: branch,
        hubId: 'hub-a',
        writerGeneration: 1,
      );
    });

    tearDown(() async {
      await api.close();
      await cafe.hub.close();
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

    test('PostgreSQL ends with exactly the hub rows, table by table', () async {
      while (true) {
        final events = store().unsyncedEvents(limit: 3);
        if (events.isEmpty) break;
        final r = await upload(events);
        expect(r.status, IngestStatus.accepted, reason: r.message);
        store().markSynced(r.receivedSeq);
      }
      await cafe.hub.close();
      final hubDb = sqlite3.open(cafe.dbPath);
      for (final t in domainTables) {
        final types = {for (final c in t.allCols) c.name: c.type};
        Object? norm(String col, Object? v) => switch ((types[col], v)) {
          (_, null) => null,
          (ColType.bool, final int i) => i == 1,
          (ColType.ts, final String s) => DateTime.parse(s).toUtc(),
          _ => v,
        };
        Map<String, Map<String, Object?>> byId(
          Iterable<Map<String, Object?>> rows,
        ) => {
          for (final r in rows)
            r['id']! as String: {
              for (final e in r.entries) e.key: norm(e.key, e.value),
            },
        };
        final hub = byId([
          for (final r in hubDb.select('SELECT * FROM ${t.name}')) Map.of(r),
        ]);
        final pg = byId(await api.select('SELECT * FROM ${t.name}', const []));
        expect(hub, isNotEmpty, reason: t.name);
        expect(pg, hub, reason: t.name);
      }
      hubDb.close();
      cafe.open(); // for tearDown
      final sum = await admin(
        "SELECT sum(amount_santim), sum(tip_santim), pg_typeof(sum(amount_santim)) "
        "FROM payment WHERE tenant_id = '$tenant'",
      );
      expect(sum.trim(), '12733|1000|numeric');
    });

    test('resend is a no-op; a gap is refused and rolled back', () async {
      final events = store().unsyncedEvents();
      expect((await upload(events)).status, IngestStatus.accepted);
      final again = await upload(events);
      expect(again.status, IngestStatus.accepted);
      expect(again.receivedSeq, events.last.seq);
      final count = await admin('SELECT count(*) FROM sync_event');
      expect(int.parse(count.trim()), events.length);

      await admin('TRUNCATE $tenantTables');
      await cloud.registerHub(
        tenantId: tenant,
        branchId: branch,
        hubId: 'hub-a',
        writerGeneration: 1,
      );
      final gap = await upload(events.skip(2).toList());
      expect(gap.status, IngestStatus.gap);
      expect((await admin('SELECT count(*) FROM sync_event')).trim(), '0');
    });

    test('row-level security: another tenant sees and writes nothing', () async {
      expect(
        (await upload(store().unsyncedEvents())).status,
        IngestStatus.accepted,
      );
      final other = await PsqlSyncDb.open(env, database: testDb, api: true);
      try {
        // No tenant set: nothing visible.
        expect(await other.select('SELECT id FROM payment', const []), isEmpty);
        await other.send("SET bula.tenant_id = 'tenant-b'");
        for (final t in ['payment', 'visit', 'customer_order', 'sync_event']) {
          expect(
            await other.select('SELECT * FROM $t', const []),
            isEmpty,
            reason: t,
          );
        }
        // Writing a row for tenant A while acting as tenant B is refused.
        await expectLater(
          other.execute(
            "UPDATE payment SET amount_santim = 1 WHERE tenant_id = '$tenant'",
            const [],
          ),
          completes, // matches no visible rows: changes nothing
        );
        await expectLater(
          other.execute(
            "INSERT INTO menu_category VALUES ('$tenant', '$branch', 'x', "
            "'X', 'X', 1, TRUE, 1, 1, now())",
            const [],
          ),
          throwsA(isA<PgError>()),
        );
      } finally {
        await other.close();
      }
      final paid = await admin(
        "SELECT amount_santim FROM payment WHERE id = 'p1'",
      );
      expect(paid.trim(), '12733');
    });

    test('PostgreSQL itself refuses bad money and states', () async {
      expect(
        (await upload(store().unsyncedEvents())).status,
        IngestStatus.accepted,
      );
      for (final sql in [
        "UPDATE payment SET amount_santim = -5 WHERE id = 'p1'",
        "UPDATE payment SET method = 'card' WHERE id = 'p1'",
        "UPDATE payment SET method = 'cash' WHERE id = 'p1'",
        "UPDATE order_line SET ready_qty = 9 WHERE id = 'o1:1'",
        "UPDATE visit SET status = 'open' WHERE id = 'v1'",
        "UPDATE tax_setting SET vat_bp = 10001",
        "UPDATE menu_item SET category_id = 'nope' WHERE id = 'item-buna'",
        "UPDATE menu_item SET price_santim = -1 WHERE id = 'item-buna'",
      ]) {
        await expectLater(admin(sql), throwsA(isA<StateError>()), reason: sql);
      }
    });
  });
}
