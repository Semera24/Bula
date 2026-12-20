/// Brings the cloud database up to date: the shared schema files generated
/// by hub_core (`db/postgres/000N_*.sql`, the same text as in Git), then
/// the cloud-only migrations. Each one is applied once, in its own
/// transaction, and recorded with its SHA-256; an applied migration whose
/// text later differs stops the server instead of guessing.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hub_core/hub_core.dart';
import 'package:postgres/postgres.dart';

import 'cloud_schema.dart';
import 'db.dart';

class Migration {
  const Migration(this.name, this.sql);
  final String name;
  final String sql;
  String get sha256Hex => sha256.convert(utf8.encode(sql)).toString();
}

/// Every migration, in the order they apply.
List<Migration> allMigrations() {
  final shared =
      generatedSchemaFiles().entries
          .where((e) => e.key.contains('/db/postgres/'))
          .map(
            (e) => Migration(e.key.split('/').last.split('.').first, e.value),
          )
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));
  return [
    ...shared,
    for (final e in cloudMigrations.entries) Migration(e.key, e.value),
  ];
}

/// The shared files wrap themselves in BEGIN/COMMIT; here each runs inside
/// the migrator's own transaction together with its record.
String _body(String sql) => sql
    .split('\n')
    .where((l) => l.trim() != 'BEGIN;' && l.trim() != 'COMMIT;')
    .join('\n');

class MigrationError implements Exception {
  MigrationError(this.message);
  final String message;
  @override
  String toString() => 'Migration error: $message';
}

/// Applies what is missing as the tables' owner, then (re)grants the API
/// role its rights. Returns the names applied now.
Future<List<String>> migrate(
  Connection owner, {
  required String apiRole,
}) async {
  if (!RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(apiRole)) {
    throw MigrationError('API role name "$apiRole" is not a plain name');
  }
  final applied = <String>[];
  await owner.runTx((tx) async {
    // One migrator at a time (two containers starting together).
    await tx.execute('SELECT pg_advisory_xact_lock(72656275)');
    await tx.execute(
      'CREATE TABLE IF NOT EXISTS cloud_migration ('
      'name TEXT PRIMARY KEY, sha256 TEXT NOT NULL, '
      'applied_at TIMESTAMPTZ NOT NULL DEFAULT now())',
    );
    final done = {
      for (final r in await rows(
        tx,
        'SELECT name, sha256 FROM cloud_migration',
      ))
        r['name']! as String: r['sha256']! as String,
    };
    final migrations = allMigrations();
    if (done.isEmpty) await _adoptExisting(tx, migrations, done);
    for (final m in migrations) {
      final have = done[m.name];
      if (have != null) {
        if (have != m.sha256Hex) {
          throw MigrationError(
            '${m.name} was applied with different text; '
            'add a new migration instead of editing an old one',
          );
        }
        continue;
      }
      await tx.execute(_body(m.sql), queryMode: QueryMode.simple);
      await tx.execute(
        r'INSERT INTO cloud_migration (name, sha256) VALUES ($1, $2)',
        parameters: [m.name, m.sha256Hex],
      );
      applied.add(m.name);
    }
    await tx.execute(apiGrants(apiRole), queryMode: QueryMode.simple);
  });
  await checkSchema(owner);
  return applied;
}

/// A database set up by hand with psql before this migrator existed
/// (local `bula_dev`): record the shared files it already has, by its
/// schema_version, so they are not applied twice.
Future<void> _adoptExisting(
  TxSession tx,
  List<Migration> migrations,
  Map<String, String> done,
) async {
  final exists = await rows(
    tx,
    "SELECT to_regclass('public.schema_version') IS NOT NULL AS e",
  );
  if (exists.single['e'] != true) return;
  final version =
      (await rows(
            tx,
            'SELECT domain_version FROM schema_version',
          )).single['domain_version']!
          as int;
  for (final m in migrations) {
    final n = int.tryParse(m.name.split('_').first);
    if (n == null || n > version) continue;
    await tx.execute(
      r'INSERT INTO cloud_migration (name, sha256) VALUES ($1, $2)',
      parameters: [m.name, m.sha256Hex],
    );
    done[m.name] = m.sha256Hex;
  }
}

/// Throws unless the database holds the domain schema this build expects.
Future<void> checkSchema(Session s) async {
  final r = await rows(s, 'SELECT domain_version FROM schema_version');
  final v = r.isEmpty ? null : r.single['domain_version'];
  if (v != domainSchemaVersion) {
    throw MigrationError(
      'database has domain schema $v, this build needs $domainSchemaVersion',
    );
  }
}
