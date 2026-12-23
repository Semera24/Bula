import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  test(
    'generated SQL files are up to date (dart run tool/gen_schema.dart)',
    () {
      for (final MapEntry(:key, :value) in generatedSchemaFiles().entries) {
        final file = File(key);
        expect(file.existsSync(), isTrue, reason: key);
        expect(
          file.readAsStringSync().replaceAll('\r\n', '\n'),
          value,
          reason: '$key is stale: run dart run tool/gen_schema.dart',
        );
      }
    },
  );

  test('hub migrations v2..v4 are exactly the generated SQLite files', () {
    expect(hubMigrations[1], hubDomainMigration(1));
    expect(hubMigrations[2], hubDomainMigration(2));
    expect(hubMigrations[3], hubDomainMigration(3));
    // v1 and v5 are the hub's own tables (journal; paired phones and its
    // secrets, D-44); every business schema version has one migration.
    final domain = [
      for (final m in hubMigrations)
        if (m.any(
          (sql) =>
              sql.contains('customer_order') ||
              sql.contains('staff_member') ||
              sql.contains('bill_adjustment'),
        ))
          m,
    ];
    expect(domain, hasLength(domainSchemaVersion));
    expect(hubMigrations[4].join(), contains('paired_device'));
    expect(hubMigrations, hasLength(2 + domainSchemaVersion));
  });

  test('RBAC reference tables hold exactly the matrix in authz.dart', () {
    final db = sqlite3.open(':memory:');
    referenceDdl().forEach(db.execute);
    final rows = {
      for (final r in db.select('SELECT * FROM rbac_grant'))
        (r['role'], r['perm']): r['grant_kind'],
    };
    var expected = 0;
    for (final MapEntry(key: perm, value: grants) in rbacMatrix.entries) {
      for (final MapEntry(key: role, value: g) in grants.entries) {
        if (g == Grant.deny) continue;
        expected++;
        expect(rows[(role.name, perm.name)], g.name);
      }
    }
    expect(rows, hasLength(expected));
    final ceilings = db.select('SELECT * FROM device_ceiling');
    expect(
      ceilings.length,
      deviceCeiling.values.fold<int>(0, (n, s) => n + s.length),
    );
    db.close();
  });

  test('hub and cloud have the same business tables and columns', () {
    final db = sqlite3.open(':memory:');
    for (final s in domainDdl(Dialect.sqlite)) {
      db.execute(s);
    }
    final pg = postgresSchema() + postgresSchemaV2() + postgresSchemaV3();
    for (final t in domainTables) {
      final hubCols = [
        for (final r in db.select('PRAGMA table_info(${t.name})')) r['name'],
      ];
      expect(hubCols, [for (final c in t.allCols) c.name], reason: t.name);
      // The PostgreSQL CREATE TABLE lists the same columns in the same order.
      final body = RegExp(
        'CREATE TABLE ${t.name} \\((.*?)\\n\\);',
        dotAll: true,
      ).firstMatch(pg)!.group(1)!;
      final pgCols = [
        for (final line in body.split(',\n'))
          if (!line.trim().startsWith(RegExp('PRIMARY|FOREIGN|CHECK')))
            line.trim().split(' ').first,
        // Columns added later, in migration order.
        for (final m in RegExp(
          'ALTER TABLE ${t.name} ADD COLUMN (\\w+)',
        ).allMatches(pg))
          m.group(1),
      ];
      expect(pgCols, hubCols, reason: t.name);
      expect(pg, contains('ALTER TABLE ${t.name} ENABLE ROW LEVEL SECURITY'));
      expect(pg, contains('ALTER TABLE ${t.name} FORCE ROW LEVEL SECURITY'));
    }
    db.close();
  });

  test('money columns are whole numbers in both dialects', () {
    for (final t in domainTables) {
      for (final c in t.cols.where((c) => c.name.endsWith('_santim'))) {
        expect(c.type, ColType.santim, reason: '${t.name}.${c.name}');
      }
    }
    final pg = postgresSchema();
    expect(pg, isNot(contains(RegExp('NUMERIC|REAL|DOUBLE|FLOAT|MONEY'))));
    expect(
      pg,
      contains('price_santim BIGINT NOT NULL CHECK (price_santim >= 0)'),
    );
  });

  test('every business event maps to a table that exists', () {
    for (final type in [
      'menu_category.set',
      'menu_item.set',
      'dining_table.set',
      'tax_setting.set',
      'visit.opened',
      'visit.closed',
      'order.placed',
      'order.line_ready',
      'order.line_issue',
      'order.served',
      'payment.recorded',
      'payment.voided',
    ]) {
      expect(isDomainEvent(type), isTrue, reason: type);
      expect(tableSpec(domainTableFor(type)).name, domainTableFor(type));
    }
    expect(isDomainEvent('order.submitted'), isFalse, reason: 'spike event');
  });

  test('a hub migrated step by step has the same columns as a fresh one', () {
    final migrated = sqlite3.open(':memory:');
    for (var v = 1; v <= domainSchemaVersion; v++) {
      hubDomainMigration(v).forEach(migrated.execute);
    }
    final fresh = sqlite3.open(':memory:');
    domainDdl(Dialect.sqlite).forEach(fresh.execute);
    for (final t in domainTables) {
      List<Object?> cols(Database db) => [
        for (final r in db.select('PRAGMA table_info(${t.name})')) r['name'],
      ];
      expect(cols(migrated), cols(fresh), reason: t.name);
    }
    migrated.close();
    fresh.close();
  });
}
