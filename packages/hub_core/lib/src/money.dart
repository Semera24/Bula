/// Money rules shared by the hub, the cloud and the apps. Integer santim
/// only (1 birr = 100 santim); rates are basis points (1500 = 15 %).
library;

/// [santim] × [bp] / 10000, rounded half up. Both must be >= 0.
int applyBp(int santim, int bp) {
  if (santim < 0 || bp < 0) throw ArgumentError('negative money or rate');
  return (santim * bp + 5000) ~/ 10000;
}

/// The money breakdown of one order, priced with the tax settings in force
/// when it was placed (a snapshot: later settings never rewrite it).
///
/// Service charge is applied to the subtotal. VAT is then either the share
/// already included in (subtotal + service), rounded down, or added on top,
/// rounded half up. Same rule as the prototype's `BillTotals`.
class OrderMoney {
  const OrderMoney({
    required this.subtotal,
    required this.service,
    required this.vat,
    required this.total,
  });

  factory OrderMoney.compute({
    required int subtotal,
    required int serviceBp,
    required int vatBp,
    required bool pricesIncludeVat,
  }) {
    final service = applyBp(subtotal, serviceBp);
    final base = subtotal + service;
    if (pricesIncludeVat) {
      return OrderMoney(
        subtotal: subtotal,
        service: service,
        vat: base * vatBp ~/ (10000 + vatBp),
        total: base,
      );
    }
    final vat = applyBp(base, vatBp);
    return OrderMoney(
      subtotal: subtotal,
      service: service,
      vat: vat,
      total: base + vat,
    );
  }

  final int subtotal;
  final int service;

  /// VAT included in, or added to, [total].
  final int vat;
  final int total;
}
