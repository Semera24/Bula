import 'package:flutter/foundation.dart' show Listenable;

import 'models.dart';

/// What the screens need from the restaurant, whoever provides it.
///
/// BULA-103 uses `DemoRestaurantStore` (lib/demo/), which keeps everything in
/// memory. Later the hub client (packages/hub_core) implements this same
/// interface, so the approved screens move to real data without redesign.
/// Screens must depend only on this interface, never on lib/demo/.
abstract interface class RestaurantRepository implements Listenable {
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

  BillTotals billFor(String tableId);
  List<PaymentRecord> get payments;
  PaymentRecord startPayment(String tableId, PayMethod method);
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
}
