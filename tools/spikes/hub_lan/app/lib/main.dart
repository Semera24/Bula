// BULA-102/102b DISPOSABLE SPIKE. Not production code; deleted after the hub
// decision. Two entry points:
//   main()    – screen: hub status, start/stop hub service, run load tests.
//   hubMain() – started by HubService (Kotlin) in a screenless Flutter
//               engine in the `:hub` process: opens the journal and serves
//               HTTPS + WebSocket on <bind>:8443 (bind from HubControl).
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

const hubChannel = MethodChannel('bula.spike/hub');

/// Tells HubService (Kotlin) the hub failed, once; it retries or halts.
var _failReported = false;
Future<void> _reportFailure(String reason) async {
  if (_failReported) return;
  _failReported = true;
  logLine('hub_error', {'error': reason});
  try {
    await hubChannel.invokeMethod<void>('hubFailed', reason);
  } on Object catch (_) {}
}

@pragma('vm:entry-point')
Future<void> hubMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Any uncaught async error in the hub is a hub failure (counted by the
  // crash-loop guard), not something to keep running through silently.
  await runZonedGuarded(
    () => _startHub(args),
    (e, _) => unawaited(_reportFailure('${e.runtimeType}: $e')),
  );
}

Future<void> _startHub(List<String> args) async {
  final dir = args.isNotEmpty ? args.first : Directory.systemTemp.path;
  final bind = args.length > 1 ? args[1] : '0.0.0.0';
  if (secret.isEmpty) {
    await _reportFailure('built without SPIKE_SECRET');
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
  final certBytes = cert.buffer.asUint8List();
  final LanServer server;
  try {
    server = await LanServer.start(
      hub,
      address: bind,
      port: hubPort,
      tls: SecurityContext()
        ..useCertificateChainBytes(certBytes)
        ..usePrivateKeyBytes(key.buffer.asUint8List()),
      selfCheckPin: pinFromPem(utf8.decode(certBytes)),
    );
  } on Object catch (e) {
    await hub.close();
    await _reportFailure('start: ${e.runtimeType}');
    return;
  }
  final info = {
    'port': server.port,
    'bind': bind,
    'seq': hub.seq,
    'boot_count': hub.bootCount,
    'ready': server.ready,
    'journal_open_ms': openMs,
    'ready_ms': watch.elapsedMilliseconds,
    'committed': hub.stats()['committed_commands'],
  };
  logLine('hub_started', info);
  await hubChannel.invokeMethod<void>('hubReady', jsonEncode(info));
}

/// What a waiter or kitchen screen shows when the hub does not answer.
/// It cannot tell "switched off" from "restarted and still locked", so it
/// names both.
String clientRecoveryHint({required bool reachable, required bool ready}) {
  if (reachable && ready) return 'Connected to the hub.';
  if (reachable) {
    return 'The hub is starting. Orders you send now are kept and sent '
        'when it is ready.';
  }
  return 'Cannot reach the hub. Orders you send are kept on this device '
      'and retried.\n'
      '1. Check the hub tablet is switched on and charging.\n'
      '2. If it restarted (for example after a power cut), unlock it once '
      'with the owner PIN: the hub cannot start until it is unlocked.\n'
      '3. Check this device is on the restaurant Wi-Fi.\n'
      '4. On the hub tablet, open Bula and tap Restart hub.';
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

class _SpikeHomeState extends State<SpikeHome> with WidgetsBindingObserver {
  AppLifecycleState _life = AppLifecycleState.resumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _life = state;

  String _pin = '';
  String _health = 'unknown';
  String _hint = '';
  Map<String, Object?> _state = {};
  int _healthFailures = 0;
  DateTime? _lastWatchdog;
  String _result = '';
  bool _busy = false;
  Timer? _timer;
  final _url = TextEditingController(text: 'https://127.0.0.1:$hubPort');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_init());
  }

  Future<void> _init() async {
    _pin = (await rootBundle.loadString('assets/certs/pin.txt')).trim();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _poll());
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

  bool get _isLocalHub => _url.text.contains('127.0.0.1');

  Future<void> _poll() async {
    final state = await control.invokeMapMethod<String, Object?>('hubState');
    final c = _client();
    var reachable = false;
    var ready = false;
    try {
      final h = await c.getJson('/v1/health', auth: false);
      reachable = true;
      ready = h['ready'] == true;
      _health =
          '${ready ? 'READY' : 'STARTING'} · seq ${h['seq']} · '
          'boots ${h['boot_count']} · since ${h['started_at']}';
    } on Object catch (e) {
      _health = 'NOT CONNECTED (${e.runtimeType})';
    } finally {
      c.close();
    }
    _healthFailures = ready ? 0 : _healthFailures + 1;
    // UI watchdog: only while this screen is visible (Android allows the
    // foreground-service start then), only for the hub on this device, and
    // never past a crash-loop halt (the service refuses that itself too).
    if (_life == AppLifecycleState.resumed &&
        _isLocalHub &&
        state?['enabled'] == true &&
        state?['crash_loop'] != true &&
        _healthFailures >= 3 &&
        (_lastWatchdog == null ||
            DateTime.now().difference(_lastWatchdog!) >
                const Duration(seconds: 30))) {
      _lastWatchdog = DateTime.now();
      final ok = await control.invokeMethod<bool>(
        'watchdogRestart',
        'health_failures=$_healthFailures',
      );
      logLine('ui_watchdog', {'restart_accepted': ok});
    }
    if (mounted) {
      setState(() {
        _state = state ?? {};
        _hint = _state['crash_loop'] == true && _isLocalHub
            ? 'The hub stopped after failing ${_state['recent_failures']} '
                  'times (last: ${_state['last_failure']}). It will not '
                  'restart by itself. Tap Restart hub.'
            : clientRecoveryHint(reachable: reachable, ready: ready);
      });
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
    WidgetsBinding.instance.removeObserver(this);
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
        const SizedBox(height: 4),
        Text(_hint),
        const SizedBox(height: 4),
        Text(
          'Service: enabled ${_state['enabled']} · process '
          '${_state['hub_process_alive']} · crash-loop ${_state['crash_loop']} '
          '· failures ${_state['recent_failures']} · bind ${_state['bind']} '
          '· exact alarms ${_state['exact_alarms_allowed']} · SDK '
          '${_state['sdk']}',
          style: const TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => control.invokeMethod<void>('startHub'),
              child: const Text('Start hub service'),
            ),
            FilledButton.tonal(
              onPressed: () => control.invokeMethod<void>('restartHub'),
              child: const Text('Restart hub'),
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
