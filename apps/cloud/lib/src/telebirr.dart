/// telebirr paid to Bula's own company number, checked by us (no
/// middleman). Ported from Weraje Ale's `web/server/telebirr.js` (fb2becd).
///
/// The café owner sends the plan price by telebirr to Bula's company number
/// and pastes the telebirr SMS (or the receipt link, or the transaction
/// number) on the `/pay` page. Only the transaction number is kept: the
/// SMS also holds the payer's balance, so the pasted text is never stored,
/// logged or shown again.
///
/// Then ethio telecom's public receipt page for that number is read:
///   `https://transactioninfo.ethiotelecom.et/receipt/<TXN>`
/// UNOFFICIAL: a public web page, not an API. The parser follows one real
/// receipt seen on 2026-12-20; ethio telecom may change the page at any
/// time. When the page cannot be read the payment waits for an operator;
/// it is never approved on a guess.
///
/// Differences from the Node original: amounts are parsed digit by digit
/// into santim (no floating point), and times are UTC [DateTime]s.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

const receiptBase = 'https://transactioninfo.ethiotelecom.et/receipt/';
const _addisOffset = Duration(hours: 3);

final _txnRe = RegExp(r'^[A-Z0-9]{8,14}$');

/// A telebirr transaction number: 8–14 capital letters and digits, with at
/// least one of each. Null when [v] is not one.
String? cleanTxn(Object? v) {
  final t = (v?.toString() ?? '').toUpperCase().replaceAll(
    RegExp(r'[\s-]'),
    '',
  );
  return _txnRe.hasMatch(t) &&
          RegExp('[A-Z]').hasMatch(t) &&
          RegExp(r'\d').hasMatch(t)
      ? t
      : null;
}

/// The transaction number in what the payer pasted: the whole telebirr
/// SMS, the receipt link or the number itself. The caller must drop [text]
/// right after this call.
String? extractTxn(String? text) {
  var s = text ?? '';
  if (s.length > 4000) s = s.substring(0, 4000);
  // 1. The receipt link inside the SMS (or pasted alone).
  final link = RegExp(
    r'transactioninfo\.ethiotelecom\.et/receipt/([A-Za-z0-9]{6,20})',
    caseSensitive: false,
  ).firstMatch(s);
  if (link != null) return cleanTxn(link[1]);
  // 2. "... transaction number is DLK0TEST01".
  final said = RegExp(
    r'transaction\s*(?:number|no\.?|id)\s*(?:is|:|-)?\s*([A-Za-z0-9]{8,14})\b',
    caseSensitive: false,
  ).firstMatch(s);
  if (said != null) {
    final t = cleanTxn(said[1]);
    if (t != null) return t;
  }
  // Amharic: "የግብይት ቁጥር(ዎ) DLK0TEST01" (wording not confirmed).
  final am = RegExp(r'ቁጥር\S*\s*[:፦]?\s*([A-Z0-9]{8,14})\b').firstMatch(s);
  if (am != null) {
    final t = cleanTxn(am[1]);
    if (t != null) return t;
  }
  // 3. Only the number was typed.
  final whole = cleanTxn(s.trim());
  if (whole != null) return whole;
  // 4. One capital letters-and-digits word of 10 characters in the text.
  final words = {
    for (final m in RegExp(
      r'\b(?=[A-Z0-9]*[A-Z])(?=[A-Z0-9]*\d)[A-Z0-9]{10}\b',
    ).allMatches(s))
      m[0]!,
  };
  return words.length == 1 ? words.single : null;
}

const _entities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

/// The text pieces of an HTML page, one per element, in order.
List<String> htmlCells(String? html) {
  final cleaned = (html ?? '')
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(
        RegExp(r'<(script|style|head)\b[\s\S]*?</\1>', caseSensitive: false),
        ' ',
      );
  return [
    for (final c in cleaned.split(RegExp(r'<[^>]*>')))
      c
          .replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|\w+);'), (m) {
            final e = m[1]!;
            if (e.startsWith('#')) {
              final n = e[1] == 'x' || e[1] == 'X'
                  ? int.tryParse(e.substring(2), radix: 16)
                  : int.tryParse(e.substring(1));
              return n != null && n > 0 && n <= 0x10FFFF
                  ? String.fromCharCode(n)
                  : ' ';
            }
            return _entities[e.toLowerCase()] ?? m[0]!;
          })
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
  ].where((c) => c.isNotEmpty).toList();
}

// Labels are bilingual ("የከፋይ ስም/Payer Name"); the English part is matched.
final _labels = <String, RegExp>{
  'payerName': RegExp(r'payer\s*name', caseSensitive: false),
  'payerNumber': RegExp(r'payer\s*telebirr\s*no', caseSensitive: false),
  'creditedName': RegExp(r'credited\s*party\s*name', caseSensitive: false),
  'creditedNumber': RegExp(
    r'credited\s*party\s*account\s*no',
    caseSensitive: false,
  ),
  'status': RegExp(r'transaction\s*status', caseSensitive: false),
  'invoice': RegExp(r'invoice\s*no', caseSensitive: false),
  'date': RegExp(r'payment\s*date', caseSensitive: false),
  'amount': RegExp(r'settled\s*amount', caseSensitive: false),
  'reason': RegExp(r'payment\s*reason', caseSensitive: false),
};

bool _isLabel(String cell) =>
    cell.length < 80 && _labels.values.any((re) => re.hasMatch(cell));

final _dateRe = RegExp(r'^(\d{2})-(\d{2})-(\d{4})\s+(\d{2}):(\d{2}):(\d{2})$');
final _amountRe = RegExp(
  r'^([\d,]+)(?:\.(\d{1,2}))?\s*(?:birr|etb|ብር)$',
  caseSensitive: false,
);

/// "385 Birr" / "1,385.50 Birr" → santim, or null. Whole numbers only:
/// never through floating point.
int? amountToSantim(String? text) {
  final m = _amountRe.firstMatch((text ?? '').trim());
  if (m == null) return null;
  final whole = m[1]!.replaceAll(',', '');
  if (whole.isEmpty || whole.length > 12) return null;
  final birr = int.tryParse(whole);
  if (birr == null) return null;
  final cents = int.parse((m[2] ?? '0').padRight(2, '0'));
  return birr * 100 + cents;
}

/// "20-12-2026 09:15:00" (Addis Ababa time, UTC+3) → UTC, or null.
DateTime? receiptDate(String? text) {
  final m = _dateRe.firstMatch((text ?? '').trim());
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
  final (d, mo, y, h, mi, s) = (v[0], v[1], v[2], v[3], v[4], v[5]);
  if (mo < 1 || mo > 12 || h > 23 || mi > 59 || s > 59) return null;
  final local = DateTime.utc(y, mo, d, h, mi, s);
  if (local.day != d || local.month != mo) return null; // 31-02 etc.
  return local.subtract(_addisOffset);
}

/// Last 4 digits of a masked number like "2519****1234", or null.
String? last4(String? masked) {
  final d = (masked ?? '').replaceAll(RegExp(r'[^\d*]'), '');
  return RegExp(r'(\d{4})$').firstMatch(d)?[1];
}

class Receipt {
  const Receipt({
    this.txn,
    this.payerName,
    this.payerNumber,
    this.creditedName,
    this.creditedNumber,
    this.status,
    this.paidAt,
    this.amountSantim,
    this.reason,
  });
  final String? txn;
  final String? payerName;
  final String? payerNumber;
  final String? creditedName;
  final String? creditedNumber;
  final String? status;
  final DateTime? paidAt;
  final int? amountSantim;
  final String? reason;
  String? get creditedLast4 => last4(creditedNumber);
}

/// Reads a receipt page. Null when it is not a receipt (unknown number,
/// error page, or the layout changed); fields it could not read are null.
///
/// Layout (one real receipt, 2026-12-20; unofficial page, may change):
/// label cells followed by their value cell, then an invoice table whose
/// header row (Invoice No. | Payment date | Settled Amount ...) is followed
/// by a row of values in the same order.
Receipt? parseReceipt(String? html) {
  final cells = htmlCells(html);
  int find(RegExp re) =>
      cells.indexWhere((c) => re.hasMatch(c) && c.length < 80);
  String? after(RegExp re) {
    final i = find(re);
    if (i < 0 || i + 1 >= cells.length) return null;
    final v = cells[i + 1];
    return _isLabel(v) ? null : v;
  }

  // Invoice table: a run of header cells, then the values in that order.
  final heads = [
    for (final k in ['invoice', 'date', 'amount', 'reason'])
      if (find(_labels[k]!) >= 0) (k, find(_labels[k]!)),
  ];
  final table = <String, String?>{};
  if (heads.length >= 2) {
    final first = heads.map((h) => h.$2).reduce((a, b) => a < b ? a : b);
    var last = first;
    while (last + 1 < cells.length && _isLabel(cells[last + 1])) {
      last++;
    }
    for (final (k, i) in heads) {
      if (i <= last) {
        final at = last + 1 + (i - first);
        table[k] = at < cells.length ? cells[at] : null;
      }
    }
  }
  String? pick(String k, bool Function(String) ok) {
    for (final v in [table[k], after(_labels[k]!)]) {
      if (v != null && ok(v)) return v;
    }
    return null;
  }

  final dateText =
      pick('date', _dateRe.hasMatch) ??
      cells.where(_dateRe.hasMatch).firstOrNull;
  final amountText = pick('amount', _amountRe.hasMatch);
  final invoice = pick(
    'invoice',
    (v) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch(v),
  );
  final r = Receipt(
    txn: invoice?.toUpperCase(),
    payerName: after(_labels['payerName']!),
    payerNumber: after(_labels['payerNumber']!),
    creditedName: after(_labels['creditedName']!),
    creditedNumber: after(_labels['creditedNumber']!),
    status: after(_labels['status']!),
    paidAt: receiptDate(dateText),
    amountSantim: amountToSantim(amountText),
    reason: pick('reason', (_) => true),
  );
  if (r.txn == null &&
      r.creditedName == null &&
      r.amountSantim == null &&
      r.status == null) {
    return null;
  }
  return r;
}

/// "Test  Company plc" and "test company PLC" are the same name.
bool sameName(String? a, String? b) {
  String n(String? s) => (s ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
  return n(a).isNotEmpty && n(a) == n(b);
}

class Plan {
  const Plan({
    required this.id,
    required this.months,
    required this.amountSantim,
  });
  final String id;
  final int months;
  final int amountSantim;
}

/// The plan an amount buys: it must equal one plan's price exactly.
Plan? planForAmount(List<Plan> plans, int amountSantim) =>
    plans.where((p) => p.amountSantim == amountSantim).firstOrNull;

/// Why a receipt is not accepted (stable codes, shown to the operator).
enum CheckCode {
  notFound,
  notCompleted,
  wrongReceiver,
  wrongAmount,
  badDate,
  tooOld,
}

class Check {
  const Check.ok(Plan this.plan) : code = null, reason = '';
  const Check.fail(CheckCode this.code, this.reason) : plan = null;
  final Plan? plan;
  final CheckCode? code;

  /// In English, for the operator.
  final String reason;
  bool get ok => plan != null;
}

/// All checks on a parsed receipt.
Check checkReceipt(
  Receipt? r, {
  required String txn,
  required String receiverName,
  required String receiverNumber,
  required List<Plan> plans,
  required int maxAgeDays,
  required DateTime now,
}) {
  if (r == null) {
    return const Check.fail(
      CheckCode.notFound,
      'Not found: no telebirr receipt for this number.',
    );
  }
  if (r.txn != null && r.txn != txn) {
    return Check.fail(
      CheckCode.notFound,
      'The receipt is for another number (${r.txn}).',
    );
  }
  if (!RegExp(
    r'^completed$',
    caseSensitive: false,
  ).hasMatch((r.status ?? '').trim())) {
    return Check.fail(
      CheckCode.notCompleted,
      'Status is "${r.status ?? 'unknown'}", not Completed.',
    );
  }
  final digits = receiverNumber.replaceAll(RegExp(r'\D'), '');
  final want4 = digits.length >= 4 ? digits.substring(digits.length - 4) : '';
  if (!sameName(r.creditedName, receiverName) ||
      want4.isEmpty ||
      r.creditedLast4 != want4) {
    return Check.fail(
      CheckCode.wrongReceiver,
      'Paid to "${r.creditedName ?? '?'}" (…${r.creditedLast4 ?? '????'}), '
      'not to the company number.',
    );
  }
  final amount = r.amountSantim;
  if (amount == null) {
    return const Check.fail(
      CheckCode.wrongAmount,
      'Could not read the amount.',
    );
  }
  final plan = planForAmount(plans, amount);
  if (plan == null) {
    return Check.fail(
      CheckCode.wrongAmount,
      'Paid ${formatSantim(amount)} birr: not the price of any plan.',
    );
  }
  final paidAt = r.paidAt;
  if (paidAt == null) {
    return const Check.fail(
      CheckCode.badDate,
      'Could not read the payment date.',
    );
  }
  if (paidAt.isAfter(now.add(const Duration(minutes: 10)))) {
    return const Check.fail(
      CheckCode.badDate,
      'The payment date is in the future.',
    );
  }
  if (paidAt.isBefore(now.subtract(Duration(days: maxAgeDays)))) {
    return Check.fail(CheckCode.tooOld, 'Paid more than $maxAgeDays days ago.');
  }
  return Check.ok(plan);
}

/// 30000 → "300.00".
String formatSantim(int santim) {
  final neg = santim < 0;
  final s = santim.abs();
  return '${neg ? '-' : ''}${s ~/ 100}.${(s % 100).toString().padLeft(2, '0')}';
}

enum FetchStatus { ok, notFound, unreachable }

class FetchResult {
  const FetchResult(this.status, {this.receipt, this.error});
  final FetchStatus status;
  final Receipt? receipt;
  final String? error;
}

typedef ReceiptFetcher = Future<FetchResult> Function(String txn);

/// Reads the receipt page over HTTPS (certificates checked as usual).
/// Never throws. [timeout] is long: the site's first TLS handshake is slow.
ReceiptFetcher httpReceiptFetcher({
  Duration timeout = const Duration(seconds: 60),
  String base = receiptBase,
}) => (txn) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client
        .getUrl(Uri.parse(base + Uri.encodeComponent(txn)))
        .timeout(timeout);
    req.headers
      ..set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
      )
      ..set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');
    final res = await req.close().timeout(timeout);
    if (res.statusCode == 404) {
      await res.drain<void>();
      return const FetchResult(FetchStatus.notFound);
    }
    if (res.statusCode != 200) {
      await res.drain<void>();
      return FetchResult(
        FetchStatus.unreachable,
        error: 'HTTP ${res.statusCode}',
      );
    }
    final bytes = <int>[];
    await for (final chunk in res.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > 500000) break;
    }
    final receipt = parseReceipt(utf8.decode(bytes, allowMalformed: true));
    return receipt == null
        ? const FetchResult(FetchStatus.notFound)
        : FetchResult(FetchStatus.ok, receipt: receipt);
  } on Object catch (e) {
    final name = e.runtimeType.toString();
    return FetchResult(
      FetchStatus.unreachable,
      error: name.length > 60 ? name.substring(0, 60) : name,
    );
  } finally {
    client.close(force: true);
  }
};

/// "0911000001" → "09••••0001" for people who should not see it whole.
String maskNumber(String? n) {
  final s = n ?? '';
  if (s.length > 6) {
    return '${s.substring(0, 2)}••••${s.substring(s.length - 4)}';
  }
  return s.isEmpty ? '' : '••••';
}
