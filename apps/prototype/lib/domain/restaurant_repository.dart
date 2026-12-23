import 'package:flutter/foundation.dart' show Listenable;

import 'models.dart';

/// What the screens need from the restaurant, whoever provides it.
///
/// BULA-103 uses `DemoRestaurantStore` (lib/demo/), which keeps everything in
/// memory. Later the hub client (packages/hub_core) implements this same
/// interface, so the approved screens move to real data without redesign.
/// Screens must depend only on this interface, never on lib/demo/.
abstract interface class RestaurantRepository implements Listenable {
  /// Made-up café data (the demo). Only then may screens add sample figures
  /// to make the demo look lived-in; real data is shown as it is.
  bool get isDemo;

  String get restaurantName;
  Bilingual get restaurantArea;

  List<StaffMember> get staff;
  StaffMember? staffById(String id);

  /// Checks a staff PIN with attempt limiting (5 wrong → locked 30 s).
  PinResult checkPin(String staffId, String pin, {DateTime? now});

  List<MenuCategory> get categories;
  List<MenuItem> get menu;
  void setItemAvailable(String itemId, bool available);
  void setItemPrice(String itemId, int priceSantim);

  List<DiningTable> get tables;
  List<String> get areas;
  DiningTable tableById(String id);
  void seatTable(String tableId, int guests, String waiterId);
  void requestBill(String tableId);

  List<Order> get orders;
  List<Order> ordersForTable(String tableId);
  Order submitOrder({
    required String tableId,
    required String waiterId,
    required List<OrderLine> lines,
    bool fromGuestQr = false,
  });
  void advanceOrder(String orderId);

  /// Kitchen finished one more portion of a line (partial preparation).
  /// When every line is fully ready the order becomes ready.
  void markLineReady(String orderId, int lineIndex);

  /// Kitchen reports a problem with a line; the waiter and owner see it.
  void reportIssue(String orderId, int lineIndex, IssueReason reason);

  /// Service/VAT rules applied to new orders. Owner only (enforced by the
  /// route guard here and by the hub's paymentAccountSettings later).
  TaxSettings get taxSettings;
  void setTaxSettings(TaxSettings s);

  /// Kitchen refuses a ticket that is not ready yet; it leaves the bill and
  /// the waiter is told.
  void rejectOrder(String orderId, String reason);

  /// Orders as ordered (service and VAT included), before adjustments.
  BillTotals billFor(String tableId);

  /// Adjustments on the table's open bill (pending, approved, rejected).
  List<BillAdjustment> adjustmentsFor(String tableId);

  /// Pending adjustments on any open bill (the owner's approval list).
  List<BillAdjustment> get pendingAdjustments;

  /// Asks to take [qty] of an order line off the bill, or for a discount
  /// of [amountSantim]. The owner's own request is approved at once.
  /// Null when refused: more than the open balance, or more portions than
  /// are left on the line.
  BillAdjustment? requestAdjustment({
    required String tableId,
    required AdjustmentKind kind,
    required String reason,
    required String requestedBy,
    String? orderId,
    int? lineIndex,
    int qty = 1,
    int amountSantim = 0,
  });

  /// Owner approves or turns down a pending adjustment. False when it can
  /// no longer be approved (the bill was paid down below it).
  bool decideAdjustment(int id, {required bool approve, required String by});

  /// What the open bill owes: orders less approved adjustments.
  int dueFor(String tableId);

  /// Confirmed payments on the open bill.
  int paidFor(String tableId);

  List<PaymentRecord> get payments;

  /// Pays [amountSantim] of the open balance (default: all of it). Several
  /// payments, any methods, can share one bill. The table closes when the
  /// balance reaches zero.
  PaymentRecord startPayment(
    String tableId,
    PayMethod method, {
    int? amountSantim,
  });
  void confirmPayment(String paymentId);
  void resolvePayment(String paymentId);

  List<TipEntry> get tips;
  void addTip(String waiterId, int santim, {required bool digital});
  void payOutTip(String waiterId);

  List<StockItem> get stock;
  void receiveStock(String stockId, double qty);
  List<Expense> get expenses;
  void addExpense(Expense e);

  /// Sales per opening hour today, 08:00 onwards (index 0 = 08:00).
  List<int> get hourlySalesSantim;

  /// Rings for the staff who must act next: new order (kitchen), food ready
  /// or kitchen problem (the order's waiter), bill requested (cashier).
  /// An alert ends when someone answers it, or when the work it asks for is
  /// done (order started, served, table paid).
  List<StaffAlert> get alerts;
  void acknowledgeAlert(int id);

  /// Changes that did not happen, newest last, for the app to show. The demo
  /// never refuses; the hub refuses what its rules forbid (D-42).
  List<Refusal> get refusals;

  /// True while the café has no tables, menu or tax setting yet (hub mode,
  /// before first-run setup is finished). The demo is always set up.
  bool get needsSetup;

  /// Writes the owner's first-run choices (tables, menu, tax, name). Sent in
  /// the signed-in owner's name. The demo ignores it.
  void completeSetup(CafeSetup setup);

  /// Adds a person with [role] and makes them a one-time code to join on
  /// their phone. Null when refused (the reason is in [refusals]). Hub mode:
  /// on the café hub phone only.
  StaffInvite? addStaff(String name, StaffRole role);

  /// A new code for someone already on the team (a new phone, or they
  /// forgot their PIN). Null when refused.
  StaffInvite? newInvite(String staffId);

  /// Someone types the code they were given, on this phone, and chooses a
  /// PIN. The PIN stays on this phone (D-42).
  Future<JoinOutcome> joinHere(String code, String pin);

  /// How this phone reaches the café's records.
  HubConnection get connection;
}
