import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../app/strings.dart';
import '../app/theme.dart';
import '../domain/models.dart';
import 'common.dart';

/// "Removed: 1× Shiro · Returned by guest" or "Discount · Regular guest".
String adjustmentLabel(BuildContext context, BillAdjustment a) {
  if (a.kind == AdjustmentKind.discount) {
    return '${context.t('discount')} · ${a.reason}';
  }
  final repo = context.repo;
  final order = repo.orders.where((o) => o.id == a.orderId);
  final name = order.isEmpty
      ? '?'
      : context.b(order.first.lines[a.lineIndex!].item.name);
  return '${context.t('removed')}: ${a.qty}× $name · ${a.reason}';
}

/// A pending adjustment with Approve / Decline for the owner, or a
/// "waiting for approval" note for everyone else.
class ApprovalTile extends StatelessWidget {
  const ApprovalTile({super.key, required this.adjustment, this.dense = false});
  final BillAdjustment adjustment;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final me = context.me;
    final a = adjustment;
    final who = repo.staffById(a.requestedBy);
    final owner = me?.role == StaffRole.owner;
    return Padding(
      key: Key('adj-${a.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.hourglass_top_rounded,
                size: 18,
                color: BulaColors.accentInk,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${dense ? '' : '${repo.tableById(a.tableId).label} · '}'
                  '${adjustmentLabel(context, a)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '-${formatBirr(a.amountSantim)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 24, top: 2),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  who == null
                      ? context.t('pendingApproval')
                      : '${context.t('pendingApproval')} · ${context.t('requestedBy').replaceFirst('{n}', context.b(who.name).split(' ').first)}',
                  style: const TextStyle(color: BulaColors.muted, fontSize: 12),
                ),
                if (owner) ...[
                  FilledButton(
                    key: Key('adj-approve-${a.id}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: BulaColors.green,
                      minimumSize: const Size(0, 36),
                    ),
                    onPressed: () => _decide(context, approve: true),
                    child: Text(context.t('approve')),
                  ),
                  OutlinedButton(
                    key: Key('adj-decline-${a.id}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                    ),
                    onPressed: () => _decide(context, approve: false),
                    child: Text(context.t('decline')),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _decide(BuildContext context, {required bool approve}) {
    final ok = context.repo.decideAdjustment(
      adjustment.id,
      approve: approve,
      by: context.me!.id,
    );
    if (!ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t('adjRefused'))));
    }
  }
}

void _afterRequest(BuildContext context, BillAdjustment? a) {
  final msg = a == null
      ? context.t('adjRefused')
      : a.status == AdjustmentStatus.pending
      ? context.t('askApproval')
      : null;
  if (msg != null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// Asks to take portions of an order line off the bill.
Future<void> requestRemoval(
  BuildContext context,
  String tableId,
  Order order,
  int lineIndex,
) async {
  final repo = context.repo;
  final me = context.me!;
  final line = order.lines[lineIndex];
  var qty = 1;
  final reason = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '${c.t('removeItem')} · ${c.b(line.item.name)}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(c.t('removeWhy')),
              trailing: line.qty > 1
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const Key('remove-qty-minus'),
                          onPressed: qty > 1
                              ? () => setState(() => qty--)
                              : null,
                          icon: const Icon(Icons.remove_rounded),
                        ),
                        Text(
                          '$qty / ${line.qty}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        IconButton(
                          key: const Key('remove-qty-plus'),
                          onPressed: qty < line.qty
                              ? () => setState(() => qty++)
                              : null,
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    )
                  : null,
            ),
            for (final r in const [
              'reasonReturned',
              'reasonWrong',
              'reasonCold',
              'reasonNotServed',
            ])
              ListTile(
                key: Key('remove-reason-$r'),
                leading: const Icon(Icons.remove_circle_outline_rounded),
                title: Text(c.t(r)),
                onTap: () => Navigator.pop(c, tr(r, 'en')),
              ),
          ],
        ),
      ),
    ),
  );
  if (reason == null || !context.mounted) return;
  final a = repo.requestAdjustment(
    tableId: tableId,
    kind: AdjustmentKind.lineVoid,
    reason: reason,
    requestedBy: me.id,
    orderId: order.id,
    lineIndex: lineIndex,
    qty: qty,
  );
  _afterRequest(context, a);
}

/// Asks for a discount on the open bill.
Future<void> requestDiscount(BuildContext context, String tableId) async {
  final repo = context.repo;
  final me = context.me!;
  final open = repo.dueFor(tableId) - repo.paidFor(tableId);
  final result = await showModalBottomSheet<(int, String)>(
    context: context,
    builder: (c) {
      var amount = 0;
      var reason = '';
      final options = <(String, int)>[
        ('5%', open * 5 ~/ 100),
        ('10%', open * 10 ~/ 100),
        // Down to the whole 10 birr.
        (c.t('reasonRound'), open % 1000),
      ];
      return StatefulBuilder(
        builder: (c, setState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  c.t('discount'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, v) in options)
                      if (v > 0)
                        BulaChip(
                          key: Key('discount-$label'),
                          label: '$label · ${formatBirr(v)}',
                          selected: amount == v,
                          onTap: () => setState(() => amount = v),
                        ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  c.t('discountWhy'),
                  style: const TextStyle(color: BulaColors.muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final r in const [
                      'reasonRegular',
                      'reasonLate',
                      'reasonStaffMeal',
                      'reasonRound',
                    ])
                      BulaChip(
                        key: Key('discount-reason-$r'),
                        label: c.t(r),
                        selected: reason == tr(r, 'en'),
                        onTap: () => setState(() => reason = tr(r, 'en')),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('discount-send'),
                  onPressed: amount > 0 && reason.isNotEmpty
                      ? () => Navigator.pop(c, (amount, reason))
                      : null,
                  child: Text(
                    amount > 0
                        ? '${c.t('discount')} · ${formatBirr(amount)}'
                        : c.t('discount'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  if (result == null || !context.mounted) return;
  final a = repo.requestAdjustment(
    tableId: tableId,
    kind: AdjustmentKind.discount,
    reason: result.$2,
    requestedBy: me.id,
    amountSantim: result.$1,
  );
  _afterRequest(context, a);
}

/// One line of the internal receipt: a label with an amount, a rule, or a
/// plain line of text.
typedef ReceiptRow = ({String left, String? right, bool rule});

List<ReceiptRow> receiptRowsFor(BuildContext context, String tableId) {
  final repo = context.repo;
  ReceiptRow row(String left, String right) =>
      (left: left, right: right, rule: false);
  ReceiptRow text(String t) => (left: t, right: null, rule: false);
  const ReceiptRow rule = (left: '', right: null, rule: true);
  String b(int s) => formatBirr(s, withUnit: false);
  final bill = repo.billFor(tableId);
  final adjustments = repo
      .adjustmentsFor(tableId)
      .where((a) => a.status == AdjustmentStatus.approved);
  final due = repo.dueFor(tableId);
  final paid = repo.paidFor(tableId);
  final payments = repo.payments.where(
    (p) => p.tableId == tableId && !p.closed && p.state == MatchState.matched,
  );
  return [
    text(repo.restaurantName),
    text('${context.t('table')} ${repo.tableById(tableId).label}'),
    rule,
    for (final o in repo.ordersForTable(tableId))
      for (final l in o.lines)
        row('${l.qty}× ${context.b(l.item.name)}', b(l.totalSantim)),
    rule,
    row(context.t('subtotal'), b(bill.subtotal)),
    row(context.t('serviceLabel'), b(bill.service)),
    if (!bill.tax.pricesIncludeVat) row('VAT', b(bill.vat)),
    for (final a in adjustments)
      row(adjustmentLabel(context, a), '-${b(a.amountSantim)}'),
    row(context.t('total').toUpperCase(), b(due)),
    if (bill.tax.pricesIncludeVat) row('incl. VAT', b(bill.vat)),
    for (final p in payments)
      row(payLabel(context, p.method), b(p.amountSantim)),
    row(context.t('balance'), b(due - paid)),
    rule,
    text(context.t('notFiscal')),
  ];
}

/// The internal receipt of a table's open bill, 32 columns wide, as a small
/// receipt printer would print it. Never a fiscal receipt.
String receiptTextFor(BuildContext context, String tableId) {
  const w = 32;
  String line(ReceiptRow r) {
    if (r.rule) return '-' * w;
    final right = r.right;
    if (right == null) return r.left;
    final room = w - right.length - 1;
    final l = r.left.length > room ? r.left.substring(0, room) : r.left;
    return '${l.padRight(room)} $right';
  }

  return receiptRowsFor(context, tableId).map(line).join('\n');
}

/// Shows the receipt on screen as label and amount rows, so it lines up in
/// any script and font; [receiptTextFor] is the printer's copy.
Future<void> showReceipt(BuildContext context, String tableId) =>
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.t('receiptTitle')),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              key: const Key('receipt-text'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in receiptRowsFor(context, tableId))
                  if (r.rule)
                    const Divider(height: 12)
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Text(r.left)),
                          if (r.right != null) ...[
                            const SizedBox(width: 12),
                            Text(
                              r.right!,
                              style: const TextStyle(
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(c.t('close')),
          ),
        ],
      ),
    );
