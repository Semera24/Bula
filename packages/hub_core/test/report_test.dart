// The owner's day report (W3) from the hub's own entities.
import 'dart:io';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

import 'support/cafe.dart';

void main() {
  late Directory dir;
  late Cafe cafe;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('bula_report_');
    cafe = Cafe(dir, sqlite: false)..setUp();
    runCafeFlow(cafe);
    runTwoDayFlow(cafe);
  });

  tearDown(() async {
    await cafe.hub.close();
    dir.deleteSync(recursive: true);
  });

  DayReport day(int d) {
    final r = addisDay(2026, 12, d);
    return dayReport(cafe.hub.domainView, r.from, r.to);
  }

  test('Addis days start at 21:00 UTC the evening before', () {
    final r = addisDay(2026, 12, 20);
    expect(r.from, DateTime.utc(2026, 12, 19, 21));
    expect(r.to, DateTime.utc(2026, 12, 20, 21));
    expect(addisDate(DateTime.utc(2026, 12, 19, 20, 59)), '2026-12-19');
    expect(addisDate(DateTime.utc(2026, 12, 19, 21)), '2026-12-20');
  });

  test('19 December: two visits, a voided payment, a waiting discount', () {
    final r = day(19);
    final o3 = cafe.hub.domainView.stateOf('o3')!['total_santim']! as int;
    expect(r.salesSantim, 12733 + 5000);
    expect(r.tipsSantim, 1000 + 500);
    expect(r.byMethod, {'telebirr': 12733, 'cash': 5000});
    expect(r.byMethod.keys.first, 'telebirr', reason: 'largest first');
    expect(r.orderCount, 2);
    expect(r.orderedSantim, 12733 + o3);
    expect(r.averageOrderSantim, (12733 + o3) ~/ 2);
    expect(r.cancelledOrders, 1);
    expect(r.voidedPayments, 1);
    expect(r.voidedSantim, 5000);
    expect(r.discountSantim, 0);
    expect(
      [for (final p in r.payments) p.id],
      ['p2', 'p3', 'p1'],
      reason: 'newest first; same time by id',
    );
    expect(r.payments.first.receivedBy, 'Meron Girma');
    expect(r.payments.first.table, 'T1');
    expect(r.payments.first.voidReason, 'wrong table');
    expect(
      [for (final a in r.adjustments) (a.id, a.status)],
      [('adj2', 'pending'), ('adj1', 'rejected')],
    );
    expect(r.pendingApprovals, 1);
    expect(
      [for (final i in r.topItems) (i.nameEn, i.qty, i.santim)],
      [('Buna', 5, 22500), ('Shai', 1, 2575)],
    );
    expect(r.staff, hasLength(6));
    expect(r.staff.first.name, 'Abebe Kebede');
  });

  test('20 December: after midnight in Addis, still 19 Dec in UTC', () {
    final r = day(20);
    expect(r.salesSantim, 2000);
    expect(r.byMethod, {'telebirr': 2000});
    expect(r.orderCount, 1);
    expect(r.discountSantim, 300);
    expect(
      [for (final a in r.adjustments) (a.id, a.status)],
      [('adj2', 'pending'), ('adj3', 'approved')],
    );
    expect(r.openTables, 1);
    expect(r.kitchenQueue, 2);
  });

  test('a day with nothing: zeros, but waiting approvals still show', () {
    final r = day(18);
    expect(r.salesSantim, 0);
    expect(r.orderCount, 0);
    expect(r.averageOrderSantim, 0);
    expect(r.payments, isEmpty);
    expect(r.byMethod, isEmpty);
    expect([for (final a in r.adjustments) a.id], ['adj2']);
    final json = r.toJson();
    expect(json['sales_santim'], 0);
    expect(json['from'], '2026-12-17T21:00:00.000Z');
  });
}
