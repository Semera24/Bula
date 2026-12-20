// Phase 2 (BULA-201/202/203): kitchen timings and refusal, bill
// adjustments with approval, split and prepaid bills, late paper entry,
// the internal receipt, and restart recovery. Runs on both stores.
import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

import 'support/cafe.dart';

// Menu (support/cafe.dart): buna 45.00, shai 25.75; 10 % service, VAT
// included. One buna on an order = 45.00 + 4.50 = 49.50.
const bunaOrder = 4950;
const shaiOrder = 2833; // 25.75 + 2.575 → 2.58 = 28.33

void main() {
  for (final sqlite in [false, true]) {
    group(sqlite ? 'phase 2 on SQLite' : 'phase 2 on journal', () {
      late Directory dir;
      late Cafe cafe;

      setUp(() {
        dir = Directory.systemTemp.createTempSync('bula_phase2_');
        cafe = Cafe(dir, sqlite: sqlite)..setUp();
        ok(cafe.send('visit.open', 'v1', {'table_id': 'table-1'}, actor: 'w1'));
      });
      tearDown(() async {
        await cafe.hub.close();
        dir.deleteSync(recursive: true);
      });

      Map<String, Object?> state(String id) => cafe.hub.domainView.stateOf(id)!;
      (int, int) balance() => visitBalance(cafe.hub.domainView, 'v1');
      String at(DateTime t) => t.toUtc().toIso8601String();

      void place(String id, List<(String, int)> items, {String? paperAt}) => ok(
        cafe.send('order.place', id, {
          'visit_id': 'v1',
          'lines': [
            for (final (item, qty) in items) {'item_id': item, 'qty': qty},
          ],
          'occurred_at': ?paperAt,
        }, actor: 'w1'),
      );
      void cook(String id, List<(int, int)> lines) {
        for (final (line, qty) in lines) {
          ok(
            cafe.send(
              'order.mark_ready',
              id,
              {'line_no': line, 'ready_qty': qty},
              actor: 'chef',
              device: 'kit',
            ),
          );
        }
      }

      CommandResult pay(String id, String method, int amount, {String? ref}) =>
          cafe.send('payment.record', id, {
            'visit_id': 'v1',
            'method': method,
            'amount_santim': amount,
            'reference': ?ref,
          }, actor: 'cash');

      test('kitchen: start, ready and served times with who did it', () {
        place('o1', [('item-buna', 1)]);
        cafe.now = cafe.now.add(const Duration(minutes: 2));
        ok(cafe.send('order.start', 'o1', {}, actor: 'chef', device: 'kit'));
        expect(
          cafe
              .send('order.start', 'o1', {}, actor: 'chef', device: 'kit')
              .message,
          'order already started',
        );
        cafe.now = cafe.now.add(const Duration(minutes: 9));
        cook('o1', [(1, 1)]);
        cafe.now = cafe.now.add(const Duration(minutes: 1));
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        final o = state('o1');
        expect(o['placed_at'], '2026-12-19T09:00:00.000Z');
        expect(
          (o['started_by'], o['started_at']),
          ('chef', '2026-12-19T09:02:00.000Z'),
        );
        expect(o['ready_at'], '2026-12-19T09:11:00.000Z');
        expect(
          (o['served_by'], o['served_at']),
          ('w1', '2026-12-19T09:12:00.000Z'),
        );
      });

      test('kitchen: the first ready portion also marks the start', () {
        place('o1', [('item-buna', 2)]);
        cafe.now = cafe.now.add(const Duration(minutes: 5));
        cook('o1', [(1, 1)]);
        expect(state('o1')['started_at'], '2026-12-19T09:05:00.000Z');
        expect(state('o1')['ready_at'], isNull);
        cook('o1', [(1, 2)]);
        expect(state('o1')['ready_at'], '2026-12-19T09:05:00.000Z');
        expect(state('o1')['status'], 'ready');
      });

      test('kitchen refuses an order: reason kept, off the bill', () {
        place('o1', [('item-buna', 1)]);
        place('o2', [('item-shai', 1)]);
        expect(balance(), (bunaOrder + shaiOrder, 0));
        expect(
          cafe.send('order.reject', 'o2', {
            'reason': 'out of shai',
          }, actor: 'w1').status,
          CommandStatus.forbidden,
          reason: 'only the kitchen (or a manager) refuses a ticket',
        );
        expect(
          cafe
              .send('order.reject', 'o2', {}, actor: 'chef', device: 'kit')
              .message,
          'reason required',
        );
        ok(
          cafe.send(
            'order.reject',
            'o2',
            {'reason': 'out of shai'},
            actor: 'chef',
            device: 'kit',
          ),
        );
        final o2 = state('o2');
        expect(o2['status'], 'cancelled');
        expect(
          (o2['cancelled_by'], o2['cancel_reason']),
          ('chef', 'out of shai'),
        );
        expect(balance(), (bunaOrder, 0));
        // Ready food is not refused: it goes off the bill by adjustment.
        cook('o1', [(1, 1)]);
        expect(
          cafe
              .send(
                'order.reject',
                'o1',
                {'reason': 'x'},
                actor: 'chef',
                device: 'kit',
              )
              .status,
          CommandStatus.conflictState,
        );
        // A cancelled order does not block closing.
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        ok(pay('p1', 'cash', bunaOrder));
        ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
      });

      test('taking a line off needs approval; pending changes nothing', () {
        place('o1', [('item-buna', 2), ('item-shai', 1)]);
        const total = 2 * 4500 + 2575 + 1158; // 127.33
        expect(balance(), (total, 0));
        ok(
          cafe.send('adjustment.request', 'a1', {
            'visit_id': 'v1',
            'kind': 'line_void',
            'order_id': 'o1',
            'line_no': 2,
            'qty': 1,
            'reason': 'returned: cold',
          }, actor: 'w1'),
        );
        expect(state('a1')['amount_santim'], shaiOrder, reason: 'hub prices');
        expect(state('a1')['status'], 'pending');
        expect(balance(), (total, 0));
        // The same portion cannot be asked for twice.
        expect(
          cafe.send('adjustment.request', 'a2', {
            'visit_id': 'v1',
            'kind': 'line_void',
            'order_id': 'o1',
            'line_no': 2,
            'qty': 1,
            'reason': 'again',
          }, actor: 'w1').status,
          CommandStatus.invalid,
        );
        // Waiter and cashier may not approve; a manager needs delegation.
        for (final who in ['w1', 'cash', 'mgr']) {
          expect(
            cafe.send('adjustment.decide', 'a1', {
              'approve': true,
            }, actor: who).status,
            CommandStatus.forbidden,
            reason: who,
          );
        }
        ok(cafe.send('adjustment.decide', 'a1', {'approve': true}));
        expect(
          (state('a1')['status'], state('a1')['decided_by']),
          ('approved', 'owner'),
        );
        expect(balance(), (total - shaiOrder, 0));
        expect(
          cafe.send('adjustment.decide', 'a1', {'approve': false}).message,
          'adjustment already approved',
        );
      });

      test('four eyes: a manager cannot approve their own request', () {
        ok(
          cafe.sendCmd(
            cafe.cmd('staff.set_roles', 'mgr', {
              'actor_id': 'mgr',
              'roles': ['manager'],
              'delegations': ['approveRefundVoid'],
            }, rev: cafe.hub.revisionOf('mgr')),
          ),
        );
        place('o1', [('item-buna', 2)]);
        ok(
          cafe.send('adjustment.request', 'd1', {
            'visit_id': 'v1',
            'kind': 'discount',
            'amount_santim': 500,
            'reason': 'late food',
          }, actor: 'mgr'),
        );
        expect(
          cafe.send('adjustment.decide', 'd1', {
            'approve': true,
          }, actor: 'mgr').message,
          'someone else must approve your own request',
        );
        // Turning one's own request down is allowed.
        ok(
          cafe.send('adjustment.decide', 'd1', {
            'approve': false,
          }, actor: 'mgr'),
        );
        // A waiter's request: the delegated manager approves it.
        ok(
          cafe.send('adjustment.request', 'd2', {
            'visit_id': 'v1',
            'kind': 'discount',
            'amount_santim': 500,
            'reason': 'late food',
          }, actor: 'w1'),
        );
        ok(
          cafe.send('adjustment.decide', 'd2', {'approve': true}, actor: 'mgr'),
        );
        expect(balance(), (2 * bunaOrder - 500, 0));
        // The owner may approve their own.
        ok(
          cafe.send('adjustment.request', 'd3', {
            'visit_id': 'v1',
            'kind': 'discount',
            'amount_santim': 100,
            'reason': 'owner',
          }),
        );
        ok(cafe.send('adjustment.decide', 'd3', {'approve': true}));
      });

      test('adjustments cannot go below what is already paid', () {
        place('o1', [('item-buna', 1)]);
        ok(pay('p1', 'cash', 4000));
        expect(
          cafe.send('adjustment.request', 'd1', {
            'visit_id': 'v1',
            'kind': 'discount',
            'amount_santim': 951,
            'reason': 'too much',
          }, actor: 'w1').message,
          'more than the open balance 950',
        );
        ok(
          cafe.send('adjustment.request', 'd2', {
            'visit_id': 'v1',
            'kind': 'discount',
            'amount_santim': 950,
            'reason': 'rest free',
          }, actor: 'w1'),
        );
        // A pending adjustment blocks closing until someone decides.
        cook('o1', [(1, 1)]);
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        expect(
          cafe.send('visit.close', 'v1', {}, actor: 'cash').message,
          'an adjustment is waiting for approval',
        );
        ok(cafe.send('adjustment.decide', 'd2', {'approve': true}));
        expect(balance(), (4000, 4000));
        ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
      });

      test('split bill: two payments, two methods, then closed', () {
        place('o1', [('item-buna', 2), ('item-shai', 1)]);
        const total = 12733;
        ok(pay('p1', 'cash', 5000));
        ok(pay('p2', 'telebirr', total - 5000, ref: 'TB7781230'));
        expect(balance(), (total, total));
        expect(pay('p3', 'cash', 1).message, 'more than the open balance 0');
        cook('o1', [(1, 2), (2, 1)]);
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
      });

      test('prepaid, then more food: the new order is still owed', () {
        place('o1', [('item-buna', 1)]);
        ok(pay('p1', 'cash', bunaOrder));
        place('o2', [('item-shai', 1)]);
        expect(balance(), (bunaOrder + shaiOrder, bunaOrder));
        cook('o1', [(1, 1)]);
        cook('o2', [(1, 1)]);
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        ok(cafe.send('order.serve', 'o2', {}, actor: 'w1'));
        expect(
          cafe.send('visit.close', 'v1', {}, actor: 'cash').message,
          'bill not settled: due ${bunaOrder + shaiOrder}, paid $bunaOrder',
        );
        ok(pay('p2', 'cash', shaiOrder));
        ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
      });

      test('outage: paper orders and payments typed in later', () {
        cafe.now = DateTime.utc(2026, 12, 19, 14);
        final paper = at(DateTime.utc(2026, 12, 19, 11, 30));
        place('o1', [('item-buna', 1)], paperAt: paper);
        expect(state('o1')['placed_at'], paper);
        expect(state('o1')['entered_late_at'], '2026-12-19T14:00:00.000Z');
        ok(
          cafe.send('payment.record', 'p1', {
            'visit_id': 'v1',
            'method': 'cash',
            'amount_santim': bunaOrder,
            'occurred_at': at(DateTime.utc(2026, 12, 19, 12)),
          }, actor: 'cash'),
        );
        expect(state('p1')['received_at'], '2026-12-19T12:00:00.000Z');
        expect(state('p1')['entered_late_at'], '2026-12-19T14:00:00.000Z');
        // Not from the future, not older than 48 hours.
        for (final bad in [
          at(DateTime.utc(2026, 12, 19, 15)),
          at(DateTime.utc(2026, 12, 17, 13)),
          '2026-12-19 11:00',
        ]) {
          expect(
            cafe.send('order.place', 'bad', {
              'visit_id': 'v1',
              'lines': [
                {'item_id': 'item-buna', 'qty': 1},
              ],
              'occurred_at': bad,
            }, actor: 'w1').status,
            CommandStatus.invalid,
            reason: bad,
          );
        }
        // Normal orders have no late-entry time.
        place('o2', [('item-shai', 1)]);
        expect(state('o2')['entered_late_at'], isNull);
      });

      test('receipt: matches the hub balance and says it is not fiscal', () {
        place('o1', [('item-buna', 2), ('item-shai', 1)]);
        place('o2', [('item-buna', 1)]);
        ok(
          cafe.send(
            'order.reject',
            'o2',
            {'reason': 'closed kitchen'},
            actor: 'chef',
            device: 'kit',
          ),
        );
        ok(
          cafe.send('adjustment.request', 'a1', {
            'visit_id': 'v1',
            'kind': 'line_void',
            'order_id': 'o1',
            'line_no': 2,
            'qty': 1,
            'reason': 'cold',
          }, actor: 'w1'),
        );
        ok(cafe.send('adjustment.decide', 'a1', {'approve': true}));
        ok(pay('p1', 'telebirr', 5000, ref: 'TB5550001'));
        final r = visitReceipt(cafe.hub.domainView, 'v1');
        expect(r.tableLabel, 'T1');
        expect(r.lines.map((l) => (l.nameEn, l.qty)), [
          ('Buna', 2),
          ('Shai', 1),
        ], reason: 'refused order left out');
        expect(r.subtotalSantim, 2 * 4500 + 2575);
        expect(r.adjustments.single.label, '1× Shai');
        expect(r.dueSantim, 12733 - shaiOrder);
        expect((r.dueSantim, r.paidSantim), balance());
        expect(r.balanceSantim, 12733 - shaiOrder - 5000);
        final text = receiptText(r, cafeName: 'Selam Café');
        expect(text, contains('Removed: 1× Shai'));
        expect(text, contains('Not a fiscal'));
        expect(text, contains('99.00')); // 2 × 45.00 buna... and the total
        for (final line in text.split('\n')) {
          expect(line.length, lessThanOrEqualTo(32), reason: line);
        }
        final am = receiptText(r, lang: 'am');
        expect(am, contains('ቡና'));
        expect(am, contains('የግብር ደረሰኝ'));
      });

      test('restart keeps every committed step and the same balance', () async {
        place('o1', [('item-buna', 2), ('item-shai', 1)]);
        ok(cafe.send('order.start', 'o1', {}, actor: 'chef', device: 'kit'));
        ok(
          cafe.send('adjustment.request', 'a1', {
            'visit_id': 'v1',
            'kind': 'discount',
            'amount_santim': 733,
            'reason': 'round down',
          }, actor: 'w1'),
        );
        ok(cafe.send('adjustment.decide', 'a1', {'approve': true}));
        ok(pay('p1', 'cash', 6000));
        final before = (balance(), state('o1')['started_at']);
        await cafe.reopen();
        expect((balance(), state('o1')['started_at']), before);
        expect(state('a1')['status'], 'approved');
        // Work continues after the restart.
        ok(pay('p2', 'cash', 12000 - 6000));
        cook('o1', [(1, 2), (2, 1)]);
        ok(cafe.send('order.serve', 'o1', {}, actor: 'w1'));
        ok(cafe.send('visit.close', 'v1', {}, actor: 'cash'));
      });
    });
  }
}
