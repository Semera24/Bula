// Writes the generated schema files from lib/src/schema.dart:
//   db/sqlite/hub_v2_domain.sql   (what the hub's v2 migration runs)
//   db/postgres/0001_bula_cloud.sql (the cloud schema)
// Run from packages/hub_core: dart run tool/gen_schema.dart
// test/schema_test.dart fails when these files are out of date.
import 'dart:io';

import 'package:hub_core/hub_core.dart';

void main() {
  for (final MapEntry(:key, :value) in generatedSchemaFiles().entries) {
    File(key)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(value);
    stdout.writeln('wrote $key');
  }
}
