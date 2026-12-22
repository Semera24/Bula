// Phase 2 end to end: a real café hub (encrypted SQLite) uploads through
// HTTP + gzip to the real cloud server and PostgreSQL. Includes the cloud
// being restored from an older backup, a server restart, an outage, and
// the bandwidth compared with re-sending a 2-day window each time.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bula_cloud/bula_cloud.dart';
import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../../../packages/hub_core/test/support/cafe.dart';
import '../../../packages/hub_core/test/support/psql.dart';

const dbA = 'bula_cloud_uploader_test';
const dbB = 'bula_cloud_uploader_restored';

void main() {
  final env = PgEnv.load();
  if (env == null) {
    test('PostgreSQL', () {}, skip: 'no .env.postgres-dev or psql');
    return;
  }

  late Connection owner;
  late CloudConfig config;
  late Directory dir;
  late Cafe cafe;
  late String token;
  final servers = <CloudServer>[];
  final pools = <Pool<Object?>>[];
  var wire = 0, raw = 0;

  Future<void> admin(String sql) => env.run(database: 'postgres', sql: sql);
  String bin(String tool) => env.psql.replaceFirst(
    RegExp(r'psql(\.exe)?$'),
    tool + (Platform.isWindows ? '.exe' : ''),
  );
  Map<String, String> ownerEnv() => env.envFor(api: false);

  Future<CloudServer> serve(String database, {int port = 0}) async {
    final c = CloudConfig(
      host: '127.0.0.1',
      port: port,
      dbHost: config.dbHost,
      dbPort: config.dbPort,
      database: database,
      api: config.api,
      owner: config.owner,
      secureCookies: false,
    );
    final pool = Pool<Object?>.withEndpoints([
      c.endpoint(c.api),
    ], settings: c.poolSettings(max: 4));
    pools.add(pool);
    final s = CloudServer(
      pool: pool,
      config: c,
      runJobs: false,
      fetchReceipt: (_) async => const FetchResult(FetchStatus.unreachable),
    );
    await s.start();
    servers.add(s);
    return s;
  }

  CloudUploader uploaderFor(CloudServer s) => CloudUploader(
    outbox: cafe.hub.store as SqliteHubStore,
    transport: HttpSyncTransport(
      Uri.parse('http://127.0.0.1:${s.port}'),
      token,
      onBytes: (w, r) {
        wire += w;
        raw += r;
      },
    ),
    writerGeneration: 1,
    random: Random(1),
  );

  Future<(int, int)> cloudHolds(String database) async {
    final c = await Connection.open(() {
      final e = config.endpoint(config.owner!);
      return Endpoint(
        host: e.host,
        port: e.port,
        database: database,
        username: e.username,
        password: e.password,
      );
    }(), settings: config.connectionSettings);
    try {
      final r = await c.execute(
        'SELECT (SELECT count(*) FROM sync_event)::int, '
        '(SELECT received_seq FROM branch_hub)::int',
      );
      return (r.single[0]! as int, r.single[1]! as int);
    } finally {
      await c.close();
    }
  }

  int hubLastSeq() => cafe.hub.seq;

  setUpAll(() async {
    for (final d in [dbA, dbB]) {
      await admin('DROP DATABASE IF EXISTS $d WITH (FORCE)');
    }
    await admin('CREATE DATABASE $dbA');
    final user = env.values['BULA_API_USER']!;
    final apiPw = env.values['BULA_API_PASSWORD']!.replaceAll("'", "''");
    await admin(
      "DO \$\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = "
      "'$user') THEN CREATE ROLE $user LOGIN NOSUPERUSER NOBYPASSRLS; "
      "END IF; END \$\$",
    );
    await admin("ALTER ROLE $user PASSWORD '$apiPw'");
    final base = CloudConfig.fromEnv({...env.values, 'PGDATABASE': dbA});
    config = base;
    owner = await Connection.open(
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
    token = await addHub(
      owner,
      tenantId: tenant,
      branchId: branch,
      hubId: 'hub-a',
    );
    dir = Directory.systemTemp.createTempSync('bula_upload_');
    cafe = Cafe(dir, sqlite: true)..setUp();
  });

  tearDownAll(() async {
    for (final s in servers) {
      await s.close();
    }
    for (final p in pools) {
      await p.close();
    }
    await owner.close();
    await cafe.hub.close();
    dir.deleteSync(recursive: true);
    await admin('DROP DATABASE IF EXISTS $dbB WITH (FORCE)');
  });

  test('a day uploads incrementally, gzip, acknowledged', () async {
    final a = await serve(dbA);
    final up = uploaderFor(a);
    runCafeFlow(cafe);
    final first = await up.syncNow();
    expect(up.status.state, UploaderState.idle, reason: up.status.problem);
    expect(first.acknowledged, hubLastSeq());
    expect(await cloudHolds(dbA), (hubLastSeq(), hubLastSeq()));
    expect((cafe.hub.store as SqliteHubStore).unsyncedCount(), 0);

    // Nothing new: one ~100-byte check, then nothing for 15 minutes.
    final idle = await up.syncNow();
    expect((idle.requests, idle.sent, idle.recoveredFrom), (1, 0, null));
    expect((await up.syncNow()).requests, 0);
    expect(wire, lessThan(raw ~/ 3), reason: 'gzip: wire $wire, raw $raw');
  });

  test('the cloud is restored from an older backup: the hub re-uploads the '
      'lost part', () async {
    // Nightly backup now (custom format, as deploy/backup does).
    final dump = '${dir.path}/cloud.dump';
    final d = await Process.run(bin('pg_dump'), [
      '-Fc', '-f', dump, '-d', dbA, '-h', config.dbHost, //
      '-p', '${config.dbPort}', '-U', env.values['PGUSER']!,
    ], environment: ownerEnv());
    expect(d.exitCode, 0, reason: '${d.stderr}');
    final atBackup = hubLastSeq();

    // The café works on; everything reaches the cloud.
    runTwoDayFlow(cafe);
    final a = servers.first;
    await uploaderFor(a).syncNow();
    expect(await cloudHolds(dbA), (hubLastSeq(), hubLastSeq()));

    // Disaster: the cloud comes back from last night's backup.
    await admin('CREATE DATABASE $dbB');
    final r = await Process.run(bin('pg_restore'), [
      '-d', dbB, '-h', config.dbHost, '-p', '${config.dbPort}', //
      '-U', env.values['PGUSER']!, '--no-owner', dump,
    ], environment: ownerEnv());
    expect(r.exitCode, 0, reason: '${r.stderr}');
    await admin('GRANT CONNECT ON DATABASE $dbB TO ${config.api.user}');
    expect(await cloudHolds(dbB), (atBackup, atBackup));

    final b = await serve(dbB);
    final up = uploaderFor(b);
    final round = await up.syncNow();
    expect(round.recoveredFrom, atBackup);
    expect(up.status.state, UploaderState.idle, reason: up.status.problem);
    expect(await cloudHolds(dbB), (hubLastSeq(), hubLastSeq()));
  });

  test('outage and server restart: the hub waits, then catches up', () async {
    final b = servers.last;
    final port = b.port;
    final up = uploaderFor(b);
    await b.close();
    servers.remove(b);

    cafe.now = cafe.now.add(const Duration(days: 1));
    runCafeFlowAgain(cafe);
    final before = (cafe.hub.store as SqliteHubStore).unsyncedCount();
    expect(before, greaterThan(0));
    await up.syncNow();
    expect(up.status.state, UploaderState.retrying);
    expect((cafe.hub.store as SqliteHubStore).unsyncedCount(), before);

    final again = await serve(dbB, port: port);
    final round = await up.syncNow();
    expect(round.acknowledged, before);
    expect(up.status.failures, 0);
    expect(await cloudHolds(dbB), (hubLastSeq(), hubLastSeq()));
    expect(again.port, port);
  });

  test('the cloud refuses bad gzip, other encodings and gzip bombs', () async {
    final s = servers.last;
    final client = HttpClient();
    Future<int> post(List<int> body, String encoding) async {
      final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:${s.port}/api/hub/sync'),
      );
      req.headers
        ..set('Authorization', 'Bearer $token')
        ..contentType = ContentType.json
        ..set('Content-Encoding', encoding);
      req.add(body);
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode;
    }

    expect(await post([1, 2, 3, 4], 'gzip'), 400);
    expect(await post(gzip.encode([123, 125]), 'br'), 415);
    // 6 MB of zeros packs into a few KB; the cap is 4 MB unpacked.
    final bomb = gzip.encode(List<int>.filled(6 * 1024 * 1024, 32));
    expect(bomb.length, lessThan(64 * 1024));
    expect(await post(bomb, 'gzip'), 413);
    client.close(force: true);
  });

  test('bandwidth: incremental against re-sending a 2-day window', () async {
    final store = cafe.hub.store as SqliteHubStore;
    final all = cafe.hub.seq;
    // Incremental: what this test file actually sent (resends after the
    // restore included).
    final incrementalWire = wire;
    // Re-sending everything of the last 2 days every minute for a 14-hour
    // day, as Weraje's current design does every 5 minutes.
    final events = [for (final e in store.unsyncedEvents(limit: 0)) e];
    expect(events, isEmpty);
    final window = HubEventSizes.of(store);
    final perRound = window.gzipBytes;
    // The measurement goes to the test log on purpose.
    // ignore: avoid_print
    print(
      'events: $all; incremental sent ${(incrementalWire / 1024).toStringAsFixed(1)} KB '
      'gzip (${(raw / 1024).toStringAsFixed(1)} KB raw, '
      '${(raw / wire).toStringAsFixed(1)}x smaller); one full re-send of '
      'these events is ${(perRound / 1024).toStringAsFixed(1)} KB gzip, '
      '${(window.rawBytes / 1024).toStringAsFixed(1)} KB raw',
    );
    expect(perRound, greaterThan(0));
  });
}

/// Another ordinary day of the test café (new visit ids).
void runCafeFlowAgain(Cafe cafe) {
  ok(
    cafe.send('dining_table.set', 'table-9', {
      'label': 'T9',
      'area': 'Outside',
      'seats': 2,
      'active': true,
    }),
  );
  ok(cafe.send('visit.open', 'v-next', {'table_id': 'table-9'}, actor: 'w1'));
}

/// Sizes of all the hub's events sent as one batch.
class HubEventSizes {
  HubEventSizes(this.rawBytes, this.gzipBytes);
  final int rawBytes;
  final int gzipBytes;

  static HubEventSizes of(SqliteHubStore store) {
    store.markUnsyncedAfter(0);
    final events = store.unsyncedEvents(limit: 100000);
    store.markSynced(events.last.seq);
    final raw = utf8.encode(
      jsonEncode({
        'writer_generation': 1,
        'events': [for (final e in events) e.toJson()],
      }),
    );
    return HubEventSizes(raw.length, gzip.encode(raw).length);
  }
}
