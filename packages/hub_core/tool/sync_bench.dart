// A measuring tool that reports on the console.
// ignore_for_file: avoid_print
// Bula hub → cloud bandwidth on a realistic café day (made-up data).
// Run from packages/hub_core (Phase 2 measurement, repeat in Phase 4):
//   dart run tool/sync_bench.dart
import 'dart:convert';
import 'dart:io';

import 'package:hub_core/hub_core.dart';

import '../test/support/cafe.dart';

/// A cloud that accepts everything and counts what arrives.
class CountingCloud implements SyncTransport {
  int requests = 0, raw = 0, wire = 0, received = 0;
  @override
  Future<SyncReply> post(Map<String, Object?> body) async {
    final bytes = utf8.encode(jsonEncode(body));
    requests++;
    raw += bytes.length;
    wire += gzip.encode(bytes).length + 350; // + HTTP/TLS headers, roughly
    final events = body['events']! as List;
    if (events.isNotEmpty) {
      received = (events.last as Map)['seq'] as int;
    }
    return SyncReply(200, {'status': 'accepted', 'received_seq': received});
  }
}

const ordersPerDay = 150;
const openMinutes = 14 * 60;

/// One visit's steps and the minute (after arrival) each happens: order
/// at 0, kitchen starts at 2, ready at 8 and 9, served at 10, paid and
/// closed at 30.
List<(int, void Function())> visit(Cafe cafe, int n) {
  final v = 'v$n', o = 'o$n', t = 'table-${n % 10 + 1}';
  return [
    (0, () => ok(cafe.send('visit.open', v, {'table_id': t}, actor: 'w1'))),
    (
      0,
      () => ok(
        cafe.send('order.place', o, {
          'visit_id': v,
          'lines': [
            {'item_id': 'item-buna', 'qty': 2},
            {'item_id': 'item-shai', 'qty': 1},
          ],
        }, actor: 'w1'),
      ),
    ),
    (
      2,
      () => ok(cafe.send('order.start', o, {}, actor: 'chef', device: 'kit')),
    ),
    for (final (line, qty, at) in [(1, 2, 8), (2, 1, 9)])
      (
        at,
        () => ok(
          cafe.send(
            'order.mark_ready',
            o,
            {'line_no': line, 'ready_qty': qty},
            actor: 'chef',
            device: 'kit',
          ),
        ),
      ),
    (10, () => ok(cafe.send('order.serve', o, {}, actor: 'w1'))),
    (
      30,
      () => ok(
        cafe.send('payment.record', 'p$n', {
          'visit_id': v,
          'method': n.isEven ? 'cash' : 'telebirr',
          'amount_santim': 12733,
          'tip_santim': 0,
          'reference': n.isEven ? null : 'TX${100000000 + n}',
        }, actor: 'cash'),
      ),
    ),
    (30, () => ok(cafe.send('visit.close', v, {}, actor: 'cash'))),
  ];
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('bula_bench_');
  final cafe = Cafe(dir, sqlite: true)..setUp();
  final store = cafe.hub.store as SqliteHubStore;
  final inc = CountingCloud();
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
  store.markSynced(cafe.hub.seq); // set-up is not part of the day
  final up = CloudUploader(
    outbox: store,
    transport: inc,
    writerGeneration: 1,
    clock: () => cafe.now,
  );
  final due = <int, List<void Function()>>{};

  // Weraje-style: every 5 minutes re-send everything of the last 2 days.
  var resendRaw = 0, resendWire = 0, resendRequests = 0;
  final day0 = DateTime.utc(2026, 12, 20, 3); // 06:00 Addis
  var n = 0;
  int? day2FirstSeq;
  var incAtDay2 = (0, 0, 0);
  for (var day = 0; day < 2; day++) {
    if (day == 1) {
      day2FirstSeq = cafe.hub.seq + 1;
      incAtDay2 = (inc.requests, inc.raw, inc.wire);
      resendRaw = resendWire = resendRequests = 0;
    }
    for (var minute = 0; minute < openMinutes; minute++) {
      cafe.now = day0.add(Duration(days: day, minutes: minute));
      final at = day * 10000 + minute;
      // Arrivals during the first 13.5 hours, the last served before close.
      if (minute < openMinutes - 30 &&
          minute % ((openMinutes - 30) ~/ ordersPerDay) == 0 &&
          n < (day + 1) * ordersPerDay) {
        for (final (after, step) in visit(cafe, ++n)) {
          (due[at + after] ??= []).add(step);
        }
      }
      for (final step in due.remove(at) ?? const <void Function()>[]) {
        step();
      }
      await up.syncNow(); // incremental, every minute
      if (minute % 5 == 0) {
        final since = cafe.now.subtract(const Duration(days: 2));
        store.markUnsyncedAfter(0);
        final window = [
          for (final e in store.unsyncedEvents(limit: 1000000))
            if (DateTime.parse(e.committedAt).isAfter(since)) e.toJson(),
        ];
        store.markSynced(cafe.hub.seq);
        final bytes = utf8.encode(
          jsonEncode({'writer_generation': 1, 'events': window}),
        );
        resendRequests++;
        resendRaw += bytes.length;
        resendWire += gzip.encode(bytes).length + 350;
      }
    }
  }
  final events = cafe.hub.seq - day2FirstSeq! + 1;
  final dbBytes = File(cafe.dbPath).lengthSync();
  String kb(int b) => '${(b / 1024).toStringAsFixed(0)} KB';
  final incReq = inc.requests - incAtDay2.$1;
  final incRaw = inc.raw - incAtDay2.$2;
  final incWire = inc.wire - incAtDay2.$3;
  print(
    'Second day: $ordersPerDay orders, $events events '
    '(${(events / ordersPerDay).toStringAsFixed(1)} per order)',
  );
  print(
    'A incremental + gzip, check every minute: $incReq requests, '
    '${kb(incWire)} on the wire (${kb(incRaw)} before gzip)',
  );
  print(
    'B re-send 2-day window every 5 min:      $resendRequests requests, '
    '${kb(resendWire)} on the wire (${kb(resendRaw)} before gzip)',
  );
  print(
    'A is ${(resendWire / incWire).toStringAsFixed(0)}x less on the wire; '
    'gzip alone saves ${(incRaw / (incWire - 350 * incReq)).toStringAsFixed(1)}x '
    'on event data',
  );
  print(
    'Hub SQLite file after 2 days: ${kb(dbBytes)} '
    '(${(dbBytes / (2 * ordersPerDay)).toStringAsFixed(0)} bytes per order, '
    'all tables and indexes, encrypted)',
  );
  await cafe.hub.close();
  dir.deleteSync(recursive: true);
}
