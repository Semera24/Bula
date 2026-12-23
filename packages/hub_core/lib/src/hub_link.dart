/// A device's live connection to the café hub (app ↔ hub wiring, stage 1).
///
/// Loads `/v1/snapshot` into a [HubMirror], follows `/v1/stream` from that
/// point, and reconnects with backoff after the Wi-Fi drops or the hub
/// restarts, catching up from the last event it applied. When the hub asks
/// for it, or the mirror cannot follow, it loads a fresh snapshot.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'command.dart';
import 'hub.dart';
import 'lan_client.dart';
import 'mirror.dart';

enum LinkState {
  /// Not started, or stopped.
  stopped,

  /// Trying to reach the hub.
  connecting,

  /// Snapshot loaded and following the stream.
  live,

  /// The hub could not be reached; trying again after a pause.
  offline,

  /// The hub refused this device (unknown or revoked): pair again.
  refused,
}

class HubLink {
  HubLink(
    this.client, {
    HubMirror? mirror,
    this.minBackoff = const Duration(milliseconds: 500),
    this.maxBackoff = const Duration(seconds: 15),
  }) : mirror = mirror ?? HubMirror();

  final LanClient client;
  final HubMirror mirror;
  final Duration minBackoff;
  final Duration maxBackoff;

  LinkState get state => _state;
  LinkState _state = LinkState.stopped;

  /// Fires after the mirror changed or [state] changed.
  Stream<void> get changes => _changes.stream;
  final _changes = StreamController<void>.broadcast();

  /// Each hub event the mirror applied, as it arrives (for alerts).
  Stream<HubEvent> get events => _events.stream;
  final _events = StreamController<HubEvent>.broadcast();

  /// Times a fresh snapshot was loaded (the first load included).
  int get snapshots => _snapshots;
  int _snapshots = 0;

  bool _running = false;
  bool _needSnapshot = true;
  WebSocket? _ws;
  Completer<void>? _wake;
  Future<void>? _loop;

  /// Starts connecting; returns at once. Safe to call twice.
  void start() {
    if (_running) return;
    _running = true;
    _loop = _run();
  }

  /// Stops and closes the stream. The mirror keeps its state, so a later
  /// [start] catches up from where it stopped.
  Future<void> stop() async {
    _running = false;
    nudge();
    await _ws?.close();
    await _loop;
    _loop = null;
    _set(LinkState.stopped);
  }

  /// Sends a command (retried with the same id until the hub answers). The
  /// change itself arrives through the stream.
  Future<CommandResult> send(CommandEnvelope cmd, {Duration? retryFor}) async =>
      (await client.send(
        cmd,
        retryFor: retryFor ?? const Duration(seconds: 20),
      )).result;

  /// Retry now instead of waiting out the pause (e.g. Wi-Fi came back).
  void nudge() {
    final w = _wake;
    if (w != null && !w.isCompleted) w.complete();
  }

  Future<void> dispose() async {
    await stop();
    await _changes.close();
    await _events.close();
  }

  void _set(LinkState s) {
    if (_state == s) return;
    _state = s;
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> _run() async {
    var backoff = minBackoff;
    while (_running) {
      _set(LinkState.connecting);
      try {
        if (_needSnapshot || !mirror.loaded) {
          final snap = await client.getJson('/v1/snapshot');
          if (snap['status'] == 'unauthenticated' ||
              snap['status'] == CommandStatus.deviceRevoked.name) {
            _set(LinkState.refused);
            _running = false;
            return;
          }
          mirror.loadSnapshot(snap);
          _snapshots++;
          _needSnapshot = false;
          if (!_changes.isClosed) _changes.add(null);
        }
        final ws = await client.openStream(mirror.seq);
        _ws = ws;
        if (!_running) {
          await ws.close();
          break;
        }
        _set(LinkState.live);
        backoff = minBackoff;
        await for (final raw in ws) {
          if (raw is! String) continue;
          final msg = jsonDecode(raw);
          if (msg is! Map<String, Object?>) continue;
          if (msg['kind'] == 'resnapshot') {
            _needSnapshot = true;
            await ws.close();
            break;
          }
          if (msg['kind'] != 'event') continue;
          try {
            final e = HubEvent.fromJson(msg);
            if (mirror.apply(e) && !_changes.isClosed) {
              _events.add(e);
              _changes.add(null);
            }
          } on MirrorReset {
            _needSnapshot = true;
            await ws.close();
            break;
          }
        }
        _ws = null;
        if (ws.closeCode == 4003) {
          _set(LinkState.refused);
          _running = false;
          return;
        }
        if (_needSnapshot) continue; // reload at once
      } on Object catch (e) {
        _ws = null;
        if (e is! SocketException &&
            e is! WebSocketException &&
            e is! HttpException &&
            e is! TimeoutException &&
            e is! HandshakeException &&
            e is! TlsException &&
            e is! FormatException) {
          rethrow;
        }
        if (e is FormatException) _needSnapshot = true;
      }
      if (!_running) break;
      _set(LinkState.offline);
      _wake = Completer<void>();
      await Future.any([Future<void>.delayed(backoff), _wake!.future]);
      _wake = null;
      final next = backoff * 2;
      backoff = next > maxBackoff ? maxBackoff : next;
    }
  }
}
