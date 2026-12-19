// BULA-102 DISPOSABLE SPIKE. Not production code; deleted after the hub
// decision. Two entry points:
//   main()    – screen: hub status, start/stop hub service, run load tests.
//   hubMain() – started by HubService (Kotlin) in a screenless Flutter
//               engine: opens the journal and serves HTTPS + WebSocket on
//               0.0.0.0:8443.
// Build with --dart-define=SPIKE_SECRET=<secret> (dev tokens are derived
// from it; nothing usable is stored in the repository).
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hub_core/hub_core.dart';
import 'package:material_ui/material_ui.dart';

const secret = String.fromEnvironment('SPIKE_SECRET');
const hubPort = 8443;
const control = MethodChannel('bula.spike/control');

void logLine(String kind, Map<String, Object?> data) =>
    print('BULASPIKE ${jsonEncode({'kind': kind, ...data})}');

@pragma('vm:entry-point')
Future<void> hubMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = args.isNotEmpty ? args.first : Directory.systemTemp.path;
  if (secret.isEmpty) {
    logLine('hub_error', {'error': 'built without SPIKE_SECRET'});
    return;
  }
  final cert = await rootBundle.load('assets/certs/hub_cert.pem');
  final key = await rootBundle.load('assets/certs/hub_key.pem');
  final watch = Stopwatch()..start();
  final hub = Hub.open(
    journalPath: '$dir/hub/journal.jsonl',
    hubId: spikeHubId,
    tenantId: spikeTenant,
    branchId: spikeBranch,
    devices: spikeDevices(secret),
    actors: spikeActors,
  );
  final openMs = watch.elapsedMilliseconds;
  final server = await LanServer.start(
    hub,
    port: hubPort,
    tls: SecurityContext()
      ..useCertificateChainBytes(cert.buffer.asUint8List())
      ..usePrivateKeyBytes(key.buffer.asUint8List()),
  );
  logLine('hub_started', {
    'port': server.port,
    'seq': hub.seq,
    'boot_count': hub.bootCount,
    'journal_open_ms': openMs,
    'committed': hub.stats()['committed_commands'],
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SpikeApp());
}

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Bula hub spike',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF8A4B2A)),
    home: const SpikeHome(),
  );
}

class SpikeHome extends StatefulWidget {
  const SpikeHome({super.key});

  @override
  State<SpikeHome> createState() => _SpikeHomeState();
}

class _SpikeHomeState extends State<SpikeHome> {
  String _pin = '';
  String _health = 'unknown';
  String _result = '';
  bool _busy = false;
  Timer? _timer;
  final _url = TextEditingController(text: 'https://127.0.0.1:$hubPort');

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    _pin = (await rootBundle.loadString('assets/certs/pin.txt')).trim();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    // Automation without screen taps: adb shell am start ... --es autorun X
    final args = await control.invokeMapMethod<String, Object?>('launchArgs');
    final autorun = args?['autorun'];
    if (autorun is String && autorun.isNotEmpty) {
      if (autorun.startsWith('url:')) _url.text = autorun.substring(4);
      final orders = int.tryParse('${args?['orders'] ?? ''}') ?? 250;
      await _runLoad(orders: orders);
    }
  }

  String get _deviceId =>
      _url.text.contains('127.0.0.1') ? 'dev-lobby' : 'dev-phone';

  LanClient _client() => LanClient(
    baseUri: Uri.parse(_url.text.trim()),
    deviceToken: spikeToken(secret, _deviceId),
    pinSha256: _pin,
  );

  Future<void> _poll() async {
    final c = _client();
    try {
      final h = await c.getJson('/v1/health', auth: false);
      if (mounted) {
        setState(
          () => _health =
              'UP · seq ${h['seq']} · boots ${h['boot_count']} · '
              'since ${h['started_at']}',
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _health = 'NOT CONNECTED ($e)');
    } finally {
      c.close();
    }
  }

  Future<void> _runLoad({int orders = 250}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = 'running $orders orders × 2 commands…';
    });
    final c = _client();
    final runId = 'a${DateTime.now().millisecondsSinceEpoch}';
    try {
      final r = await runSpikeLoad(
        c,
        deviceId: _deviceId,
        runId: runId,
        orders: orders,
      );
      final j = {'run_id': runId, 'url': _url.text, ...r.toJson()};
      logLine('load_result', j);
      if (mounted) {
        setState(() => _result = const JsonEncoder.withIndent(' ').convert(j));
      }
    } on Object catch (e) {
      logLine('load_error', {'error': '$e'});
      if (mounted) setState(() => _result = 'error: $e');
    } finally {
      c.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bula hub spike (BULA-102)')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (secret.isEmpty)
          const Text(
            'Built without SPIKE_SECRET',
            style: TextStyle(color: Colors.red),
          ),
        Text('Hub: $_health'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => control.invokeMethod<void>('startHub'),
              child: const Text('Start hub service'),
            ),
            OutlinedButton(
              onPressed: () => control.invokeMethod<void>('stopHub'),
              child: const Text('Stop hub service'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _url,
          decoration: const InputDecoration(labelText: 'Hub URL'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : () => _runLoad(),
          child: const Text('Run 500-command test'),
        ),
        const SizedBox(height: 16),
        SelectableText(
          _result,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
      ],
    ),
  );
}
