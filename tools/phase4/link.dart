/// A simulated network link for Phase 4 tests (127.0.0.1 only): forwards
/// TCP ports to local servers through ONE shared link with a set speed in
/// each direction, a delay, and optionally connections that break. Like a
/// VPS's single uplink shared by every client.
///
///   dart run tools/phase4/link.dart --mbps 2 --delay-ms 40 \
///       --forward 9101=127.0.0.1:8080 --forward 9102=127.0.0.1:8787
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Bytes per second in one direction, shared by every connection.
class Bucket {
  Bucket(this.bytesPerSecond);
  final int bytesPerSecond;
  var _nextFree = DateTime.now();

  /// Waits until [n] bytes may pass.
  Future<void> take(int n) async {
    final now = DateTime.now();
    final start = _nextFree.isAfter(now) ? _nextFree : now;
    _nextFree = start.add(
      Duration(microseconds: n * 1000000 ~/ bytesPerSecond),
    );
    final wait = _nextFree.difference(now);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }
}

class Link {
  Link({
    required double mbps,
    this.delay = Duration.zero,
    this.breakChance = 0,
    Random? random,
  }) : up = Bucket((mbps * 1000000 / 8).round()),
       down = Bucket((mbps * 1000000 / 8).round()),
       _random = random ?? Random(7);

  /// Client → server.
  final Bucket up;

  /// Server → client.
  final Bucket down;
  final Duration delay;

  /// Chance that a connection breaks somewhere in each 16 KB it carries.
  final double breakChance;
  final Random _random;
  final _servers = <ServerSocket>[];
  int broken = 0;

  Future<int> forward(int listenPort, String host, int port) async {
    final server = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      listenPort,
    );
    _servers.add(server);
    server.listen((client) async {
      Socket target;
      try {
        target = await Socket.connect(host, port);
      } on Object {
        client.destroy();
        return;
      }
      // A peer that hangs up must not stop the whole link.
      client.done.catchError((Object _) => client);
      target.done.catchError((Object _) => target);
      void kill() {
        client.destroy();
        target.destroy();
      }

      _pipe(client, target, up, kill);
      _pipe(target, client, down, kill);
    });
    return server.port;
  }

  void _pipe(Socket from, Socket to, Bucket bucket, void Function() kill) {
    // One chunk at a time, in order: pause the source while one waits.
    late StreamSubscription<Uint8List> sub;
    sub = from.listen(
      (data) async {
        sub.pause();
        try {
          for (var i = 0; i < data.length; i += 16384) {
            final part = data.sublist(i, min(i + 16384, data.length));
            if (breakChance > 0 && _random.nextDouble() < breakChance) {
              broken++;
              kill();
              return;
            }
            await bucket.take(part.length);
            if (delay > Duration.zero) await Future<void>.delayed(delay);
            to.add(part);
          }
        } on Object {
          kill();
          return;
        }
        sub.resume();
      },
      onDone: () => to.close().ignore(),
      onError: (_) => kill(),
      cancelOnError: true,
    );
  }

  Future<void> close() async {
    for (final s in _servers) {
      await s.close();
    }
  }
}

Future<void> main(List<String> args) async {
  var mbps = 2.0, delayMs = 0, chance = 0.0;
  final forwards = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--mbps':
        mbps = double.parse(args[++i]);
      case '--delay-ms':
        delayMs = int.parse(args[++i]);
      case '--break':
        chance = double.parse(args[++i]);
      case '--forward':
        forwards.add(args[++i]);
    }
  }
  final link = Link(
    mbps: mbps,
    delay: Duration(milliseconds: delayMs),
    breakChance: chance,
  );
  for (final f in forwards) {
    final m = RegExp(r'^(\d+)=([\w.]+):(\d+)$').firstMatch(f)!;
    await link.forward(int.parse(m[1]!), m[2]!, int.parse(m[3]!));
    stdout.writeln('127.0.0.1:${m[1]} -> ${m[2]}:${m[3]} at $mbps Mbit/s');
  }
}
