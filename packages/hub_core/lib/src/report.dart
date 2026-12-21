/// The owner's day report (W3): sales, payments, orders, approvals and
/// staff for one business day. A pure function of entity states, so the
/// hub (from its own entities) and the cloud (from the synced copies) give
/// the same numbers for the same events.
library;

import 'domain_commands.dart';

/// Ethiopia is UTC+3 all year (no daylight saving).
const addisOffset = Duration(hours: 3);

/// The UTC range of calendar day [y]-[m]-[d] in Addis Ababa.
({DateTime from, DateTime to}) addisDay(int y, int m, int d) {
  final from = DateTime.utc(y, m, d).subtract(addisOffset);
  return (from: from, to: from.add(const Duration(days: 1)));
}

/// The Addis calendar day that [t] falls on, as `YYYY-MM-DD`.
String addisDate(DateTime t) =>
    t.toUtc().add(addisOffset).toIso8601String().substring(0, 10);

class ReportPayment {
  const ReportPayment({
    required this.id,
    required this.at,
    required this.table,
    required this.method,
    required this.amountSantim,
    required this.tipSantim,
    required this.reference,
    required this.receivedBy,
    required this.voided,
    required this.voidReason,
    required this.enteredLate,
  });
  final String id;
  final DateTime at;
  final String table;
  final String method;
  final int amountSantim;
  final int tipSantim;
  final String? reference;
  final String receivedBy;
  final bool voided;
  final String? voidReason;
  final bool enteredLate;
}

class ReportAdjustment {
  const ReportAdjustment({
    required this.id,
    required this.at,
    required this.table,
    required this.kind,
    required this.amountSantim,
    required this.reason,
    required this.status,
    required this.requestedBy,
    required this.decidedBy,
  });
  final String id;
  final DateTime at;
  final String table;
  final String kind;
  final int amountSantim;
  final String reason;
  final String status;
  final String requestedBy;
  final String? decidedBy;
}

class ReportItem {
  const ReportItem(this.nameEn, this.nameAm, this.qty, this.santim);
  final String nameEn;
  final String nameAm;
  final int qty;
  final int santim;
}

class ReportStaff {
  const ReportStaff(this.id, this.name, this.roles, this.active);
  final String id;
  final String name;
  final List<String> roles;
  final bool active;
}

class DayReport {
  const DayReport({
    required this.from,
    required this.to,
    required this.salesSantim,
    required this.tipsSantim,
    required this.byMethod,
    required this.orderCount,
    required this.orderedSantim,
    required this.cancelledOrders,
    required this.discountSantim,
    required this.voidedPayments,
    required this.voidedSantim,
    required this.openTables,
    required this.kitchenQueue,
    required this.topItems,
    required this.payments,
    required this.adjustments,
    required this.staff,
  });

  final DateTime from;
  final DateTime to;

  /// Recorded (not voided) payments received in the day, without tips.
  final int salesSantim;
  final int tipsSantim;

  /// Sales per method (`cash`, `telebirr`, ...), largest first.
  final Map<String, int> byMethod;

  /// Orders placed in the day and not cancelled, and their totals.
  final int orderCount;
  final int orderedSantim;
  final int cancelledOrders;

  /// Approved voids and discounts decided in the day.
  final int discountSantim;

  /// Payments received in the day and later voided.
  final int voidedPayments;
  final int voidedSantim;

  /// Now, not for the day: open visits and orders the kitchen has not
  /// finished.
  final int openTables;
  final int kitchenQueue;

  /// Items of the day's orders, most sold first (at most 10).
  final List<ReportItem> topItems;

  /// The day's payments, newest first.
  final List<ReportPayment> payments;

  /// Waiting approvals (whatever day they were asked), then the day's
  /// decided ones, newest first.
  final List<ReportAdjustment> adjustments;

  final List<ReportStaff> staff;

  int get averageOrderSantim =>
      orderCount == 0 ? 0 : orderedSantim ~/ orderCount;
  int get pendingApprovals =>
      adjustments.where((a) => a.status == 'pending').length;

  /// Everything as JSON (amounts in santim, times in UTC ISO 8601).
  Map<String, Object?> toJson() => {
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
    'sales_santim': salesSantim,
    'tips_santim': tipsSantim,
    'by_method': byMethod,
    'order_count': orderCount,
    'ordered_santim': orderedSantim,
    'average_order_santim': averageOrderSantim,
    'cancelled_orders': cancelledOrders,
    'discount_santim': discountSantim,
    'voided_payments': voidedPayments,
    'voided_santim': voidedSantim,
    'open_tables': openTables,
    'kitchen_queue': kitchenQueue,
    'pending_approvals': pendingApprovals,
    'top_items': [
      for (final i in topItems)
        {
          'name_en': i.nameEn,
          'name_am': i.nameAm,
          'qty': i.qty,
          'santim': i.santim,
        },
    ],
    'payments': [
      for (final p in payments)
        {
          'id': p.id,
          'at': p.at.toIso8601String(),
          'table': p.table,
          'method': p.method,
          'amount_santim': p.amountSantim,
          'tip_santim': p.tipSantim,
          'reference': p.reference,
          'received_by': p.receivedBy,
          'voided': p.voided,
          'void_reason': p.voidReason,
          'entered_late': p.enteredLate,
        },
    ],
    'adjustments': [
      for (final a in adjustments)
        {
          'id': a.id,
          'at': a.at.toIso8601String(),
          'table': a.table,
          'kind': a.kind,
          'amount_santim': a.amountSantim,
          'reason': a.reason,
          'status': a.status,
          'requested_by': a.requestedBy,
          'decided_by': a.decidedBy,
        },
    ],
    'staff': [
      for (final s in staff)
        {'id': s.id, 'name': s.name, 'roles': s.roles, 'active': s.active},
    ],
  };
}

DateTime? _time(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;

/// The report for [from]..[to] (UTC, `to` excluded) from [v].
///
/// Reads `staff_member`, `dining_table`, `visit`, `customer_order`,
/// `payment` and `bill_adjustment`. A caller that loads only some entities
/// (the cloud) must load: all staff and tables; every open visit; orders,
/// payments and adjustments of the day, every unfinished order and every
/// waiting adjustment; and the visits those belong to.
DayReport dayReport(DomainView v, DateTime from, DateTime to) {
  from = from.toUtc();
  to = to.toUtc();
  bool inDay(DateTime? t) => t != null && !t.isBefore(from) && t.isBefore(to);
  Iterable<(String, Map<String, Object?>)> all(String table) sync* {
    for (final id in v.idsOf(table)) {
      final s = v.stateOf(id);
      if (s != null) yield (id, s);
    }
  }

  final names = <String, String>{};
  final staff = <ReportStaff>[];
  for (final (id, s) in all('staff_member')) {
    final name = s['name'] as String? ?? id;
    names[id] = name;
    staff.add(
      ReportStaff(id, name, [
        for (final r in s['roles'] as List<Object?>? ?? const []) '$r',
      ], s['active'] == true),
    );
  }
  staff.sort((a, b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    return a.name.compareTo(b.name);
  });
  String who(Object? id) => id is String ? (names[id] ?? id) : '';

  String tableOfVisit(Object? visitId) {
    final visit = visitId is String ? v.stateOf(visitId) : null;
    final tableId = visit?['table_id'];
    final table = tableId is String ? v.stateOf(tableId) : null;
    return table?['label'] as String? ?? '';
  }

  var openTables = 0;
  for (final (_, s) in all('visit')) {
    if (s['status'] == 'open') openTables++;
  }

  var orderCount = 0, ordered = 0, cancelled = 0, queue = 0;
  final items = <String, (String, String, int, int)>{};
  for (final (_, o) in all('customer_order')) {
    final status = o['status'];
    if (status == 'submitted') queue++;
    if (!inDay(_time(o['placed_at']))) continue;
    if (status == 'cancelled') {
      cancelled++;
      continue;
    }
    orderCount++;
    ordered += o['total_santim'] as int? ?? 0;
    for (final l in o['lines'] as List<Object?>? ?? const []) {
      final line = (l! as Map).cast<String, Object?>();
      final en = line['name_en'] as String? ?? '';
      final am = line['name_am'] as String? ?? '';
      final qty = line['qty'] as int? ?? 0;
      final price = line['unit_price_santim'] as int? ?? 0;
      final key = '${line['item_id']}';
      final prev = items[key];
      items[key] = (
        en,
        am,
        (prev?.$3 ?? 0) + qty,
        (prev?.$4 ?? 0) + qty * price,
      );
    }
  }
  final top = [for (final i in items.values) ReportItem(i.$1, i.$2, i.$3, i.$4)]
    ..sort((a, b) {
      final c = b.qty.compareTo(a.qty);
      return c != 0 ? c : a.nameEn.compareTo(b.nameEn);
    });

  var sales = 0, tips = 0, voidedN = 0, voidedSantim = 0;
  final byMethod = <String, int>{};
  final payments = <ReportPayment>[];
  for (final (id, p) in all('payment')) {
    final at = _time(p['received_at']);
    if (!inDay(at)) continue;
    final amount = p['amount_santim'] as int? ?? 0;
    final tip = p['tip_santim'] as int? ?? 0;
    final method = p['method'] as String? ?? '';
    final voided = p['status'] == 'voided';
    if (voided) {
      voidedN++;
      voidedSantim += amount;
    } else {
      sales += amount;
      tips += tip;
      byMethod[method] = (byMethod[method] ?? 0) + amount;
    }
    payments.add(
      ReportPayment(
        id: id,
        at: at!,
        table: tableOfVisit(p['visit_id']),
        method: method,
        amountSantim: amount,
        tipSantim: tip,
        reference: p['reference'] as String?,
        receivedBy: who(p['received_by']),
        voided: voided,
        voidReason: p['void_reason'] as String?,
        enteredLate: p['entered_late_at'] != null,
      ),
    );
  }
  payments.sort((a, b) {
    final c = b.at.compareTo(a.at);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  final methods = byMethod.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });

  var discount = 0;
  final pending = <ReportAdjustment>[];
  final decided = <ReportAdjustment>[];
  for (final (id, a) in all('bill_adjustment')) {
    final status = a['status'] as String? ?? '';
    final decidedAt = _time(a['decided_at']);
    final amount = a['amount_santim'] as int? ?? 0;
    if (status == 'approved' && inDay(decidedAt)) discount += amount;
    if (status != 'pending' && !inDay(decidedAt)) continue;
    final r = ReportAdjustment(
      id: id,
      at: decidedAt ?? _time(a['requested_at']) ?? from,
      table: tableOfVisit(a['visit_id']),
      kind: a['kind'] as String? ?? '',
      amountSantim: amount,
      reason: a['reason'] as String? ?? '',
      status: status,
      requestedBy: who(a['requested_by']),
      decidedBy: a['decided_by'] == null ? null : who(a['decided_by']),
    );
    (status == 'pending' ? pending : decided).add(r);
  }
  int newest(ReportAdjustment a, ReportAdjustment b) {
    final c = b.at.compareTo(a.at);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  pending.sort(newest);
  decided.sort(newest);

  return DayReport(
    from: from,
    to: to,
    salesSantim: sales,
    tipsSantim: tips,
    byMethod: {for (final e in methods) e.key: e.value},
    orderCount: orderCount,
    orderedSantim: ordered,
    cancelledOrders: cancelled,
    discountSantim: discount,
    voidedPayments: voidedN,
    voidedSantim: voidedSantim,
    openTables: openTables,
    kitchenQueue: queue,
    topItems: top.take(10).toList(),
    payments: payments,
    adjustments: [...pending, ...decided],
    staff: staff,
  );
}
