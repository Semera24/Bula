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

  test('the hub migration v2 is exactly the generated SQLite file', () {
    expect(hubMigrations[1], domainDdl(Dialect.sqlite));
  });

  test('hub and cloud have the same business tables and columns', () {
    final db = sqlite3.open(':memory:');
    for (final s in domainDdl(Dialect.sqlite)) {
      db.execute(s);
    }
    final pg = postgresSchema();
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
}
