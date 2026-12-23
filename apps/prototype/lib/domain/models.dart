// Domain types used by the screens. Pure Dart: no Flutter, no demo data.
// Money is always integer santim (1 birr = 100 santim).
import 'dart:math';

enum StaffRole { waiter, cashier, kitchen, owner }

enum TableStatus { free, seated, ordered, ready, billRequested }

/// [cancelled]: the kitchen refused the ticket; it is not on the bill.
enum OrderStatus { newOrder, preparing, ready, served, paid, cancelled }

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

  /// How many of [qty] the kitchen has finished (partial preparation).
  int readyQty = 0;

  /// Kitchen-reported problem with this line, or null.
  IssueReason? issue;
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
    TaxSettings? tax,
    DateTime? placedAt,
  }) : tax = tax ?? TaxSettings.initial,
       placedAt = placedAt ?? DateTime.now();
  final String id;
  final int number;
  final String tableId;
  final String waiterId;
  final List<OrderLine> lines;
  int minutesAgo;
  OrderStatus status;
  final bool fromGuestQr;

  /// When the order was sent. "My day" lists only today's orders, so the
  /// list starts empty every morning.
  DateTime placedAt;

  /// When the kitchen finished it, the waiter served it, the table paid.
  DateTime? readyAt;
  DateTime? servedAt;
  DateTime? paidAt;

  /// Kitchen refused the ticket ([OrderStatus.cancelled]): why and when.
  String? cancelReason;
  DateTime? cancelledAt;

  /// Tax/service rules in force when the order was taken (snapshot), so a
  /// later settings change never rewrites an existing bill.
  final TaxSettings tax;
  int get subtotalSantim => lines.fold(0, (s, l) => s + l.totalSantim);
}

enum IssueReason { outOfStock, wrongItem, returned, other }

/// Restaurant-configured service charge and VAT, effective from a date.
/// Rates are basis points (1000 = 10 %). Not a fiscal configuration: Bula
/// prints no fiscal receipts.
class TaxSettings {
  const TaxSettings({
    required this.serviceBp,
    required this.vatBp,
    required this.pricesIncludeVat,
    required this.effectiveFrom,
  });
  final int serviceBp;
  final int vatBp;
  final bool pricesIncludeVat;
  final DateTime effectiveFrom;

  static final initial = TaxSettings(
    serviceBp: 1000,
    vatBp: 1500,
    pricesIncludeVat: true,
    effectiveFrom: DateTime(2026),
  );

  /// "10" or "7.5" for display.
  static String pct(int bp) =>
      bp % 100 == 0 ? '${bp ~/ 100}' : (bp / 100).toStringAsFixed(1);
}

/// Integer santim, half-up: amount × bp / 10000.
int applyBp(int santim, int bp) => (santim * bp + 5000) ~/ 10000;

/// A bill's money breakdown in integer santim. Each order is priced with its
/// own [TaxSettings] snapshot; [tax] is the snapshot shown (the newest order's).
class BillTotals {
  const BillTotals(
    this.subtotal,
    this.service,
    this.vat,
    this.total, {
    required this.tax,
  });
  final int subtotal;
  final int service;

  /// VAT included in (or added to) the total, depending on [tax].
  final int vat;
  final int total;
  final TaxSettings tax;

  static BillTotals of(List<Order> orders) {
    var sub = 0, service = 0, vat = 0, total = 0;
    var tax = TaxSettings.initial;
    for (final o in orders) {
      final s = o.subtotalSantim;
      final sv = applyBp(s, o.tax.serviceBp);
      final base = s + sv;
      final int v;
      final int t;
      if (o.tax.pricesIncludeVat) {
        // Included share: base × vat / (1 + vat), rounded down.
        v = base * o.tax.vatBp ~/ (10000 + o.tax.vatBp);
        t = base;
      } else {
        v = applyBp(base, o.tax.vatBp);
        t = base + v;
      }
      sub += s;
      service += sv;
      vat += v;
      total += t;
      tax = o.tax;
    }
    return BillTotals(sub, service, vat, total, tax: tax);
  }
}

/// Whole percentages that always add up to 100 (largest-remainder method),
/// so a chart legend never sums to 98 % or 101 %. Empty or all-zero → zeros.
List<int> wholePercents(List<int> values) {
  final total = values.fold(0, (s, v) => s + v);
  if (total <= 0) return [for (final _ in values) 0];
  final floors = [for (final v in values) v * 100 ~/ total];
  final rems = [for (final v in values) v * 100 % total];
  var left = 100 - floors.fold(0, (s, v) => s + v);
  final order = [for (var i = 0; i < values.length; i++) i]
    ..sort((a, b) => rems[b].compareTo(rems[a]));
  for (final i in order) {
    if (left == 0) break;
    floors[i]++;
    left--;
  }
  return floors;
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
    this.tableId,
  });

  /// The table whose open bill this pays (null for older demo history).
  final String? tableId;

  /// The bill it paid is closed.
  bool closed = false;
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

/// What a staff alert is about. Each kind rings its own tone.
enum AlertKind {
  /// Waiter or guest QR sent an order: the kitchen hears it.
  newOrder,

  /// Kitchen finished an order: its waiter hears it.
  foodReady,

  /// Kitchen cannot make a dish: its waiter hears it.
  kitchenIssue,

  /// Waiter asked for the bill: the cashier hears it.
  billRequested,

  /// Cashier closed the bill (receipt done): the table's waiter hears it.
  paid,

  /// Cashier recorded a tip for a waiter: that waiter hears it.
  tipAdded,

  /// Kitchen refused a ticket: its waiter hears it.
  orderRejected,

  /// Someone asked to take food off a bill or give a discount: the owner
  /// hears it, on any screen.
  approvalNeeded,
}

/// A ring for the staff who must act next. In the real app the hub sends
/// these to the right devices over the café network; here the demo store
/// keeps them in memory.
class StaffAlert {
  StaffAlert({
    required this.id,
    required this.kind,
    this.tableId,
    this.orderId,
    this.staffId,
    this.amountSantim,
  });
  final int id;
  final AlertKind kind;

  /// The table it is about; null for a tip.
  final String? tableId;
  final String? orderId;

  /// The tip amount, for [AlertKind.tipAdded].
  final int? amountSantim;

  /// One person (the order's waiter), or null for everyone in the role.
  final String? staffId;
  bool acknowledged = false;

  /// How many times this alert has rung (it repeats until answered).
  int rings = 0;

  /// The role that must act.
  StaffRole get role => switch (kind) {
    AlertKind.newOrder => StaffRole.kitchen,
    AlertKind.foodReady ||
    AlertKind.kitchenIssue ||
    AlertKind.paid ||
    AlertKind.tipAdded ||
    AlertKind.orderRejected => StaffRole.waiter,
    AlertKind.approvalNeeded => StaffRole.owner,
    AlertKind.billRequested => StaffRole.cashier,
  };

  /// Is this alert for [me]? Owners hear an alert while they are on that
  /// role's screen ([route]), so an owner covering the kitchen hears orders.
  bool isFor(StaffMember me, String route) {
    if (acknowledged) return false;
    if (me.role == StaffRole.owner) {
      // A tip is personal: only the waiter who got it hears it.
      if (kind == AlertKind.tipAdded) return false;
      // Approvals are the owner's own work: heard on every screen.
      if (role == StaffRole.owner) return true;
      return route ==
          switch (role) {
            StaffRole.kitchen => '/kitchen',
            StaffRole.waiter => '/waiter',
            StaffRole.cashier => '/cashier',
            StaffRole.owner => '/owner',
          };
    }
    if (me.role != role) return false;
    return staffId == null || staffId == me.id;
  }
}

/// What a bill adjustment does: take order lines off, or a discount.
enum AdjustmentKind { lineVoid, discount }

enum AdjustmentStatus { pending, approved, rejected }

/// Taking food off a bill or giving a discount. One person asks; the owner
/// (or a manager the owner allows) approves. Only approved ones lower the
/// bill. Same rules as the hub's `bill_adjustment` (domain schema v3).
class BillAdjustment {
  BillAdjustment({
    required this.id,
    required this.tableId,
    required this.kind,
    required this.amountSantim,
    required this.reason,
    required this.requestedBy,
    this.orderId,
    this.lineIndex,
    this.qty,
  });
  final int id;
  final String tableId;
  final AdjustmentKind kind;
  final int amountSantim;
  final String reason;
  final String requestedBy;
  final String? orderId;
  final int? lineIndex;
  final int? qty;
  AdjustmentStatus status = AdjustmentStatus.pending;
  String? decidedBy;

  /// The bill it belongs to is closed.
  bool closed = false;
}

/// What [santim] of food on order [o] costs the guest, with the order's own
/// service and VAT snapshot (the hub's `OrderMoney`).
int orderShareSantim(Order o, int santim) {
  final service = applyBp(santim, o.tax.serviceBp);
  final base = santim + service;
  return o.tax.pricesIncludeVat ? base : base + applyBp(base, o.tax.vatBp);
}

/// Why a change did not happen, for the screen to show (hub mode: the hub
/// refused it, or it is not on the hub yet).
class Refusal {
  const Refusal(this.action, this.message);
  final String action;
  final String message;
  @override
  String toString() => '$action: $message';
}

/// One table written at first-run setup.
class SetupTable {
  const SetupTable({
    required this.label,
    required this.area,
    required this.seats,
  });
  final String label;

  /// Area key ('indoor', 'terrace', 'vip') or a name the owner typed.
  final String area;
  final int seats;
}

/// One dish or drink written at first-run setup. [section] is 'drinks' or
/// 'food'.
class SetupItem {
  const SetupItem({
    required this.section,
    required this.name,
    required this.priceSantim,
  });
  final String section;
  final Bilingual name;
  final int priceSantim;
}

/// What the owner chose at first-run setup.
class CafeSetup {
  const CafeSetup({
    required this.name,
    required this.area,
    required this.tables,
    required this.menu,
    required this.tax,
  });
  final String name;
  final String area;
  final List<SetupTable> tables;
  final List<SetupItem> menu;
  final TaxSettings tax;
}

/// A one-time code for one person, to join the café on a phone.
class StaffInvite {
  const StaffInvite({
    required this.staffId,
    required this.staffName,
    required this.code,
    this.hubAddresses = const [],
    this.validFor,
  });
  final String staffId;
  final String staffName;

  /// As shown to the owner ("K7QF-2MXP-9TZD"; the demo: 6 letters).
  final String code;

  /// Where a new phone finds the café hub (hub mode), e.g. "192.168.1.20".
  final List<String> hubAddresses;
  final Duration? validFor;
}

/// What happened when someone typed their code on this phone.
class JoinOutcome {
  const JoinOutcome.joined(String this.staffId, String this.staffName)
    : problem = null;
  const JoinOutcome.failed(String this.problem)
    : staffId = null,
      staffName = null;
  final String? staffId;
  final String? staffName;

  /// A strings.dart key ('joinWrong', 'joinOffline', …) when it failed.
  final String? problem;
  bool get ok => problem == null;
}

/// How this phone reaches the café's records, for the status strip.
enum HubConnection {
  /// Made-up data.
  demo,

  /// This phone is the café hub, and other phones can connect.
  hub,

  /// This phone is the café hub, but other phones cannot connect.
  hubAlone,

  /// Connected to the café hub.
  live,

  /// Trying to reach the café hub.
  connecting,

  /// The café hub cannot be reached (Wi-Fi, or the hub phone is off).
  offline,

  /// The café removed this phone: join again.
  refused,
}

/// The letters a join code uses: no 0/O/1/I/L to misread.
const inviteAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

/// A demo invite code: 6 letters (hub mode uses the hub's 12-letter codes).
String newInviteCode([Random? random]) {
  final r = random ?? Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 6; i++)
      inviteAlphabet.codeUnitAt(r.nextInt(inviteAlphabet.length)),
  ]);
}

/// A hub join code as typed: 12 letters from the clear alphabet, dashes and
/// spaces allowed.
bool isHubJoinCode(String typed) =>
    RegExp(r'^[2-9A-HJKMNP-Z]{12}$')
        .hasMatch(typed.toUpperCase().replaceAll(RegExp(r'[\s\-_.]'), ''));
