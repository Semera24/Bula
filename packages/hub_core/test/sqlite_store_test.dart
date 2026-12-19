// BULA-104 acceptance for the SQLite store: replay 100× = 1 effect, stale
// revision refused, atomic commits, projection checked against events,
// migrations, encryption at rest, outbox, and survival of a killed process.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hub_core/hub_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const secret = 'sqlite-test-secret';

void main() {
  late Directory dir;
  late String dbPath;
  Hub? hub;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sqlite_store_test');
    dbPath = '${dir.path}/hub.db';
  });
  tearDown(() async {
    await hub?.close();
    hub = null;
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may hold the file briefly after a killed child process.
    }
  });

  /// Events the hub writes at creation: one per genesis device and staff
  /// member (`device.paired`, `staff.enrolled`).
  final seeded = spikeDevices(secret).length + spikeActors.length;
  const userEvents =
      "SELECT count(*) n FROM event "
      "WHERE type NOT IN ('device.paired', 'staff.enrolled')";

  Hub open({Uint8List? key}) => hub = Hub.open(
    store: SqliteHubStore.open(dbPath, key: key),
    hubId: spikeHubId,
    tenantId: spikeTenant,
    branchId: spikeBranch,
    devices: spikeDevices(secret),
    actors: spikeActors,
  )..recordBoot();

  DeviceRecord dev(String id) => hub!.deviceForToken(spikeToken(secret, id))!;

  CommandEnvelope submit(String id, {int total = 70000, int rev = 0}) =>
      CommandEnvelope(
        commandId: 'c-$id',
        tenantId: spikeTenant,
        branchId: spikeBranch,
        deviceId: 'dev-lobby',
        actorUserId: 'u-abebe',
        type: 'spike.order_submit',
        entityId: id,
        expectedRevision: rev,
        issuedAtDevice: '2026-12-19T10:00:00Z',
        payload: {
          'table': 'T1',
          'items': [
            {'name': 'Shiro', 'qty': 1},
          ],
          'total_santim': total,
        },
      );

  CommandEnvelope accept(String id) => CommandEnvelope(
    commandId: 'c-$id-accept',
    tenantId: spikeTenant,
    branchId: spikeBranch,
    deviceId: 'dev-kitchen',
    actorUserId: 'u-chef',
    type: 'spike.order_status',
    entityId: id,
    expectedRevision: 1,
    issuedAtDevice: '2026-12-19T10:00:00Z',
    payload: {'status': 'accepted'},
  );

  /// Raw access to the closed database file, for checks and tampering.
  T raw<T>(T Function(Database db) f, {Uint8List? key}) {
    final db = sqlite3.open(dbPath);
    try {
      if (key != null) {
        db.execute(
          "PRAGMA hexkey = '${[for (final b in key) b.toRadixString(16).padLeft(2, '0')].join()}'",
        );
      }
      return f(db);
    } finally {
      db.close();
    }
  }

  test('replaying one command 100 times has exactly one effect', () async {
    open();
    final first = hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
    expect(first.status, CommandStatus.ok);
    for (var i = 0; i < 99; i++) {
      final r = hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
      expect(r.status, CommandStatus.duplicate);
      expect(r.seq, first.seq);
    }
    await hub!.close();
    hub = null;
    raw((db) {
      expect(db.select(userEvents).first['n'], 1);
      expect(
        db
            .select("SELECT count(*) n FROM command WHERE binding <> 'system'")
            .first['n'],
        1,
      );
    });
    // And after reopen the stored result is still returned.
    open();
    expect(
      hub!.handle(submit('o1'), authDevice: dev('dev-lobby')).status,
      CommandStatus.duplicate,
    );
    expect(hub!.seq, seeded + 1);
  });

  test('stale expected revision is refused and writes nothing', () async {
    open();
    hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
    final r = hub!.handle(
      CommandEnvelope(
        commandId: 'c-stale',
        tenantId: spikeTenant,
        branchId: spikeBranch,
        deviceId: 'dev-kitchen',
        actorUserId: 'u-chef',
        type: 'spike.order_status',
        entityId: 'o1',
        expectedRevision: 0,
        issuedAtDevice: '2026-12-19T10:00:00Z',
        payload: {'status': 'accepted'},
      ),
      authDevice: dev('dev-kitchen'),
    );
    expect(r.status, CommandStatus.stale);
    expect(r.revision, 1);
    expect(hub!.seq, seeded + 1);
  });

  test('state, totals and projection survive reopen', () async {
    open();
    hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
    hub!.handle(submit('o2', total: 300), authDevice: dev('dev-lobby'));
    expect(
      hub!.handle(accept('o1'), authDevice: dev('dev-kitchen')).status,
      CommandStatus.ok,
    );
    await hub!.close();
    hub = null;
    open();
    expect(hub!.seq, seeded + 3);
    expect(hub!.bootCount, 2);
    expect(hub!.stats()['total_santim'], 70300);
    expect((hub!.store as SqliteHubStore).totalOrderSantim(), 70300);
    await hub!.close();
    hub = null;
    raw((db) {
      final o1 = db.select("SELECT * FROM entity WHERE id = 'o1'").first;
      expect(o1['revision'], 2);
      final state = jsonDecode(o1['state'] as String) as Map<String, Object?>;
      expect(state['status'], 'accepted');
      expect(state['actor'], 'u-abebe', reason: 'submitter is kept');
      expect(state['total_santim'], 70000);
    });
  });

  test('a failing commit leaves no partial rows', () async {
    open();
    hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
    final store = hub!.store;
    // Same seq again: the event insert succeeds in SQL terms only if seq is
    // new, so this must fail and roll back the whole record.
    expect(
      () => store.append({
        'k': 'cmd',
        'command_id': 'c-other',
        'binding': 'b',
        'result': {'status': 'ok'},
        'event': {
          'writer_generation': 1,
          'seq': 1,
          'type': 'order.submitted',
          'entity_id': 'o9',
          'revision': 1,
          'data': {'total_santim': 5},
          'committed_at': 'x',
        },
      }),
      throwsA(isA<SqliteException>()),
    );
    await hub!.close();
    hub = null;
    raw((db) {
      expect(db.select(userEvents).first['n'], 1);
      expect(
        db
            .select(
              "SELECT count(*) n FROM command WHERE command_id = 'c-other'",
            )
            .first['n'],
        0,
      );
      expect(
        db.select("SELECT count(*) n FROM entity WHERE id = 'o9'").first['n'],
        0,
      );
    });
  });

  test('an edited projection or a missing event is refused on open', () async {
    open();
    hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
    hub!.handle(submit('o2'), authDevice: dev('dev-lobby'));
    await hub!.close();
    hub = null;
    raw(
      (db) => db.execute(
        "UPDATE entity SET state = json_set(state, '\$.total_santim', 1) "
        "WHERE id = 'o1'",
      ),
    );
    expect(open, throwsA(isA<StoreException>()));
    raw((db) {
      // Put the projection back, then remove the first event instead.
      db.execute(
        "UPDATE entity SET state = json_set(state, '\$.total_santim', 70000) "
        "WHERE id = 'o1'",
      );
      db.execute('PRAGMA foreign_keys = OFF');
      db.execute('DELETE FROM command WHERE seq = 1');
      db.execute('DELETE FROM event WHERE seq = 1');
    });
    expect(open, throwsA(isA<StoreException>()));
  });

  group('migrations', () {
    test('a new database is at the current schema version', () {
      final s = SqliteHubStore.open(dbPath);
      expect(s.schemaVersion, hubMigrations.length);
      s.close();
    });

    test('a newer database is refused, never downgraded', () {
      SqliteHubStore.open(dbPath).close();
      raw((db) => db.userVersion = 99);
      expect(() => SqliteHubStore.open(dbPath), throwsA(isA<StoreException>()));
    });

    test(
      'a later step migrates and keeps data; a failing step rolls back',
      () async {
        open();
        hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
        await hub!.close();
        hub = null;
        final v2 = [
          ...hubMigrations,
          ['ALTER TABLE event ADD COLUMN note TEXT'],
        ];
        final broken = [
          ...hubMigrations,
          ['ALTER TABLE event ADD COLUMN half TEXT', 'THIS IS NOT SQL'],
        ];
        expect(
          () => SqliteHubStore.open(dbPath, migrations: broken),
          throwsA(isA<SqliteException>()),
        );
        raw((db) {
          expect(db.userVersion, hubMigrations.length);
          final cols = [
            for (final r in db.select('PRAGMA table_info(event)')) r['name'],
          ];
          expect(cols, isNot(contains('half')), reason: 'step rolled back');
        });
        final s = SqliteHubStore.open(dbPath, migrations: v2);
        expect(s.schemaVersion, hubMigrations.length + 1);
        expect(
          s.load().where((r) => r['k'] == 'cmd' && r['binding'] != 'system'),
          hasLength(1),
        );
        s.close();
      },
    );
  });

  group('encryption at rest', () {
    final key = Uint8List.fromList(List.generate(32, (i) => i * 7 + 3));
    final wrong = Uint8List.fromList(List.generate(32, (i) => 255 - i));

    test('the file is unreadable without the key', () async {
      open(key: key);
      hub!.handle(submit('o1'), authDevice: dev('dev-lobby'));
      await hub!.close();
      hub = null;
      final bytes = File(dbPath).readAsBytesSync();
      expect(
        ascii.decode(bytes.sublist(0, 15), allowInvalid: true),
        isNot('SQLite format 3'),
      );
      expect(latin1.decode(bytes), isNot(contains('Shiro')));
      expect(latin1.decode(bytes), isNot(contains('u-abebe')));
      expect(
        () => SqliteHubStore.open(dbPath, key: wrong),
        throwsA(isA<StoreException>()),
      );
      expect(() => SqliteHubStore.open(dbPath), throwsA(isA<StoreException>()));
      open(key: key);
      expect(hub!.seq, seeded + 1);
    });

    test('without a key the file is plain SQLite (development only)', () async {
      open();
      await hub!.close();
      hub = null;
      final bytes = File(dbPath).readAsBytesSync();
      expect(ascii.decode(bytes.sublist(0, 15)), 'SQLite format 3');
    });
  });

  test('audit rows hold no payload values', () async {
    open();
    final r = hub!.handle(
      CommandEnvelope(
        commandId: 'c-deny',
        tenantId: spikeTenant,
        branchId: spikeBranch,
        deviceId: 'dev-kitchen',
        actorUserId: 'u-chef',
        type: 'spike.order_submit',
        entityId: 'o1',
        expectedRevision: 0,
        issuedAtDevice: '2026-12-19T10:00:00Z',
        payload: {
          'table': 'T1',
          'items': [
            {'name': 'Shiro', 'qty': 1},
          ],
          'total_santim': 70000,
        },
      ),
      authDevice: dev('dev-kitchen'),
    );
    expect(r.status, CommandStatus.forbidden);
    await hub!.close();
    hub = null;
    raw((db) {
      final rows = db.select('SELECT * FROM audit');
      expect(rows, hasLength(1));
      final dump = jsonEncode([for (final row in rows) row.values]);
      expect(dump, isNot(contains('70000')));
      expect(dump, isNot(contains('Shiro')));
      expect(dump, isNot(contains(secret)));
    });
  });

  test('outbox lists unsynced events and marks them synced', () {
    open();
    for (final id in ['o1', 'o2', 'o3']) {
      hub!.handle(submit(id), authDevice: dev('dev-lobby'));
    }
    final store = hub!.store as SqliteHubStore;
    // Genesis staff/device events come first, then the three orders.
    expect(store.unsyncedSeqs(), [for (var i = 1; i <= seeded + 3; i++) i]);
    store.markSynced(seeded + 2);
    expect(store.unsyncedSeqs(), [seeded + 3]);
  });

  test(
    'a killed hub process keeps every acknowledged command',
    timeout: const Timeout(Duration(minutes: 3)),
    () async {
      // The first child creates the database; later ones reopen it.
      final acked = <int>[];
      for (var round = 0; round < 3; round++) {
        final child = await Process.start(Platform.resolvedExecutable, [
          'run',
          'test/support/crash_writer.dart',
          dbPath,
          '${round * 100000}',
        ]);
        final roundAcks = <int>[];
        final errors = StringBuffer();
        child.stderr.transform(utf8.decoder).listen(errors.write);
        final done = child.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((l) {
              if (l.startsWith('ack ')) {
                roundAcks.add(int.parse(l.split(' ')[1]));
              }
            });
        // Let it write for a while, then kill it without warning.
        final sw = Stopwatch()..start();
        while (roundAcks.length < 200 && sw.elapsed.inSeconds < 60) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        child.kill(ProcessSignal.sigkill);
        await child.exitCode;
        await done.cancel();
        expect(
          roundAcks.length,
          greaterThanOrEqualTo(200),
          reason: 'round $round: $errors',
        );
        acked.addAll(roundAcks);
      }
      // Reopen: integrity check, projection check and seq continuity run in
      // SqliteHubStore.open/load; every acknowledged seq must be there.
      final store = SqliteHubStore.open(dbPath);
      final records = store.load().where((r) => r['k'] == 'cmd').toList();
      final orders = records.where((r) => r['binding'] != 'system').length;
      final maxAck = acked.reduce((a, b) => a > b ? a : b);
      expect(records.length, greaterThanOrEqualTo(maxAck));
      expect(store.totalOrderSantim(), orders * 100);
      store.close();
      raw((db) {
        final seqs = {
          for (final r in db.select('SELECT seq FROM event')) r['seq'] as int,
        };
        expect(seqs.containsAll(acked), isTrue);
        expect(db.select('PRAGMA integrity_check').first.values.first, 'ok');
      });
    },
  );
}
