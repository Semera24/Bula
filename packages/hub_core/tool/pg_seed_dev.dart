// Builds the local development database `bula_dev` for browsing in pgAdmin:
// the cloud schema, two demo cafés (tenants), and one café's day synced
// from a real hub run through the cloud ingest. Demo data only.
// Run from packages/hub_core: dart run tool/pg_seed_dev.dart
import 'dart:io';

import 'package:hub_core/hub_core.dart';

import '../test/support/cafe.dart';
import '../test/support/psql.dart';

const devDb = 'bula_dev';

Future<void> main() async {
  final env = PgEnv.load();
  if (env == null) {
    stderr.writeln('needs ../../.env.postgres-dev and psql');
    exitCode = 1;
    return;
  }
  Future<String> admin(String sql, {String db = devDb}) =>
      env.run(database: db, sql: sql);

  await admin('DROP DATABASE IF EXISTS $devDb WITH (FORCE)', db: 'postgres');
  await admin('CREATE DATABASE $devDb', db: 'postgres');
  for (final f in [
    '../../db/postgres/0001_bula_cloud.sql',
    '../../db/postgres/0002_staff_rbac.sql',
    '../../db/postgres/0003_kitchen_bills.sql',
  ]) {
    await env.run(database: devDb, file: f);
  }
  final user = env.values['BULA_API_USER']!;
  final pw = env.values['BULA_API_PASSWORD']!.replaceAll("'", "''");
  await admin(
    "DO \$\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = "
    "'$user') THEN CREATE ROLE $user LOGIN NOSUPERUSER NOBYPASSRLS; "
    "END IF; END \$\$",
    db: 'postgres',
  );
  await admin("ALTER ROLE $user PASSWORD '$pw'", db: 'postgres');
  await admin(
    'GRANT USAGE ON SCHEMA public TO $user; '
    'GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO $user; '
    // The RBAC reference is read-only for the API.
    'REVOKE INSERT, UPDATE ON rbac_grant, device_ceiling FROM $user',
  );
  await admin(
    "INSERT INTO tenant (id, name, status) VALUES "
    "('$tenant', 'Selam Cafe (demo)', 'trial'), "
    "('tenant-b', 'Other Cafe (demo)', 'trial'); "
    "INSERT INTO branch (tenant_id, id, name) VALUES "
    "('$tenant', '$branch', 'Bole'), ('tenant-b', 'branch-b', 'Piassa')",
  );

  final dir = Directory.systemTemp.createTempSync('bula_seed_');
  final cafe = Cafe(dir, sqlite: true)..setUp();
  runCafeFlow(cafe);
  // A second visit still open: order in the kitchen, part paid in cash,
  // a discount waiting for approval.
  ok(
    cafe.send('dining_table.set', 'table-2', {
      'label': 'T2',
      'area': 'Terrace',
      'seats': 2,
      'active': true,
    }),
  );
  ok(cafe.send('visit.open', 'v2', {'table_id': 'table-2'}, actor: 'w2'));
  ok(
    cafe.send('order.place', 'o3', {
      'visit_id': 'v2',
      'lines': [
        {'item_id': 'item-shai', 'qty': 2},
      ],
    }, actor: 'w2'),
  );
  ok(
    cafe.send('payment.record', 'p2', {
      'visit_id': 'v2',
      'method': 'cash',
      'amount_santim': 2000,
    }, actor: 'cash'),
  );
  // A discount the waiter asked for, still waiting for the owner.
  ok(
    cafe.send('adjustment.request', 'adj2', {
      'visit_id': 'v2',
      'kind': 'discount',
      'amount_santim': 500,
      'reason': 'regular guest',
    }, actor: 'w2'),
  );

  final store = cafe.hub.store as SqliteHubStore;
  final api = await PsqlSyncDb.open(env, database: devDb, api: true);
  await api.send("SET bula.tenant_id = '$tenant'");
  final cloud = CloudIngest(api);
  await cloud.registerHub(
    tenantId: tenant,
    branchId: branch,
    hubId: 'hub-a',
    writerGeneration: 1,
  );
  final r = await cloud.ingest(
    tenantId: tenant,
    branchId: branch,
    hubId: 'hub-a',
    writerGeneration: 1,
    events: store.unsyncedEvents(),
  );
  await api.close();
  await cafe.hub.close();
  dir.deleteSync(recursive: true);
  stdout.writeln('ingest: ${r.status.name}, events up to seq ${r.receivedSeq}');
  stdout.write(
    await admin(
      "SELECT 'staff', count(*) FROM staff_member UNION ALL "
      "SELECT 'devices', count(*) FROM device UNION ALL "
      "SELECT 'rbac grants', count(*) FROM rbac_grant UNION ALL "
      "SELECT 'orders', count(*) FROM customer_order UNION ALL "
      "SELECT 'payments', count(*) FROM payment UNION ALL "
      "SELECT 'bill adjustments', count(*) FROM bill_adjustment UNION ALL "
      "SELECT 'events', count(*) FROM sync_event",
    ),
  );
}
