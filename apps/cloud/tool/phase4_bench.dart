// Phase 4 measurement (127.0.0.1 only, made-up data): café days on a real
// hub (encrypted SQLite) uploaded through the real cloud server into a
// fresh PostgreSQL database, optionally over a simulated link with broken
// connections and a server restart in the middle of the day.
//
//   dart run tool/phase4_bench.dart --days 2 --orders 150 [--mbps 2]
//       [--delay-ms 40] [--break 0.02] [--restart] [--port 8095]
//
// Prints upload latency, traffic, retries, and database growth per order.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import '../../../packages/hub_core/test/support/cafe.dart';
import '../../../packages/hub_core/test/support/psql.dart';
import '../../../tools/phase4/link.dart';

const db = 'bula_phase4';

Future<void> main(List<String> args) async {
  var days = 2, orders = 150, delayMs = 0, port = 8095;
  double? mbps;
  var breakChance = 0.0;
  var restart = false;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--days':
        days = int.parse(args[++i]);
      case '--orders':
        orders = int.parse(args[++i]);
      case '--mbps':
        mbps = double.parse(args[++i]);
      case '--delay-ms':
        delayMs = int.parse(args[++i]);
      case '--break':
        breakChance = double.parse(args[++i]);
      case '--restart':
        restart = true;
      case '--port':
        port = int.parse(args[++i]);
    }
  }
  final env = PgEnv.load()!;
  Future<void> admin(String sql) => env.run(database: 'postgres', sql: sql);
  await admin('DROP DATABASE IF EXISTS $db WITH (FORCE)');
  await admin('CREATE DATABASE $db');
  final base = CloudConfig.fromEnv({...env.values, 'PGDATABASE': db});
  final config = CloudConfig(
    host: '127.0.0.1',
    port: port,
    dbHost: base.dbHost,
    dbPort: base.dbPort,
    database: db,
    api: base.api,
    owner: base.owner,
    secureCookies: false,
  );
  final owner = await Connection.open(
    config.endpoint(config.owner!),
    settings: config.connectionSettings,
  );
  await migrate(owner, apiRole: config.api.user);
  await createCafe(
    owner,
    tenantId: tenant,
    name: 'Café A',
    branchId: branch,
    branchName: 'Main',
  );
  final token = await addHub(
    owner,
    tenantId: tenant,
    branchId: branch,
    hubId: 'hub-a',
  );
  Future<int> dbBytes() async =>
      (await owner.execute(
            'SELECT pg_database_size(current_database())::bigint',
          )).single.single!
          as int;

  final pool = Pool<Object?>.withEndpoints([
    config.endpoint(config.api),
  ], settings: config.poolSettings(max: 4));
  Future<CloudServer> start() async {
    final s = CloudServer(
      pool: pool,
      config: config,
      runJobs: false,
      fetchReceipt: (_) async => const FetchResult(FetchStatus.unreachable),
    );
    await s.start();
    return s;
  }

  var server = await start();
  Link? link;
  var target = port;
  if (mbps != null || breakChance > 0) {
    link = Link(
      mbps: mbps ?? 1000,
      delay: Duration(milliseconds: delayMs),
      breakChance: breakChance,
    );
    target = await link.forward(0, '127.0.0.1', port);
  }

  final dir = Directory.systemTemp.createTempSync('bula_p4_');
  final cafe = Cafe(dir, sqlite: true)..setUp();
  for (var t = 2; t <= 10; t++) {
    ok(
      cafe.send('dining_table.set', 'table-$t', {
        'label': 'T$t',
        'area': 'Inside',
        'seats': 4,
        'active': true,
      }),
    );
  }
  var wire = 0;
  final up = CloudUploader(
    outbox: cafe.hub.store as SqliteHubStore,
    transport: HttpSyncTransport(
      Uri.parse('http://127.0.0.1:$target'),
      token,
      timeout: const Duration(seconds: 30),
      onBytes: (w, _) => wire += w,
    ),
    writerGeneration: 1,
    clock: () => cafe.now,
  );
  await up.syncNow(); // set-up events
  final before = await dbBytes();
  final seqBefore = cafe.hub.seq;

  const openMinutes = 14 * 60;
  final due = <int, List<void Function()>>{};
  final latencies = <int>[];
  var n = 0, requests = 0, failures = 0, restarted = false;
  final day0 = DateTime.utc(2026, 12, 20, 3);
  final wall = Stopwatch()..start();
  for (var day = 0; day < days; day++) {
    for (var minute = 0; minute < openMinutes; minute++) {
      cafe.now = day0.add(Duration(days: day, minutes: minute));
      final at = day * 10000 + minute;
      if (minute < openMinutes - 30 &&
          minute % ((openMinutes - 30) ~/ orders) == 0 &&
          n < (day + 1) * orders) {
        n++;
        final v = 'v$n', o = 'o$n', t = 'table-${n % 10 + 1}';
        void add(int after, void Function() f) =>
            (due[at + after] ??= []).add(f);
        add(0, () {
          ok(cafe.send('visit.open', v, {'table_id': t}, actor: 'w1'));
          ok(
            cafe.send('order.place', o, {
              'visit_id': v,
              'lines': [
                {'item_id': 'item-buna', 'qty': 2},
                {'item_id': 'item-shai', 'qty': 1},
              ],
            }, actor: 'w1'),
          );
        });
        add(
          2,
          () =>
              ok(cafe.send('order.start', o, {}, actor: 'chef', device: 'kit')),
        );
        for (final (line, qty, after) in [(1, 2, 8), (2, 1, 9)]) {
          add(
            after,
            () => ok(
              cafe.send(
                'order.mark_ready',
                o,
                {'line_no': line, 'ready_qty': qty},
                actor: 'chef',
                device: 'kit',
              ),
            ),
          );
        }
        add(10, () => ok(cafe.send('order.serve', o, {}, actor: 'w1')));
        final paid = n;
        add(30, () {
          ok(
            cafe.send('payment.record', 'p$paid', {
              'visit_id': v,
              'method': paid.isEven ? 'cash' : 'telebirr',
              'amount_santim': 12733,
              'tip_santim': 0,
              'reference': paid.isEven ? null : 'TX${100000000 + paid}',
            }, actor: 'cash'),
          );
          ok(cafe.send('visit.close', v, {}, actor: 'cash'));
        });
      }
      for (final step in due.remove(at) ?? const <void Function()>[]) {
        step();
      }
      if (restart && !restarted && day == days - 1 && minute == 300) {
        await server.close(); // the cloud goes down mid-day...
        restarted = true;
      }
      if (restart && restarted && minute == 330 && day == days - 1) {
        server = await start(); // ...and is back 30 minutes later
      }
      final sw = Stopwatch()..start();
      final r = await up.syncNow();
      if (r.requests > 0) latencies.add(sw.elapsedMilliseconds);
      requests += r.requests;
      if (up.status.state == UploaderState.retrying) failures++;
      if (up.status.state == UploaderState.stopped) {
        print('STOPPED: ${up.status.problem}');
        exit(1);
      }
    }
  }
  // Drain anything left after the last failure.
  for (
    var i = 0;
    i < 20 && (cafe.hub.store as SqliteHubStore).unsyncedCount() > 0;
    i++
  ) {
    await up.syncNow();
  }
  final after = await dbBytes();
  final held = (await owner.execute(
    'SELECT (SELECT count(*) FROM sync_event)::int, '
    '(SELECT received_seq FROM branch_hub)::int',
  )).single;
  final tables = await owner.execute(
    'SELECT relname, pg_total_relation_size(relid)::bigint AS b '
    'FROM pg_catalog.pg_statio_user_tables ORDER BY b DESC LIMIT 6',
  );
  latencies.sort();
  int p(double q) => latencies.isEmpty
      ? 0
      : latencies[min(latencies.length - 1, (latencies.length * q).floor())];
  final events = cafe.hub.seq - seqBefore;
  print(
    'link: ${mbps == null ? 'none' : '$mbps Mbit/s'} delay ${delayMs}ms '
    'break $breakChance restart $restart',
  );
  print(
    '$days days x $orders orders: $n orders, $events events, $requests '
    'requests, ${(wire / 1024).toStringAsFixed(0)} KB on the wire, upload '
    'rounds p50 ${p(.5)} ms p95 ${p(.95)} ms p99 ${p(.99)} ms, rounds '
    'that failed and were retried: $failures, connections broken by the '
    'link: ${link?.broken ?? 0}, wall ${wall.elapsed.inSeconds}s',
  );
  print(
    'cloud holds ${held[0]} events, received_seq ${held[1]}, hub seq '
    '${cafe.hub.seq}, unsent ${(cafe.hub.store as SqliteHubStore).unsyncedCount()}',
  );
  print(
    'database grew ${((after - before) / 1024).toStringAsFixed(0)} KB = '
    '${((after - before) / n).toStringAsFixed(0)} bytes per order',
  );
  for (final t in tables) {
    print('  ${t[0]}: ${((t[1]! as int) / 1024).toStringAsFixed(0)} KB');
  }
  await server.close();
  await link?.close();
  await pool.close();
  await owner.close();
  await cafe.hub.close();
  dir.deleteSync(recursive: true);
  exit(0);
}
