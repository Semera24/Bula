// Domain types used by the screens. Pure Dart: no Flutter, no demo data.
// Money is always integer santim (1 birr = 100 santim).

enum StaffRole { waiter, cashier, kitchen, owner }

enum TableStatus { free, seated, ordered, ready, billRequested }

enum OrderStatus { newOrder, preparing, ready, served, paid }

enum PayMethod { telebirr, cbeBirr, cbeTransfer, mpesa, cash }

enum MatchState { matched, waiting, needsReview }

class Bilingual {
  const Bilingual(this.en, this.am);
  final String en;
  final String am;
  String of(String lang) => lang == 'am' ? am : en;
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.name,
    required this.role,
    required this.initials,
    required this.colorValue,
  });
  final String id;
  final Bilingual name;
  final StaffRole role;
  final String initials;
  final int colorValue;
}

class MenuCategory {
  const MenuCategory(this.id, this.name);
  final String id;
  final Bilingual name;
}

/// What the placeholder food art draws until real photos are approved.
enum DishArt {
  shiro,
  doroWat,
  kitfo,
  tibs,
  beyaynetu,
  firfir,
  ful,
  pasta,
  coffee,
  macchiato,
  tea,
  juice,
  tej,
  water,
}

class MenuItem {
  const MenuItem({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.description,
    required this.priceSantim,
    required this.art,
    this.fasting = false,
    this.spicy = false,
    this.popular = false,
    this.available = true,
    this.prepMinutes = 10,
  });
  final String id;
  final String categoryId;
  final Bilingual name;
  final Bilingual description;
  final int priceSantim;
  final DishArt art;
  final bool fasting;
  final bool spicy;
  final bool popular;
  final bool available;
  final int prepMinutes;

  MenuItem copyWith({int? priceSantim, bool? available}) => MenuItem(
    id: id,
    categoryId: categoryId,
    name: name,
    description: description,
    priceSantim: priceSantim ?? this.priceSantim,
    art: art,
    fasting: fasting,
    spicy: spicy,
    popular: popular,
    available: available ?? this.available,
    prepMinutes: prepMinutes,
  );
}

class DiningTable {
  DiningTable({
    required this.id,
    required this.label,
    required this.area,
    required this.seats,
    this.status = TableStatus.free,
    this.guests = 0,
    this.waiterId,
    this.seatedMinutesAgo = 0,
  });
  final String id;
  final String label;
  final String area;
  final int seats;
  TableStatus status;
  int guests;
  String? waiterId;
  int seatedMinutesAgo;
}

class OrderLine {
  OrderLine(this.item, this.qty, {this.note = ''});
  final MenuItem item;
  int qty;
  String note;
  int get totalSantim => item.priceSantim * qty;
}

class Order {
  Order({
    required this.id,
    required this.number,
    required this.tableId,
    required this.waiterId,
    required this.lines,
    required this.minutesAgo,
    this.status = OrderStatus.newOrder,
    this.fromGuestQr = false,
  });
  final String id;
  final int number;
  final String tableId;
  final String waiterId;
  final List<OrderLine> lines;
  int minutesAgo;
  OrderStatus status;
  final bool fromGuestQr;
  int get subtotalSantim => lines.fold(0, (s, l) => s + l.totalSantim);
}

/// A bill's money breakdown. Prices are VAT-inclusive (15 %); VAT is shown
/// as the included share, rounded down to the santim.
class BillTotals {
  const BillTotals(this.subtotal, this.service, this.vatIncluded, this.total);
  final int subtotal;
  final int service;
  final int vatIncluded;
  final int total;
}

class PaymentRecord {
  PaymentRecord({
    required this.id,
    required this.method,
    required this.amountSantim,
    required this.reference,
    required this.tableLabel,
    required this.minutesAgo,
    required this.state,
  });
  final String id;
  final PayMethod method;
  final int amountSantim;
  final String reference; // synthetic demo reference, never a real one
  final String tableLabel;
  final int minutesAgo;
  MatchState state;
}

class TipEntry {
  TipEntry(
    this.waiterId,
    this.cashSantim,
    this.digitalSantim, {
    this.paidOut = false,
  });
  final String waiterId;
  int cashSantim;
  int digitalSantim;
  bool paidOut;
  int get totalSantim => cashSantim + digitalSantim;
}

class StockItem {
  StockItem({
    required this.id,
    required this.name,
    required this.unit,
    required this.onHand,
    required this.par,
  });
  final String id;
  final Bilingual name;
  final Bilingual unit;
  double onHand;
  final double par;
  double get level => (onHand / par).clamp(0, 1).toDouble();
  bool get low => onHand < par * 0.3;
}

class Expense {
  Expense({
    required this.id,
    required this.category,
    required this.supplier,
    required this.amountSantim,
    required this.method,
    required this.daysAgo,
  });
  final String id;
  final Bilingual category;
  final String supplier;
  final int amountSantim;
  final PayMethod method;
  final int daysAgo;
}

String formatBirr(int santim, {bool withUnit = true}) {
  final birr = santim ~/ 100;
  final cents = (santim % 100).abs();
  final s = birr.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  final sign = santim < 0 ? '-' : '';
  final c = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  return withUnit ? '$sign${b.toString()}$c ETB' : '$sign${b.toString()}$c';
}

/// Stock quantity for display: "46", "2.5".
String formatQty(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Outcome of a PIN check.
class PinResult {
  const PinResult.ok() : ok = true, attemptsLeft = null, lockedFor = null;
  const PinResult.wrong(int left)
    : ok = false,
      attemptsLeft = left,
      lockedFor = null;
  const PinResult.locked(Duration d)
    : ok = false,
      attemptsLeft = null,
      lockedFor = d;
  final bool ok;
  final int? attemptsLeft;
  final Duration? lockedFor;
}
