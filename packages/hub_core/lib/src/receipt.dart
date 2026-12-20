/// The internal (non-fiscal) receipt of one visit: what was ordered, what
/// was taken off, what was paid. Built from the same entity states the hub
/// keeps, so the receipt and the hub's balance can never disagree.
library;

import 'domain_commands.dart';

/// One printed line: an order line, with portions taken off shown apart.
class ReceiptLine {
  const ReceiptLine({
    required this.orderNumber,
    required this.nameEn,
    required this.nameAm,
    required this.qty,
    required this.unitPriceSantim,
  });
  final int orderNumber;
  final String nameEn;
  final String nameAm;
  final int qty;
  final int unitPriceSantim;
  int get amountSantim => qty * unitPriceSantim;
}

/// An approved adjustment: a line taken off, or a discount.
class ReceiptAdjustment {
  const ReceiptAdjustment({
    required this.kind,
    required this.reason,
    required this.amountSantim,
    this.label,
  });
  final String kind;
  final String reason;
  final int amountSantim;

  /// "1× Doro Wat" for a line taken off; null for a discount.
  final String? label;
}

class ReceiptPayment {
  const ReceiptPayment({
    required this.method,
    required this.amountSantim,
    required this.tipSantim,
    this.reference,
  });
  final String method;
  final int amountSantim;
  final int tipSantim;
  final String? reference;
}

class VisitReceipt {
  const VisitReceipt({
    required this.visitId,
    required this.tableLabel,
    required this.openedAt,
    required this.closed,
    required this.lines,
    required this.subtotalSantim,
    required this.serviceSantim,
    required this.vatSantim,
    required this.pricesIncludeVat,
    required this.adjustments,
    required this.dueSantim,
    required this.payments,
  });
  final String visitId;
  final String tableLabel;
  final String openedAt;
  final bool closed;
  final List<ReceiptLine> lines;

  /// Sums of the orders' own snapshots (cancelled orders left out).
  final int subtotalSantim;
  final int serviceSantim;
  final int vatSantim;
  final bool pricesIncludeVat;
  final List<ReceiptAdjustment> adjustments;

  /// What the visit owes: orders less approved adjustments. Same number as
  /// [visitBalance].
  final int dueSantim;
  final List<ReceiptPayment> payments;

  int get paidSantim => payments.fold(0, (s, p) => s + p.amountSantim);
  int get tipsSantim => payments.fold(0, (s, p) => s + p.tipSantim);
  int get balanceSantim => dueSantim - paidSantim;
}

/// Receipt of [visitId] from [v]. Throws [ArgumentError] for an unknown
/// visit.
VisitReceipt visitReceipt(DomainView v, String visitId) {
  final visit = v.stateOf(visitId);
  if (visit == null || !v.idsOf('visit').contains(visitId)) {
    throw ArgumentError('unknown visit $visitId');
  }
  final table = v.stateOf(visit['table_id']! as String);
  final lines = <ReceiptLine>[];
  var subtotal = 0, service = 0, vat = 0;
  var include = true;
  final numbers = <String, int>{};
  for (final id in v.idsOf('customer_order')) {
    final o = v.stateOf(id)!;
    if (o['visit_id'] != visitId) continue;
    numbers[id] = o['number']! as int;
    if (o['status'] == 'cancelled') continue;
    subtotal += o['subtotal_santim']! as int;
    service += o['service_santim']! as int;
    vat += o['vat_santim']! as int;
    include = o['prices_include_vat']! as bool;
    for (final l in o['lines']! as List<Object?>) {
      final line = l! as Map<String, Object?>;
      lines.add(
        ReceiptLine(
          orderNumber: o['number']! as int,
          nameEn: line['name_en']! as String,
          nameAm: line['name_am']! as String,
          qty: line['qty']! as int,
          unitPriceSantim: line['unit_price_santim']! as int,
        ),
      );
    }
  }
  final adjustments = <ReceiptAdjustment>[];
  for (final id in v.idsOf('bill_adjustment')) {
    final a = v.stateOf(id)!;
    if (a['visit_id'] != visitId || a['status'] != 'approved') continue;
    final oid = a['order_id'] as String?;
    if (oid != null && v.stateOf(oid)!['status'] == 'cancelled') continue;
    String? label;
    if (oid != null) {
      final order = v.stateOf(oid)!;
      for (final l in order['lines']! as List<Object?>) {
        final line = l! as Map<String, Object?>;
        if (line['line_no'] == a['line_no']) {
          label = '${a['qty']}× ${line['name_en']}';
        }
      }
    }
    adjustments.add(
      ReceiptAdjustment(
        kind: a['kind']! as String,
        reason: a['reason']! as String,
        amountSantim: a['amount_santim']! as int,
        label: label,
      ),
    );
  }
  final payments = <ReceiptPayment>[
    for (final id in v.idsOf('payment'))
      if (v.stateOf(id)!['visit_id'] == visitId &&
          v.stateOf(id)!['status'] == 'recorded')
        ReceiptPayment(
          method: v.stateOf(id)!['method']! as String,
          amountSantim: v.stateOf(id)!['amount_santim']! as int,
          tipSantim: v.stateOf(id)!['tip_santim']! as int,
          reference: v.stateOf(id)!['reference'] as String?,
        ),
  ];
  final (due, _) = visitBalance(v, visitId);
  return VisitReceipt(
    visitId: visitId,
    tableLabel: table?['label'] as String? ?? '?',
    openedAt: visit['opened_at']! as String,
    closed: visit['status'] == 'closed',
    lines: lines,
    subtotalSantim: subtotal,
    serviceSantim: service,
    vatSantim: vat,
    pricesIncludeVat: include,
    adjustments: adjustments,
    dueSantim: due,
    payments: payments,
  );
}

/// "1,234.50" for 123450 santim.
String birr(int santim) {
  final neg = santim < 0;
  final a = santim.abs();
  final whole = (a ~/ 100).toString();
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
    b.write(whole[i]);
  }
  return '${neg ? '-' : ''}$b.${(a % 100).toString().padLeft(2, '0')}';
}

/// Plain-text receipt, 32 characters wide (small thermal printers), in
/// English (`en`) or Amharic (`am`). Says plainly that it is not a fiscal
/// receipt.
String receiptText(VisitReceipt r, {String lang = 'en', String? cafeName}) {
  final am = lang == 'am';
  String t(String en, String amh) => am ? amh : en;
  const w = 32;
  String row(String left, String right) {
    final room = w - right.length - 1;
    final l = left.length > room ? left.substring(0, room) : left;
    return '${l.padRight(room)} $right';
  }

  final out = <String>[
    ?cafeName,
    t('Table ${r.tableLabel}', 'ጠረጴዛ ${r.tableLabel}'),
    '-' * w,
    for (final l in r.lines)
      row('${l.qty}× ${am ? l.nameAm : l.nameEn}', birr(l.amountSantim)),
    '-' * w,
    row(t('Subtotal', 'ንዑስ ድምር'), birr(r.subtotalSantim)),
    row(t('Service', 'የአገልግሎት ክፍያ'), birr(r.serviceSantim)),
    if (!r.pricesIncludeVat) row(t('VAT', 'ተ.እ.ታ'), birr(r.vatSantim)),
    for (final a in r.adjustments)
      row(
        a.label == null
            ? '${t('Discount', 'ቅናሽ')}: ${a.reason}'
            : '${t('Removed', 'ተቀንሷል')}: ${a.label}',
        '-${birr(a.amountSantim)}',
      ),
    row(t('TOTAL', 'ጠቅላላ'), birr(r.dueSantim)),
    if (r.pricesIncludeVat) row(t('incl. VAT', 'ተ.እ.ታ ጨምሮ'), birr(r.vatSantim)),
    for (final p in r.payments)
      row(
        '${t('Paid', 'ተከፍሏል')} ${p.method}'
        '${p.reference == null ? '' : ' ${p.reference}'}',
        birr(p.amountSantim),
      ),
    if (r.tipsSantim > 0) row(t('Tips', 'ጉርሻ'), birr(r.tipsSantim)),
    row(t('Balance', 'ቀሪ'), birr(r.balanceSantim)),
    '-' * w,
    t('Internal receipt. Not a fiscal', 'የውስጥ ደረሰኝ። የግብር ደረሰኝ'),
    t('receipt.', 'አይደለም።'),
  ];
  return out.join('\n');
}
