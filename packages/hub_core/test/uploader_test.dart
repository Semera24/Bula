// Hub → cloud uploader: incremental, acknowledged, idempotent, retried,
// recovering (Phase 2). A fake cloud with the real ingest rules.
import 'dart:io';
import 'dart:math';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

HubEvent ev(int seq) => HubEvent(
  writerGeneration: 1,
  seq: seq,
  type: 'test.event',
  entityId: 'e$seq',
  revision: 1,
  data: {'n': seq},
  committedAt: '2026-12-22T08:00:00.000Z',
);

/// The hub's outbox, as the SQLite store keeps it.
class FakeOutbox implements SyncOutbox {
  final events = <HubEvent>[];
  final synced = <int>{};
  void commit(int n) {
    for (var i = 0; i < n; i++) {
      events.add(ev(events.length + 1));
    }
  }

  @override
  List<HubEvent> unsyncedEvents({int limit = 500}) =>
      events.where((e) => !synced.contains(e.seq)).take(limit).toList();
  @override
  void markSynced(int seq, {DateTime? at}) {
    for (final e in events) {
      if (e.seq <= seq) synced.add(e.seq);
    }
  }

  @override
  void markUnsyncedAfter(int seq) => synced.removeWhere((s) => s > seq);
  @override
  int unsyncedCount() => events.length - synced.length;
  @override
  int lastSeq() => events.isEmpty ? 0 : events.last.seq;
}

/// A cloud with the same answers as CloudIngest.
class FakeCloud implements SyncTransport {
  final stored = <int, HubEvent>{};
  int received = 0;
  int requests = 0;
  int eventsReceived = 0;

  /// Scripted trouble for the next requests.
  final trouble = <String>[];

  @override
  Future<SyncReply> post(Map<String, Object?> body) async {
    requests++;
    final events = [
      for (final e in body['events']! as List)
        HubEvent.fromJson((e as Map).cast<String, Object?>()),
    ];
    eventsReceived += events.length;
    final t = trouble.isEmpty ? '' : trouble.removeAt(0);
    if (t == 'offline') throw const SocketException('no route');
    if (t == '502') return const SyncReply(502);
    if (t == '413') return const SyncReply(413);
    if (t == '401') return const SyncReply(401, {'error': 'Hub token'});
    if (t == 'stale') {
      return SyncReply(200, {
        'status': 'staleWriter',
        'received_seq': received,
      });
    }
    for (final e in events) {
      if (e.seq <= received) {
        if (canonicalJson(stored[e.seq]!.toJson()) !=
            canonicalJson(e.toJson())) {
          return SyncReply(200, {
            'status': 'conflict',
            'received_seq': received,
            'message': 'seq ${e.seq} differs',
          });
        }
        continue;
      }
      if (e.seq != received + 1) {
        return SyncReply(200, {'status': 'gap', 'received_seq': received});
      }
      stored[e.seq] = e;
      received = e.seq;
    }
    // 'lostReply': stored, but the answer never reaches the hub.
    if (t == 'lostReply') throw const SocketException('connection reset');
    return SyncReply(200, {'status': 'accepted', 'received_seq': received});
  }

  /// The cloud was restored from a backup taken at [seq].
  void restoreTo(int seq) {
    stored.removeWhere((s, _) => s > seq);
    received = seq;
  }
}

void main() {
  late FakeOutbox hub;
  late FakeCloud cloud;
  late CloudUploader up;
  var now = DateTime.utc(2026, 12, 22, 8);

  setUp(() {
    hub = FakeOutbox();
    cloud = FakeCloud();
    up = CloudUploader(
      outbox: hub,
      transport: cloud,
      writerGeneration: 1,
      batchSize: 50,
      clock: () => now,
      random: Random(1),
    );
  });

  test('only new events are sent, and only once', () async {
    hub.commit(120);
    final r = await up.syncNow();
    expect(r.acknowledged, 120);
    expect(r.requests, 3); // 50 + 50 + 20
    expect(cloud.received, 120);
    expect(up.status.state, UploaderState.idle);

    hub.commit(3);
    final r2 = await up.syncNow();
    expect(r2.sent, 3, reason: 'incremental: nothing re-sent');
    expect(cloud.eventsReceived, 123);
    // Idle: one small check that the cloud still holds everything, then
    // nothing until checkEvery has passed.
    final idle = await up.syncNow();
    expect((idle.requests, idle.sent), (1, 0));
    expect((await up.syncNow()).requests, 0);
    now = now.add(const Duration(minutes: 16));
    expect((await up.syncNow()).requests, 1);
  });

  test('a quiet day: a restored cloud is still noticed and refilled', () async {
    hub.commit(60);
    await up.syncNow();
    cloud.restoreTo(25); // no new events at the café since
    now = now.add(const Duration(minutes: 16));
    final r = await up.syncNow();
    expect(r.recoveredFrom, 25);
    expect(cloud.received, 60);
    expect(hub.unsyncedCount(), 0);
  });

  test(
    'offline: nothing is marked, the café keeps working, then catches up',
    () async {
      hub.commit(10);
      cloud.trouble.add('offline');
      final r = await up.syncNow();
      expect(r.acknowledged, 0);
      expect(hub.unsyncedCount(), 10);
      expect(up.status.state, UploaderState.retrying);
      expect(up.status.nextTryAt!.isAfter(now), isTrue);

      // Three days of work while offline.
      hub.commit(500);
      cloud.trouble.addAll(['offline', '502']);
      await up.syncNow();
      await up.syncNow();
      expect(up.status.failures, 3);
      final back = await up.syncNow();
      expect(back.acknowledged, 510);
      expect(cloud.received, 510);
      expect(up.status.failures, 0);
      expect(up.status.state, UploaderState.idle);
    },
  );

  test('waits grow 2 s, 4 s, 8 s … up to 5 minutes', () async {
    hub.commit(1);
    final waits = <Duration>[];
    for (var i = 0; i < 12; i++) {
      cloud.trouble.add('offline');
      await up.syncNow();
      waits.add(up.status.nextTryAt!.difference(now));
    }
    expect(waits.first, greaterThanOrEqualTo(const Duration(seconds: 2)));
    expect(waits.first, lessThan(const Duration(seconds: 3)));
    expect(waits[2], greaterThanOrEqualTo(const Duration(seconds: 8)));
    for (final w in waits) {
      expect(w, lessThanOrEqualTo(CloudUploader.maxDelay * 1.25));
    }
    expect(waits.last, greaterThanOrEqualTo(CloudUploader.maxDelay));
  });

  test(
    'a lost answer: the same events are sent again and not stored twice',
    () async {
      hub.commit(30);
      cloud.trouble.add('lostReply');
      await up.syncNow();
      expect(cloud.received, 30, reason: 'the cloud stored them');
      expect(hub.unsyncedCount(), 30, reason: 'the hub never heard back');
      final r = await up.syncNow();
      expect(r.acknowledged, 30);
      expect(cloud.stored.length, 30);
    },
  );

  test(
    'the cloud lost data (restored from a backup): the hub re-uploads it',
    () async {
      hub.commit(100);
      await up.syncNow();
      cloud.restoreTo(40);
      hub.commit(5);
      final r = await up.syncNow();
      expect(r.recoveredFrom, 40);
      expect(cloud.received, 105);
      expect(
        cloud.stored.keys,
        containsAll([for (var i = 41; i <= 105; i++) i]),
      );
      expect(hub.unsyncedCount(), 0);
    },
  );

  test(
    'conflict, another hub, a refused token: stop and keep the data',
    () async {
      hub.commit(5);
      await up.syncNow();
      // The cloud holds a different seq 3 than the hub sends now.
      cloud.stored[3] = HubEvent.fromJson({
        ...ev(3).toJson(),
        'data': {'n': -1},
      });
      hub.markUnsyncedAfter(2);
      final r = await up.syncNow();
      expect(r.acknowledged, 0);
      expect(up.status.state, UploaderState.stopped);
      expect(up.status.problem, contains('a person must check'));
      expect(
        await up.syncNow(),
        isA<SyncRound>().having((r) => r.requests, 'requests', 0),
      );
      expect(hub.unsyncedCount(), 3, reason: 'nothing dropped');

      for (final (t, words) in [('stale', 'Another hub'), ('401', 'token')]) {
        final h = FakeOutbox()..commit(2);
        final c = FakeCloud()..trouble.add(t);
        final u = CloudUploader(outbox: h, transport: c, writerGeneration: 1);
        await u.syncNow();
        expect(u.status.state, UploaderState.stopped, reason: t);
        expect(u.status.problem, contains(words));
        expect(h.unsyncedCount(), 2);
        u.resume();
        await u.syncNow();
        expect(h.unsyncedCount(), 0, reason: 'after a person fixed it');
      }
    },
  );

  test('a batch too large for a proxy is halved', () async {
    hub.commit(50);
    cloud.trouble.add('413');
    final r = await up.syncNow();
    expect(up.batchSize, 25);
    expect(r.acknowledged, 50);
  });

  test('batches respect the byte limit', () async {
    final small = CloudUploader(
      outbox: hub,
      transport: cloud,
      writerGeneration: 1,
      maxBatchBytes: 1000,
    );
    hub.commit(40);
    final r = await small.syncNow();
    expect(r.requests, greaterThan(4));
    expect(cloud.received, 40);
  });

  test('two calls at once share one round', () async {
    hub.commit(10);
    final a = up.syncNow();
    final b = up.syncNow();
    expect(identical(await a, await b), isTrue);
    expect(cloud.eventsReceived, 10);
  });

  test('http is refused except on this computer', () {
    expect(
      () => HttpSyncTransport(Uri.parse('http://bula.example.com'), 't'),
      throwsArgumentError,
    );
    HttpSyncTransport(Uri.parse('http://127.0.0.1:8080'), 't').close();
    HttpSyncTransport(Uri.parse('https://bula.example.com'), 't').close();
    now = now.add(Duration.zero);
  });
}
