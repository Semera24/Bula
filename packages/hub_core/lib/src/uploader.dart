/// Hub → cloud upload (Phase 2): sends the hub's committed events to the
/// Bula cloud (`POST /api/hub/sync`) incrementally, and only marks them sent
/// when the cloud acknowledges them.
///
/// - **Incremental:** only events the cloud has not acknowledged leave the
///   hub (the outbox, `event.synced_at IS NULL`), oldest first, in batches.
///   Nothing is ever re-sent "just in case": a resend happens only after a
///   failure or when the cloud says it is behind.
/// - **Acknowledgement:** an event is marked sent only after the cloud
///   answers `accepted` with a `received_seq` that covers it.
/// - **Idempotent:** if the answer is lost, the next round sends the same
///   events again; the cloud skips the ones it holds (and refuses any that
///   differ, `conflict`).
/// - **Retry:** network errors, timeouts and server errors wait 2 s, 4 s,
///   8 s … up to 5 minutes (with jitter, so many hubs do not return at the
///   same second), then try again. The café keeps working meanwhile; the
///   outbox just grows.
/// - **Reconciliation and recovery:** a `gap` answer means the cloud holds
///   less than the hub thought (for example it was restored from an older
///   backup). The hub marks everything after the cloud's `received_seq` as
///   unsent again and re-uploads it. When nothing is waiting, the hub still
///   asks the cloud how far it holds (an empty batch, about 100 bytes) at
///   most every [CloudUploader.checkEvery], so a restored cloud is noticed
///   even on a quiet day.
/// - **Stops and says why** on answers a retry cannot fix: `conflict`,
///   `staleWriter` (another hub took over the branch), an unknown branch or
///   a refused hub token. A person must look; data stays in the outbox.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'hub.dart';

/// What the uploader needs from the hub's store ([SqliteHubStore]).
abstract interface class SyncOutbox {
  List<HubEvent> unsyncedEvents({int limit});
  void markSynced(int seq, {DateTime? at});

  /// Marks events after [seq] as not sent (the cloud lost them).
  void markUnsyncedAfter(int seq);
  int unsyncedCount();

  /// The newest event's seq (0 when there is none).
  int lastSeq();
}

/// The cloud's answer to one batch.
class SyncReply {
  const SyncReply(this.httpStatus, [this.body = const {}]);
  final int httpStatus;
  final Map<String, Object?> body;
  String? get status => body['status'] as String?;
  int? get receivedSeq => body['received_seq'] as int?;
}

/// Sends one batch. [HttpSyncTransport] in production; tests use fakes.
abstract interface class SyncTransport {
  /// Throws on network errors and timeouts.
  Future<SyncReply> post(Map<String, Object?> body);
}

/// HTTPS to `<baseUrl>/api/hub/sync` with the hub's token. The body is
/// gzip-compressed (the cloud accepts `Content-Encoding: gzip`).
class HttpSyncTransport implements SyncTransport {
  HttpSyncTransport(
    this.baseUrl,
    this.token, {
    HttpClient? client,
    this.timeout = const Duration(seconds: 60),
    this.onBytes,
  }) : _client = client ?? HttpClient() {
    if (baseUrl.scheme != 'https' && !_isLocal(baseUrl.host)) {
      throw ArgumentError('The cloud must be reached over https.');
    }
  }

  final Uri baseUrl;
  final String token;
  final Duration timeout;

  /// Called with (bytes sent on the wire, bytes before compression).
  final void Function(int wire, int raw)? onBytes;
  final HttpClient _client;

  static bool _isLocal(String host) =>
      host == '127.0.0.1' || host == 'localhost' || host == '::1';

  @override
  Future<SyncReply> post(Map<String, Object?> body) async {
    final raw = utf8.encode(jsonEncode(body));
    final gz = gzip.encode(raw);
    onBytes?.call(gz.length, raw.length);
    final req = await _client
        .postUrl(baseUrl.resolve('/api/hub/sync'))
        .timeout(timeout);
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
      ..contentType = ContentType.json
      ..set(HttpHeaders.contentEncodingHeader, 'gzip')
      ..contentLength = gz.length;
    req.add(gz);
    final res = await req.close().timeout(timeout);
    final text = await utf8.decodeStream(res).timeout(timeout);
    Map<String, Object?> json = const {};
    try {
      final d = jsonDecode(text);
      if (d is Map) json = d.cast<String, Object?>();
    } on FormatException {
      // A proxy error page: keep the status code only.
    }
    return SyncReply(res.statusCode, json);
  }

  void close() => _client.close(force: true);
}

enum UploaderState {
  /// Everything acknowledged.
  idle,

  /// Uploading now.
  sending,

  /// The last try failed; trying again at [UploaderStatus.nextTryAt].
  retrying,

  /// Stopped: a person must look ([UploaderStatus.problem]).
  stopped,
}

class UploaderStatus {
  const UploaderStatus({
    required this.state,
    this.lastSuccessAt,
    this.nextTryAt,
    this.problem,
    this.failures = 0,
  });
  final UploaderState state;
  final DateTime? lastSuccessAt;
  final DateTime? nextTryAt;
  final String? problem;
  final int failures;
}

/// Outcome of one [CloudUploader.syncNow].
class SyncRound {
  const SyncRound({
    required this.sent,
    required this.acknowledged,
    required this.requests,
    this.recoveredFrom,
  });

  /// Events in the batches sent (resends included).
  final int sent;

  /// Events newly marked as acknowledged.
  final int acknowledged;
  final int requests;

  /// Set when the cloud was behind and the hub re-queued events after it.
  final int? recoveredFrom;
}

class CloudUploader {
  CloudUploader({
    required this.outbox,
    required this.transport,
    required this.writerGeneration,
    this.batchSize = 200,
    this.maxBatchBytes = 512 * 1024,
    this.interval = const Duration(minutes: 1),
    this.checkEvery = const Duration(minutes: 15),
    DateTime Function()? clock,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random();

  final SyncOutbox outbox;
  final SyncTransport transport;
  final int writerGeneration;

  /// Events per request at most (the cloud accepts up to 1000).
  int batchSize;

  /// Raw JSON bytes per request at most (the cloud accepts 4 MB).
  final int maxBatchBytes;

  /// How often [start] checks the outbox when nothing nudges it.
  final Duration interval;

  /// How often an idle hub asks the cloud how far it holds.
  final Duration checkEvery;
  DateTime? _lastCheck;
  final DateTime Function() _clock;
  final Random _random;

  static const firstDelay = Duration(seconds: 2);
  static const maxDelay = Duration(minutes: 5);

  UploaderStatus _status = const UploaderStatus(state: UploaderState.idle);
  UploaderStatus get status => _status;
  Timer? _timer;
  Future<SyncRound>? _running;

  /// Uploads until the outbox is empty or a try fails. Never runs twice at
  /// once: a call while a round runs gets that round.
  Future<SyncRound> syncNow() => _running ??= _round().whenComplete(() {
    _running = null;
  });

  Future<SyncRound> _round() async {
    if (_status.state == UploaderState.stopped) {
      return const SyncRound(sent: 0, acknowledged: 0, requests: 0);
    }
    var sent = 0, acked = 0, requests = 0;
    int? recovered;
    while (true) {
      final batch = _nextBatch();
      if (batch.isEmpty) {
        final check = _lastCheck;
        if (requests == 0 &&
            recovered == null &&
            (check == null || !_clock().isBefore(check.add(checkEvery)))) {
          // Nothing waiting: is the cloud still where the hub thinks?
          requests++;
          final behind = await _check();
          if (behind == _checkFailed) break;
          if (behind != null) {
            outbox.markUnsyncedAfter(behind);
            recovered = behind;
            continue;
          }
        }
        _status = UploaderStatus(
          state: UploaderState.idle,
          lastSuccessAt: requests > 0 ? _clock() : _status.lastSuccessAt,
        );
        break;
      }
      _status = UploaderStatus(
        state: UploaderState.sending,
        lastSuccessAt: _status.lastSuccessAt,
        failures: _status.failures,
      );
      SyncReply reply;
      requests++;
      sent += batch.length;
      try {
        reply = await transport.post({
          'writer_generation': writerGeneration,
          'events': [for (final e in batch) e.toJson()],
        });
      } on Object catch (e) {
        _retryLater('The cloud could not be reached (${e.runtimeType}).');
        break;
      }
      final last = batch.last.seq;
      final received = reply.receivedSeq;
      if (reply.httpStatus == 413 && batchSize > 1) {
        batchSize = max(1, batchSize ~/ 2); // too big for a proxy: halve
        continue;
      }
      if (reply.httpStatus == 401 || reply.httpStatus == 403) {
        _stop('The cloud refused this hub\'s token. Pair the hub again.');
        break;
      }
      if (reply.httpStatus != 200 || reply.status == null || received == null) {
        _retryLater('The cloud answered ${reply.httpStatus}.');
        break;
      }
      switch (reply.status) {
        case 'accepted':
          final before = outbox.unsyncedCount();
          outbox.markSynced(min(received, last), at: _clock());
          acked += before - outbox.unsyncedCount();
          _status = UploaderStatus(
            state: UploaderState.sending,
            lastSuccessAt: _clock(),
          );
          if (received < batch.first.seq) {
            // Accepted but nothing new taken: never loop on it.
            _retryLater('The cloud accepted nothing new (at $received).');
            return SyncRound(
              sent: sent,
              acknowledged: acked,
              requests: requests,
            );
          }
        case 'gap':
          // The cloud holds less than this hub thought: send again from
          // what it really has. Done once per round, so a cloud that keeps
          // answering gap cannot make the hub loop.
          if (recovered != null) {
            _retryLater('The cloud keeps asking from seq ${received + 1}.');
            return SyncRound(
              sent: sent,
              acknowledged: acked,
              requests: requests,
              recoveredFrom: recovered,
            );
          }
          outbox.markUnsyncedAfter(received);
          recovered = received;
        case 'conflict':
          _stop(
            'The cloud holds a different event with the same number '
            '(${reply.body['message'] ?? 'conflict'}). Nothing is lost; '
            'a person must check before uploads continue.',
          );
          return SyncRound(sent: sent, acknowledged: acked, requests: requests);
        case 'staleWriter':
          _stop(
            'Another hub now writes for this branch. This hub stopped '
            'uploading; its events stay on it.',
          );
          return SyncRound(sent: sent, acknowledged: acked, requests: requests);
        case 'unknownBranch':
          _stop('The cloud does not know this branch. Pair the hub again.');
          return SyncRound(sent: sent, acknowledged: acked, requests: requests);
        default:
          _retryLater('Unexpected answer from the cloud: ${reply.status}.');
          return SyncRound(sent: sent, acknowledged: acked, requests: requests);
      }
    }
    return SyncRound(
      sent: sent,
      acknowledged: acked,
      requests: requests,
      recoveredFrom: recovered,
    );
  }

  static const _checkFailed = -1;

  /// Asks the cloud how far it holds. Returns its `received_seq` when it is
  /// behind this hub, null when it is not, [_checkFailed] when the
  /// question failed (the status says why).
  Future<int?> _check() async {
    final SyncReply reply;
    try {
      reply = await transport.post({
        'writer_generation': writerGeneration,
        'events': const <Object?>[],
      });
    } on Object catch (e) {
      _retryLater('The cloud could not be reached (${e.runtimeType}).');
      return _checkFailed;
    }
    if (reply.httpStatus == 401 || reply.httpStatus == 403) {
      _stop('The cloud refused this hub\'s token. Pair the hub again.');
      return _checkFailed;
    }
    final received = reply.receivedSeq;
    if (reply.httpStatus != 200 || received == null) {
      _retryLater('The cloud answered ${reply.httpStatus}.');
      return _checkFailed;
    }
    if (reply.status == 'staleWriter') {
      _stop(
        'Another hub now writes for this branch. This hub stopped '
        'uploading; its events stay on it.',
      );
      return _checkFailed;
    }
    _lastCheck = _clock();
    return received < outbox.lastSeq() ? received : null;
  }

  /// The next events to send: at most [batchSize] and [maxBatchBytes].
  List<HubEvent> _nextBatch() {
    final events = outbox.unsyncedEvents(limit: batchSize);
    var bytes = 0;
    final out = <HubEvent>[];
    for (final e in events) {
      bytes += jsonEncode(e.toJson()).length;
      if (out.isNotEmpty && bytes > maxBatchBytes) break;
      out.add(e);
    }
    return out;
  }

  void _retryLater(String why) {
    final failures = _status.failures + 1;
    final base = firstDelay * pow(2, min(failures - 1, 12)).toInt();
    final capped = base > maxDelay ? maxDelay : base;
    // Up to 25% jitter.
    final wait = capped + capped * (_random.nextDouble() * 0.25);
    _status = UploaderStatus(
      state: UploaderState.retrying,
      lastSuccessAt: _status.lastSuccessAt,
      nextTryAt: _clock().add(wait),
      problem: why,
      failures: failures,
    );
    if (_timer != null) _schedule(wait);
  }

  void _stop(String why) {
    _status = UploaderStatus(
      state: UploaderState.stopped,
      lastSuccessAt: _status.lastSuccessAt,
      problem: why,
      failures: _status.failures,
    );
  }

  /// Uploads every [interval], and sooner after [nudge]. Failures wait
  /// as described above.
  void start() {
    _schedule(Duration.zero);
  }

  /// Something was committed: upload within a few seconds.
  void nudge() {
    if (_timer == null || _status.state != UploaderState.idle) return;
    _schedule(const Duration(seconds: 5));
  }

  /// A person fixed what stopped the uploader (pairing, investigation).
  void resume() {
    _status = UploaderStatus(
      state: UploaderState.idle,
      lastSuccessAt: _status.lastSuccessAt,
    );
    if (_timer != null) _schedule(Duration.zero);
  }

  void _schedule(Duration wait) {
    _timer?.cancel();
    _timer = Timer(wait, () async {
      await syncNow();
      if (_timer == null) return;
      if (_status.state == UploaderState.idle) _schedule(interval);
      if (_status.state == UploaderState.stopped) _timer = null;
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
