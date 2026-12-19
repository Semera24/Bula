import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  test('bundled SQLite3MultipleCiphers loads (not the system SQLite)', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final v = db.select('select sqlite_version() as v').single['v'];
    final mc = db.select('select sqlite3mc_version() as v').single['v'];
    // ignore: avoid_print
    print('sqlite $v / $mc');
    expect(mc, isNotNull);
  });
}
