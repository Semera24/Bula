/// Business commands: menu, tables, tax settings, visits, orders and
/// payments. Each one is checked here and becomes one event (domain.dart
/// turns events into rows). The hub runs these; the hub's permission,
/// idempotency and revision checks run first (hub.dart).
library;

import 'authz.dart';
import 'command.dart';
import 'money.dart';
import 'schema.dart';

/// Result of deciding a command: event type and data, or an error result.
typedef Decision = (String?, Map<String, Object?>?, CommandResult?);

/// What a decision may read: current entity states and which ids each
/// business table has.
class DomainView {
  const DomainView({required this.stateOf, required this.idsOf});
  final Map<String, Object?>? Function(String id) stateOf;
  final Iterable<String> Function(String table) idsOf;
}

/// Command types handled here, with the permission each needs.
const Map<String, Perm> domainCommandPerms = {
  'menu_category.set': Perm.editMenuPrices,
  'menu_item.set': Perm.editMenuPrices,
  // Floor plan is set up by whoever may edit the menu (owner, manager).
  'dining_table.set': Perm.editMenuPrices,
  'tax_setting.set': Perm.paymentAccountSettings,
  'visit.open': Perm.createOrder,
  'visit.close': Perm.takePayment,
  // Staff app wiring: the waiter asks the cashier for the bill.
  'visit.request_bill': Perm.viewEditSession,
  'order.place': Perm.createOrder,
  'order.mark_ready': Perm.kitchenPrep,
  'order.report_issue': Perm.kitchenPrep,
  'order.serve': Perm.confirmServed,
  // v3: the kitchen starts or refuses a ticket.
  'order.start': Perm.kitchenPrep,
  'order.reject': Perm.kitchenPrep,
  // v3: anyone working the table may ask to take food off the bill or give
  // a discount; a manager (delegated) or the owner decides.
  'adjustment.request': Perm.viewEditSession,
  'adjustment.decide': Perm.approveRefundVoid,
  'payment.record': Perm.takePayment,
  'payment.void': Perm.approveRefundVoid,
  // Roles and delegations change with `staff.set_roles` (hub.dart), which
  // has the grant-ceiling rules.
  'staff.enroll': Perm.manageStaff,
  'staff.update': Perm.manageStaff,
};

/// Actor who owns the resource, for "own only" grants: a new order is the
/// sender's; serving an order is checked against who placed it.
String? domainResourceOwner(
  String type,
  String senderActorId,
  Map<String, Object?>? entity,
) => switch (type) {
  'visit.open' || 'order.place' || 'adjustment.request' => senderActorId,
  'order.serve' => entity?['placed_by'] as String?,
  'visit.request_bill' => entity?['opened_by'] as String?,
  _ => null,
};

/// Upper bounds that catch typing and unit mistakes (birr typed as santim).
const maxPriceSantim = 10000000; // 100,000 birr per item
const maxPaymentSantim = 100000000; // 1,000,000 birr per payment
const maxQty = 99;
const maxLines = 100;

/// How far back a paper order or payment may be typed in (outage).
const lateEntryWindow = Duration(hours: 48);

CommandResult _invalid(String m) =>
    CommandResult(status: CommandStatus.invalid, message: m);
CommandResult _conflict(String m) =>
    CommandResult(status: CommandStatus.conflictState, message: m);

Decision _err(CommandResult r) => (null, null, r);

String? _text(Object? v, {int max = 80, bool allowEmpty = false}) {
  if (v is! String) return null;
  final t = v.trim();
  if ((!allowEmpty && t.isEmpty) || t.length > max) return null;
  return t;
}

int? _int(Object? v, int min, int max) =>
    v is int && v >= min && v <= max ? v : null;

/// Strict UTC ISO-8601 as Dart writes it, e.g. 2026-12-19T10:00:00.000Z.
String? _utc(Object? v) {
  if (v is! String || !v.endsWith('Z')) return null;
  final d = DateTime.tryParse(v);
  return d?.toUtc().toIso8601String();
}

/// Paper time for a late entry: `occurred_at` in [p], not after [now] and
/// at most [lateEntryWindow] before it. (null, null) when not given.
(String?, CommandResult?) _lateEntry(Map<String, Object?> p, String now) {
  final raw = p['occurred_at'];
  if (raw == null) return (null, null);
  final at = _utc(raw);
  if (at == null) return (null, _invalid('occurred_at: UTC ISO-8601'));
  final t = DateTime.parse(at);
  final n = DateTime.parse(now);
  if (t.isAfter(n)) return (null, _invalid('occurred_at is in the future'));
  if (n.difference(t) > lateEntryWindow) {
    return (null, _invalid('occurred_at older than $lateEntryWindow'));
  }
  return (at, null);
}

/// Decides [cmd] against [current] (the entity's state, null when new).
/// [now] is the commit time; [newCode] makes a guest visit code.
Decision decideDomain(
  CommandEnvelope cmd,
  Map<String, Object?>? current,
  DomainView view,
  String now,
  String Function() newCode,
) {
  final p = cmd.payload;
  final actor = cmd.actorUserId;
  switch (cmd.type) {
    case 'menu_category.set':
      final en = _text(p['name_en']);
      final am = _text(p['name_am']);
      final sort = _int(p['sort'], 0, 100000);
      if (en == null || am == null || sort == null || p['active'] is! bool) {
        return _err(_invalid('name_en, name_am, sort and active required'));
      }
      return (
        'menu_category.set',
        {'name_en': en, 'name_am': am, 'sort': sort, 'active': p['active']},
        null,
      );

    case 'menu_item.set':
      final cat = p['category_id'];
      if (cat is! String || !_isA(view, 'menu_category', cat)) {
        return _err(_invalid('unknown category'));
      }
      final en = _text(p['name_en']);
      final am = _text(p['name_am']);
      final price = _int(p['price_santim'], 0, maxPriceSantim);
      final sort = _int(p['sort'], 0, 100000);
      if (en == null ||
          am == null ||
          price == null ||
          sort == null ||
          p['available'] is! bool) {
        return _err(
          _invalid(
            'name_en, name_am, price_santim (0..$maxPriceSantim), sort and '
            'available required',
          ),
        );
      }
      return (
        'menu_item.set',
        {
          'category_id': cat,
          'name_en': en,
          'name_am': am,
          'price_santim': price,
          'available': p['available'],
          'sort': sort,
        },
        null,
      );

    case 'dining_table.set':
      final label = _text(p['label'], max: 20);
      final area = _text(p['area'], max: 40, allowEmpty: true);
      final seats = _int(p['seats'], 1, 50);
      if (label == null || area == null || seats == null) {
        return _err(_invalid('label, area and seats (1..50) required'));
      }
      if (p['active'] is! bool) return _err(_invalid('active required'));
      if (p['active'] == false && _openVisitAt(view, cmd.entityId) != null) {
        return _err(_conflict('table has an open visit'));
      }
      return (
        'dining_table.set',
        {'label': label, 'area': area, 'seats': seats, 'active': p['active']},
        null,
      );

    case 'tax_setting.set':
      // Versioned: a change is a new setting with its own id, so orders that
      // point at an old one keep meaning what they meant.
      if (current != null) {
        return _err(_conflict('tax settings are never edited; add a new one'));
      }
      final service = _int(p['service_bp'], 0, 10000);
      final vat = _int(p['vat_bp'], 0, 10000);
      final from = _utc(p['effective_from']);
      if (service == null ||
          vat == null ||
          from == null ||
          p['prices_include_vat'] is! bool) {
        return _err(
          _invalid(
            'service_bp, vat_bp (0..10000), prices_include_vat and '
            'effective_from (UTC) required',
          ),
        );
      }
      return (
        'tax_setting.set',
        {
          'service_bp': service,
          'vat_bp': vat,
          'prices_include_vat': p['prices_include_vat'],
          'effective_from': from,
        },
        null,
      );

    case 'visit.open':
      if (current != null) return _err(_invalid('visit exists'));
      final table = p['table_id'];
      if (table is! String || !_isA(view, 'dining_table', table)) {
        return _err(_invalid('unknown table'));
      }
      if (view.stateOf(table)!['active'] != true) {
        return _err(_conflict('table is not in use'));
      }
      if (_openVisitAt(view, table) != null) {
        return _err(_conflict('table already has an open visit'));
      }
      final open = {
        for (final id in view.idsOf('visit'))
          if (view.stateOf(id)!['status'] == 'open') view.stateOf(id)!['code'],
      };
      var code = newCode();
      for (var i = 0; open.contains(code) && i < 20; i++) {
        code = newCode();
      }
      if (open.contains(code)) return _err(_conflict('no free visit code'));
      // Guests at the table: shown to staff only, optional.
      final guests = p['guests'];
      if (guests != null && _int(guests, 1, 50) == null) {
        return _err(_invalid('guests 1..50'));
      }
      return (
        'visit.opened',
        {
          'table_id': table,
          'guests': guests,
          'bill_requested_by': null,
          'bill_requested_at': null,
          'code': code,
          'status': 'open',
          'opened_by': actor,
          'opened_at': now,
          'closed_by': null,
          'closed_at': null,
        },
        null,
      );

    case 'visit.request_bill':
      if (current == null || !_isA(view, 'visit', cmd.entityId)) {
        return _err(_invalid('no such visit'));
      }
      if (current['status'] != 'open') {
        return _err(_conflict('visit is not open'));
      }
      if (current['bill_requested_at'] != null) {
        return _err(_conflict('bill already requested'));
      }
      return (
        'visit.bill_requested',
        {'bill_requested_by': actor, 'bill_requested_at': now},
        null,
      );
    case 'visit.close':
      if (current == null || !_isA(view, 'visit', cmd.entityId)) {
        return _err(_invalid('no such visit'));
      }
      if (current['status'] != 'open') {
        return _err(_conflict('visit is not open'));
      }
      final orders = _ordersOf(view, cmd.entityId);
      if (orders.any(
        (o) => o['status'] != 'served' && o['status'] != 'cancelled',
      )) {
        return _err(_conflict('orders not served yet'));
      }
      if (_adjustmentsOf(
        view,
        cmd.entityId,
      ).any((a) => a['status'] == 'pending')) {
        return _err(_conflict('an adjustment is waiting for approval'));
      }
      final (due, paid) = visitBalance(view, cmd.entityId);
      if (due != paid) {
        return _err(_conflict('bill not settled: due $due, paid $paid'));
      }
      return (
        'visit.closed',
        {'status': 'closed', 'closed_by': actor, 'closed_at': now},
        null,
      );

    case 'order.place':
      if (current != null) return _err(_invalid('order exists'));
      final visitId = p['visit_id'];
      if (visitId is! String || !_isA(view, 'visit', visitId)) {
        return _err(_invalid('unknown visit'));
      }
      if (view.stateOf(visitId)!['status'] != 'open') {
        return _err(_conflict('visit is not open'));
      }
      final rawLines = p['lines'];
      if (rawLines is! List || rawLines.isEmpty || rawLines.length > maxLines) {
        return _err(_invalid('1..$maxLines lines required'));
      }
      final (late, lateErr) = _lateEntry(p, now);
      if (lateErr != null) return _err(lateErr);
      // A paper order is priced with the settings in force on paper time.
      final placedAt = late ?? now;
      final taxId = currentTaxSetting(view, placedAt);
      if (taxId == null) return _err(_conflict('no tax settings in force'));
      final tax = view.stateOf(taxId)!;
      final lines = <Map<String, Object?>>[];
      var subtotal = 0;
      for (final l in rawLines) {
        if (l is! Map) return _err(_invalid('line must be an object'));
        final itemId = l['item_id'];
        final qty = _int(l['qty'], 1, maxQty);
        final note = _text(l['note'] ?? '', max: 140, allowEmpty: true);
        if (itemId is! String || !_isA(view, 'menu_item', itemId)) {
          return _err(_invalid('unknown menu item'));
        }
        if (qty == null || note == null) {
          return _err(_invalid('qty 1..$maxQty and note up to 140 chars'));
        }
        final item = view.stateOf(itemId)!;
        if (item['available'] != true) {
          return _err(_conflict('item not available: ${item['name_en']}'));
        }
        // Price comes from the hub's menu, never from the device.
        final price = item['price_santim']! as int;
        subtotal += price * qty;
        lines.add({
          'line_no': lines.length + 1,
          'item_id': itemId,
          'name_en': item['name_en'],
          'name_am': item['name_am'],
          'unit_price_santim': price,
          'qty': qty,
          'ready_qty': 0,
          'issue': null,
          'note': note,
        });
      }
      final money = OrderMoney.compute(
        subtotal: subtotal,
        serviceBp: tax['service_bp']! as int,
        vatBp: tax['vat_bp']! as int,
        pricesIncludeVat: tax['prices_include_vat']! as bool,
      );
      return (
        'order.placed',
        {
          'visit_id': visitId,
          'number': view.idsOf('customer_order').length + 1,
          'status': 'submitted',
          'placed_by': actor,
          'placed_at': placedAt,
          'entered_late_at': late == null ? null : now,
          'tax_setting_id': taxId,
          'service_bp': tax['service_bp'],
          'vat_bp': tax['vat_bp'],
          'prices_include_vat': tax['prices_include_vat'],
          'subtotal_santim': money.subtotal,
          'service_santim': money.service,
          'vat_santim': money.vat,
          'total_santim': money.total,
          'served_by': null,
          'served_at': null,
          'lines': lines,
        },
        null,
      );

    case 'order.mark_ready':
      final line = _orderLine(view, cmd.entityId, current, p['line_no']);
      if (line == null) return _err(_invalid('no such order line'));
      if (current!['status'] != 'submitted') {
        return _err(_conflict('order is ${current['status']}'));
      }
      final qty = line['qty']! as int;
      final ready = _int(p['ready_qty'], 1, qty);
      if (ready == null || ready <= (line['ready_qty']! as int)) {
        return _err(_invalid('ready_qty must grow, up to $qty'));
      }
      final allReady =
          [
            for (final l in current['lines']! as List<Object?>)
              l! as Map<String, Object?>,
          ].every(
            (l) =>
                (l['line_no'] == line['line_no'] ? ready : l['ready_qty']) ==
                l['qty'],
          );
      // Order-level fields: the first portion marks the ticket started
      // (if nobody pressed Start), the last one marks it ready.
      final started = current['started_at'] != null;
      return (
        'order.line_ready',
        {
          'line_no': line['line_no'],
          'ready_qty': ready,
          if (allReady) 'status': 'ready',
          if (!started || allReady)
            'order': {
              if (!started) 'started_by': actor,
              if (!started) 'started_at': now,
              if (allReady) 'ready_at': now,
            },
        },
        null,
      );

    case 'order.start':
      if (current == null || !_isA(view, 'customer_order', cmd.entityId)) {
        return _err(_invalid('no such order'));
      }
      if (current['status'] != 'submitted') {
        return _err(_conflict('order is ${current['status']}'));
      }
      if (current['started_at'] != null) {
        return _err(_conflict('order already started'));
      }
      return ('order.started', {'started_by': actor, 'started_at': now}, null);

    case 'order.reject':
      if (current == null || !_isA(view, 'customer_order', cmd.entityId)) {
        return _err(_invalid('no such order'));
      }
      // Food already made is taken off the bill with an adjustment instead.
      if (current['status'] != 'submitted') {
        return _err(_conflict('order is ${current['status']}'));
      }
      final reason = _text(p['reason'], max: 200);
      if (reason == null) return _err(_invalid('reason required'));
      final visitId = current['visit_id']! as String;
      final (due, paid) = visitBalance(view, visitId);
      final after = due - _orderDue(view, cmd.entityId, current);
      if (after < paid) {
        return _err(
          _conflict(
            'already paid more than the rest; void a '
            'payment first',
          ),
        );
      }
      return (
        'order.rejected',
        {
          'status': 'cancelled',
          'cancelled_by': actor,
          'cancelled_at': now,
          'cancel_reason': reason,
        },
        null,
      );

    case 'adjustment.request':
      if (current != null) return _err(_invalid('adjustment exists'));
      final visitId = p['visit_id'];
      if (visitId is! String || !_isA(view, 'visit', visitId)) {
        return _err(_invalid('unknown visit'));
      }
      if (view.stateOf(visitId)!['status'] != 'open') {
        return _err(_conflict('visit is not open'));
      }
      final reason = _text(p['reason'], max: 200);
      if (reason == null) return _err(_invalid('reason required'));
      final kind = p['kind'];
      String? orderId;
      int? lineNo;
      int? qty;
      int amount;
      if (kind == 'line_void') {
        final oid = p['order_id'];
        final order = oid is String ? view.stateOf(oid) : null;
        if (oid is! String ||
            order == null ||
            !_isA(view, 'customer_order', oid) ||
            order['visit_id'] != visitId) {
          return _err(_invalid('order not on this visit'));
        }
        if (order['status'] == 'cancelled') {
          return _err(_conflict('order is cancelled'));
        }
        final line = _orderLine(view, oid, order, p['line_no']);
        if (line == null) return _err(_invalid('no such order line'));
        final left = (line['qty']! as int) - _voidedQty(view, oid, line);
        final q = _int(p['qty'], 1, left < 1 ? 1 : left);
        if (left < 1 || q == null) {
          return _err(_invalid('qty 1..$left'));
        }
        orderId = oid;
        lineNo = line['line_no']! as int;
        qty = q;
        // The line's share of the order total, with the order's own rates.
        amount = OrderMoney.compute(
          subtotal: (line['unit_price_santim']! as int) * q,
          serviceBp: order['service_bp']! as int,
          vatBp: order['vat_bp']! as int,
          pricesIncludeVat: order['prices_include_vat']! as bool,
        ).total;
      } else if (kind == 'discount') {
        final a = _int(p['amount_santim'], 1, maxPaymentSantim);
        if (a == null) return _err(_invalid('amount_santim 1..'));
        amount = a;
      } else {
        return _err(_invalid('kind must be one of $adjustmentKinds'));
      }
      final (due, paid) = visitBalance(view, visitId);
      final pending = _adjustmentsOf(view, visitId)
          .where((a) => a['status'] == 'pending')
          .fold(0, (s, a) => s + (a['amount_santim']! as int));
      if (amount > due - paid - pending) {
        return _err(
          _conflict(
            'more than the open balance '
            '${due - paid - pending}',
          ),
        );
      }
      return (
        'adjustment.requested',
        {
          'visit_id': visitId,
          'kind': kind,
          'order_id': orderId,
          'line_no': lineNo,
          'qty': qty,
          'amount_santim': amount,
          'reason': reason,
          'status': 'pending',
          'requested_by': actor,
          'requested_at': now,
          'decided_by': null,
          'decided_at': null,
        },
        null,
      );

    case 'adjustment.decide':
      if (current == null || !_isA(view, 'bill_adjustment', cmd.entityId)) {
        return _err(_invalid('no such adjustment'));
      }
      if (current['status'] != 'pending') {
        return _err(_conflict('adjustment already ${current['status']}'));
      }
      final approve = p['approve'];
      if (approve is! bool) return _err(_invalid('approve: true or false'));
      final visitId = current['visit_id']! as String;
      if (view.stateOf(visitId)!['status'] != 'open') {
        return _err(_conflict('visit is not open'));
      }
      // Four eyes: someone else approves, except the owner.
      final roles = view.stateOf(actor)?['roles'] as List<Object?>? ?? const [];
      if (approve &&
          current['requested_by'] == actor &&
          !roles.contains('owner')) {
        return _err(_conflict('someone else must approve your own request'));
      }
      if (approve) {
        final oid = current['order_id'] as String?;
        if (oid != null && view.stateOf(oid)!['status'] == 'cancelled') {
          return _err(_conflict('order is cancelled'));
        }
        final (due, paid) = visitBalance(view, visitId);
        if ((current['amount_santim']! as int) > due - paid) {
          return _err(_conflict('more than the open balance ${due - paid}'));
        }
      }
      return (
        'adjustment.decided',
        {
          'status': approve ? 'approved' : 'rejected',
          'decided_by': actor,
          'decided_at': now,
        },
        null,
      );

    case 'order.report_issue':
      final line = _orderLine(view, cmd.entityId, current, p['line_no']);
      if (line == null) return _err(_invalid('no such order line'));
      if (current!['status'] == 'served' || current['status'] == 'cancelled') {
        return _err(_conflict('order is ${current['status']}'));
      }
      final issue = p['issue'];
      if (issue is! String || !issueReasons.contains(issue)) {
        return _err(_invalid('issue must be one of $issueReasons'));
      }
      return (
        'order.line_issue',
        {'line_no': line['line_no'], 'issue': issue},
        null,
      );

    case 'order.serve':
      if (current == null || !_isA(view, 'customer_order', cmd.entityId)) {
        return _err(_invalid('no such order'));
      }
      if (current['status'] != 'ready') {
        return _err(_conflict('order is ${current['status']}, not ready'));
      }
      return (
        'order.served',
        {'status': 'served', 'served_by': actor, 'served_at': now},
        null,
      );

    case 'payment.record':
      if (current != null) return _err(_invalid('payment exists'));
      final visitId = p['visit_id'];
      if (visitId is! String || !_isA(view, 'visit', visitId)) {
        return _err(_invalid('unknown visit'));
      }
      if (view.stateOf(visitId)!['status'] != 'open') {
        return _err(_conflict('visit is not open'));
      }
      final method = p['method'];
      final amount = _int(p['amount_santim'], 1, maxPaymentSantim);
      final tip = _int(p['tip_santim'] ?? 0, 0, maxPaymentSantim);
      if (method is! String || !paymentMethods.contains(method)) {
        return _err(_invalid('method must be one of $paymentMethods'));
      }
      if (amount == null || tip == null) {
        return _err(_invalid('amount_santim 1..$maxPaymentSantim, tip >= 0'));
      }
      String? ref;
      if (method == 'cash') {
        if (p['reference'] != null) {
          return _err(_invalid('cash has no reference'));
        }
      } else {
        ref = _reference(p['reference']);
        if (ref == null) {
          return _err(_invalid('reference: 6..40 letters, digits or -'));
        }
        for (final id in view.idsOf('payment')) {
          final other = view.stateOf(id)!;
          if (other['status'] == 'recorded' &&
              other['method'] == method &&
              other['reference'] == ref) {
            return _err(_conflict('reference already recorded'));
          }
        }
      }
      final (due, paid) = visitBalance(view, visitId);
      if (amount > due - paid) {
        return _err(_conflict('more than the open balance ${due - paid}'));
      }
      final (late, lateErr) = _lateEntry(p, now);
      if (lateErr != null) return _err(lateErr);
      return (
        'payment.recorded',
        {
          'visit_id': visitId,
          'method': method,
          'amount_santim': amount,
          'tip_santim': tip,
          'reference': ref,
          'status': 'recorded',
          'received_by': actor,
          'received_at': late ?? now,
          'entered_late_at': late == null ? null : now,
          'voided_by': null,
          'voided_at': null,
          'void_reason': null,
        },
        null,
      );

    case 'payment.void':
      if (current == null || !_isA(view, 'payment', cmd.entityId)) {
        return _err(_invalid('no such payment'));
      }
      if (current['status'] != 'recorded') {
        return _err(_conflict('payment already voided'));
      }
      final visit = view.stateOf(current['visit_id']! as String)!;
      if (visit['status'] != 'open') {
        return _err(_conflict('visit is closed'));
      }
      final reason = _text(p['reason'], max: 200);
      if (reason == null) return _err(_invalid('reason required'));
      return (
        'payment.voided',
        {
          'status': 'voided',
          'voided_by': actor,
          'voided_at': now,
          'void_reason': reason,
        },
        null,
      );

    case 'staff.enroll':
      if (current != null) return _err(_invalid('id already in use'));
      final name = _text(p['name']);
      if (name == null) return _err(_invalid('name required (1..80)'));
      // New staff start with no roles: the owner or a manager grants them.
      return (
        'staff.enrolled',
        {
          'name': name,
          'active': true,
          'roles': const <String>[],
          'delegations': const <String>[],
        },
        null,
      );

    case 'staff.update':
      if (current == null || !_isA(view, 'staff_member', cmd.entityId)) {
        return _err(_invalid('no such staff member'));
      }
      final name = _text(p['name']);
      final active = p['active'];
      if (name == null || active is! bool) {
        return _err(_invalid('name and active required'));
      }
      if (!active && cmd.entityId == actor) {
        return _err(_conflict('you cannot deactivate yourself'));
      }
      bool isOwner(Map<String, Object?>? s) =>
          (s?['roles'] as List<Object?>? ?? const []).contains('owner');
      if (isOwner(current) && !isOwner(view.stateOf(actor))) {
        return _err(_conflict('only an owner changes an owner'));
      }
      return ('staff.updated', {'name': name, 'active': active}, null);
  }
  return _err(_invalid('unknown command'));
}

bool _isA(DomainView v, String table, String id) =>
    v.idsOf(table).contains(id) && v.stateOf(id) != null;

String? _openVisitAt(DomainView v, String tableId) {
  for (final id in v.idsOf('visit')) {
    final s = v.stateOf(id)!;
    if (s['table_id'] == tableId && s['status'] == 'open') return id;
  }
  return null;
}

List<Map<String, Object?>> _ordersOf(DomainView v, String visitId) => [
  for (final id in v.idsOf('customer_order'))
    if (v.stateOf(id)!['visit_id'] == visitId) v.stateOf(id)!,
];

Map<String, Object?>? _orderLine(
  DomainView v,
  String orderId,
  Map<String, Object?>? order,
  Object? lineNo,
) {
  if (order == null || !_isA(v, 'customer_order', orderId)) return null;
  for (final l in order['lines']! as List<Object?>) {
    final line = l! as Map<String, Object?>;
    if (line['line_no'] == lineNo) return line;
  }
  return null;
}

final _refPattern = RegExp(r'^[A-Za-z0-9-]{6,40}$');

String? _reference(Object? v) {
  if (v is! String) return null;
  final t = v.trim().toUpperCase();
  return _refPattern.hasMatch(t) ? t : null;
}

List<Map<String, Object?>> _adjustmentsOf(DomainView v, String visitId) => [
  for (final id in v.idsOf('bill_adjustment'))
    if (v.stateOf(id)!['visit_id'] == visitId) v.stateOf(id)!,
];

/// Portions of [line] already asked for or taken off the bill.
int _voidedQty(DomainView v, String orderId, Map<String, Object?> line) {
  var n = 0;
  for (final id in v.idsOf('bill_adjustment')) {
    final a = v.stateOf(id)!;
    if (a['order_id'] == orderId &&
        a['line_no'] == line['line_no'] &&
        a['status'] != 'rejected') {
      n += a['qty']! as int;
    }
  }
  return n;
}

/// What [order] adds to its visit's bill: its total less approved
/// adjustments on its lines.
int _orderDue(DomainView v, String orderId, Map<String, Object?> order) {
  var due = order['total_santim']! as int;
  for (final id in v.idsOf('bill_adjustment')) {
    final a = v.stateOf(id)!;
    if (a['order_id'] == orderId && a['status'] == 'approved') {
      due -= a['amount_santim']! as int;
    }
  }
  return due;
}

/// (amount due, amount paid) for a visit in santim. Due is the total of its
/// orders that are not cancelled, less approved adjustments (discounts, and
/// lines taken off orders that are not cancelled); paid is its recorded
/// (not voided) payments, tips excluded.
(int, int) visitBalance(DomainView v, String visitId) {
  var due = 0;
  final cancelled = <Object?>{};
  for (final o in _ordersOf(v, visitId)) {
    if (o['status'] != 'cancelled') {
      due += o['total_santim']! as int;
    }
  }
  for (final id in v.idsOf('customer_order')) {
    if (v.stateOf(id)!['status'] == 'cancelled') cancelled.add(id);
  }
  for (final a in _adjustmentsOf(v, visitId)) {
    if (a['status'] == 'approved' && !cancelled.contains(a['order_id'])) {
      due -= a['amount_santim']! as int;
    }
  }
  var paid = 0;
  for (final id in v.idsOf('payment')) {
    final s = v.stateOf(id)!;
    if (s['visit_id'] == visitId && s['status'] == 'recorded') {
      paid += s['amount_santim']! as int;
    }
  }
  return (due, paid);
}

/// Id of the tax setting in force at [now]: the latest `effective_from` not
/// after [now]. Null when none is.
String? currentTaxSetting(DomainView v, String now) {
  final at = DateTime.parse(now);
  String? best;
  DateTime? bestFrom;
  for (final id in v.idsOf('tax_setting')) {
    final from = DateTime.parse(v.stateOf(id)!['effective_from']! as String);
    if (!from.isAfter(at) && (bestFrom == null || from.isAfter(bestFrom))) {
      best = id;
      bestFrom = from;
    }
  }
  return best;
}
