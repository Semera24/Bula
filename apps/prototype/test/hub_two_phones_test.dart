// Stage 3: a café hub phone and a staff phone in one process, over TLS on
// loopback (D-44). The hub's certificate comes from openssl here; on a
// phone HubCert.java makes it (checked in hub_cert_test.dart). Made-up data
// only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bula_prototype/app/alert_sound.dart';
import 'package:bula_prototype/app/hub_boot.dart';
import 'package:bula_prototype/app/scope.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/domain/restaurant_repository.dart';
import 'package:bula_prototype/hub/hub_boot_io.dart';
import 'package:bula_prototype/hub/hub_store.dart';
import 'package:bula_prototype/hub/remote_port.dart';
import 'package:bula_prototype/main.dart';
import 'package:bula_prototype/screens/login_screen.dart';
import 'package:bula_prototype/screens/waiter_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const phrase = 'made-up unlock phrase';

CafeSetup setup() => CafeSetup(
  name: 'Made-up Café',
  area: 'Test area',
  tables: const [SetupTable(label: 'T1', area: 'indoor', seats: 4)],
  menu: const [
    SetupItem(
      section: 'drinks',
      name: Bilingual('Buna', 'ቡና'),
      priceSantim: 4500,
    ),
  ],
  tax: TaxSettings(
    serviceBp: 1000,
    vatBp: 1500,
    pricesIncludeVat: true,
    effectiveFrom: DateTime.utc(2026),
  ),
);

bool _hasOpenssl() {
  try {
    return Process.runSync('openssl', ['version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// A throwaway self-signed certificate: (certificate PEM, key PEM).
(String, String) _cert(Directory dir) {
  final cert = '${dir.path}/hub.pem', key = '${dir.path}/hub.key';
  final r = Process.runSync(
    'openssl',
    [
      'req',
      '-x509',
      '-newkey',
      'ec',
      '-pkeyopt',
      'ec_paramgen_curve:prime256v1',
      '-nodes',
      '-keyout',
      key,
      '-out',
      cert,
      '-days',
      '1',
      '-subj',
      '/CN=bula-hub',
    ],
    environment: {'MSYS_NO_PATHCONV': '1'},
  );
  if (r.exitCode != 0) fail('openssl failed: ${r.stderr}');
  return (File(cert).readAsStringSync(), File(key).readAsStringSync());
}

/// A port free just now on loopback (the hub keeps one port across
/// restarts, as on a phone).
Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

Future<void> until(bool Function() f, [String what = 'condition']) async {
  for (var i = 0; i < 500; i++) {
    if (f()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('timed out waiting for $what');
}

class _Quiet implements AlertSound {
  @override
  Future<void> ring(AlertKind kind, {Spoken? say}) async {}
}

/// Lets real work (network, files) finish, pumping frames, until [f] shows.
Future<void> settle(WidgetTester t, Finder f) async {
  for (var i = 0; i < 300 && f.evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    // Work started from a tap runs on the test's clock: move it too.
    await t.pump(const Duration(milliseconds: 20));
  }
  await t.pump(const Duration(milliseconds: 400));
  expect(f, findsWidgets);
}

void main() {
  final skip = _hasOpenssl() ? false : 'openssl not found';
  late Directory root, hubDir, staffDir;
  late (String, String) cert;
  late int port;
  String? hubWho, staffWho;
  final opened = <HubRestaurantStore>[];

  IoHubBoot hubBoot() => IoHubBoot(
    () async => hubDir.path,
    rounds: 1000,
    makeCert: () async => cert,
    serveAddress: InternetAddress.loopbackIPv4,
    servePort: port,
    addresses: () async => ['127.0.0.1'],
  );

  IoHubBoot staffBoot() =>
      IoHubBoot(() async => staffDir.path, pinRounds: 1000);

  HubRestaurantStore keep(RestaurantRepository r) {
    final s = r as HubRestaurantStore;
    opened.add(s);
    return s;
  }

  /// A café hub phone, set up with a table and a menu, owner signed in.
  Future<(HubRestaurantStore, String)> startHub() async {
    final o = await hubBoot().create(
      actor: () => hubWho,
      ownerName: 'Made-up Owner',
      pin: '2580',
      phrase: phrase,
      cafeName: 'Made-up Café',
      area: 'Test area',
    );
    hubWho = o.personId;
    final repo = keep(o.repo)..completeSetup(setup());
    expect(repo.needsSetup, isFalse);
    return (repo, o.personId);
  }

  /// Joins the staff phone with [invite]; waits for the hub's records.
  Future<HubRestaurantStore> join(StaffInvite invite, String pin) async {
    final o = await staffBoot().join(
      address: invite.hubAddresses.single,
      code: invite.code,
      pin: pin,
      actor: () => staffWho,
    );
    expect(o.personId, invite.staffId);
    staffWho = o.personId;
    final repo = keep(o.repo);
    await until(() => repo.connection == HubConnection.live, 'live');
    await until(() => repo.tables.isNotEmpty, 'tables');
    return repo;
  }

  // testWidgets in this file makes Flutter's test binding answer every
  // HttpClient request with 400; these tests need the real network
  // (loopback only).
  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('hub_two_phones');
    hubDir = Directory('${root.path}/hub')..createSync();
    staffDir = Directory('${root.path}/staff')..createSync();
    if (skip == false) cert = _cert(root);
    port = await _freePort();
    hubWho = staffWho = null;
  });
  tearDown(() async {
    for (final s in opened.reversed) {
      await s.close();
    }
    opened.clear();
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a database file; the system cleans temp.
    }
  });

  test('the owner adds a waiter; the waiter joins with the code and the '
      'PIN stays on the staff phone', () async {
    final (hub, _) = await startHub();
    expect(hub.connection, HubConnection.hub);
    final invite = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
    expect(invite.hubAddresses, ['127.0.0.1:$port']);
    expect(invite.code.replaceAll('-', ''), hasLength(12));
    // Ten minutes from when it was made (the clock moved a little since).
    expect(invite.validFor!.inSeconds, inInclusiveRange(595, 600));

    final staff = await join(invite, '1357');
    expect(await staffBoot().check(), HubBootState.paired);
    expect(staff.restaurantName, 'Made-up Café');
    expect(staff.staffById(invite.staffId)?.role, StaffRole.waiter);
    expect(staff.checkPin(invite.staffId, '1357').ok, isTrue);
    expect(staff.checkPin(invite.staffId, '0000').ok, isFalse);
    // The hub never learns the PIN; the staff phone keeps no plain PIN.
    for (final f in [...hubDir.listSync(), ...staffDir.listSync()]) {
      if (f is File && f.path.endsWith('.json')) {
        expect(f.readAsStringSync(), isNot(contains('1357')));
      }
    }
    final link = jsonDecode(
      File('${staffDir.path}/link.json').readAsStringSync(),
    ) as Map<String, Object?>;
    expect(link['pin'], isA<String>());
    expect(link['port'], port);

    // A code works once.
    final again = await staffBoot()
        .join(
          address: invite.hubAddresses.single,
          code: invite.code,
          pin: '1357',
          actor: () => null,
        )
        .then<Object>((o) => o, onError: (Object e) => e);
    expect(again, isA<JoinFailed>());
    expect((again as JoinFailed).key, 'joinAlready');
  }, skip: skip);

  test('a wrong code or no hub is said plainly', () async {
    final (hub, _) = await startHub();
    final invite = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
    Future<String> fails(String address, String code) => staffBoot()
        .join(address: address, code: code, pin: '1357', actor: () => null)
        .then((_) => 'joined', onError: (Object e) => (e as JoinFailed).key);
    expect(
      await fails(invite.hubAddresses.single, 'AAAA-AAAA-AAAA'),
      'joinWrong',
    );
    expect(
      await fails('127.0.0.1:${await _freePort()}', invite.code),
      'joinOffline',
    );
    expect(await fails('not an address!', invite.code), 'errHubAddress');
    expect(
      staffDir.listSync().whereType<File>().map((f) => f.path),
      isNot(contains(endsWith('link.json'))),
    );
  }, skip: skip);

  test(
    'an order from the staff phone shows at once and reaches the hub',
    () async {
      final (hub, _) = await startHub();
      final invite = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
      final staff = await join(invite, '1357');
      final table = staff.tables.single;
      final item = staff.menu.single;
      final order = staff.submitOrder(
        tableId: table.id,
        waiterId: invite.staffId,
        lines: [OrderLine(item, 2)],
      );
      // Shown before the hub answered.
      expect(order.status, isNot(OrderStatus.cancelled));
      expect(staff.ordersForTable(table.id), hasLength(1));
      await (staff.port as RemoteHubPort).settled();
      expect(staff.refusals, isEmpty);
      expect(hub.ordersForTable(table.id).single.lines.single.qty, 2);
      expect(hub.ordersForTable(table.id).single.waiterId, invite.staffId);
    },
    skip: skip,
  );

  test(
    'a change the hub refuses later is taken back and its reason shown',
    () async {
      final (hub, _) = await startHub();
      final invite = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
      final staff = await join(invite, '1357');
      final item = staff.menu.single;
      // Prices are the owner's: the staff phone guesses yes, the hub says no.
      staff.setItemPrice(item.id, 9900);
      expect(staff.menu.single.priceSantim, 9900);
      await (staff.port as RemoteHubPort).settled();
      await until(() => staff.refusals.isNotEmpty, 'refusal');
      expect(staff.menu.single.priceSantim, 4500);
      expect(hub.menu.single.priceSantim, 4500);
      expect(staff.refusals.last.action, 'Menu');
    },
    skip: skip,
  );

  test('staff are added only on the hub phone; a second person joins on a '
      'paired phone, and the hub phone itself', () async {
    final (hub, _) = await startHub();
    final waiter = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
    final staff = await join(waiter, '1357');

    expect(staff.addStaff('Someone', StaffRole.waiter), isNull);
    expect(staff.refusals.last.message, 'Add staff on the café hub phone.');

    final cashier = hub.addStaff('Made-up Cashier', StaffRole.cashier)!;
    final there = await staff.joinHere(cashier.code, '2468');
    expect(there.ok, isTrue);
    expect(there.staffName, 'Made-up Cashier');
    await until(() => staff.staffById(cashier.staffId) != null, 'cashier');
    expect(staff.checkPin(cashier.staffId, '2468').ok, isTrue);
    expect((await staff.joinHere(cashier.code, '2468')).problem, 'joinWrong');

    final cook = hub.addStaff('Made-up Cook', StaffRole.kitchen)!;
    final here = await hub.joinHere(cook.code, '8642');
    expect(here.ok, isTrue);
    expect(hub.checkPin(cook.staffId, '8642').ok, isTrue);

    // A new code replaces the old one for that person.
    final first = hub.newInvite(cook.staffId)!;
    final second = hub.newInvite(cook.staffId)!;
    expect((await staff.joinHere(first.code, '1111')).problem, 'joinWrong');
    expect((await staff.joinHere(second.code, '1111')).ok, isTrue);

    // A waiter signed in on the hub phone may not make codes.
    hubWho = waiter.staffId;
    expect(hub.newInvite(cook.staffId), isNull);
    expect(
      hub.refusals.last.message,
      'Only the owner or a manager adds staff.',
    );
  }, skip: skip);

  test('both phones restart and carry on; with the hub off, changes are '
      'refused, not lost', () async {
    final (hub, _) = await startHub();
    final invite = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
    var staff = await join(invite, '1357');

    // Staff phone restarts.
    await staff.close();
    final o = await staffBoot().openPaired(actor: () => staffWho);
    staff = keep(o.repo);
    await until(() => staff.connection == HubConnection.live, 'live again');
    expect(staff.checkPin(invite.staffId, '1357').ok, isTrue);

    // Hub phone off: the staff phone says so and refuses changes.
    await hub.close();
    await until(() => staff.connection == HubConnection.offline, 'offline');
    final table = staff.tables.single;
    staff.seatTable(table.id, 2, invite.staffId);
    expect(
      staff.refusals.last.message,
      'Not connected to the café hub. Check the Wi-Fi.',
    );

    // Hub phone back on the same port: the staff phone follows again.
    final back = await hubBoot().unlock(phrase, actor: () => hubWho);
    keep(back!.repo);
    expect(back.repo.connection, HubConnection.hub);
    (staff.port as RemoteHubPort).link.nudge();
    await until(() => staff.connection == HubConnection.live, 'reconnected');
    staff.seatTable(table.id, 2, invite.staffId);
    await (staff.port as RemoteHubPort).settled();
    await until(() => back.repo.tableById(table.id).guests > 0, 'seated');
  }, skip: skip);

  test('a hub phone that cannot serve still works alone and says so', () async {
    final o =
        await IoHubBoot(
          () async => hubDir.path,
          rounds: 1000,
          makeCert: () async => throw StateError('no certificate'),
          serveAddress: InternetAddress.loopbackIPv4,
          servePort: port,
        ).create(
          actor: () => hubWho,
          ownerName: 'Made-up Owner',
          pin: '2580',
          phrase: phrase,
          cafeName: 'Made-up Café',
          area: 'Test area',
        );
    hubWho = o.personId;
    final hub = keep(o.repo);
    expect(hub.connection, HubConnection.hubAlone);
    hub.completeSetup(setup());
    expect(hub.tables, hasLength(1));
    final invite = hub.addStaff('Made-up Waiter', StaffRole.waiter)!;
    expect(invite.hubAddresses, isEmpty);
  }, skip: skip);

  testWidgets('a new phone joins through the screens and shows it is '
      'connected', (t) async {
    alertSound = _Quiet();
    final invite = (await t.runAsync(() async {
      final (hub, _) = await startHub();
      return hub.addStaff('Made-up Waiter', StaffRole.waiter);
    }))!;
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(BulaPrototype(hubBoot: staffBoot()));
    await settle(t, find.byKey(const Key('gate-join')));
    await t.tap(find.byKey(const Key('gate-join')));
    await t.pumpAndSettle();

    final address = invite.hubAddresses.single;
    await t.enterText(find.byKey(const Key('join-address')), address);
    await t.enterText(find.byKey(const Key('join-hub-code')), 'AAAA-AAAA-AAAA');
    await t.enterText(find.byKey(const Key('join-hub-pin')), '1357');
    await t.enterText(find.byKey(const Key('join-hub-pin2')), '1357');
    await t.ensureVisible(find.byKey(const Key('join-hub')));
    await t.tap(find.byKey(const Key('join-hub')));
    await settle(
      t,
      find.text(
        'That code is wrong, used or expired. Ask the owner for a new one.',
      ),
    );

    await t.enterText(find.byKey(const Key('join-hub-code')), invite.code);
    await t.ensureVisible(find.byKey(const Key('join-hub')));
    await t.tap(find.byKey(const Key('join-hub')));
    await settle(t, find.byType(LoginScreen));
    // The login grid shows the name on two lines; the café name comes
    // from the hub.
    await settle(t, find.text('Made-up\nWaiter'));
    expect(find.text('Made-up Café'), findsOneWidget);

    final scope = AppScope.of(t.element(find.byType(LoginScreen)));
    scope.session.signIn(invite.staffId);
    unawaited(
      Navigator.of(t.element(find.byType(LoginScreen))).pushNamed('/waiter'),
    );
    await settle(t, find.byType(WaiterScreen));
    await settle(t, find.byKey(const Key('hub-status-live')));
    expect(find.text('Connected to the café hub'), findsOneWidget);

    // This phone's link runs on the test's clock: close it here, moving
    // the clock, not in tearDown.
    var closed = false;
    unawaited(
      (scope.repo as HubRestaurantStore).close().whenComplete(
        () => closed = true,
      ),
    );
    for (var i = 0; i < 300 && !closed; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(closed, isTrue);
    await t.pumpWidget(const SizedBox());
  }, skip: skip != false);
}
