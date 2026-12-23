// The staff screens on real café data (app ↔ hub wiring, stage 2a).
//
// Implements the same RestaurantRepository the demo store does, so the
// approved screens need no redesign. Reads come from the hub's business
// state; every change is a hub command, decided by the hub's own rules
// (permissions, revisions, balances). Nothing here invents a payment,
// a reference or a price.
//
// Not on the hub yet, so refused here with a message (see [refusals]):
// digital payments (they need the SMS phone, Phase 3), tip payouts and
// added tips (Phase 3), stock and expenses (Phase 4).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hub_core/hub_core.dart' as hc;

import '../domain/models.dart';
import '../domain/restaurant_repository.dart';
import 'hub_port.dart';
import 'hub_side.dart';

class HubRestaurantStore extends ChangeNotifier
    implements RestaurantRepository {
  HubRestaurantStore({
    required this.port,
    required this.actor,
    required this.restaurantName,
    required this.restaurantArea,
    required this.verifyPin,
    this.onProfile,
    this.side,
  }) {
    _sub = port.events.listen(_onEvent);
    _changedSub = port.changed.listen((_) => notifyListeners());
    _lateSub = port.lateRefusals.listen(
      (l) => _refuse(
        _actionFor(l.cmd.type),
        l.result.message ?? l.result.status.name,
      ),
    );
  }

  /// Hub phone or staff phone; null in tests of the store alone.
  final HubSide? side;
  late final StreamSubscription<void> _changedSub;
  late final StreamSubscription<LateRefusal> _lateSub;

  static String _actionFor(String type) => switch (type.split('.').first) {
    'visit' => 'Table',
    'order' => 'Order',
    'payment' => 'Payment',
    'adjustment' => 'Bill',
    'menu_item' || 'menu_category' => 'Menu',
    'staff' => 'Staff',
    'tax_setting' => 'Tax',
    'dining_table' => 'Tables',
    _ => type,
  };

  final HubPort port;

  /// The signed-in staff member: every command is sent in their name.
  final String? Function() actor;

  @override
  String restaurantName;
  @override
  Bilingual restaurantArea;

  /// Saves a changed café name and area (kept on this device, not on the
  /// hub yet).
  final void Function(String name, String area)? onProfile;

  /// Checks a staff PIN (kept on this device; never sent to the hub).
  final bool Function(String staffId, String pin) verifyPin;
  late final StreamSubscription<hc.HubEvent> _sub;
  var _commandNo = 0;

  /// Changes the hub refused, newest last; the app shows them.
  @override
  final List<Refusal> refusals = [];

  @override
  void dispose() {
    _sub.cancel();
    _changedSub.cancel();
    _lateSub.cancel();
    unawaited(side?.close());
    super.dispose();
  }

  /// Closes the hub side and waits for it (tests; the app just disposes).
  Future<void> close() async {
    await side?.close();
  }

  // ---------- people and phones (stage 3) ----------

  @override
  HubConnection get connection => side?.connection ?? HubConnection.hub;

  /// May the signed-in person add staff and make codes? (The hub checks
  /// enrolling too; codes are made here, so this is the check for them.)
  bool _canManageStaff(String who) {
    final s = _v.stateOf(who);
    if (s == null) return false;
    final roles = {
      for (final r in s['roles'] as List<Object?>? ?? const [])
        ...hc.StaffRole.values.where((v) => v.name == r),
    };
    final delegations = {
      for (final p in s['delegations'] as List<Object?>? ?? const [])
        ...hc.Perm.values.where((v) => v.name == p),
    };
    return hc.effectiveGrant(
          hc.ActorRecord(
            id: who,
            tenantId: port.tenantId,
            roles: roles,
            delegations: delegations,
          ),
          hc.Perm.manageStaff,
        ) ==
        hc.Grant.allow;
  }

  /// Checks before making a code; the reason is shown when refused.
  String? _codeMaker() {
    final who = actor();
    if (who == null) return _no('Staff', 'Sign in first.');
    if (side?.makesCodes != true) {
      return _no('Staff', 'Add staff on the café hub phone.');
    }
    if (!_canManageStaff(who)) {
      return _no('Staff', 'Only the owner or a manager adds staff.');
    }
    return who;
  }

  String? _no(String action, String message) {
    _refuse(action, message);
    return null;
  }

  StaffInvite _invite(String staffId, String name) {
    final c = side!.issueCode(staffId)!;
    return StaffInvite(
      staffId: staffId,
      staffName: name,
      code: hc.formatJoinCode(c.code),
      hubAddresses: side!.addresses,
      validFor: c.expiresAt.difference(port.now()),
    );
  }

  @override
  StaffInvite? addStaff(String name, StaffRole role) {
    if (_codeMaker() == null) return null;
    final id = _newId('staff');
    final clean = name.trim();
    if (!_send('Staff', 'staff.enroll', id, {'name': clean})) return null;
    final hubRole = switch (role) {
      StaffRole.waiter => 'waiter',
      StaffRole.cashier => 'cashier',
      StaffRole.kitchen => 'kitchen',
      StaffRole.owner => 'manager',
    };
    if (!_send('Staff', 'staff.set_roles', id, {
      'actor_id': id,
      'roles': [hubRole],
      'delegations': const <String>[],
    })) {
      return null;
    }
    return _invite(id, clean);
  }

  @override
  StaffInvite? newInvite(String staffId) {
    if (_codeMaker() == null) return null;
    final s = staffById(staffId);
    if (s == null) {
      _refuse('Staff', 'No such person.');
      return null;
    }
    return _invite(staffId, s.name.en);
  }

  @override
  Future<JoinOutcome> joinHere(String code, String pin) async {
    final side = this.side;
    if (side == null) return const JoinOutcome.failed('joinWrong');
    try {
      final (id, name) = await side.redeem(code);
      side.savePin(id, pin);
      notifyListeners();
      return JoinOutcome.joined(id, name);
    } on hc.JoinException catch (e) {
      return JoinOutcome.failed(switch (e.message) {
        'unauthenticated' || 'deviceRevoked' => 'joinRemoved',
        _ => 'joinWrong',
      });
    } on Exception {
      return const JoinOutcome.failed('joinOffline');
    }
  }

  // ---------- reading the hub ----------

  hc.DomainView get _v => port.view;

  Iterable<(String, Map<String, Object?>)> _all(String table) sync* {
    for (final id in _v.idsOf(table)) {
      final s = _v.stateOf(id);
      if (s != null) yield (id, s);
    }
  }

  String get _nowIso => port.now().toUtc().toIso8601String();

  DateTime? _time(Object? iso) =>
      iso is String ? DateTime.parse(iso).toLocal() : null;

  int _minutesSince(Object? iso) {
    final t = _time(iso);
    if (t == null) return 0;
    final m = port.now().difference(t).inMinutes;
    return m < 0 ? 0 : m;
  }

  /// The open visit at [tableId], if any.
  (String, Map<String, Object?>)? _openVisit(String tableId) {
    for (final (id, s) in _all('visit')) {
      if (s['table_id'] == tableId && s['status'] == 'open') return (id, s);
    }
    return null;
  }

  // ---------- staff and PIN ----------

  static const _palette = [
    0xFF1F6FB2,
    0xFF2E8B57,
    0xFFB8860B,
    0xFF8E44AD,
    0xFFC0392B,
    0xFF16A085,
    0xFFD35400,
  ];

  StaffMember _staff(String id, Map<String, Object?> s) {
    final name = (s['name'] as String?) ?? id;
    final roles = (s['roles'] as List<Object?>? ?? const []).toSet();
    final role = roles.contains('owner') || roles.contains('manager')
        ? StaffRole.owner
        : roles.contains('cashier')
        ? StaffRole.cashier
        : roles.contains('kitchen')
        ? StaffRole.kitchen
        : StaffRole.waiter;
    final parts = name.trim().split(RegExp(r'\s+'));
    final initials = parts
        .take(2)
        .map((p) => p.isEmpty ? '' : String.fromCharCode(p.runes.first))
        .map((c) => c.toUpperCase())
        .join();
    return StaffMember(
      id: id,
      name: Bilingual(name, name),
      role: role,
      initials: initials,
      colorValue: _palette[id.hashCode.abs() % _palette.length],
    );
  }

  @override
  List<StaffMember> get staff => [
    for (final (id, s) in _all('staff_member'))
      if (s['active'] == true &&
          (s['roles'] as List<Object?>? ?? const []).isNotEmpty)
        _staff(id, s),
  ];

  @override
  StaffMember? staffById(String id) {
    final s = _v.stateOf(id);
    return s == null || !_v.idsOf('staff_member').contains(id)
        ? null
        : _staff(id, s);
  }

  final Map<String, int> _pinFailures = {};
  final Map<String, DateTime> _pinLockedUntil = {};
  static const _maxPinFailures = 5;
  static const _pinLock = Duration(seconds: 30);

  @override
  PinResult checkPin(String staffId, String pin, {DateTime? now}) {
    final t = now ?? port.now();
    final until = _pinLockedUntil[staffId];
    if (until != null && t.isBefore(until)) {
      return PinResult.locked(until.difference(t));
    }
    if (staffById(staffId) != null && verifyPin(staffId, pin)) {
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

  // ---------- menu ----------

  @override
  List<MenuCategory> get categories {
    final list = [
      for (final (id, s) in _all('menu_category'))
        if (s['active'] == true) (id, s),
    ]..sort((a, b) => (a.$2['sort']! as int).compareTo(b.$2['sort']! as int));
    return [
      for (final (id, s) in list)
        MenuCategory(
          id,
          Bilingual(s['name_en']! as String, s['name_am']! as String),
        ),
    ];
  }

  MenuItem _item(String id, Map<String, Object?> s) => MenuItem(
    id: id,
    categoryId: s['category_id']! as String,
    name: Bilingual(s['name_en']! as String, s['name_am']! as String),
    description: const Bilingual('', ''),
    priceSantim: s['price_santim']! as int,
    art: dishArtFor(s['name_en']! as String),
    available: s['available'] == true,
  );

  @override
  List<MenuItem> get menu {
    final list = [for (final e in _all('menu_item')) e]
      ..sort((a, b) => (a.$2['sort']! as int).compareTo(b.$2['sort']! as int));
    return [for (final (id, s) in list) _item(id, s)];
  }

  void _setItem(String itemId, {int? price, bool? available}) {
    final s = _v.stateOf(itemId);
    if (s == null) return;
    _send('Menu', 'menu_item.set', itemId, {
      'category_id': s['category_id'],
      'name_en': s['name_en'],
      'name_am': s['name_am'],
      'price_santim': price ?? s['price_santim'],
      'available': available ?? s['available'],
      'sort': s['sort'],
    });
  }

  @override
  void setItemAvailable(String itemId, bool available) =>
      _setItem(itemId, available: available);

  @override
  void setItemPrice(String itemId, int priceSantim) =>
      _setItem(itemId, price: priceSantim);

  @override
  bool get isDemo => false;

  // ---------- first-run setup ----------

  bool get _hasTax => hc.currentTaxSetting(_v, _nowIso) != null;

  @override
  bool get needsSetup => tables.isEmpty || menu.isEmpty || !_hasTax;

  /// Writes what is still missing, so an interrupted setup can be finished
  /// without making the tables or the menu twice.
  @override
  void completeSetup(CafeSetup setup) {
    if (actor() == null) {
      _refuse('Setup', 'Sign in first.');
      return;
    }
    final name = setup.name.trim(), area = setup.area.trim();
    if (name.isNotEmpty) {
      restaurantName = name;
      restaurantArea = Bilingual(area, area);
      onProfile?.call(name, area);
    }
    if (!_hasTax && !_sendTax(setup.tax)) return;
    if (tables.isEmpty) {
      for (final t in setup.tables) {
        if (!_send('Tables', 'dining_table.set', _newId('table'), {
          'label': t.label,
          'area': t.area,
          'seats': t.seats,
          'active': true,
        })) {
          return;
        }
      }
    }
    if (menu.isEmpty) {
      final sections = <String, String>{};
      var sort = 0;
      for (final item in setup.menu) {
        final cat = sections[item.section] ??= () {
          final id = _newId('cat');
          final (en, am) = item.section == 'drinks'
              ? ('Drinks', 'መጠጦች')
              : ('Food', 'ምግብ');
          _send('Menu', 'menu_category.set', id, {
            'name_en': en,
            'name_am': am,
            'sort': item.section == 'drinks' ? 1 : 2,
            'active': true,
          });
          return id;
        }();
        final am = item.name.am.trim().isEmpty ? item.name.en : item.name.am;
        if (!_send('Menu', 'menu_item.set', _newId('item'), {
          'category_id': cat,
          'name_en': item.name.en.trim(),
          'name_am': am.trim(),
          'price_santim': item.priceSantim,
          'available': true,
          'sort': sort++,
        })) {
          return;
        }
      }
    }
    notifyListeners();
  }

  // ---------- tables ----------

  DiningTable _table(String id, Map<String, Object?> s) {
    final t = DiningTable(
      id: id,
      label: s['label']! as String,
      area: s['area']! as String,
      seats: s['seats']! as int,
    );
    final open = _openVisit(id);
    if (open == null) return t;
    final (visitId, v) = open;
    final orders = _visitOrders(visitId)
        .where((o) => o.status != OrderStatus.cancelled)
        .toList();
    t
      ..guests = (v['guests'] as int?) ?? 0
      ..waiterId = v['opened_by'] as String?
      ..seatedMinutesAgo = _minutesSince(v['opened_at'])
      ..status = v['bill_requested_at'] != null
          ? TableStatus.billRequested
          : orders.isEmpty
          ? TableStatus.seated
          : orders.any((o) => o.status == OrderStatus.ready)
          ? TableStatus.ready
          : TableStatus.ordered;
    return t;
  }

  @override
  List<DiningTable> get tables => [
    for (final (id, s) in _all('dining_table'))
      if (s['active'] == true) _table(id, s),
  ];

  @override
  List<String> get areas => [
    for (final a in {for (final t in tables) t.area}) a,
  ];

  @override
  DiningTable tableById(String id) {
    final s = _v.stateOf(id);
    if (s == null || !_v.idsOf('dining_table').contains(id)) {
      throw StateError('no table $id');
    }
    return _table(id, s);
  }

  @override
  void seatTable(String tableId, int guests, String waiterId) {
    if (_openVisit(tableId) != null) return;
    _send('Seat', 'visit.open', _newId('v'), {
      'table_id': tableId,
      'guests': guests.clamp(1, 50),
    }, as: waiterId);
  }

  @override
  void requestBill(String tableId) {
    final open = _openVisit(tableId);
    if (open == null || open.$2['bill_requested_at'] != null) return;
    _send('Bill', 'visit.request_bill', open.$1, const {});
  }

  // ---------- orders ----------

  TaxSettings _tax(Map<String, Object?> o) {
    final setting = _v.stateOf(o['tax_setting_id']! as String);
    return TaxSettings(
      serviceBp: o['service_bp']! as int,
      vatBp: o['vat_bp']! as int,
      pricesIncludeVat: o['prices_include_vat']! as bool,
      effectiveFrom:
          _time(setting?['effective_from']) ?? DateTime.utc(2026).toLocal(),
    );
  }

  Order _order(String id, Map<String, Object?> o) {
    final visit = _v.stateOf(o['visit_id']! as String)!;
    final lines = [
      for (final raw in o['lines']! as List<Object?>)
        () {
          final l = raw! as Map<String, Object?>;
          final itemId = l['item_id']! as String;
          final current = _v.stateOf(itemId);
          final item = MenuItem(
            id: itemId,
            categoryId: (current?['category_id'] as String?) ?? '',
            name: Bilingual(l['name_en']! as String, l['name_am']! as String),
            description: const Bilingual('', ''),
            // The price the order was taken at, never today's price.
            priceSantim: l['unit_price_santim']! as int,
            art: dishArtFor(l['name_en']! as String),
          );
          final line = OrderLine(
            item,
            l['qty']! as int,
            note: (l['note'] as String?) ?? '',
          )..readyQty = l['ready_qty']! as int;
          final issue = l['issue'];
          if (issue is String) {
            line.issue = IssueReason.values.firstWhere(
              (r) => r.name == issue,
              orElse: () => IssueReason.other,
            );
          }
          return line;
        }(),
    ];
    final status = switch (o['status']) {
      'cancelled' => OrderStatus.cancelled,
      _ when visit['status'] == 'closed' => OrderStatus.paid,
      'served' => OrderStatus.served,
      'ready' => OrderStatus.ready,
      _ when o['started_at'] != null => OrderStatus.preparing,
      _ => OrderStatus.newOrder,
    };
    return Order(
        id: id,
        number: o['number']! as int,
        tableId: visit['table_id']! as String,
        waiterId: o['placed_by']! as String,
        lines: lines,
        minutesAgo: _minutesSince(o['placed_at']),
        status: status,
        tax: _tax(o),
        placedAt: _time(o['placed_at']),
      )
      ..readyAt = _time(o['ready_at'])
      ..servedAt = _time(o['served_at'])
      ..paidAt = status == OrderStatus.paid ? _time(visit['closed_at']) : null
      ..cancelReason = o['cancel_reason'] as String?
      ..cancelledAt = _time(o['cancelled_at']);
  }

  List<Order> _visitOrders(String visitId) => [
    for (final (id, o) in _all('customer_order'))
      if (o['visit_id'] == visitId) _order(id, o),
  ];

  @override
  List<Order> get orders => [
    for (final (id, o) in _all('customer_order')) _order(id, o),
  ];

  @override
  List<Order> ordersForTable(String tableId) {
    final open = _openVisit(tableId);
    if (open == null) return const [];
    return [
      for (final o in _visitOrders(open.$1))
        if (o.status != OrderStatus.cancelled && o.status != OrderStatus.paid)
          o,
    ];
  }

  Order? _orderById(String id) {
    final o = _v.stateOf(id);
    return o == null || !_v.idsOf('customer_order').contains(id)
        ? null
        : _order(id, o);
  }

  @override
  Order submitOrder({
    required String tableId,
    required String waiterId,
    required List<OrderLine> lines,
    bool fromGuestQr = false,
  }) {
    if (_openVisit(tableId) == null) {
      seatTable(tableId, 2, waiterId);
    }
    final open = _openVisit(tableId);
    final id = _newId('o');
    if (open != null) {
      _send('Order', 'order.place', id, {
        'visit_id': open.$1,
        'lines': [
          for (final l in lines)
            {
              'item_id': l.item.id,
              'qty': l.qty,
              if (l.note.trim().isNotEmpty) 'note': l.note.trim(),
            },
        ],
      }, as: waiterId);
    }
    // The order as the hub took it (its prices), or as asked when refused.
    return _orderById(id) ??
        Order(
          id: id,
          number: 0,
          tableId: tableId,
          waiterId: waiterId,
          lines: lines,
          minutesAgo: 0,
          status: OrderStatus.cancelled,
        );
  }

  @override
  void advanceOrder(String orderId) {
    final o = _orderById(orderId);
    if (o == null) return;
    switch (o.status) {
      case OrderStatus.newOrder:
        _send('Kitchen', 'order.start', orderId, const {});
      case OrderStatus.preparing:
        for (var i = 0; i < o.lines.length; i++) {
          final l = o.lines[i];
          if (l.readyQty < l.qty) {
            _send('Kitchen', 'order.mark_ready', orderId, {
              'line_no': i + 1,
              'ready_qty': l.qty,
            });
          }
        }
      case OrderStatus.ready:
        _send('Serve', 'order.serve', orderId, const {});
        _closeIfSettled(o.tableId);
      case OrderStatus.served:
      case OrderStatus.paid:
      case OrderStatus.cancelled:
        return;
    }
  }

  @override
  void markLineReady(String orderId, int lineIndex) {
    final o = _orderById(orderId);
    if (o == null || o.status != OrderStatus.preparing) return;
    if (lineIndex < 0 || lineIndex >= o.lines.length) return;
    final l = o.lines[lineIndex];
    if (l.readyQty >= l.qty) return;
    _send('Kitchen', 'order.mark_ready', orderId, {
      'line_no': lineIndex + 1,
      'ready_qty': l.readyQty + 1,
    });
  }

  @override
  void reportIssue(String orderId, int lineIndex, IssueReason reason) => _send(
    'Kitchen',
    'order.report_issue',
    orderId,
    {'line_no': lineIndex + 1, 'issue': reason.name},
  );

  @override
  void rejectOrder(String orderId, String reason) =>
      _send('Kitchen', 'order.reject', orderId, {'reason': reason});

  // ---------- tax ----------

  @override
  TaxSettings get taxSettings {
    final id = hc.currentTaxSetting(_v, _nowIso);
    final s = id == null ? null : _v.stateOf(id);
    if (s == null) return TaxSettings.initial;
    return TaxSettings(
      serviceBp: s['service_bp']! as int,
      vatBp: s['vat_bp']! as int,
      pricesIncludeVat: s['prices_include_vat']! as bool,
      effectiveFrom: _time(s['effective_from'])!,
    );
  }

  /// A new setting from now on: the hub never edits one, so bills already
  /// taken keep their rates.
  @override
  void setTaxSettings(TaxSettings s) => _sendTax(s);

  bool _sendTax(TaxSettings s) {
    final from = s.effectiveFrom.toUtc().isAfter(port.now().toUtc())
        ? s.effectiveFrom.toUtc()
        : port.now().toUtc();
    return _send('Tax', 'tax_setting.set', _newId('tax'), {
      'service_bp': s.serviceBp,
      'vat_bp': s.vatBp,
      'prices_include_vat': s.pricesIncludeVat,
      'effective_from': from.toIso8601String(),
    });
  }

  // ---------- bills ----------

  @override
  BillTotals billFor(String tableId) => BillTotals.of(ordersForTable(tableId));

  /// Hub ids of adjustments, numbered for the screens (stable per run).
  final Map<String, int> _adjNo = {};
  final Map<int, String> _adjId = {};

  int _adjustmentNo(String id) => _adjNo.putIfAbsent(id, () {
    final n = _adjNo.length + 1;
    _adjId[n] = id;
    return n;
  });

  BillAdjustment _adjustment(String id, Map<String, Object?> a) {
    final visit = _v.stateOf(a['visit_id']! as String)!;
    final lineNo = a['line_no'] as int?;
    return BillAdjustment(
        id: _adjustmentNo(id),
        tableId: visit['table_id']! as String,
        kind: a['kind'] == 'line_void'
            ? AdjustmentKind.lineVoid
            : AdjustmentKind.discount,
        amountSantim: a['amount_santim']! as int,
        reason: a['reason']! as String,
        requestedBy: a['requested_by']! as String,
        orderId: a['order_id'] as String?,
        lineIndex: lineNo == null ? null : lineNo - 1,
        qty: a['qty'] as int?,
      )
      ..status = switch (a['status']) {
        'approved' => AdjustmentStatus.approved,
        'rejected' => AdjustmentStatus.rejected,
        _ => AdjustmentStatus.pending,
      }
      ..decidedBy = a['decided_by'] as String?
      ..closed = visit['status'] == 'closed';
  }

  @override
  List<BillAdjustment> adjustmentsFor(String tableId) {
    final open = _openVisit(tableId);
    if (open == null) return const [];
    return [
      for (final (id, a) in _all('bill_adjustment'))
        if (a['visit_id'] == open.$1) _adjustment(id, a),
    ];
  }

  @override
  List<BillAdjustment> get pendingAdjustments => [
    for (final (id, a) in _all('bill_adjustment'))
      if (a['status'] == 'pending' &&
          _v.stateOf(a['visit_id']! as String)?['status'] == 'open')
        _adjustment(id, a),
  ];

  @override
  int dueFor(String tableId) {
    final open = _openVisit(tableId);
    return open == null ? 0 : hc.visitBalance(_v, open.$1).$1;
  }

  @override
  int paidFor(String tableId) {
    final open = _openVisit(tableId);
    return open == null ? 0 : hc.visitBalance(_v, open.$1).$2;
  }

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
    final open = _openVisit(tableId);
    if (open == null) return null;
    final id = _newId('adj');
    final ok = _send('Adjustment', 'adjustment.request', id, {
      'visit_id': open.$1,
      if (kind == AdjustmentKind.lineVoid) ...{
        'kind': 'line_void',
        'order_id': orderId,
        'line_no': (lineIndex ?? -1) + 1,
        'qty': qty,
      } else ...{
        'kind': 'discount',
        'amount_santim': amountSantim,
      },
      'reason': reason,
    }, as: requestedBy);
    if (!ok) return null;
    // The owner's own request is approved at once (the hub allows it).
    final roles = _v.stateOf(requestedBy)?['roles'];
    if (roles is List && roles.contains('owner')) {
      _send('Approve', 'adjustment.decide', id, const {
        'approve': true,
      }, as: requestedBy);
      _closeIfSettled(tableId);
    }
    final s = _v.stateOf(id);
    return s == null ? null : _adjustment(id, s);
  }

  @override
  bool decideAdjustment(int id, {required bool approve, required String by}) {
    final hubId = _adjId[id];
    if (hubId == null) return false;
    final a = _v.stateOf(hubId);
    final ok = _send(
      approve ? 'Approve' : 'Turn down',
      'adjustment.decide',
      hubId,
      {'approve': approve},
      as: by,
    );
    if (ok && a != null) {
      final table = _v.stateOf(a['visit_id']! as String)?['table_id'];
      if (table is String) _closeIfSettled(table);
    }
    return ok;
  }

  // ---------- payments ----------

  static const _methods = {
    PayMethod.cash: 'cash',
    PayMethod.telebirr: 'telebirr',
    PayMethod.cbeBirr: 'cbe_birr',
    PayMethod.cbeTransfer: 'bank_transfer',
  };

  PaymentRecord _payment(String id, Map<String, Object?> p) {
    final visit = _v.stateOf(p['visit_id']! as String)!;
    final tableId = visit['table_id']! as String;
    final method = _methods.entries
        .firstWhere(
          (e) => e.value == p['method'],
          orElse: () => const MapEntry(PayMethod.cash, 'cash'),
        )
        .key;
    return PaymentRecord(
      id: id,
      method: method,
      amountSantim: p['amount_santim']! as int,
      reference: (p['reference'] as String?) ?? '',
      tableLabel: (_v.stateOf(tableId)?['label'] as String?) ?? tableId,
      minutesAgo: _minutesSince(p['received_at']),
      state: MatchState.matched,
      tableId: tableId,
    )..closed = visit['status'] == 'closed';
  }

  @override
  List<PaymentRecord> get payments {
    final list =
        [
          for (final (id, p) in _all('payment'))
            if (p['status'] == 'recorded') (id, p),
        ]..sort(
          (a, b) => (b.$2['received_at']! as String).compareTo(
            a.$2['received_at']! as String,
          ),
        );
    return [for (final (id, p) in list) _payment(id, p)];
  }

  @override
  PaymentRecord startPayment(
    String tableId,
    PayMethod method, {
    int? amountSantim,
  }) {
    final open = _openVisit(tableId);
    final left = dueFor(tableId) - paidFor(tableId);
    final amount = (amountSantim ?? left).clamp(0, left);
    final id = _newId('p');
    if (method != PayMethod.cash) {
      // A digital payment is recorded with its transaction number, which
      // comes from the SMS phone (Phase 3). Never made up here.
      _refuse(
        'Payment',
        'Digital payments are recorded when the payment phone is connected. '
            'Take cash for now.',
      );
    } else if (open != null && amount > 0) {
      if (_send('Payment', 'payment.record', id, {
        'visit_id': open.$1,
        'method': 'cash',
        'amount_santim': amount,
        'tip_santim': 0,
      })) {
        _closeIfSettled(tableId);
      }
    }
    final s = _v.stateOf(id);
    if (s != null) return _payment(id, s);
    return PaymentRecord(
      id: id,
      method: method,
      amountSantim: amount,
      reference: '',
      tableLabel: (_v.stateOf(tableId)?['label'] as String?) ?? tableId,
      minutesAgo: 0,
      state: MatchState.needsReview,
      tableId: tableId,
    );
  }

  @override
  void confirmPayment(String paymentId) => _refuse(
    'Payment',
    'Matching payment SMS comes with the payment phone (Phase 3).',
  );

  @override
  void resolvePayment(String paymentId) => _refuse(
    'Payment',
    'Matching payment SMS comes with the payment phone (Phase 3).',
  );

  /// Closes the table's visit once it is paid in full, every order is
  /// served or refused and nothing waits for approval (the hub's rule).
  /// Only someone who may take payments can close it; otherwise it stays
  /// open for the cashier.
  void _closeIfSettled(String tableId) {
    final open = _openVisit(tableId);
    if (open == null) return;
    final (due, paid) = hc.visitBalance(_v, open.$1);
    if (due != paid || paid == 0) return;
    for (final (_, o) in _all('customer_order')) {
      if (o['visit_id'] == open.$1 &&
          o['status'] != 'served' &&
          o['status'] != 'cancelled') {
        return;
      }
    }
    for (final (_, a) in _all('bill_adjustment')) {
      if (a['visit_id'] == open.$1 && a['status'] == 'pending') return;
    }
    _send('Close', 'visit.close', open.$1, const {}, quiet: true);
  }

  // ---------- not on the hub yet ----------

  /// Tips taken with payments, per waiter of the table (not yet paid out:
  /// tip payouts come with shifts and cash, Phase 3).
  @override
  List<TipEntry> get tips {
    final byWaiter = <String, TipEntry>{};
    for (final (_, p) in _all('payment')) {
      final tip = (p['tip_santim'] as int?) ?? 0;
      if (p['status'] != 'recorded' || tip == 0) continue;
      final waiter = _v.stateOf(p['visit_id']! as String)?['opened_by'];
      if (waiter is! String) continue;
      final t = byWaiter.putIfAbsent(waiter, () => TipEntry(waiter, 0, 0));
      if (p['method'] == 'cash') {
        t.cashSantim += tip;
      } else {
        t.digitalSantim += tip;
      }
    }
    return byWaiter.values.toList();
  }

  @override
  void addTip(String waiterId, int santim, {required bool digital}) =>
      _refuse('Tip', 'Tips are taken with the payment on the hub.');

  @override
  void payOutTip(String waiterId) =>
      _refuse('Tip', 'Tip payouts come with shifts and cash (Phase 3).');

  @override
  List<StockItem> get stock => const [];

  @override
  void receiveStock(String stockId, double qty) =>
      _refuse('Supplies', 'Supplies come in Phase 4.');

  @override
  List<Expense> get expenses => const [];

  @override
  void addExpense(Expense e) =>
      _refuse('Expenses', 'Expenses come in Phase 4.');

  /// Payments received today (this device's day), per hour from 08:00.
  @override
  List<int> get hourlySalesSantim {
    final out = List<int>.filled(16, 0);
    final now = port.now().toLocal();
    for (final (_, p) in _all('payment')) {
      if (p['status'] != 'recorded') continue;
      final t = _time(p['received_at'])!;
      if (t.year != now.year || t.month != now.month || t.day != now.day) {
        continue;
      }
      final i = t.hour - 8;
      if (i >= 0 && i < out.length) out[i] += p['amount_santim']! as int;
    }
    return out;
  }

  // ---------- alerts, from what the hub commits ----------

  final List<StaffAlert> _alerts = [];
  var _alertNo = 0;

  @override
  List<StaffAlert> get alerts => _alerts;

  @override
  void acknowledgeAlert(int id) {
    for (final a in _alerts) {
      if (a.id == id) a.acknowledged = true;
    }
    notifyListeners();
  }

  void _alert(
    AlertKind kind,
    String? tableId, {
    String? orderId,
    String? staffId,
  }) => _alerts.add(
    StaffAlert(
      id: ++_alertNo,
      kind: kind,
      tableId: tableId,
      orderId: orderId,
      staffId: staffId,
    ),
  );

  void _settle(bool Function(StaffAlert a) done) {
    for (final a in _alerts) {
      if (!a.acknowledged && done(a)) a.acknowledged = true;
    }
  }

  void _onEvent(hc.HubEvent e) {
    final id = e.entityId;
    String? tableOfVisit(Object? visitId) => visitId is String
        ? (_v.stateOf(visitId)?['table_id'] as String?)
        : null;
    final order = e.type.startsWith('order.') ? _v.stateOf(id) : null;
    final orderTable = order == null ? null : tableOfVisit(order['visit_id']);
    final waiter = order?['placed_by'] as String?;
    switch (e.type) {
      case 'order.placed':
        _alert(AlertKind.newOrder, orderTable, orderId: id);
      case 'order.started':
        _settle((a) => a.orderId == id && a.kind == AlertKind.newOrder);
      case 'order.line_ready':
        _settle((a) => a.orderId == id && a.kind == AlertKind.newOrder);
        if (e.data['status'] == 'ready') {
          _alert(AlertKind.foodReady, orderTable, orderId: id, staffId: waiter);
        }
      case 'order.line_issue':
        _alert(
          AlertKind.kitchenIssue,
          orderTable,
          orderId: id,
          staffId: waiter,
        );
      case 'order.served':
        _settle((a) => a.orderId == id && a.kind == AlertKind.foodReady);
      case 'order.rejected':
        _settle((a) => a.orderId == id);
        _alert(
          AlertKind.orderRejected,
          orderTable,
          orderId: id,
          staffId: waiter,
        );
      case 'visit.bill_requested':
        _alert(AlertKind.billRequested, tableOfVisit(id));
      case 'adjustment.requested':
        if (_v.stateOf(id)?['status'] == 'pending') {
          _alert(AlertKind.approvalNeeded, tableOfVisit(e.data['visit_id']));
        }
      case 'adjustment.decided':
        final visitId = _v.stateOf(id)?['visit_id'];
        final stillPending = _all('bill_adjustment').any(
          (x) => x.$2['visit_id'] == visitId && x.$2['status'] == 'pending',
        );
        if (!stillPending) {
          final t = tableOfVisit(visitId);
          _settle((a) => a.kind == AlertKind.approvalNeeded && a.tableId == t);
        }
      case 'visit.closed':
        final v = _v.stateOf(id);
        final t = v?['table_id'] as String?;
        _settle((a) => a.tableId == t);
        final w = v?['opened_by'];
        if (w is String) _alert(AlertKind.paid, t, staffId: w);
    }
    notifyListeners();
  }

  // ---------- sending ----------

  String _newId(String prefix) =>
      '$prefix-${port.deviceId}-${port.now().microsecondsSinceEpoch}-'
      '${_commandNo++}';

  void _refuse(String action, String message) {
    refusals.add(Refusal(action, message));
    notifyListeners();
  }

  /// Sends one command in the signed-in staff member's name (or [as]).
  /// True when the hub committed it; otherwise the refusal is kept.
  bool _send(
    String action,
    String type,
    String entityId,
    Map<String, Object?> payload, {
    String? as,
    bool quiet = false,
  }) {
    final who = as ?? actor();
    if (who == null) {
      _refuse(action, 'Sign in first.');
      return false;
    }
    final r = port.submit(
      hc.CommandEnvelope(
        commandId:
            'cmd-${port.deviceId}-${port.now().microsecondsSinceEpoch}-'
            '${_commandNo++}',
        tenantId: port.tenantId,
        branchId: port.branchId,
        deviceId: port.deviceId,
        actorUserId: who,
        type: type,
        entityId: entityId,
        expectedRevision: port.revisionOf(entityId),
        issuedAtDevice: _nowIso,
        payload: payload,
      ),
    );
    if (r.status == hc.CommandStatus.ok) {
      notifyListeners();
      return true;
    }
    if (!quiet) _refuse(action, r.message ?? r.status.name);
    return false;
  }
}

/// Placeholder food art for a dish name, until real photos are approved.
DishArt dishArtFor(String nameEn) {
  final n = nameEn.toLowerCase();
  for (final (key, art) in const [
    ('macchiato', DishArt.macchiato),
    ('buna', DishArt.coffee),
    ('coffee', DishArt.coffee),
    ('shai', DishArt.tea),
    ('tea', DishArt.tea),
    ('juice', DishArt.juice),
    ('spris', DishArt.juice),
    ('tej', DishArt.tej),
    ('water', DishArt.water),
    ('ambo', DishArt.water),
    ('shiro', DishArt.shiro),
    ('doro', DishArt.doroWat),
    ('kitfo', DishArt.kitfo),
    ('tibs', DishArt.tibs),
    ('beyaynetu', DishArt.beyaynetu),
    ('firfir', DishArt.firfir),
    ('ful', DishArt.ful),
    ('pasta', DishArt.pasta),
  ]) {
    if (n.contains(key)) return art;
  }
  return DishArt.beyaynetu;
}
