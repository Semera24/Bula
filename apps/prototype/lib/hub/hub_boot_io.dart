// Hub mode on this device: creates the café hub, or unlocks it after a
// restart (D-16), and hands the screens a HubRestaurantStore on it.
//
// Files, in the app's private storage (Android: not backed up, D-39):
//   hub.db       the hub, encrypted (SQLite3MultipleCiphers, BULA-104)
//   unlock.json  salt, rounds and a check value for the unlock phrase; the
//                phrase and the database key are never written (D-43)
//   cafe.json    the hub's ids, this device, the owner, café name and area
//   pins.json    staff PIN checks, keyed with the database key, so they
//                cannot be tried without the unlock phrase (D-42: PINs never
//                go to the hub)
// unlock.json is written last: without it nothing else can be opened, so a
// create that stopped half-way is started again from nothing.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:hub_core/hub_core.dart' as hc;

import '../app/hub_boot.dart';
import '../domain/models.dart';
import 'hub_port.dart';
import 'hub_store.dart';

const _storage = MethodChannel('bula/storage');

/// The hub for this platform: Android app storage, or a folder given with
/// `--dart-define=BULA_HUB_DIR=...` on a development desktop.
HubBoot? platformHubBoot() {
  if (Platform.isAndroid) {
    return IoHubBoot(() async {
      final d = await _storage.invokeMethod<String>('filesDir');
      if (d == null) throw StateError('no app storage');
      return '$d/bula_hub';
    });
  }
  const dev = String.fromEnvironment('BULA_HUB_DIR');
  return dev.isEmpty ? null : IoHubBoot(() async => dev);
}

/// Opens the hub's storage at a path with a key (tests may use another).
typedef OpenStore = hc.HubStore Function(String path, Uint8List key);

hc.HubStore _sqlite(String path, Uint8List key) =>
    hc.SqliteHubStore.open(path, key: key);

class IoHubBoot implements HubBoot {
  IoHubBoot(
    this._dir, {
    OpenStore? openStore,
    this.rounds = hc.storeKeyIterations,
    DateTime Function()? clock,
  }) : _open = openStore ?? _sqlite,
       _clock = clock ?? DateTime.now;

  final Future<String> Function() _dir;
  final OpenStore _open;
  final DateTime Function() _clock;

  /// PBKDF2 rounds for a new hub (an existing hub keeps its own).
  final int rounds;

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
    return File('$d/unlock.json').existsSync()
        ? HubBootState.locked
        : HubBootState.fresh;
  }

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
    if (File('$d/unlock.json').existsSync()) {
      throw StateError('this device already has a café hub');
    }
    // Left by a create that stopped before unlock.json: unreadable without
    // it, so it holds nothing that can be recovered.
    for (final n in [
      'hub.db',
      'hub.db-wal',
      'hub.db-shm',
      'hub.db-journal',
      'cafe.json',
      'pins.json',
    ]) {
      final f = File('$d/$n');
      if (f.existsSync()) f.deleteSync();
    }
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
    final hub = hc.Hub.open(
      store: _open('$d/hub.db', key),
      hubId: cafe['hub_id']! as String,
      tenantId: tenantId,
      branchId: branchId,
      devices: [device],
      actors: [owner],
      clock: _clock,
    )..recordBoot();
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
    return HubOpened(_store(d, hub, key, cafe, pins, actor), owner.id);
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
    final hub = hc.Hub.open(
      store: _open('$d/hub.db', key),
      hubId: cafe['hub_id']! as String,
      tenantId: cafe['tenant_id']! as String,
      branchId: cafe['branch_id']! as String,
      clock: _clock,
    )..recordBoot();
    final pinsFile = File('$d/pins.json');
    final pins = pinsFile.existsSync()
        ? _read(pinsFile).cast<String, Object?>()
        : <String, Object?>{};
    return HubOpened(
      _store(d, hub, key, cafe, pins, actor),
      cafe['owner_id']! as String,
    );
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

  HubRestaurantStore _store(
    String d,
    hc.Hub hub,
    Uint8List key,
    Map<String, Object?> cafe,
    Map<String, Object?> pins,
    String? Function() actor,
  ) {
    final device = hub.deviceById(cafe['device_id']! as String);
    if (device == null) throw StateError('this device is not on the hub');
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
      onProfile: (name, area) =>
          _write(File('$d/cafe.json'), {...cafe, 'name': name, 'area': area}),
    );
  }
}
