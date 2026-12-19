// SPIKE ONLY (BULA-102). Fixed ids, dev tokens and the load runner used by
// the LAN feasibility spike. Deleted or replaced by real pairing (BULA-105).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'authz.dart';
import 'command.dart';
import 'hub.dart';
import 'lan_client.dart';

const spikeTenant = 'tenant-spike';
const spikeBranch = 'branch-spike';
const spikeHubId = 'hub-spike';

/// Spike device ids. Tokens are derived from a secret given at build/run
/// time, so no usable token is written in the repository.
const spikeDeviceIds = {
  'dev-lobby': DeviceRole.pos,
  'dev-kitchen': DeviceRole.kitchen,
  'dev-desktop': DeviceRole.pos,
  'dev-phone': DeviceRole.pos,
};

String spikeToken(String secret, String deviceId) =>
    sha256.convert(utf8.encode('$secret|$deviceId')).toString();

List<DeviceRecord> spikeDevices(String secret) => [
  for (final e in spikeDeviceIds.entries)
    DeviceRecord(
      id: e.key,
      tenantId: spikeTenant,
      branchId: spikeBranch,
      role: e.value,
      tokenHash: Hub.hashToken(spikeToken(secret, e.key)),
    ),
];

const spikeActors = [
  ActorRecord(id: 'u-abebe', tenantId: spikeTenant, roles: {StaffRole.waiter}),
  ActorRecord(id: 'u-chef', tenantId: spikeTenant, roles: {StaffRole.kitchen}),
  ActorRecord(id: 'u-owner', tenantId: spikeTenant, roles: {StaffRole.owner}),
];

CommandEnvelope spikeCommand({
  required String commandId,
  required String deviceId,
  required String actor,
  required String type,
  required String entityId,
  required int expectedRevision,
  required Map<String, Object?> payload,
}) => CommandEnvelope(
  commandId: commandId,
  tenantId: spikeTenant,
  branchId: spikeBranch,
  deviceId: deviceId,
  actorUserId: actor,
  type: type,
  entityId: entityId,
  expectedRevision: expectedRevision,
  issuedAtDevice: DateTime.now().toUtc().toIso8601String(),
  payload: payload,
);

class LoadReport {
  int commandsPlanned = 0;
  int ok = 0;
  int duplicateReplies = 0;
  int injectedReplyDrops = 0;
  int explicitResends = 0;
  int retriedCommands = 0;
  int unexpected = 0;
  int failedAfterRetries = 0;
  final List<String> problems = [];
  final List<int> latencyMicros = [];
  final List<int> slowestRetryMillis = [];
  int committedDelta = -1;
  int totalSantimDelta = -1;
  int expectedSantim = 0;
  int streamEvents = 0;
  int streamGaps = 0;
  String? streamCloseInfo;
  int streamResumes = 0;
  int realRetryDuplicates = 0;
  final List<int> gapAt = [];
  Duration wall = Duration.zero;

  int _pct(double p) {
    if (latencyMicros.isEmpty) return -1;
    final s = [...latencyMicros]..sort();
    return s[((s.length - 1) * p).round()];
  }

  bool get passed =>
      unexpected == 0 &&
      failedAfterRetries == 0 &&
      committedDelta == commandsPlanned &&
      totalSantimDelta == expectedSantim &&
      ok == commandsPlanned &&
      duplicateReplies ==
          injectedReplyDrops + explicitResends + realRetryDuplicates &&
      streamEvents == commandsPlanned &&
      streamGaps == 0;

  Map<String, Object?> toJson() => {
    'passed': passed,
    'commands_planned': commandsPlanned,
    'ok': ok,
    'duplicate_replies': duplicateReplies,
    'injected_reply_drops': injectedReplyDrops,
    'explicit_resends': explicitResends,
    'retried_commands': retriedCommands,
    'real_retry_duplicates': realRetryDuplicates,
    'unexpected': unexpected,
    'failed_after_retries': failedAfterRetries,
    'hub_committed_delta': committedDelta,
    'hub_total_santim_delta': totalSantimDelta,
    'expected_total_santim': expectedSantim,
    'lost': commandsPlanned - (committedDelta < 0 ? 0 : committedDelta),
    'stream_events': streamEvents,
    'stream_gaps': streamGaps,
    'stream_gap_at': gapAt.take(10).toList(),
    'stream_close': streamCloseInfo,
    'stream_resumes': streamResumes,
    'latency_ms_p50': _pct(0.5) / 1000,
    'latency_ms_p95': _pct(0.95) / 1000,
    'latency_ms_max': _pct(1.0) / 1000,
    'latency_samples': latencyMicros.length,
    'slowest_retried_ms': (slowestRetryMillis..sort()).reversed
        .take(5)
        .toList(),
    'wall_seconds': wall.inMilliseconds / 1000,
    'problems': problems.take(20).toList(),
  };
}

/// Runs [orders] orders × 2 commands (submit, accept) against the hub.
/// Every 10th command has its first reply dropped (lost-ACK test) and every
/// 20th successful command is sent again on purpose (duplicate test).
/// With [pace] each worker waits that long after each order: a steady,
/// restaurant-like rate for soak tests instead of a burst.
Future<LoadReport> runSpikeLoad(
  LanClient client, {
  required String deviceId,
  required String runId,
  int orders = 250,
  int workers = 4,
  Duration? pace,
  void Function(String)? log,
}) async {
  final report = LoadReport()..commandsPlanned = orders * 2;
  final before = await client.getJson('/v1/stats');
  final startSeq = before['seq']! as int;

  // Event stream check: every event must arrive, in order, without gaps.
  // If the hub closes the stream, the client resumes from its last seq
  // (protocol docs/phase0/02 §4.2); each resume is counted.
  var lastSeq = startSeq;
  var finished = false;
  WebSocket? ws;
  final runEntities = <String>{};
  final streamDone = Completer<void>();

  Future<void> connect() async {
    while (!finished) {
      try {
        final socket = await client.openStream(lastSeq);
        ws = socket;
        socket.listen(
          (msg) {
            final m = jsonDecode(msg as String) as Map<String, Object?>;
            if (m['kind'] == 'resnapshot') {
              report.problems.add('stream asked to resnapshot');
              return;
            }
            if (m['kind'] != 'event') return;
            final seq = m['seq']! as int;
            if (seq <= lastSeq) return; // already seen before a resume
            if (seq != lastSeq + 1) {
              report.streamGaps++;
              report.gapAt.add(seq);
            }
            lastSeq = seq;
            if ((m['entity_id']! as String).startsWith(runId)) {
              report.streamEvents++;
            }
          },
          onDone: () {
            report.streamCloseInfo =
                'closed code=${socket.closeCode} at seq=$lastSeq';
            if (finished) {
              if (!streamDone.isCompleted) streamDone.complete();
            } else {
              report.streamResumes++;
              unawaited(connect());
            }
          },
          onError: (Object e) {
            report.streamCloseInfo = 'error $e at seq=$lastSeq';
          },
          cancelOnError: false,
        );
        return;
      } on Object catch (e) {
        report.streamCloseInfo = 'connect failed $e';
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  await connect();

  final watch = Stopwatch()..start();
  var counter = 0;
  var next = 0;

  Future<void> one(CommandEnvelope cmd) async {
    final n = ++counter;
    final drop = n % 10 == 0 ? 1 : 0;
    if (drop > 0) report.injectedReplyDrops++;
    final SendOutcome out;
    try {
      out = await client.send(cmd, dropFirstReplies: drop);
    } on Object catch (e) {
      report.failedAfterRetries++;
      report.problems.add('${cmd.commandId}: $e');
      return;
    }
    if (out.attempts > 1) {
      report.retriedCommands++;
      report.slowestRetryMillis.add(out.elapsed.inMilliseconds);
    }
    final st = out.result.status;
    if (st == CommandStatus.ok && out.attempts == 1) {
      report.ok++;
      report.latencyMicros.add(out.elapsed.inMicroseconds);
    } else if (st == CommandStatus.duplicate && out.attempts > 1) {
      // The first (dropped or cut) attempt committed; this reply is the
      // stored result. Counts as the command's one success.
      report.ok++;
      report.duplicateReplies++;
      // Not an injected drop: a real cut/crash lost the reply after commit.
      if (drop == 0) report.realRetryDuplicates++;
    } else if (st == CommandStatus.ok && out.attempts > 1) {
      // Earlier attempts never reached the hub (real network cut).
      report.ok++;
      if (drop > 0) report.injectedReplyDrops--; // drop did not apply
    } else {
      report.unexpected++;
      report.problems.add('${cmd.commandId}: ${st.name} ${out.result.message}');
      return;
    }
    if (n % 20 == 0) {
      report.explicitResends++;
      try {
        final again = await client.send(cmd);
        if (again.result.status == CommandStatus.duplicate) {
          report.duplicateReplies++;
        } else {
          report.unexpected++;
          report.problems.add(
            '${cmd.commandId} resend: ${again.result.status.name}',
          );
        }
      } on Object catch (e) {
        report.failedAfterRetries++;
        report.problems.add('${cmd.commandId} resend: $e');
      }
    }
  }

  Future<void> worker() async {
    while (true) {
      final i = next++;
      if (i >= orders) return;
      final id = '$runId-o$i';
      runEntities.add(id);
      final total = 1000 + (i % 37) * 2550; // santim
      report.expectedSantim += total;
      await one(
        spikeCommand(
          commandId: '$id-submit',
          deviceId: deviceId,
          actor: 'u-abebe',
          type: 'spike.order_submit',
          entityId: id,
          expectedRevision: 0,
          payload: {
            'table': 'T${i % 12 + 1}',
            'items': [
              {'name': 'Shiro', 'qty': 1 + i % 3},
            ],
            'total_santim': total,
          },
        ),
      );
      await one(
        spikeCommand(
          commandId: '$id-accept',
          deviceId: deviceId,
          // Accepting is kitchen preparation: a waiter may not (RBAC).
          actor: 'u-chef',
          type: 'spike.order_status',
          entityId: id,
          expectedRevision: 1,
          payload: {'status': 'accepted'},
        ),
      );
      if (i % 50 == 49) {
        log?.call(
          '  ${i + 1}/$orders orders t=${watch.elapsed.inSeconds}s '
          'p95=${report._pct(0.95) / 1000}ms retried=${report.retriedCommands} '
          'resumes=${report.streamResumes} failed=${report.failedAfterRetries}',
        );
      }
      if (pace != null) await Future<void>.delayed(pace);
    }
  }

  await Future.wait([for (var w = 0; w < workers; w++) worker()]);
  report.wall = watch.elapsed;

  final after = await client.getJson('/v1/stats');
  report.committedDelta =
      (after['committed_commands']! as int) -
      (before['committed_commands']! as int);
  report.totalSantimDelta =
      (after['total_santim']! as int) - (before['total_santim']! as int);

  // Give the stream a moment to deliver the tail, then close it.
  final endSeq = after['seq']! as int;
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (lastSeq < endSeq && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  if (lastSeq < endSeq) report.streamGaps += endSeq - lastSeq;
  finished = true;
  await ws?.close();
  await streamDone.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  return report;
}

/// Polls /v1/health until it answers; returns the time it took.
Future<Duration?> waitForHealth(
  LanClient client, {
  Duration limit = const Duration(minutes: 4),
}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < limit) {
    try {
      final h = await client.getJson('/v1/health', auth: false);
      // A listener that answers but has not passed its self-check is not up.
      if (h['ready'] == true) return watch.elapsed;
    } on Object catch (e) {
      if (e is! SocketException &&
          e is! TimeoutException &&
          e is! HttpException &&
          e is! HandshakeException &&
          e is! TlsException &&
          e is! FormatException) {
        rethrow;
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return null;
}
