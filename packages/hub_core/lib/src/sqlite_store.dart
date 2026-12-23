import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'domain.dart';
import 'hub.dart';
import 'schema.dart';
import 'store.dart';
import 'uploader.dart';

/// One schema step: SQL statements run in one transaction.
typedef Migration = List<String>;

/// Schema history. Index i moves the database from version i to i + 1
/// (`PRAGMA user_version`). Append only: never edit a released step. Steps
/// built from [domainTables] are pinned by the golden files under `db/`
/// (test/schema_test.dart), so a schema edit cannot silently change one.
final List<Migration> hubMigrations = [
  _v1,
  // v2: business tables, the same ones the cloud has (schema.dart).
  hubDomainMigration(1),
  // v3: staff, roles, delegations, devices; RBAC reference tables.
  hubDomainMigration(2),
  // v4: kitchen timings, late paper entry, bill adjustments.
  hubDomainMigration(3),
  _v5,
];

const Migration _v5 = [
  // v5 (stage 3, D-44): phones paired after genesis (their records hold the
  // token hash, so they stay out of events and sync), and this hub's own
  // secrets (its TLS key). Local to the hub; never synced.
  '''CREATE TABLE paired_device (
      pos INTEGER PRIMARY KEY,
      json TEXT NOT NULL
    ) STRICT''',
  '''CREATE TABLE local_secret (
      k TEXT PRIMARY KEY,
      v TEXT NOT NULL
    ) STRICT''',
];

const Migration _v1 = [
  // v1 (BULA-104): hub identity, genesis devices/actors, append-only events
  // (also the cloud outbox via synced_at), idempotency store, entity
  // projection, audit, boots. Money stays integer santim inside event data.
  '''CREATE TABLE hub_meta (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      hub_id TEXT NOT NULL,
      tenant_id TEXT NOT NULL,
      branch_id TEXT NOT NULL,
      writer_generation INTEGER NOT NULL,
      created_at TEXT NOT NULL
    ) STRICT''',
  '''CREATE TABLE genesis_device (
      pos INTEGER PRIMARY KEY,
      json TEXT NOT NULL
    ) STRICT''',
  '''CREATE TABLE genesis_actor (
      pos INTEGER PRIMARY KEY,
      json TEXT NOT NULL
    ) STRICT''',
  '''CREATE TABLE boot (
      id INTEGER PRIMARY KEY,
      at TEXT NOT NULL
    ) STRICT''',
  '''CREATE TABLE event (
      seq INTEGER PRIMARY KEY,
      writer_generation INTEGER NOT NULL,
      type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      revision INTEGER NOT NULL CHECK (revision > 0),
      data TEXT NOT NULL,
      committed_at TEXT NOT NULL,
      synced_at TEXT,
      UNIQUE (entity_id, revision)
    ) STRICT''',
  '''CREATE TABLE command (
      command_id TEXT PRIMARY KEY,
      binding TEXT NOT NULL,
      result TEXT NOT NULL,
      seq INTEGER NOT NULL UNIQUE REFERENCES event (seq)
    ) STRICT''',
  '''CREATE TABLE entity (
      id TEXT PRIMARY KEY,
      revision INTEGER NOT NULL,
      state TEXT NOT NULL,
      last_seq INTEGER NOT NULL REFERENCES event (seq)
    ) STRICT''',
  '''CREATE TABLE audit (
      id INTEGER PRIMARY KEY,
      at TEXT NOT NULL,
      actor_id TEXT NOT NULL,
      device_id TEXT NOT NULL,
      action TEXT NOT NULL,
      perm TEXT,
      outcome TEXT NOT NULL,
      reason TEXT NOT NULL
    ) STRICT''',
  'CREATE INDEX event_unsynced ON event (seq) WHERE synced_at IS NULL',
];

/// The hub's SQLite database (SQLite3MultipleCiphers, see pubspec hooks).
///
/// - One transaction per record: a command's event, idempotency row and
///   entity projection commit together or not at all.
/// - WAL with `synchronous=FULL`: a record is durable when [append] returns.
/// - Encrypted when [open] gets a key (ChaCha20-Poly1305, sqlite3mc default).
///   Key custody (owner unlock, recovery key) is BULA-105/402; without a key
///   the file is plain SQLite, for development and tests only.
/// - On open: `quick_check`, migrations, then the `entity` table is checked
///   against a replay of the events, so a damaged or edited projection is
///   refused instead of trusted.
class SqliteHubStore implements HubStore, SyncOutbox {
  SqliteHubStore._(this.path, this._db);

  final String path;
  final Database _db;

  /// Opens or creates the database at [path].
  ///
  /// [key] (32 random bytes recommended) encrypts the whole file. A wrong key
  /// throws [StoreException]. [migrations] is for tests; production uses
  /// [hubMigrations].
  static SqliteHubStore open(
    String path, {
    Uint8List? key,
    List<Migration>? migrations,
  }) {
    File(path).parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    try {
      final cipher = db.select('PRAGMA cipher').firstOrNull;
      if (cipher == null) {
        throw const StoreException(
          'SQLite build without encryption support (system SQLite loaded?)',
        );
      }
      if (key != null) {
        if (key.length < 16) throw ArgumentError('key too short');
        db.execute("PRAGMA hexkey = '${_hex(key)}'");
      }
      try {
        db.select('SELECT count(*) FROM sqlite_master');
      } on SqliteException {
        throw const StoreException(
          'cannot read database: wrong key, not encrypted as expected, '
          'or not a Bula database',
        );
      }
      final check = db.select('PRAGMA quick_check').first.values.first;
      if (check != 'ok') throw StoreException('integrity check failed: $check');
      db
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('PRAGMA synchronous = FULL')
        ..execute('PRAGMA foreign_keys = ON');
      _migrate(db, migrations ?? hubMigrations);
      return SqliteHubStore._(path, db);
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static String _hex(Uint8List b) =>
      [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

  static void _migrate(Database db, List<Migration> migrations) {
    final from = db.userVersion;
    if (from > migrations.length) {
      throw StoreException(
        'database schema v$from is newer than this app (v${migrations.length})',
      );
    }
    for (var v = from; v < migrations.length; v++) {
      db.execute('BEGIN IMMEDIATE');
      try {
        for (final sql in migrations[v]) {
          db.execute(sql);
        }
        db.userVersion = v + 1;
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  }

  /// Schema version of the open database.
  int get schemaVersion => _db.userVersion;

  void _tx(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  void append(Map<String, Object?> r) {
    switch (r['k']) {
      case 'genesis':
        _tx(() {
          _db.execute('INSERT INTO hub_meta VALUES (1, ?, ?, ?, ?, ?)', [
            r['hub_id'],
            r['tenant_id'],
            r['branch_id'],
            r['writer_generation'],
            DateTime.now().toUtc().toIso8601String(),
          ]);
          final devices = r['devices']! as List<Object?>;
          for (var i = 0; i < devices.length; i++) {
            _db.execute('INSERT INTO genesis_device VALUES (?, ?)', [
              i,
              jsonEncode(devices[i]),
            ]);
          }
          final actors = r['actors']! as List<Object?>;
          for (var i = 0; i < actors.length; i++) {
            _db.execute('INSERT INTO genesis_actor VALUES (?, ?)', [
              i,
              jsonEncode(actors[i]),
            ]);
          }
        });
      case 'boot':
        _db.execute('INSERT INTO boot (at) VALUES (?)', [r['at']]);
      case 'device':
        _db.execute('INSERT INTO paired_device (json) VALUES (?)', [
          jsonEncode(r['device']),
        ]);
      case 'audit':
        final e = r['entry']! as Map<String, Object?>;
        _db.execute(
          'INSERT INTO audit (at, actor_id, device_id, action, perm, outcome, '
          'reason) VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            e['at'],
            e['actor_id'],
            e['device_id'],
            e['action'],
            e['perm'],
            e['outcome'],
            e['reason'],
          ],
        );
      case 'cmd':
        final ev = r['event']! as Map<String, Object?>;
        final type = ev['type']! as String;
        final entityId = ev['entity_id']! as String;
        final data = ev['data']! as Map<String, Object?>;
        final seq = ev['seq']! as int;
        _tx(() {
          _db.execute(
            'INSERT INTO event (seq, writer_generation, type, entity_id, '
            'revision, data, committed_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [
              seq,
              ev['writer_generation'],
              type,
              entityId,
              ev['revision'],
              jsonEncode(data),
              ev['committed_at'],
            ],
          );
          _db.execute('INSERT INTO command VALUES (?, ?, ?, ?)', [
            r['command_id'],
            r['binding'],
            jsonEncode(r['result']),
            seq,
          ]);
          final prev = _db.select('SELECT state FROM entity WHERE id = ?', [
            entityId,
          ]).firstOrNull;
          final state = projectEntity(
            prev == null ? null : _map(prev['state'] as String),
            type,
            data,
          );
          _db.execute(
            'INSERT INTO entity VALUES (?, ?, ?, ?) ON CONFLICT (id) DO UPDATE '
            'SET revision = excluded.revision, state = excluded.state, '
            'last_seq = excluded.last_seq',
            [entityId, ev['revision'], jsonEncode(state), seq],
          );
          if (isDomainEvent(type)) {
            for (final row in domainRows(type, entityId, state)) {
              _upsertRow(
                row,
                ev['revision']! as int,
                seq,
                ev['committed_at']! as String,
              );
            }
          }
        });
      default:
        throw ArgumentError('unknown record kind ${r['k']}');
    }
  }

  (String, String)? _scope;

  /// Tenant and branch of this hub (from genesis).
  (String, String) get _tenantBranch => _scope ??= () {
    final m = _db.select('SELECT tenant_id, branch_id FROM hub_meta').first;
    return (m['tenant_id'] as String, m['branch_id'] as String);
  }();

  /// The full row as stored, with bools as 0/1.
  Map<String, Object?> _fullRow(
    DomainRow row,
    int revision,
    int seq,
    String at,
  ) {
    final (tenant, branch) = _tenantBranch;
    return {
      for (final e in storedRow(
        row,
        tenantId: tenant,
        branchId: branch,
        revision: revision,
        seq: seq,
        at: at,
      ).entries)
        e.key: switch (e.value) {
          true => 1,
          false => 0,
          final v => v,
        },
    };
  }

  void _upsertRow(DomainRow row, int revision, int seq, String at) {
    final full = _fullRow(row, revision, seq, at);
    final cols = full.keys.toList();
    final updates = [
      for (final c in cols)
        if (c != 'tenant_id' && c != 'id') '$c = excluded.$c',
    ];
    _db.execute(
      'INSERT INTO ${row.table} (${cols.join(', ')}) '
      'VALUES (${List.filled(cols.length, '?').join(', ')}) '
      'ON CONFLICT (tenant_id, id) DO UPDATE SET ${updates.join(', ')}',
      full.values.toList(),
    );
  }

  static Map<String, Object?> _map(String json) =>
      jsonDecode(json) as Map<String, Object?>;

  /// One of this hub's own secrets (e.g. its TLS key), or null. Stored in
  /// the encrypted database, never in events.
  String? secret(String k) =>
      _db.select('SELECT v FROM local_secret WHERE k = ?', [
            k,
          ]).firstOrNull?['v']
          as String?;

  void putSecret(String k, String v) => _db.execute(
    'INSERT INTO local_secret (k, v) VALUES (?, ?) '
    'ON CONFLICT (k) DO UPDATE SET v = excluded.v',
    [k, v],
  );

  @override
  List<Map<String, Object?>> load() {
    final meta = _db.select('SELECT * FROM hub_meta').firstOrNull;
    if (meta == null) return const [];
    final out = <Map<String, Object?>>[
      {
        'k': 'genesis',
        'hub_id': meta['hub_id'],
        'tenant_id': meta['tenant_id'],
        'branch_id': meta['branch_id'],
        'writer_generation': meta['writer_generation'],
        'devices': [
          for (final r in _db.select(
            'SELECT json FROM genesis_device ORDER BY pos',
          ))
            jsonDecode(r['json'] as String),
        ],
        'actors': [
          for (final r in _db.select(
            'SELECT json FROM genesis_actor ORDER BY pos',
          ))
            jsonDecode(r['json'] as String),
        ],
      },
      for (final r in _db.select('SELECT at FROM boot ORDER BY id'))
        {'k': 'boot', 'at': r['at']},
      // Before the events, so a later revocation finds its device.
      for (final r in _db.select('SELECT json FROM paired_device ORDER BY pos'))
        {'k': 'device', 'device': jsonDecode(r['json'] as String)},
    ];
    // Replay events in seq order and rebuild the projection to compare.
    final rebuilt = <String, (int, Map<String, Object?>)>{};
    _lastDomain.clear();
    var expectSeq = 1;
    for (final r in _db.select(
      'SELECT e.*, c.command_id, c.binding, c.result FROM event e '
      'JOIN command c ON c.seq = e.seq ORDER BY e.seq',
    )) {
      final seq = r['seq'] as int;
      if (seq != expectSeq) {
        throw StoreException('event seq gap: expected $expectSeq, found $seq');
      }
      expectSeq++;
      final data = _map(r['data'] as String);
      final type = r['type'] as String;
      final entityId = r['entity_id'] as String;
      final revision = r['revision'] as int;
      if (isDomainEvent(type)) {
        _lastDomain[entityId] = (type, seq, r['committed_at'] as String);
      }
      rebuilt[entityId] = (
        revision,
        projectEntity(rebuilt[entityId]?.$2, type, data),
      );
      out.add({
        'k': 'cmd',
        'command_id': r['command_id'],
        'binding': r['binding'],
        'result': _map(r['result'] as String),
        'event': {
          'writer_generation': r['writer_generation'],
          'seq': seq,
          'type': type,
          'entity_id': entityId,
          'revision': revision,
          'data': data,
          'committed_at': r['committed_at'],
        },
      });
    }
    final events = _db.select('SELECT count(*) AS n FROM event').first['n'];
    if (events != expectSeq - 1) {
      throw const StoreException('event without its command row');
    }
    final stored = {
      for (final r in _db.select('SELECT id, revision, state FROM entity'))
        r['id'] as String: (r['revision'] as int, r['state'] as String),
    };
    if (stored.length != rebuilt.length) {
      throw const StoreException('entity projection does not match events');
    }
    for (final MapEntry(:key, :value) in rebuilt.entries) {
      final s = stored[key];
      if (s == null || s.$1 != value.$1 || s.$2 != jsonEncode(value.$2)) {
        throw StoreException('entity projection does not match events: $key');
      }
    }
    _verifyDomainRows(rebuilt);
    for (final r in _db.select('SELECT * FROM audit ORDER BY id')) {
      out.add({
        'k': 'audit',
        'entry': {
          'at': r['at'],
          'actor_id': r['actor_id'],
          'device_id': r['device_id'],
          'action': r['action'],
          'perm': r['perm'],
          'outcome': r['outcome'],
          'reason': r['reason'],
        },
      });
    }
    return out;
  }

  /// Per business entity: its last event's type, seq and time (for the
  /// row check on open).
  final Map<String, (String, int, String)> _lastDomain = {};

  /// Every business table must hold exactly the rows the events give.
  void _verifyDomainRows(Map<String, (int, Map<String, Object?>)> rebuilt) {
    final expected = <String, Map<String, Map<String, Object?>>>{
      for (final t in domainTables) t.name: {},
    };
    for (final MapEntry(key: id, value: (type, seq, at))
        in _lastDomain.entries) {
      final (revision, state) = rebuilt[id]!;
      for (final row in domainRows(type, id, state)) {
        expected[row.table]![row.id] = _fullRow(row, revision, seq, at);
      }
    }
    for (final t in domainTables) {
      final want = expected[t.name]!;
      final got = _db.select('SELECT * FROM ${t.name}');
      if (got.length != want.length) {
        throw StoreException('${t.name} rows do not match events');
      }
      for (final r in got) {
        final w = want[r['id']];
        if (w == null) {
          throw StoreException('${t.name} has a row no event made');
        }
        for (final MapEntry(:key, :value) in w.entries) {
          if (r[key] != value) {
            throw StoreException(
              '${t.name}.$key does not match events for ${r['id']}',
            );
          }
        }
      }
    }
  }

  /// Events not yet acknowledged by the cloud (outbox), oldest first.
  List<int> unsyncedSeqs({int limit = 500}) => [
    for (final r in _db.select(
      'SELECT seq FROM event WHERE synced_at IS NULL ORDER BY seq LIMIT ?',
      [limit],
    ))
      r['seq'] as int,
  ];

  /// The outbox events themselves (as the hub committed them), oldest first,
  /// for upload to the cloud (uploader.dart, sync.dart).
  @override
  List<HubEvent> unsyncedEvents({int limit = 500}) => [
    for (final r in _db.select(
      'SELECT * FROM event WHERE synced_at IS NULL ORDER BY seq LIMIT ?',
      [limit],
    ))
      HubEvent(
        writerGeneration: r['writer_generation'] as int,
        seq: r['seq'] as int,
        type: r['type'] as String,
        entityId: r['entity_id'] as String,
        revision: r['revision'] as int,
        data: _map(r['data'] as String),
        committedAt: r['committed_at'] as String,
      ),
  ];

  /// Marks events after [seq] as not sent: the cloud holds only up to
  /// [seq] (for example after it was restored from an older backup).
  @override
  void markUnsyncedAfter(int seq) =>
      _db.execute('UPDATE event SET synced_at = NULL WHERE seq > ?', [seq]);

  /// The newest event's seq (0 when there is none).
  @override
  int lastSeq() =>
      _db.select('SELECT coalesce(max(seq), 0) AS s FROM event').single['s']
          as int;

  /// How many events the cloud has not acknowledged yet.
  @override
  int unsyncedCount() =>
      _db
              .select('SELECT count(*) AS n FROM event WHERE synced_at IS NULL')
              .single['n']
          as int;

  /// Marks events up to and including [seq] as accepted by the cloud.
  @override
  void markSynced(int seq, {DateTime? at}) => _db.execute(
    'UPDATE event SET synced_at = ? WHERE seq <= ? AND synced_at IS NULL',
    [(at ?? DateTime.now()).toUtc().toIso8601String(), seq],
  );

  /// Sum of `total_santim` over submitted orders, straight from SQL (integer).
  int totalOrderSantim() =>
      (_db
              .select(
                "SELECT coalesce(sum(json_extract(data, '\$.total_santim')), 0) "
                "AS t FROM event WHERE type = 'order.submitted'",
              )
              .first['t']
          as int);

  @override
  void close() => _db.close();
}

class StoreException implements Exception {
  const StoreException(this.message);
  final String message;
  @override
  String toString() => 'StoreException: $message';
}
