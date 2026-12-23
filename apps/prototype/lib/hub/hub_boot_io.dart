// Hub mode on this device (stages 2b and 3).
//
// The café hub phone: creates the café hub, or unlocks it after a restart
// (D-16), serves other phones over Wi-Fi with its own TLS certificate, and
// makes join codes (D-44). A staff phone: joins the hub with a code, then
// follows it over Wi-Fi.
//
// Files, in the app's private storage (Android: not backed up, D-39):
//   Hub phone
//     hub.db       the hub, encrypted (SQLite3MultipleCiphers, BULA-104);
//                  also holds the hub's TLS key and certificate
//     unlock.json  salt, rounds and a check value for the unlock phrase; the
//                  phrase and the database key are never written (D-43)
//     cafe.json    the hub's ids, this device, the owner, café name and area
//     pins.json    PIN checks, keyed with the database key, so they cannot
//                  be tried without the unlock phrase (D-42: PINs never go
//                  to the hub)
//   Staff phone
//     link.json    the hub's address, certificate pin, this phone's id and
//                  token (app-private storage; D-44 notes the risk)
//     pins.json    PIN checks for the people who joined on this phone
// unlock.json and link.json are written last: without them nothing else
// can be opened, so a create or join that stopped half-way starts again.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:hub_core/hub_core.dart' as hc;

import '../app/hub_boot.dart';
import '../domain/models.dart';
import 'hub_port.dart';
import 'hub_side.dart';
import 'hub_store.dart';
import 'remote_port.dart';

const _storage = MethodChannel('bula/storage');

const _loopbackOnly = bool.fromEnvironment('BULA_HUB_LOOPBACK');

/// The hub for this platform: Android app storage, or a folder given with
/// `--dart-define=BULA_HUB_DIR=...` on a development desktop (which serves
/// nobody: it never opens a network port).
HubBoot? platformHubBoot() {
  if (Platform.isAndroid) {
    return IoHubBoot(
      () async {
        final d = await _storage.invokeMethod<String>('filesDir');
        if (d == null) throw StateError('no app storage');
        return '$d/bula_hub';
      },
      makeCert: () async {
        final pems = await _storage.invokeListMethod<String>('makeHubCert');
        if (pems == null || pems.length != 2) {
          throw StateError('no hub certificate');
        }
        return (pems[0], pems[1]);
      },
      // Other phones on the café's Wi-Fi reach the hub here. A test build
      // with BULA_HUB_LOOPBACK=true listens on the phone itself only
      // (reached from a laptop over USB with `adb forward`), so testing on
      // a public network opens no port on it.
      serveAddress: _loopbackOnly
          ? InternetAddress.loopbackIPv4
          : InternetAddress.anyIPv4,
      addresses: _loopbackOnly ? () async => ['127.0.0.1'] : null,
    );
  }
  const dev = String.fromEnvironment('BULA_HUB_DIR');
  return dev.isEmpty ? null : IoHubBoot(() async => dev);
}

/// Opens the hub's storage at a path with a key.
typedef OpenStore = hc.SqliteHubStore Function(String path, Uint8List key);

/// Makes the hub phone's TLS certificate: (certificate PEM, key PEM).
typedef MakeCert = Future<(String, String)> Function();

hc.SqliteHubStore _sqlite(String path, Uint8List key) =>
    hc.SqliteHubStore.open(path, key: key);

/// Default port for other phones (the café hub's address is shown without
/// it when it is this one).
const hubPort = 8443;

class IoHubBoot implements HubBoot {
  IoHubBoot(
    this._dir, {
    OpenStore? openStore,
    this.makeCert,
    this.serveAddress,
    this.servePort = hubPort,
    this.rounds = hc.storeKeyIterations,
    this.pinRounds = 20000,
    this.addresses,
    this.phoneLabel = 'Staff phone',
    DateTime Function()? clock,
  }) : _open = openStore ?? _sqlite,
       _clock = clock ?? DateTime.now;

  final Future<String> Function() _dir;
  final OpenStore _open;
  final DateTime Function() _clock;

  /// Makes the hub's TLS certificate the first time (null: never serve).
  final MakeCert? makeCert;

  /// Where the hub phone listens for other phones (null: it does not).
  final Object? serveAddress;
  final int servePort;

  /// PBKDF2 rounds for a new hub (an existing hub keeps its own).
  final int rounds;

  /// PBKDF2 rounds for staff phone PINs.
  final int pinRounds;

  /// The hub phone's addresses as shown to the owner (tests); default: its
  /// Wi-Fi addresses.
  final Future<List<String>> Function()? addresses;

  /// How a staff phone names itself on the owner's device list.
  final String phoneLabel;

  static const _unlockCheck = 'bula-hub-unlock-check';
  static final _random = Random.secure();

  static Uint8List _bytes(int n) =>
      Uint8List.fromList([for (var i = 0; i < n; i++) _random.nextInt(256)]);

  static String _id(String prefix) =>
      '$prefix-${[for (final b in _bytes(6)) b.toRadixString(16).padLeft(2, '0')].join()}';

  static Future<Uint8List> _key(String phrase, List<int> salt, int rounds) =>
      Isolate.run(
        () => hc.storeKeyFromPhrase(phrase, salt, iterations: rounds),
      );

  static Map<String, Object?> _read(File f) =>
      jsonDecode(f.readAsStringSync()) as Map<String, Object?>;

  /// Replaces [f] whole: written beside it, then renamed over it.
  static void _write(File f, Map<String, Object?> json) {
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(jsonEncode(json), flush: true);
    tmp.renameSync(f.path);
  }

  @override
  Future<HubBootState> check() async {
    final d = await _dir();
    if (File('$d/unlock.json').existsSync()) return HubBootState.locked;
    if (File('$d/link.json').existsSync()) return HubBootState.paired;
    return HubBootState.fresh;
  }

  void _clean(String d, List<String> names) {
    for (final n in names) {
      final f = File('$d/$n');
      if (f.existsSync()) f.deleteSync();
    }
  }

  // ---------- the café hub phone ----------

  @override
  Future<HubOpened> create({
    required String? Function() actor,
    required String ownerName,
    required String pin,
    required String phrase,
    required String cafeName,
    required String area,
  }) async {
    if (phrase.length < minPhraseLength) {
      throw ArgumentError('unlock phrase too short');
    }
    final d = await _dir();
    Directory(d).createSync(recursive: true);
    if (File('$d/unlock.json').existsSync() ||
        File('$d/link.json').existsSync()) {
      throw StateError('this device already belongs to a café');
    }
    // Left by a create that stopped before unlock.json: unreadable without
    // it, so it holds nothing that can be recovered.
    _clean(d, [
      'hub.db',
      'hub.db-wal',
      'hub.db-shm',
      'hub.db-journal',
      'cafe.json',
      'pins.json',
    ]);
    final salt = _bytes(16);
    final key = await _key(phrase, salt, rounds);
    final tenantId = _id('tenant'), branchId = _id('branch');
    final device = hc.DeviceRecord(
      id: _id('device'),
      label: 'Hub phone',
      tenantId: tenantId,
      branchId: branchId,
      role: hc.DeviceRole.pos,
      // The screens on this phone reach the hub in-process, with no token;
      // this one is thrown away.
      tokenHash: hc.Hub.hashToken(base64Url.encode(_bytes(32))),
    );
    final owner = hc.ActorRecord(
      id: _id('owner'),
      name: ownerName.trim(),
      tenantId: tenantId,
      roles: const {hc.StaffRole.owner},
    );
    final cafe = <String, Object?>{
      'v': 1,
      'hub_id': _id('hub'),
      'tenant_id': tenantId,
      'branch_id': branchId,
      'device_id': device.id,
      'owner_id': owner.id,
      'name': cafeName.trim(),
      'area': area.trim(),
    };
    final store = _open('$d/hub.db', key);
    final hub = hc.Hub.open(
      store: store,
      hubId: cafe['hub_id']! as String,
      tenantId: tenantId,
      branchId: branchId,
      devices: [device],
      actors: [owner],
      clock: _clock,
    );
    _write(File('$d/cafe.json'), cafe);
    final pins = {owner.id: _pinRecord(key, owner.id, pin)};
    _write(File('$d/pins.json'), pins);
    _write(File('$d/unlock.json'), {
      'v': 1,
      'kdf': 'pbkdf2-hmac-sha256',
      'rounds': rounds,
      'salt': base64.encode(salt),
      'check': base64.encode(hc.hmacSha256(key, utf8.encode(_unlockCheck))),
    });
    final store_ = await _hubPhone(d, store, hub, key, cafe, pins, actor);
    return HubOpened(store_, owner.id);
  }

  @override
  Future<HubOpened?> unlock(
    String phrase, {
    required String? Function() actor,
  }) async {
    final d = await _dir();
    final u = _read(File('$d/unlock.json'));
    if (u['v'] != 1 || u['kdf'] != 'pbkdf2-hmac-sha256') {
      throw const FormatException('unknown unlock record');
    }
    final key = await _key(
      phrase,
      base64.decode(u['salt']! as String),
      u['rounds']! as int,
    );
    final check = hc.hmacSha256(key, utf8.encode(_unlockCheck));
    if (!hc.sameBytes(check, base64.decode(u['check']! as String))) {
      return null;
    }
    final cafe = _read(File('$d/cafe.json'));
    final store = _open('$d/hub.db', key);
    final hub = hc.Hub.open(
      store: store,
      hubId: cafe['hub_id']! as String,
      tenantId: cafe['tenant_id']! as String,
      branchId: cafe['branch_id']! as String,
      clock: _clock,
    );
    final pinsFile = File('$d/pins.json');
    final pins = pinsFile.existsSync()
        ? _read(pinsFile).cast<String, Object?>()
        : <String, Object?>{};
    final repo = await _hubPhone(d, store, hub, key, cafe, pins, actor);
    return HubOpened(repo, cafe['owner_id']! as String);
  }

  /// A PIN check: salt and HMAC under the database key.
  static Map<String, Object?> _pinRecord(
    Uint8List key,
    String staffId,
    String pin,
  ) {
    final salt = _bytes(16);
    return {
      'salt': base64.encode(salt),
      'mac': base64.encode(_pinMac(key, staffId, salt, pin)),
    };
  }

  static Uint8List _pinMac(
    Uint8List key,
    String staffId,
    List<int> salt,
    String pin,
  ) => hc.hmacSha256(key, [
    ...utf8.encode('bula-pin|$staffId|'),
    ...salt,
    ...utf8.encode(pin),
  ]);

  /// The hub's certificate: made once, kept in the encrypted database.
  Future<(String, String)?> _cert(hc.SqliteHubStore store) async {
    final cert = store.secret('tls_cert'), key = store.secret('tls_key');
    if (cert != null && key != null) return (cert, key);
    final make = makeCert;
    if (make == null) return null;
    final (c, k) = await make();
    store
      ..putSecret('tls_cert', c)
      ..putSecret('tls_key', k);
    return (c, k);
  }

  /// Starts serving other phones; on any failure the hub still works for
  /// this phone alone (the status strip says so).
  Future<HubRestaurantStore> _hubPhone(
    String d,
    hc.SqliteHubStore store,
    hc.Hub hub,
    Uint8List key,
    Map<String, Object?> cafe,
    Map<String, Object?> pins,
    String? Function() actor,
  ) async {
    final joins = hc.JoinCodes(clock: _clock);
    hc.LanServer? server;
    final address = serveAddress;
    if (address != null) {
      try {
        final cert = await _cert(store);
        if (cert != null) {
          server = await hc.LanServer.start(
            hub,
            address: address,
            port: servePort,
            tls: SecurityContext()
              ..useCertificateChainBytes(utf8.encode(cert.$1))
              ..usePrivateKeyBytes(utf8.encode(cert.$2)),
            selfCheckPin: hc.pinFromPem(cert.$1),
            joins: joins,
            about: () => {
              'cafe_name': cafe['name']! as String,
              'cafe_area': cafe['area']! as String,
            },
          );
        }
      } on Object catch (e) {
        // Shown as "other phones cannot connect"; the reason goes to the
        // device log only (no café data in it).
        debugPrint('Bula hub: not serving other phones: ${e.runtimeType}: $e');
        server = null;
      }
    }
    // Serving records the boot itself (LanServer.start); alone, record it
    // here.
    if (server == null) hub.recordBoot();
    final device = hub.deviceById(cafe['device_id']! as String);
    if (device == null) throw StateError('this device is not on the hub');
    final shown = server == null
        ? const <String>[]
        : await (addresses ?? _wifiAddresses)();
    final side = _HubPhoneSide(
      hub: hub,
      store: store,
      server: server,
      joins: joins,
      shown: [
        for (final a in shown)
          server!.port == hubPort ? a : '$a:${server.port}',
      ],
      savePin: (staffId, pin) {
        pins[staffId] = _pinRecord(key, staffId, pin);
        _write(File('$d/pins.json'), pins);
      },
    );
    return HubRestaurantStore(
      port: LocalHubPort(hub, device, clock: _clock),
      actor: actor,
      restaurantName: cafe['name']! as String,
      restaurantArea: Bilingual(
        cafe['area']! as String,
        cafe['area']! as String,
      ),
      verifyPin: (staffId, pin) {
        final r = pins[staffId];
        if (r is! Map) return false;
        final mac = _pinMac(
          key,
          staffId,
          base64.decode(r['salt']! as String),
          pin,
        );
        return hc.sameBytes(mac, base64.decode(r['mac']! as String));
      },
      onProfile: (name, area) {
        cafe
          ..['name'] = name
          ..['area'] = area;
        _write(File('$d/cafe.json'), cafe);
      },
      side: side,
    );
  }

  /// This phone's IPv4 addresses on the local network.
  static Future<List<String>> _wifiAddresses() async {
    final out = <String>[];
    for (final i in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      for (final a in i.addresses) {
        if (!a.isLoopback && !a.isLinkLocal) out.add(a.address);
      }
    }
    return out;
  }

  // ---------- a staff phone ----------

  @override
  Future<HubOpened> join({
    required String address,
    required String code,
    required String pin,
    required String? Function() actor,
  }) async {
    final d = await _dir();
    Directory(d).createSync(recursive: true);
    if (File('$d/unlock.json').existsSync() ||
        File('$d/link.json').existsSync()) {
      throw const JoinFailed('joinAlready');
    }
    final (host, port) = _parseAddress(address);
    if (host == null) throw const JoinFailed('errHubAddress');
    final hc.Joined j;
    try {
      j = await hc.joinHub(
        host: host,
        port: port,
        code: code,
        label: phoneLabel,
      );
    } on hc.JoinException catch (e) {
      throw JoinFailed(switch (e.message) {
        'wrong_code' => 'joinWrong',
        _ => 'joinNotHub',
      });
    } on SocketException {
      throw const JoinFailed('joinOffline');
    } on TimeoutException {
      throw const JoinFailed('joinOffline');
    } on HandshakeException {
      throw const JoinFailed('joinNotHub');
    } on HttpException {
      throw const JoinFailed('joinNotHub');
    }
    _clean(d, ['pins.json']);
    final pins = <String, Object?>{j.staffId: _slowPin(j.staffId, pin)};
    _write(File('$d/pins.json'), pins);
    _write(File('$d/link.json'), {'v': 1, ...j.toJson()});
    return HubOpened(_staffPhone(d, j.toJson(), pins, actor), j.staffId);
  }

  @override
  Future<HubOpened> openPaired({required String? Function() actor}) async {
    final d = await _dir();
    final link = _read(File('$d/link.json'));
    final pinsFile = File('$d/pins.json');
    final pins = pinsFile.existsSync()
        ? _read(pinsFile).cast<String, Object?>()
        : <String, Object?>{};
    return HubOpened(_staffPhone(d, link, pins, actor), '');
  }

  /// "192.168.1.20" or "192.168.1.20:9000" → (host, port).
  static (String?, int) _parseAddress(String typed) {
    final t = typed.trim();
    final m = RegExp(r'^([0-9A-Za-z.\-]+)(?::(\d{1,5}))?$').firstMatch(t);
    if (m == null) return (null, hubPort);
    final port = m.group(2) == null ? hubPort : int.parse(m.group(2)!);
    if (port < 1 || port > 65535) return (null, hubPort);
    return (m.group(1), port);
  }

  /// A staff phone's PIN check: salted PBKDF2 (no database key here).
  Map<String, Object?> _slowPin(String staffId, String pin) {
    final salt = _bytes(16);
    return {
      'salt': base64.encode(salt),
      'rounds': pinRounds,
      'hash': base64.encode(
        hc.pbkdf2HmacSha256(utf8.encode('$staffId|$pin'), salt, pinRounds),
      ),
    };
  }

  HubRestaurantStore _staffPhone(
    String d,
    Map<String, Object?> link,
    Map<String, Object?> pins,
    String? Function() actor,
  ) {
    final client = hc.LanClient(
      baseUri: Uri(
        scheme: 'https',
        host: link['host']! as String,
        port: link['port']! as int,
      ),
      deviceToken: link['token']! as String,
      pinSha256: link['pin']! as String,
    );
    final hubLink = hc.HubLink(client)..start();
    final port = RemoteHubPort(
      hubLink,
      tenantId: link['tenant_id']! as String,
      branchId: link['branch_id']! as String,
      deviceId: link['device_id']! as String,
      clock: _clock,
    );
    final name = link['cafe_name'] as String? ?? '';
    final area = link['cafe_area'] as String? ?? '';
    return HubRestaurantStore(
      port: port,
      actor: actor,
      restaurantName: name.isEmpty ? 'Bula' : name,
      restaurantArea: Bilingual(area, area),
      verifyPin: (staffId, pin) {
        final r = pins[staffId];
        if (r is! Map) return false;
        final hash = hc.pbkdf2HmacSha256(
          utf8.encode('$staffId|$pin'),
          base64.decode(r['salt']! as String),
          r['rounds']! as int,
        );
        return hc.sameBytes(hash, base64.decode(r['hash']! as String));
      },
      side: _StaffPhoneSide(
        link: hubLink,
        port: port,
        client: client,
        savePin: (staffId, pin) {
          pins[staffId] = _slowPin(staffId, pin);
          _write(File('$d/pins.json'), pins);
        },
      ),
    );
  }
}

class _HubPhoneSide implements HubSide {
  _HubPhoneSide({
    required this.hub,
    required this.store,
    required this.server,
    required this.joins,
    required this.shown,
    required void Function(String, String) savePin,
  }) : _savePin = savePin; // ignore: prefer_initializing_formals

  final hc.Hub hub;
  final hc.SqliteHubStore store;
  final hc.LanServer? server;
  Future<void>? _closing;
  final hc.JoinCodes joins;
  final List<String> shown;
  final void Function(String, String) _savePin;

  @override
  HubConnection get connection =>
      server == null ? HubConnection.hubAlone : HubConnection.hub;

  @override
  bool get makesCodes => true;

  @override
  hc.JoinCode? issueCode(String staffId) => joins.issue(staffId);

  @override
  List<String> get addresses => shown;

  @override
  Future<(String, String)> redeem(String code) async {
    final c = joins.redeem(code);
    if (c == null) throw const hc.JoinException('wrong_code');
    return (c.staffId, hub.actor(c.staffId)?.name ?? c.staffId);
  }

  @override
  void savePin(String staffId, String pin) => _savePin(staffId, pin);

  @override
  Future<void> close() => _closing ??= () async {
    await server?.close();
    store.close();
  }();
}

class _StaffPhoneSide implements HubSide {
  _StaffPhoneSide({
    required this.link,
    required this.port,
    required this.client,
    required void Function(String, String) savePin,
  }) : _savePin = savePin; // ignore: prefer_initializing_formals

  final hc.HubLink link;
  final RemoteHubPort port;
  final hc.LanClient client;
  Future<void>? _closing;
  final void Function(String, String) _savePin;

  @override
  HubConnection get connection => switch (link.state) {
    hc.LinkState.live => HubConnection.live,
    hc.LinkState.offline => HubConnection.offline,
    hc.LinkState.refused => HubConnection.refused,
    hc.LinkState.connecting || hc.LinkState.stopped => HubConnection.connecting,
  };

  @override
  bool get makesCodes => false;

  @override
  hc.JoinCode? issueCode(String staffId) => null;

  @override
  List<String> get addresses => const [];

  @override
  Future<(String, String)> redeem(String code) => client.redeemJoinCode(code);

  @override
  void savePin(String staffId, String pin) => _savePin(staffId, pin);

  @override
  Future<void> close() => _closing ??= () async {
    await port.dispose();
    await link.dispose();
    client.close();
  }();
}
