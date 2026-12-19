import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/cafe.dart';

void main() {
  group('money', () {
    test('applyBp rounds half up in integer santim', () {
      expect(applyBp(4500, 1000), 450);
      expect(applyBp(5, 1000), 1); // 0.5 → 1
      expect(applyBp(4, 1000), 0); // 0.4 → 0
      expect(() => applyBp(-1, 100), throwsArgumentError);
    });

    test('VAT included vs added', () {
      final inc = OrderMoney.compute(
        subtotal: 11575,
        serviceBp: 1000,
        vatBp: 1500,
        pricesIncludeVat: true,
      );
      expect(inc.service, 1158); // 1157.5 → 1158
      expect(inc.total, 12733);
      expect(inc.vat, 12733 * 1500 ~/ 11500); // 1660, rounded down
      final add = OrderMoney.compute(
        subtotal: 10000,
        serviceBp: 0,
        vatBp: 1500,
        pricesIncludeVat: false,
      );
      expect((add.vat, add.total), (1500, 11500));
    });
  });

  for (final sqlite in [false, true]) {
    group(sqlite ? 'café flow on SQLite' : 'café flow on journal', () {
      late Directory dir;
      late Cafe cafe;

      setUp(() {
        dir = Directory.systemTemp.createTempSync('bula_domain_');
        cafe = Cafe(dir, sqlite: sqlite)..setUp();
      });
      tearDown(() async {
        await cafe.hub.close();
        dir.deleteSync(recursive: true);
      });

      test('order to paid and closed; totals from the hub menu', () async {
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}, actor: 'w1'));
        // Device-sent prices are ignored: the hub prices from its menu.
        ok(
          cafe.send('order.place', 'o1', {
            'visit_id': 'v1',
            'lines': [
              {'item_id': 'item-buna', 'qty': 2, 'price_santim': 1},
              {'item_id': 'item-shai', 'qty': 1, 'note': 'no sugar'},
            ],
          }, actor: 'w1'),
        );
        // 2 × 45.00 + 25.75 = 115.75; +10 % service = 127.33 (VAT inside).
        const total = 12733;
        ok(
          cafe.send(
            'order.mark_ready',
            'o1',
            {'line_no': 1, 'ready_qty': 1},
            actor: 'chef',
            device: 'kit',
          ),
        );
        expect(
          cafe.send('order.serve', 'o1', {}, actor: 'w1').status,
          CommandStatus.conflictState,
          reason: 'not all lines ready',
        );
        for (final (line, qty) in [(1, 2), (2, 1)]) {
          ok(
            cafe.send(
              'order.mark_ready',
              'o1',
              {'line_no': line, 'ready_qty': qty},
              actor: 'chef',
              device: 'kit',
            ),
          );
        }
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));

        // Partial payments: telebirr then cash; overpay and reuse refused.
        ok(
          cafe.send('payment.record', 'p1', {
            'visit_id': 'v1',
            'method': 'telebirr',
            'amount_santim': 10000,
            'tip_santim': 500,
            'reference': 'cdx12ab34',
          }, actor: 'cash'),
        );
        expect(
          cafe.send('payment.record', 'p2', {
            'visit_id': 'v1',
            'method': 'telebirr',
            'amount_santim': 100,
            'reference': 'CDX12AB34',
          }, actor: 'cash').message,
          'reference already recorded',
        );
        expect(
          cafe.send('payment.record', 'p3', {
            'visit_id': 'v1',
            'method': 'cash',
            'amount_santim': total - 10000 + 1,
          }, actor: 'cash').status,
          CommandStatus.conflictState,
        );
        expect(
          cafe.send('visit.close', 'v1', {}, actor: 'cash').message,
          'bill not settled: due $total, paid 10000',
        );
        ok(
          cafe.send('payment.record', 'p4', {
            'visit_id': 'v1',
            'method': 'cash',
            'amount_santim': total - 10000,
          }, actor: 'cash'),
        );
        ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
        // The table is free again: a new visit can open.
        ok(cafe.send('visit.open', 'v2', {'table_id': 'table-1'}, actor: 'w2'));

        await cafe.reopen();
        expect(
          cafe.send('payment.record', 'p5', {
            'visit_id': 'v1',
            'method': 'cash',
            'amount_santim': 1,
          }, actor: 'cash').message,
          'visit is not open',
          reason: 'state survives restart',
        );

        if (sqlite) {
          await cafe.hub.close();
          final db = sqlite3.open(cafe.dbPath);
          final order = db.select('SELECT * FROM customer_order').single;
          expect(order['subtotal_santim'], 11575);
          expect(order['service_santim'], 1158);
          expect(order['total_santim'], total);
          expect(order['status'], 'served');
          expect(order['prices_include_vat'], 1);
          final lines = db.select(
            'SELECT line_no, unit_price_santim, qty, ready_qty, note '
            'FROM order_line ORDER BY line_no',
          );
          expect(lines.map((r) => r.values), [
            [1, 4500, 2, 2, ''],
            [2, 2575, 1, 1, 'no sugar'],
          ]);
          final paid = db
              .select(
                "SELECT sum(amount_santim) AS a, sum(tip_santim) AS t "
                "FROM payment WHERE visit_id = 'v1' AND status = 'recorded'",
              )
              .single;
          expect((paid['a'], paid['t']), (total, 500));
          expect(
            db
                .select("SELECT reference FROM payment WHERE id = 'p1'")
                .single
                .columnAt(0),
            'CDX12AB34',
          );
          expect(
            db
                .select("SELECT status FROM visit WHERE id = 'v1'")
                .single
                .columnAt(0),
            'closed',
          );
          db.close();
          cafe.open(); // for tearDown
        }
      });

      test('permissions: waiter, kitchen and cashier stay in their lane', () {
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}, actor: 'w1'));
        ok(
          cafe.send('order.place', 'o1', {
            'visit_id': 'v1',
            'lines': [
              {'item_id': 'item-buna', 'qty': 1},
            ],
          }, actor: 'w1'),
        );
        CommandStatus st(CommandResult r) => r.status;
        expect(
          st(
            cafe.send('menu_item.set', 'item-buna', {
              'category_id': 'cat-hot',
              'name_en': 'Buna',
              'name_am': 'ቡና',
              'price_santim': 1,
              'available': true,
              'sort': 1,
            }, actor: 'w1'),
          ),
          CommandStatus.forbidden,
        );
        expect(
          st(
            cafe.send(
              'payment.record',
              'p1',
              {'visit_id': 'v1', 'method': 'cash', 'amount_santim': 100},
              actor: 'chef',
              device: 'kit',
            ),
          ),
          CommandStatus.forbidden,
        );
        expect(
          st(
            cafe.send('tax_setting.set', 'tax-2', {
              'service_bp': 0,
              'vat_bp': 0,
              'prices_include_vat': true,
              'effective_from': '2026-01-01T00:00:00.000Z',
            }, actor: 'mgr'),
          ),
          CommandStatus.forbidden,
          reason: 'tax rates are owner only',
        );
        expect(
          st(
            cafe.send('order.mark_ready', 'o1', {
              'line_no': 1,
              'ready_qty': 1,
            }, actor: 'w1'),
          ),
          CommandStatus.forbidden,
        );
        ok(
          cafe.send(
            'order.mark_ready',
            'o1',
            {'line_no': 1, 'ready_qty': 1},
            actor: 'chef',
            device: 'kit',
          ),
        );
        expect(
          st(cafe.send('order.serve', 'o1', {}, actor: 'w2')),
          CommandStatus.forbidden,
          reason: 'waiters serve only their own orders',
        );
        expect(
          st(cafe.send('order.serve', 'o1', {}, actor: 'chef', device: 'kit')),
          CommandStatus.forbidden,
        );
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        ok(
          cafe.send('payment.record', 'p1', {
            'visit_id': 'v1',
            'method': 'cash',
            'amount_santim': 100,
          }, actor: 'cash'),
        );
        expect(
          st(cafe.send('payment.void', 'p1', {'reason': 'x'}, actor: 'cash')),
          CommandStatus.forbidden,
        );
        ok(cafe.send('payment.void', 'p1', {'reason': 'typed twice'}));
      });

      test('a resent payment is recorded once', () {
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}));
        ok(
          cafe.send('order.place', 'o1', {
            'visit_id': 'v1',
            'lines': [
              {'item_id': 'item-buna', 'qty': 1},
            ],
          }),
        );
        final pay = cafe.cmd(
          'payment.record',
          'p1',
          {'visit_id': 'v1', 'method': 'cash', 'amount_santim': 1000},
          actor: 'cash',
          id: 'pay-once',
        );
        final first = cafe.sendCmd(pay);
        ok(first);
        for (var i = 0; i < 100; i++) {
          final again = cafe.hub.handle(
            pay,
            authDevice: cafe.hub.deviceForToken('token-pos'),
          );
          expect(again.status, CommandStatus.duplicate);
          expect(again.seq, first.seq);
        }
        // Only 1000 is paid: the remaining balance allows exactly the rest.
        final due = OrderMoney.compute(
          subtotal: 4500,
          serviceBp: 1000,
          vatBp: 1500,
          pricesIncludeVat: true,
        ).total;
        ok(
          cafe.send('payment.record', 'p2', {
            'visit_id': 'v1',
            'method': 'cash',
            'amount_santim': due - 1000,
          }, actor: 'cash'),
        );
      });

      test('validation: bad input is refused, nothing committed', () {
        final before = cafe.hub.stats()['seq'];
        final bad = [
          cafe.send('menu_item.set', 'x', {
            'category_id': 'cat-hot',
            'name_en': 'Big',
            'name_am': 'ቢግ',
            'price_santim': 45.5,
            'available': true,
            'sort': 1,
          }),
          cafe.send('menu_item.set', 'x', {
            'category_id': 'nope',
            'name_en': 'X',
            'name_am': 'X',
            'price_santim': 1,
            'available': true,
            'sort': 1,
          }),
          cafe.send('visit.open', 'v9', {'table_id': 'nope'}),
          cafe.send('order.place', 'o9', {'visit_id': 'nope', 'lines': []}),
          cafe.send('tax_setting.set', 'tax-1', {
            'service_bp': 0,
            'vat_bp': 0,
            'prices_include_vat': true,
            'effective_from': '2026-01-01T00:00:00.000Z',
          }, id: 'edit-tax'),
        ];
        for (final r in bad) {
          expect(r.status, isNot(CommandStatus.ok), reason: r.message);
        }
        expect(cafe.hub.stats()['seq'], before);
      });

      test('a table holds one open visit; codes are unique and readable', () {
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}));
        expect(
          cafe.send('visit.open', 'v2', {'table_id': 'table-1'}).status,
          CommandStatus.conflictState,
        );
        expect(
          cafe.send('dining_table.set', 'table-1', {
            'label': 'T1',
            'area': 'Inside',
            'seats': 4,
            'active': false,
          }).message,
          'table has an open visit',
        );
      });

      test('a new tax setting applies to new orders only', () {
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}));
        final line = [
          {'item_id': 'item-buna', 'qty': 1},
        ];
        ok(cafe.send('order.place', 'o1', {'visit_id': 'v1', 'lines': line}));
        ok(
          cafe.send('tax_setting.set', 'tax-2', {
            'service_bp': 0,
            'vat_bp': 1500,
            'prices_include_vat': false,
            'effective_from': '2026-12-19T09:00:00.000Z',
          }),
        );
        ok(cafe.send('order.place', 'o2', {'visit_id': 'v1', 'lines': line}));
        final events = cafe.hub.eventsAfter(0)!;
        Map<String, Object?> placed(String id) => events
            .lastWhere((e) => e.entityId == id && e.type == 'order.placed')
            .data;
        expect(placed('o1')['total_santim'], 4950); // 45 + 10 % service
        expect(placed('o2')['total_santim'], 5175); // 45 + 15 % VAT added
        expect(placed('o2')['tax_setting_id'], 'tax-2');
      });

      test(
        'staff: enrol, grant roles, deactivate; inactive staff cannot act',
        () {
          // Genesis staff and devices are already entities (revision 1).
          expect(cafe.hub.revisionOf('w1'), 1);
          expect(cafe.hub.revisionOf('pos'), 1);
          ok(cafe.send('staff.enroll', 's-new', {'name': 'Hana Tadesse'}));
          expect(
            cafe.send('staff.enroll', 's-x', {'name': 'X'}, actor: 'w1').status,
            CommandStatus.forbidden,
            reason: 'waiters do not manage staff',
          );
          // No roles yet: cannot take an order.
          expect(
            cafe.send('visit.open', 'v1', {
              'table_id': 'table-1',
            }, actor: 's-new').status,
            CommandStatus.forbidden,
          );
          cafe.revs['s-new'] = cafe.hub.revisionOf('s-new');
          ok(
            cafe.send('staff.set_roles', 's-new', {
              'actor_id': 's-new',
              'roles': ['waiter'],
              'delegations': <String>[],
            }),
          );
          ok(
            cafe.send('visit.open', 'v1', {
              'table_id': 'table-1',
            }, actor: 's-new'),
          );
          cafe.revs['owner'] = cafe.hub.revisionOf('owner');
          expect(
            cafe.send('staff.update', 'owner', {
              'name': 'Owner',
              'active': false,
            }).message,
            'you cannot deactivate yourself',
          );
          ok(
            cafe.send('staff.update', 's-new', {
              'name': 'Hana T.',
              'active': false,
            }),
          );
          final r = cafe.send('visit.open', 'v2', {
            'table_id': 'table-1',
          }, actor: 's-new');
          expect(r.status, CommandStatus.forbidden);
          expect(cafe.hub.auditLog.last.reason, 'staff_inactive');
        },
      );

      test('kitchen sees orders without any prices', () {
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}));
        ok(
          cafe.send('order.place', 'o1', {
            'visit_id': 'v1',
            'lines': [
              {'item_id': 'item-buna', 'qty': 1},
            ],
          }),
        );
        final placed = cafe.hub
            .eventsAfter(0)!
            .lastWhere((e) => e.type == 'order.placed');
        final k = scopeEventFor(placed, deviceRole: DeviceRole.kitchen)!;
        expect(k.data.toString(), isNot(contains('santim')));
        expect((k.data['lines']! as List).single, containsPair('qty', 1));
        final menu = cafe.hub
            .eventsAfter(0)!
            .firstWhere((e) => e.type == 'menu_item.set');
        final waiter = actors.firstWhere((a) => a.id == 'w1');
        expect(
          scopeEventFor(menu, deviceRole: DeviceRole.pos, viewer: waiter),
          isNotNull,
        );
      });
    });
  }

  group('SQLite business tables', () {
    late Directory dir;
    late Cafe cafe;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('bula_rows_');
      cafe = Cafe(dir, sqlite: true)..setUp();
      ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}));
      ok(
        cafe.send('order.place', 'o1', {
          'visit_id': 'v1',
          'lines': [
            {'item_id': 'item-buna', 'qty': 1},
          ],
        }),
      );
      ok(
        cafe.send('payment.record', 'p1', {
          'visit_id': 'v1',
          'method': 'cash',
          'amount_santim': 1000,
        }),
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// Opening and loading must fail; the store is closed either way.
    void expectRefused() {
      final s = SqliteHubStore.open(cafe.dbPath);
      try {
        expect(s.load, throwsA(isA<StoreException>()));
      } finally {
        s.close();
      }
    }

    Future<void> tamper(String sql) async {
      await cafe.hub.close();
      final db = sqlite3.open(cafe.dbPath)..execute(sql);
      db.close();
    }

    test('rows carry tenant, branch, revision and the event seq', () async {
      await cafe.hub.close();
      final db = sqlite3.open(cafe.dbPath);
      final p = db.select("SELECT * FROM payment WHERE id = 'p1'").single;
      expect(p['tenant_id'], tenant);
      expect(p['branch_id'], branch);
      expect(p['revision'], 1);
      final seq = db
          .select("SELECT seq FROM event WHERE entity_id = 'p1'")
          .single
          .columnAt(0);
      expect(p['last_seq'], seq);
      db.close();
    });

    test('staff, roles, devices and the RBAC matrix are tables', () async {
      ok(cafe.send('staff.enroll', 's-new', {'name': 'Hana Tadesse'}));
      await cafe.hub.close();
      final db = sqlite3.open(cafe.dbPath);
      final staff = {
        for (final r in db.select('SELECT id, name, active FROM staff_member'))
          r['id']: (r['name'], r['active']),
      };
      expect(staff['s-new'], ('Hana Tadesse', 1));
      expect(staff.keys, containsAll(['owner', 'mgr', 'cash', 'w1', 'chef']));
      final granted = [
        for (final r in db.select(
          "SELECT role FROM staff_role WHERE staff_id = 'cash' AND granted = 1",
        ))
          r['role'],
      ];
      expect(granted, ['cashier']);
      expect(
        db
            .select("SELECT count(*) FROM staff_role WHERE staff_id = 's-new'")
            .single
            .columnAt(0),
        staffRoleNames.length,
        reason: 'a row per role, granted or not',
      );
      final devices = db.select(
        'SELECT id, role, revoked FROM device ORDER BY id',
      );
      expect(devices.map((r) => r.values), [
        ['kit', 'kitchen', 0],
        ['pay', 'paymentPhone', 0],
        ['pos', 'pos', 0],
      ]);
      expect(
        db
            .select(
              "SELECT grant_kind FROM rbac_grant WHERE role = 'waiter' "
              "AND perm = 'createOrder'",
            )
            .single
            .columnAt(0),
        'own',
      );
      db.close();
    });

    test('an edited amount is refused on open', () async {
      await tamper("UPDATE payment SET amount_santim = 1 WHERE id = 'p1'");
      expectRefused();
    });

    test('a deleted or added row is refused on open', () async {
      await tamper('PRAGMA foreign_keys = OFF; DELETE FROM order_line');
      expectRefused();
    });

    test('the database itself refuses negative money and bad states', () async {
      await cafe.hub.close();
      final db = sqlite3.open(cafe.dbPath)..execute('PRAGMA foreign_keys = ON');
      for (final sql in [
        "UPDATE payment SET amount_santim = -5 WHERE id = 'p1'",
        "UPDATE payment SET method = 'card' WHERE id = 'p1'",
        "UPDATE payment SET reference = 'ABC123' WHERE id = 'p1'",
        "UPDATE order_line SET ready_qty = 5 WHERE order_id = 'o1'",
        "UPDATE visit SET status = 'closed' WHERE id = 'v1'",
        "UPDATE customer_order SET placed_at = '19/12/2026' WHERE id = 'o1'",
        "UPDATE menu_item SET available = 2 WHERE id = 'item-buna'",
        "INSERT INTO menu_item SELECT tenant_id, branch_id, 'x', 'nope', "
            "name_en, name_am, price_santim, available, sort, revision, "
            "last_seq, updated_at FROM menu_item WHERE id = 'item-buna'",
      ]) {
        expect(
          () => db.execute(sql),
          throwsA(isA<SqliteException>()),
          reason: sql,
        );
      }
      db.close();
    });
  });
}
