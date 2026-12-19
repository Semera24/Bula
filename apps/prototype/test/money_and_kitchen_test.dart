// Review 03: QA-006 (tax snapshot), QA-008 (partial prep, issues),
// QA-011 (percentages), all in integer santim.
import 'package:bula_prototype/demo/demo_store.dart';
import 'package:bula_prototype/domain/models.dart';
import 'package:bula_prototype/screens/admin_security_screens.dart';
import 'package:bula_prototype/widgets/charts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('wholePercents', () {
    test('always sums to 100', () {
      // Naive floor gives 33+33+33 = 99.
      expect(wholePercents([1, 1, 1]), [34, 33, 33]);
      for (final v in const [
        [5130, 2210, 1480, 990, 190],
        [1, 2, 3, 4, 5, 6, 7],
        [999999, 1],
      ]) {
        expect(wholePercents(v).fold(0, (s, x) => s + x), 100, reason: '$v');
      }
    });
    test('empty and zero totals give zeros', () {
      expect(wholePercents([]), isEmpty);
      expect(wholePercents([0, 0]), [0, 0]);
    });
  });

  group('BillTotals', () {
    MenuItem item(int price) {
      final b = DemoRestaurantStore().menu.first;
      return MenuItem(
        id: 'x',
        categoryId: b.categoryId,
        name: b.name,
        description: b.description,
        priceSantim: price,
        art: b.art,
      );
    }

    test('inclusive VAT: total = sub + service, VAT is the included share', () {
      final o = Order(
        id: 'a',
        number: 1,
        tableId: 't',
        waiterId: 'w',
        lines: [OrderLine(item(10000), 2)],
        minutesAgo: 0,
      );
      final b = BillTotals.of([o]);
      expect(b.subtotal, 20000);
      expect(b.service, 2000);
      expect(b.total, 22000);
      expect(b.vat, 22000 * 1500 ~/ 11500); // 2869
    });

    test('exclusive VAT is added on top', () {
      final o = Order(
        id: 'a',
        number: 1,
        tableId: 't',
        waiterId: 'w',
        lines: [OrderLine(item(10000), 1)],
        minutesAgo: 0,
        tax: TaxSettings(
          serviceBp: 500,
          vatBp: 1500,
          pricesIncludeVat: false,
          effectiveFrom: DateTime(2026),
        ),
      );
      final b = BillTotals.of([o]);
      expect(b.service, 500);
      expect(b.vat, 1575);
      expect(b.total, 12075);
    });

    test('a settings change does not rewrite existing orders', () {
      final repo = DemoRestaurantStore();
      final m = repo.menu.first;
      final first = repo.submitOrder(
        tableId: 't1',
        waiterId: 's-abebe',
        lines: [OrderLine(m, 1)],
      );
      final before = repo.billFor('t1');
      repo.setTaxSettings(
        TaxSettings(
          serviceBp: 0,
          vatBp: 1500,
          pricesIncludeVat: true,
          effectiveFrom: DateTime(2026, 12, 19),
        ),
      );
      expect(repo.billFor('t1').total, before.total);
      expect(first.tax.serviceBp, 1000);
      repo.submitOrder(
        tableId: 't1',
        waiterId: 's-abebe',
        lines: [OrderLine(m, 1)],
      );
      // Second order adds its price with no service charge.
      expect(repo.billFor('t1').total, before.total + m.priceSantim);
    });
  });

  test('parsePercentBp avoids floating point and rejects junk', () {
    expect(parsePercentBp('10'), 1000);
    expect(parsePercentBp('7.5'), 750);
    expect(parsePercentBp('7.25'), 725);
    expect(parsePercentBp(' 0 '), 0);
    expect(parsePercentBp('31', maxBp: 3000), isNull);
    expect(parsePercentBp('-1'), isNull);
    expect(parsePercentBp('ten'), isNull);
    expect(parsePercentBp('7.255'), isNull);
  });

  test('compactBirr', () {
    expect(compactBirr(85000), '850');
    expect(compactBirr(1240000), '12k');
    expect(compactBirr(450000), '4.5k');
  });

  group('kitchen', () {
    test('partial preparation, then ready when every portion is done', () {
      final repo = DemoRestaurantStore();
      final m = repo.menu;
      final o = repo.submitOrder(
        tableId: 't1',
        waiterId: 's-abebe',
        lines: [OrderLine(m[0], 2), OrderLine(m[1], 1)],
      );
      repo.markLineReady(o.id, 0); // not preparing yet: ignored
      expect(o.lines[0].readyQty, 0);
      repo.advanceOrder(o.id); // start
      repo.markLineReady(o.id, 0);
      expect(o.lines[0].readyQty, 1);
      expect(o.status, OrderStatus.preparing);
      repo.markLineReady(o.id, 0);
      repo.markLineReady(o.id, 0); // capped at qty
      expect(o.lines[0].readyQty, 2);
      repo.markLineReady(o.id, 1);
      expect(o.status, OrderStatus.ready);
    });

    test('reported issue is stored on the line', () {
      final repo = DemoRestaurantStore();
      final o = repo.submitOrder(
        tableId: 't1',
        waiterId: 's-abebe',
        lines: [OrderLine(repo.menu.first, 1)],
      );
      repo.reportIssue(o.id, 0, IssueReason.outOfStock);
      expect(o.lines.single.issue, IssueReason.outOfStock);
    });
  });
}
