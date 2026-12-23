// Stage 2b: hub mode on one device. Creating the café hub, unlocking it
// after a restart with the owner's phrase (D-16, D-43), PINs kept on the
// device (D-42), and first-run setup written to the hub. Made-up data only.
import 'dart:convert';
import 'dart:io';

import 'package:bula_prototype/app/hub_boot.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/hub/hub_boot_io.dart';
import 'package:flutter_test/flutter_test.dart';

const phrase = 'made-up unlock phrase';
const pin = '2580';

CafeSetup setup() => CafeSetup(
  name: 'Made-up Café',
  area: 'Test area',
  tables: const [
    SetupTable(label: 'T1', area: 'indoor', seats: 4),
    SetupTable(label: 'T2', area: 'terrace', seats: 4),
  ],
  menu: const [
    SetupItem(
      section: 'drinks',
      name: Bilingual('Buna', 'ቡና'),
      priceSantim: 4500,
    ),
    SetupItem(section: 'food', name: Bilingual('Tibs', ''), priceSantim: 38000),
  ],
  tax: TaxSettings(
    serviceBp: 1000,
    vatBp: 1500,
    pricesIncludeVat: true,
    effectiveFrom: DateTime.utc(2026),
  ),
);

void main() {
  late Directory dir;
  String? who;
  final now = DateTime.utc(2026, 12, 23, 9, 30);

  IoHubBoot boot() =>
      IoHubBoot(() async => dir.path, rounds: 1000, clock: () => now);

  Future<HubOpened> create() => boot().create(
    actor: () => who,
    ownerName: 'Made-up Owner',
    pin: pin,
    phrase: phrase,
    cafeName: 'Made-up Café',
    area: 'Test area',
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hub_boot_test');
    who = null;
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold the database file; the temp folder is
      // cleaned by the system.
    }
  });

  test('a new device is fresh; after create it is locked', () async {
    expect(await boot().check(), HubBootState.fresh);
    final o = await create();
    expect(await boot().check(), HubBootState.locked);
    final repo = o.repo;
    expect(repo.staff.single.id, o.personId);
    expect(repo.staff.single.role, StaffRole.owner);
    expect(repo.restaurantName, 'Made-up Café');
    expect(repo.needsSetup, isTrue);
  });

  test(
    'the phrase and PIN are never written; the database is encrypted',
    () async {
      await create();
      for (final f in dir.listSync().whereType<File>()) {
        final bytes = f.readAsBytesSync();
        final text = latin1.decode(bytes, allowInvalid: true);
        expect(text, isNot(contains(phrase)), reason: f.path);
        expect(text, isNot(contains('"$pin"')), reason: f.path);
        if (f.path.endsWith('hub.db')) {
          // A plain SQLite file starts with this header; an encrypted one
          // does not.
          expect(text.startsWith('SQLite format 3'), isFalse);
          expect(text, isNot(contains('Made-up Owner')));
        }
      }
      final u = jsonDecode(File('${dir.path}/unlock.json').readAsStringSync());
      expect((u as Map).keys, containsAll(['salt', 'rounds', 'check']));
    },
  );

  test('wrong phrase is refused; the right one opens the same café', () async {
    final first = await create();
    expect(await boot().unlock('not the phrase!', actor: () => who), isNull);
    final o = await boot().unlock(phrase, actor: () => who);
    expect(o, isNotNull);
    expect(o!.personId, first.personId);
    expect(o.repo.staff.single.name.en, 'Made-up Owner');
  });

  test('PINs are checked on the device, under the unlock key', () async {
    await create();
    final o = (await boot().unlock(phrase, actor: () => who))!;
    expect(o.repo.checkPin(o.personId, pin, now: now).ok, isTrue);
    expect(o.repo.checkPin(o.personId, '1357', now: now).ok, isFalse);
    expect(o.repo.checkPin('someone-else', pin, now: now).ok, isFalse);
  });

  test('create refuses a short phrase and a second café', () async {
    expect(
      () => boot().create(
        actor: () => who,
        ownerName: 'Made-up Owner',
        pin: pin,
        phrase: 'short',
        cafeName: 'x',
        area: 'y',
      ),
      throwsArgumentError,
    );
    await create();
    expect(create, throwsStateError);
  });

  test('a create that stopped half-way starts again from nothing', () async {
    File('${dir.path}/hub.db').writeAsStringSync('left over');
    File('${dir.path}/cafe.json').writeAsStringSync('{}');
    expect(await boot().check(), HubBootState.fresh);
    final o = await create();
    expect(o.repo.staff, hasLength(1));
  });

  test('first-run setup writes tables, menu and tax, once', () async {
    final o = await create();
    final repo = o.repo;
    repo.completeSetup(setup());
    expect(repo.refusals.single.message, 'Sign in first.');
    expect(repo.needsSetup, isTrue);

    who = o.personId;
    repo.completeSetup(setup());
    expect(repo.refusals, hasLength(1));
    expect(repo.needsSetup, isFalse);
    expect([for (final t in repo.tables) t.label], ['T1', 'T2']);
    expect(repo.areas, ['indoor', 'terrace']);
    expect([for (final c in repo.categories) c.name.en], ['Drinks', 'Food']);
    expect([for (final m in repo.menu) m.priceSantim], [4500, 38000]);
    // No Amharic name typed: the English one is used.
    expect(repo.menu.last.name.am, 'Tibs');
    expect(repo.taxSettings.serviceBp, 1000);

    repo.completeSetup(setup());
    expect(repo.tables, hasLength(2));
    expect(repo.menu, hasLength(2));

    // After a restart the café is still set up, with its name.
    final again = (await boot().unlock(phrase, actor: () => who))!;
    expect(again.repo.needsSetup, isFalse);
    expect(again.repo.tables, hasLength(2));
    expect(again.repo.restaurantName, 'Made-up Café');
  });

  test('a renamed café keeps its new name after a restart', () async {
    final o = await create();
    who = o.personId;
    o.repo.completeSetup(
      CafeSetup(
        name: 'Made-up Bet',
        area: 'Other area',
        tables: setup().tables,
        menu: setup().menu,
        tax: setup().tax,
      ),
    );
    expect(o.repo.restaurantName, 'Made-up Bet');
    final again = (await boot().unlock(phrase, actor: () => who))!;
    expect(again.repo.restaurantName, 'Made-up Bet');
    expect(again.repo.restaurantArea.en, 'Other area');
  });

  test('orders work on the new café', () async {
    final o = await create();
    who = o.personId;
    final repo = o.repo..completeSetup(setup());
    final t = repo.tables.first;
    repo.seatTable(t.id, 2, o.personId);
    final item = repo.menu.first;
    repo.submitOrder(
      tableId: t.id,
      waiterId: o.personId,
      lines: [OrderLine(item, 2)],
    );
    expect(repo.refusals, isEmpty);
    expect(repo.ordersForTable(t.id), hasLength(1));
    expect(repo.billFor(t.id).total, 2 * 4500 + applyBp(9000, 1000));
  });
}
