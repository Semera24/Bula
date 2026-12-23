// DEMO ONLY: in-memory implementation of RestaurantRepository for the
// BULA-103 prototype. No persistence, no network, no real payments. The real
// implementation will talk to the hub (packages/hub_core).
import 'package:flutter/foundation.dart';

import '../domain/models.dart';
import '../domain/restaurant_repository.dart';
import 'demo_data.dart';

class DemoRestaurantStore extends ChangeNotifier
    implements RestaurantRepository {
  DemoRestaurantStore() {
    _seed();
  }

  final List<MenuItem> _menu = [...demoMenu];
  final List<DiningTable> _tables = demoTables();
  final List<Order> _orders = [];
  final List<PaymentRecord> _payments = [];
  final List<StockItem> _stock = demoStock();
  final List<Expense> _expenses = demoExpenses();
  final List<TipEntry> _tips = [
    TipEntry('s-abebe', 18000, 26500),
    TipEntry('s-hirut', 9500, 31000),
    TipEntry('s-dawit', 12000, 8000),
  ];
  int _orderNo = 140;
  int _ref = 0;
  final List<StaffAlert> _alerts = [];
  int _alertId = 0;

  void _alert(
    AlertKind kind,
    String? tableId, {
    String? orderId,
    String? staffId,
    int? amountSantim,
  }) => _alerts.add(
    StaffAlert(
      id: ++_alertId,
      kind: kind,
      tableId: tableId,
      orderId: orderId,
      staffId: staffId,
      amountSantim: amountSantim,
    ),
  );

  /// The work an alert asked for is done: it stops ringing.
  void _settle(bool Function(StaffAlert a) done) {
    for (final a in _alerts) {
      if (!a.acknowledged && done(a)) a.acknowledged = true;
    }
  }

  @override
  List<StaffAlert> get alerts => _alerts;

  @override
  void acknowledgeAlert(int id) {
    for (final a in _alerts) {
      if (a.id == id) a.acknowledged = true;
    }
    notifyListeners();
  }

  @override
  bool get isDemo => true;

  // The demo never refuses and is always set up.
  @override
  List<Refusal> get refusals => const [];
  @override
  bool get needsSetup => false;
  @override
  void completeSetup(CafeSetup setup) {}

  // The demo shows a code but keeps nothing (no real accounts).
  @override
  StaffInvite? addStaff(String name, StaffRole role) => StaffInvite(
    staffId: 'demo-new',
    staffName: name.trim(),
    code: newInviteCode(),
  );

  @override
  StaffInvite? newInvite(String staffId) {
    final s = staffById(staffId);
    return s == null
        ? null
        : StaffInvite(
            staffId: s.id,
            staffName: s.name.en,
            code: newInviteCode(),
          );
  }

  @override
  Future<JoinOutcome> joinHere(String code, String pin) async =>
      const JoinOutcome.joined('demo-new', '');

  @override
  HubConnection get connection => HubConnection.demo;

  MenuItem _item(String id) => _menu.firstWhere((m) => m.id == id);

  void _seed() {
    void seat(
      String t,
      int guests,
      String w,
      int mins,
      List<(String, int)> items,
      OrderStatus st,
    ) {
      seatTable(t, guests, w, notify: false);
      final table = tableById(t)..seatedMinutesAgo = mins;
      final o = submitOrder(
        tableId: t,
        waiterId: w,
        lines: [for (final (id, q) in items) OrderLine(_item(id), q)],
        notify: false,
      );
      // Demo history: placed [mins] ago, but never before today's opening,
      // so "My day" shows the seeded orders whatever the time.
      final now = DateTime.now();
      final opened = DateTime(now.year, now.month, now.day);
      final at = now.subtract(Duration(minutes: mins - 2));
      o
        ..status = st
        ..minutesAgo = mins - 2
        ..placedAt = at.isBefore(opened) ? opened : at;
      if (st == OrderStatus.ready || st == OrderStatus.served) {
        o.readyAt = o.placedAt.add(const Duration(minutes: 12));
        if (o.readyAt!.isAfter(now)) o.readyAt = now;
      }
      if (st == OrderStatus.served) o.servedAt = o.readyAt;
      table.status = switch (st) {
        OrderStatus.ready => TableStatus.ready,
        _ => TableStatus.ordered,
      };
    }

    seat('t2', 3, 's-abebe', 34, [
      ('m-doro', 1),
      ('m-kitfo', 1),
      ('m-spris', 2),
    ], OrderStatus.served);
    seat('t4', 2, 's-hirut', 18, [
      ('m-beyaynetu', 2),
      ('m-buna', 2),
    ], OrderStatus.preparing);
    seat('t5', 2, 's-abebe', 12, [
      ('m-tibs', 2),
      ('m-shiro', 1),
      ('m-ambo', 3),
    ], OrderStatus.newOrder);
    seat('t9', 2, 's-dawit', 25, [
      ('m-ful', 2),
      ('m-macchiato', 2),
    ], OrderStatus.ready);
    seat('v1', 6, 's-hirut', 41, [
      ('m-kitfo', 3),
      ('m-doro', 2),
      ('m-tej', 4),
    ], OrderStatus.served);
    tableById('v1').status = TableStatus.billRequested;
    tableById('t2').status = TableStatus.ordered;
    seatTable('t11', 2, 's-dawit', notify: false);
    final guest = submitOrder(
      tableId: 't11',
      waiterId: 's-dawit',
      lines: [OrderLine(_item('m-shiro'), 1), OrderLine(_item('m-shai'), 2)],
      fromGuestQr: true,
      notify: false,
    );
    guest.minutesAgo = 3;

    _payments.addAll([
      _pay(PayMethod.telebirr, 156000, 'T3', 72, MatchState.matched),
      _pay(PayMethod.cbeBirr, 92000, 'T7', 58, MatchState.matched),
      _pay(PayMethod.cash, 48000, 'T1', 51, MatchState.matched),
      _pay(PayMethod.cbeTransfer, 214500, 'VIP 2', 37, MatchState.needsReview),
      _pay(PayMethod.telebirr, 61000, 'T12', 22, MatchState.matched),
      _pay(PayMethod.mpesa, 38500, 'T6', 9, MatchState.matched),
    ]);
  }

  PaymentRecord _pay(
    PayMethod m,
    int amount,
    String table,
    int mins,
    MatchState st, {
    String? tableId,
  }) {
    _ref++;
    final code = switch (m) {
      PayMethod.telebirr => 'TB',
      PayMethod.cbeBirr => 'CB',
      PayMethod.cbeTransfer => 'FT',
      PayMethod.mpesa => 'MP',
      PayMethod.cash => 'CASH',
    };
    return PaymentRecord(
      id: 'p$_ref',
      method: m,
      amountSantim: amount,
      reference:
          'DEMO-$code-${(48211 + _ref * 7919).toRadixString(36).toUpperCase()}',
      tableLabel: table,
      minutesAgo: mins,
      state: st,
      tableId: tableId,
    );
  }

  @override
  String get restaurantName => demoRestaurantName;
  @override
  Bilingual get restaurantArea => demoArea;

  @override
  List<StaffMember> get staff => demoStaff;
  @override
  StaffMember? staffById(String id) {
    for (final s in demoStaff) {
      if (s.id == id) return s;
    }
    return null;
  }

  final Map<String, int> _pinFailures = {};
  final Map<String, DateTime> _pinLockedUntil = {};
  static const _maxPinFailures = 5;
  static const _pinLock = Duration(seconds: 30);

  @override
  PinResult checkPin(String staffId, String pin, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final until = _pinLockedUntil[staffId];
    if (until != null && t.isBefore(until)) {
      return PinResult.locked(until.difference(t));
    }
    if (demoPins[staffId] == pin) {
      _pinFailures.remove(staffId);
      _pinLockedUntil.remove(staffId);
      return const PinResult.ok();
    }
    final n = (_pinFailures[staffId] ?? 0) + 1;
    if (n >= _maxPinFailures) {
      _pinFailures.remove(staffId);
      _pinLockedUntil[staffId] = t.add(_pinLock);
      return PinResult.locked(_pinLock);
    }
    _pinFailures[staffId] = n;
    return PinResult.wrong(_maxPinFailures - n);
  }

  @override
  List<MenuCategory> get categories => demoCategories;
  @override
  List<MenuItem> get menu => List.unmodifiable(_menu);

  @override
  void setItemAvailable(String itemId, bool available) {
    final i = _menu.indexWhere((m) => m.id == itemId);
    _menu[i] = _menu[i].copyWith(available: available);
    notifyListeners();
  }

  @override
  void setItemPrice(String itemId, int priceSantim) {
    final i = _menu.indexWhere((m) => m.id == itemId);
    _menu[i] = _menu[i].copyWith(priceSantim: priceSantim);
    notifyListeners();
  }

  @override
  List<DiningTable> get tables => _tables;
  @override
  List<String> get areas => const ['indoor', 'terrace', 'vip'];
  @override
  DiningTable tableById(String id) => _tables.firstWhere((t) => t.id == id);

  @override
  void seatTable(
    String tableId,
    int guests,
    String waiterId, {
    bool notify = true,
  }) {
    tableById(tableId)
      ..status = TableStatus.seated
      ..guests = guests
      ..waiterId = waiterId
      ..seatedMinutesAgo = 0;
    if (notify) notifyListeners();
  }

  @override
  void requestBill(String tableId) {
    final t = tableById(tableId);
    if (t.status != TableStatus.billRequested) {
      _alert(AlertKind.billRequested, tableId);
    }
    t.status = TableStatus.billRequested;
    notifyListeners();
  }

  @override
  List<Order> get orders => _orders;
  @override
  List<Order> ordersForTable(String tableId) => [
    for (final o in _orders)
      if (o.tableId == tableId &&
          o.status != OrderStatus.paid &&
          o.status != OrderStatus.cancelled)
        o,
  ];

  @override
  Order submitOrder({
    required String tableId,
    required String waiterId,
    required List<OrderLine> lines,
    bool fromGuestQr = false,
    bool notify = true,
  }) {
    final o = Order(
      id: 'o${++_orderNo}',
      number: _orderNo,
      tableId: tableId,
      waiterId: waiterId,
      lines: lines,
      minutesAgo: 0,
      fromGuestQr: fromGuestQr,
      tax: _tax,
    );
    _orders.add(o);
    final t = tableById(tableId);
    if (t.status == TableStatus.free) {
      t
        ..guests = 2
        ..waiterId = waiterId;
    }
    t.status = TableStatus.ordered;
    if (notify) {
      _alert(AlertKind.newOrder, tableId, orderId: o.id);
      notifyListeners();
    }
    return o;
  }

  @override
  void advanceOrder(String orderId) {
    final o = _orders.firstWhere((x) => x.id == orderId);
    o.status = switch (o.status) {
      OrderStatus.newOrder => OrderStatus.preparing,
      OrderStatus.preparing => OrderStatus.ready,
      OrderStatus.ready => OrderStatus.served,
      OrderStatus.served => OrderStatus.served,
      OrderStatus.paid => OrderStatus.paid,
      OrderStatus.cancelled => OrderStatus.cancelled,
    };
    if (o.status == OrderStatus.served) o.servedAt ??= DateTime.now();
    if (o.status == OrderStatus.ready) {
      o.readyAt = DateTime.now();
      for (final l in o.lines) {
        l.readyQty = l.qty;
      }
      _alert(
        AlertKind.foodReady,
        o.tableId,
        orderId: o.id,
        staffId: o.waiterId,
      );
    }
    // Kitchen started it: the new-order ring stops. Served: so does ready.
    _settle(
      (a) =>
          a.orderId == o.id &&
          switch (a.kind) {
            AlertKind.newOrder => o.status != OrderStatus.newOrder,
            AlertKind.foodReady => o.status == OrderStatus.served,
            _ => false,
          },
    );
    final t = tableById(o.tableId);
    if (t.status != TableStatus.billRequested) {
      final open = ordersForTable(t.id);
      t.status = open.any((x) => x.status == OrderStatus.ready)
          ? TableStatus.ready
          : TableStatus.ordered;
    }
    notifyListeners();
  }

  @override
  BillTotals billFor(String tableId) => BillTotals.of(ordersForTable(tableId));

  @override
  void rejectOrder(String orderId, String reason) {
    final o = _orders.firstWhere((x) => x.id == orderId);
    if (o.status != OrderStatus.newOrder && o.status != OrderStatus.preparing) {
      return;
    }
    o
      ..status = OrderStatus.cancelled
      ..cancelReason = reason
      ..cancelledAt = DateTime.now();
    _settle((a) => a.orderId == o.id);
    _alert(
      AlertKind.orderRejected,
      o.tableId,
      orderId: o.id,
      staffId: o.waiterId,
    );
    final t = tableById(o.tableId);
    if (t.status != TableStatus.billRequested) {
      final open = ordersForTable(t.id);
      t.status = open.isEmpty
          ? TableStatus.seated
          : open.any((x) => x.status == OrderStatus.ready)
          ? TableStatus.ready
          : TableStatus.ordered;
    }
    notifyListeners();
  }

  final List<BillAdjustment> _adjustments = [];
  int _adjustmentId = 0;

  @override
  List<BillAdjustment> adjustmentsFor(String tableId) => [
    for (final a in _adjustments)
      if (a.tableId == tableId && !a.closed) a,
  ];

  @override
  List<BillAdjustment> get pendingAdjustments => [
    for (final a in _adjustments)
      if (!a.closed && a.status == AdjustmentStatus.pending) a,
  ];

  @override
  int dueFor(String tableId) =>
      billFor(tableId).total -
      adjustmentsFor(tableId)
          .where((a) => a.status == AdjustmentStatus.approved)
          .fold(0, (s, a) => s + a.amountSantim);

  @override
  int paidFor(String tableId) => _payments
      .where(
        (p) =>
            p.tableId == tableId && !p.closed && p.state == MatchState.matched,
      )
      .fold(0, (s, p) => s + p.amountSantim);

  @override
  BillAdjustment? requestAdjustment({
    required String tableId,
    required AdjustmentKind kind,
    required String reason,
    required String requestedBy,
    String? orderId,
    int? lineIndex,
    int qty = 1,
    int amountSantim = 0,
  }) {
    var amount = amountSantim;
    if (kind == AdjustmentKind.lineVoid) {
      final o = ordersForTable(tableId).where((x) => x.id == orderId);
      if (o.isEmpty || lineIndex == null) return null;
      final line = o.first.lines[lineIndex];
      final asked = adjustmentsFor(tableId)
          .where(
            (a) =>
                a.orderId == orderId &&
                a.lineIndex == lineIndex &&
                a.status != AdjustmentStatus.rejected,
          )
          .fold(0, (s, a) => s + a.qty!);
      if (qty < 1 || qty > line.qty - asked) return null;
      amount = orderShareSantim(o.first, line.item.priceSantim * qty);
    }
    final pending = adjustmentsFor(tableId)
        .where((a) => a.status == AdjustmentStatus.pending)
        .fold(0, (s, a) => s + a.amountSantim);
    if (amount < 1 || amount > dueFor(tableId) - paidFor(tableId) - pending) {
      return null;
    }
    final a = BillAdjustment(
      id: ++_adjustmentId,
      tableId: tableId,
      kind: kind,
      amountSantim: amount,
      reason: reason,
      requestedBy: requestedBy,
      orderId: kind == AdjustmentKind.lineVoid ? orderId : null,
      lineIndex: kind == AdjustmentKind.lineVoid ? lineIndex : null,
      qty: kind == AdjustmentKind.lineVoid ? qty : null,
    );
    _adjustments.add(a);
    if (staffById(requestedBy)?.role == StaffRole.owner) {
      decideAdjustment(a.id, approve: true, by: requestedBy);
    } else {
      _alert(AlertKind.approvalNeeded, tableId);
      notifyListeners();
    }
    return a;
  }

  @override
  bool decideAdjustment(int id, {required bool approve, required String by}) {
    final a = _adjustments.firstWhere((x) => x.id == id);
    if (a.status != AdjustmentStatus.pending || a.closed) return false;
    // Approving is the owner's (or a delegated manager's in the real hub).
    if (staffById(by)?.role != StaffRole.owner) return false;
    if (approve && a.amountSantim > dueFor(a.tableId) - paidFor(a.tableId)) {
      return false;
    }
    a
      ..status = approve ? AdjustmentStatus.approved : AdjustmentStatus.rejected
      ..decidedBy = by;
    if (pendingAdjustments.every((x) => x.tableId != a.tableId)) {
      _settle(
        (x) => x.kind == AlertKind.approvalNeeded && x.tableId == a.tableId,
      );
    }
    // A discount can settle a bill that was already part paid.
    if (approve &&
        paidFor(a.tableId) > 0 &&
        dueFor(a.tableId) == paidFor(a.tableId)) {
      _close(a.tableId);
    }
    notifyListeners();
    return true;
  }

  TaxSettings _tax = TaxSettings.initial;

  @override
  TaxSettings get taxSettings => _tax;

  @override
  void setTaxSettings(TaxSettings s) {
    _tax = s;
    notifyListeners();
  }

  @override
  void markLineReady(String orderId, int lineIndex) {
    final o = _orders.firstWhere((x) => x.id == orderId);
    if (o.status != OrderStatus.preparing) return;
    final l = o.lines[lineIndex];
    if (l.readyQty < l.qty) l.readyQty++;
    if (o.lines.every((x) => x.readyQty >= x.qty)) {
      advanceOrder(orderId);
    } else {
      notifyListeners();
    }
  }

  @override
  void reportIssue(String orderId, int lineIndex, IssueReason reason) {
    final o = _orders.firstWhere((x) => x.id == orderId);
    o.lines[lineIndex].issue = reason;
    _alert(
      AlertKind.kitchenIssue,
      o.tableId,
      orderId: o.id,
      staffId: o.waiterId,
    );
    notifyListeners();
  }

  @override
  List<PaymentRecord> get payments => _payments;

  @override
  PaymentRecord startPayment(
    String tableId,
    PayMethod method, {
    int? amountSantim,
  }) {
    final open = dueFor(tableId) - paidFor(tableId);
    final amount = (amountSantim ?? open).clamp(0, open);
    final p = _pay(
      method,
      amount,
      tableById(tableId).label,
      0,
      method == PayMethod.cash ? MatchState.matched : MatchState.waiting,
      tableId: tableId,
    );
    _payments.insert(0, p);
    if (method == PayMethod.cash) _closeIfSettled(tableId);
    notifyListeners();
    return p;
  }

  @override
  void confirmPayment(String paymentId) {
    final p = _payments.firstWhere((x) => x.id == paymentId)
      ..state = MatchState.matched;
    final id =
        p.tableId ?? _tables.firstWhere((x) => x.label == p.tableLabel).id;
    _closeIfSettled(id);
    notifyListeners();
  }

  /// Closes the table once confirmed payments cover what it owes. Pending
  /// adjustments wait for the owner first (as on the hub).
  void _closeIfSettled(String tableId) {
    if (paidFor(tableId) < dueFor(tableId)) return;
    if (adjustmentsFor(tableId)
        .any((a) => a.status == AdjustmentStatus.pending)) {
      return;
    }
    _close(tableId);
  }

  void _close(String tableId) {
    // Paid: nothing about this table needs anyone any more...
    _settle((a) => a.tableId == tableId);
    final now = DateTime.now();
    for (final o in ordersForTable(tableId)) {
      o
        ..status = OrderStatus.paid
        ..paidAt = now;
    }
    for (final p in _payments) {
      if (p.tableId == tableId) p.closed = true;
    }
    for (final a in _adjustments) {
      if (a.tableId == tableId) a.closed = true;
    }
    // ...except its waiter, who hears that the bill is closed.
    final waiter = tableById(tableId).waiterId;
    if (waiter != null) _alert(AlertKind.paid, tableId, staffId: waiter);
    tableById(tableId)
      ..status = TableStatus.free
      ..guests = 0
      ..waiterId = null;
  }

  @override
  void resolvePayment(String paymentId) {
    _payments.firstWhere((x) => x.id == paymentId).state = MatchState.matched;
    notifyListeners();
  }

  @override
  List<TipEntry> get tips => _tips;

  @override
  void addTip(String waiterId, int santim, {required bool digital}) {
    final t = _tips.firstWhere((x) => x.waiterId == waiterId);
    if (digital) {
      t.digitalSantim += santim;
    } else {
      t.cashSantim += santim;
    }
    t.paidOut = false;
    _alert(AlertKind.tipAdded, null, staffId: waiterId, amountSantim: santim);
    notifyListeners();
  }

  @override
  void payOutTip(String waiterId) {
    _tips.firstWhere((x) => x.waiterId == waiterId).paidOut = true;
    notifyListeners();
  }

  @override
  List<StockItem> get stock => _stock;

  @override
  void receiveStock(String stockId, double qty) {
    _stock.firstWhere((s) => s.id == stockId).onHand += qty;
    notifyListeners();
  }

  @override
  List<Expense> get expenses => _expenses;

  @override
  void addExpense(Expense e) {
    _expenses.insert(0, e);
    notifyListeners();
  }

  @override
  List<int> get hourlySalesSantim => demoHourlySales;
}
