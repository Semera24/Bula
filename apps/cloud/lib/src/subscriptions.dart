/// Café subscriptions paid to Bula's own telebirr number (W2, D-35).
///
/// 1. The owner sends a plan's price by telebirr to Bula's company number
///    (set by an operator; never in code) and pastes the SMS, link or
///    transaction number on `/pay`.
/// 2. The receipt page is checked: completed, paid to Bula's name and
///    number, the exact price of an active plan, not older than
///    `max_age_days` (3), never used before. Then the payment is verified
///    and an activation code is ready.
/// 3. The payer gets a private status link. Its token also derives the
///    activation code, so the server stores neither in plain text.
/// 4. The code is redeemed by a café owner (web, later the app) and adds
///    the plan's months to that café. Paying for someone else works.
///
/// A receipt that cannot be read yet waits and is checked again every 5
/// minutes; after 24 hours it is flagged for an operator. A receipt that
/// fails a check is flagged at once. Operators approve (choosing the plan)
/// or reject; nothing is approved on a guess.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

import 'db.dart';
import 'passwords.dart';
import 'telebirr.dart';

const recheckEvery = Duration(minutes: 5);
const flagAfter = Duration(hours: 24);
const deletionKeep = Duration(days: 90);

/// Free days a new café gets (owner, 2026-12-23), unless an operator sets
/// `trial_days`.
const defaultTrialDays = 14;

/// Reminders start this many days before the service ends, unless an
/// operator sets `remind_days`.
const defaultRemindDays = 7;

/// The operator's "ending soon" list also shows cafés that ended this long
/// ago.
const endedListDays = 7;

/// Crockford base32: no I, L, O, U.
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

String _base32(List<int> bytes, int chars) {
  var bits = 0, value = 0;
  final out = StringBuffer();
  for (final b in bytes) {
    value = (value << 8) | b;
    bits += 8;
    while (bits >= 5 && out.length < chars) {
      out.write(_alphabet[(value >> (bits - 5)) & 31]);
      bits -= 5;
    }
    value &= (1 << bits) - 1;
    if (out.length >= chars) break;
  }
  return out.toString();
}

/// "BU-XXXX-XXXX-XXXX" from 12 code characters.
String _format(String twelve) =>
    'BU-${twelve.substring(0, 4)}-${twelve.substring(4, 8)}-'
    '${twelve.substring(8)}';

/// The activation code that belongs to a payment's status-link token.
String codeForClaim(String claimToken) => _format(
  _base32(sha256.convert(utf8.encode('bula-code|$claimToken')).bytes, 12),
);

/// A random activation code (made by an operator).
String randomCode() => _format(_base32(randomBytes(10), 12));

/// What the owner typed → the canonical code, or null. Accepts small
/// letters, spaces and dashes, and the usual look-alikes (O→0, I/L→1).
String? normalizeCode(String? typed) {
  var s = (typed ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (s.startsWith('BU')) s = s.substring(2);
  s = s.replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1');
  if (s.length != 12 || s.split('').any((c) => !_alphabet.contains(c))) {
    return null;
  }
  return _format(s);
}

String codeHash(String code) => hashToken(normalizeCode(code) ?? code);

class Settings {
  const Settings({
    this.receiverName,
    this.receiverNumber,
    this.maxAgeDays = 3,
    this.trialDays = defaultTrialDays,
    this.remindDays = defaultRemindDays,
  });
  final String? receiverName;
  final String? receiverNumber;
  final int maxAgeDays;

  /// Free days for a café added from now on (0: no trial).
  final int trialDays;

  /// Days before the end when reminders start.
  final int remindDays;
  bool get open =>
      (receiverName ?? '').isNotEmpty && (receiverNumber ?? '').isNotEmpty;
}

/// Where a café's Bula service stands. Expiry only changes what is shown:
/// records stay readable and nothing is switched off (owner, 2026-12-23;
/// R13, T12).
enum ServiceState {
  /// No trial and no code used yet.
  none,

  /// In the free trial; no code used yet.
  trial,

  /// Paid (a code was used) and not ended.
  active,

  /// The trial or the paid time is over.
  ended,
}

class Service {
  const Service({
    required this.state,
    required this.until,
    required this.daysLeft,
    required this.remind,
  });

  /// The service for a café, at [now]. [until]: paid_until (null: none).
  factory Service.at({
    required DateTime now,
    required DateTime? until,
    required bool paidOnce,
    required int remindDays,
  }) {
    if (until == null) {
      return const Service(
        state: ServiceState.none,
        until: null,
        daysLeft: 0,
        remind: true,
      );
    }
    if (!until.isAfter(now)) {
      return Service(
        state: ServiceState.ended,
        until: until,
        daysLeft: 0,
        remind: true,
      );
    }
    // Whole days left, counting a part day as a day: "1 day left" until
    // the very end, never "0 days left" while it still runs.
    final minutes = until.difference(now).inMinutes;
    final days = (minutes + 1439) ~/ 1440;
    return Service(
      state: paidOnce ? ServiceState.active : ServiceState.trial,
      until: until,
      daysLeft: days < 1 ? 1 : days,
      remind: days <= remindDays,
    );
  }

  final ServiceState state;
  final DateTime? until;

  /// Whole days left (a started day counts); 0 when ended or none.
  final int daysLeft;

  /// Show a renewal reminder now.
  final bool remind;

  Map<String, Object?> toJson() => {
    'state': state.name,
    'until': until?.toUtc().toIso8601String(),
    'days_left': daysLeft,
    'remind': remind,
  };
}

enum SubmitError { noTxn, notOpen, alreadyUsed, alreadySubmitted }

class SubmitResult {
  const SubmitResult.ok(String this.claimToken) : error = null;
  const SubmitResult.refused(SubmitError this.error) : claimToken = null;
  final String? claimToken;
  final SubmitError? error;
}

class Subscriptions {
  Subscriptions({required this.pool, required this.fetch, required this.clock});
  final Pool<Object?> pool;
  final ReceiptFetcher fetch;
  final DateTime Function() clock;

  DateTime get _now => clock().toUtc();

  // ---------- settings and plans ----------

  Future<Settings> settings() async {
    final m = {
      for (final r in await rows(pool, 'SELECT key, value FROM cloud_setting'))
        r['key']! as String: r['value']! as String,
    };
    return Settings(
      receiverName: m['receiver_name'],
      receiverNumber: m['receiver_number'],
      maxAgeDays: int.tryParse(m['max_age_days'] ?? '') ?? 3,
      trialDays: int.tryParse(m['trial_days'] ?? '') ?? defaultTrialDays,
      remindDays: int.tryParse(m['remind_days'] ?? '') ?? defaultRemindDays,
    );
  }

  /// The free trial for new cafés (0-60 days, 0 = none) and when reminders
  /// start (1-30 days before the end). Cafés already added keep theirs.
  Future<void> setServiceSettings({
    required int trialDays,
    required int remindDays,
    required String by,
  }) async {
    if (trialDays < 0 || trialDays > 60) {
      throw ArgumentError('Trial days must be between 0 and 60.');
    }
    if (remindDays < 1 || remindDays > 30) {
      throw ArgumentError('Reminder days must be between 1 and 30.');
    }
    await pool.runTx((tx) async {
      for (final (k, v) in [
        ('trial_days', '$trialDays'),
        ('remind_days', '$remindDays'),
      ]) {
        await tx.execute(
          'INSERT INTO cloud_setting (key, value, updated_at, updated_by) '
          r'VALUES ($1, $2, $3, $4) ON CONFLICT (key) DO UPDATE SET '
          'value = excluded.value, updated_at = excluded.updated_at, '
          'updated_by = excluded.updated_by',
          parameters: [k, v, _now, by],
        );
      }
    });
  }

  Future<void> setSettings({
    required String receiverName,
    required String receiverNumber,
    required int maxAgeDays,
    required String by,
  }) async {
    final name = receiverName.trim();
    final number = receiverNumber.replaceAll(RegExp(r'[\s-]'), '');
    if (name.isEmpty || name.length > 120) {
      throw ArgumentError('Enter the receiver name as on the receipt.');
    }
    if (!RegExp(r'^\+?\d{9,13}$').hasMatch(number)) {
      throw ArgumentError('Enter the telebirr number (digits only).');
    }
    if (maxAgeDays < 1 || maxAgeDays > 30) {
      throw ArgumentError('Days must be between 1 and 30.');
    }
    await pool.runTx((tx) async {
      for (final (k, v) in [
        ('receiver_name', name),
        ('receiver_number', number),
        ('max_age_days', '$maxAgeDays'),
      ]) {
        await tx.execute(
          'INSERT INTO cloud_setting (key, value, updated_at, updated_by) '
          r'VALUES ($1, $2, $3, $4) ON CONFLICT (key) DO UPDATE SET '
          'value = excluded.value, updated_at = excluded.updated_at, '
          'updated_by = excluded.updated_by',
          parameters: [k, v, _now, by],
        );
      }
    });
  }

  Future<List<Plan>> plans({bool activeOnly = true}) async => [
    for (final r in await rows(
      pool,
      'SELECT id, months, amount_santim FROM sub_plan '
      '${activeOnly ? 'WHERE active ' : ''}ORDER BY months, amount_santim',
    ))
      Plan(
        id: r['id']! as String,
        months: r['months']! as int,
        amountSantim: r['amount_santim']! as int,
      ),
  ];

  /// Adds a plan, or makes an old one active again with these values.
  Future<void> setPlan(String id, int months, int amountSantim) async {
    if (!RegExp(r'^[a-z0-9-]{1,32}$').hasMatch(id)) {
      throw ArgumentError('Plan id: small letters, digits or -.');
    }
    if (months < 1 || months > 24) throw ArgumentError('1 to 24 months.');
    if (amountSantim <= 0) throw ArgumentError('Enter a price.');
    try {
      await pool.execute(
        'INSERT INTO sub_plan (id, months, amount_santim, active) '
        r'VALUES ($1, $2, $3, true) ON CONFLICT (id) DO UPDATE SET '
        'months = excluded.months, amount_santim = excluded.amount_santim, '
        'active = true',
        parameters: [id, months, amountSantim],
      );
    } on UniqueViolationException {
      throw ArgumentError('Another active plan has this price.');
    }
  }

  Future<void> retirePlan(String id) => pool.execute(
    r'UPDATE sub_plan SET active = false WHERE id = $1',
    parameters: [id],
  );

  // ---------- the pay page ----------

  /// Handles what the payer pasted. [pasted] is used for the transaction
  /// number only and dropped here.
  Future<SubmitResult> submit(String pasted) async {
    final txn = extractTxn(pasted);
    if (txn == null) return const SubmitResult.refused(SubmitError.noTxn);
    final s = await settings();
    if (!s.open) return const SubmitResult.refused(SubmitError.notOpen);
    final old = (await rows(
      pool,
      r'SELECT status FROM sub_payment WHERE txn = $1',
      [txn],
    )).firstOrNull;
    if (old != null) {
      return SubmitResult.refused(
        old['status'] == 'verified'
            ? SubmitError.alreadyUsed
            : SubmitError.alreadySubmitted,
      );
    }
    final claim = newToken();
    final int id;
    try {
      final r = await pool.execute(
        'INSERT INTO sub_payment (txn, claim_hash, code_hash, status, '
        r"created_at) VALUES ($1, $2, $3, 'waiting', $4) RETURNING id",
        parameters: [
          txn,
          hashToken(claim),
          codeHash(codeForClaim(claim)),
          _now,
        ],
      );
      id = r.single.single! as int;
    } on UniqueViolationException {
      return const SubmitResult.refused(SubmitError.alreadySubmitted);
    }
    await check(id, settings: s);
    return SubmitResult.ok(claim);
  }

  /// Reads the receipt for a waiting payment and decides what it can:
  /// verified, flagged (a check failed, or 24 hours without an answer), or
  /// still waiting.
  ///
  /// [force]: an operator asked to look again at a flagged payment; if the
  /// receipt still cannot be read it stays flagged.
  Future<String> check(int id, {Settings? settings, bool force = false}) async {
    final p = (await rows(
      pool,
      'SELECT txn, status, created_at FROM sub_payment WHERE id = \$1',
      [id],
    )).single;
    final status = p['status']! as String;
    if (status != 'waiting' && !(force && status == 'flagged')) return status;
    final s = settings ?? await this.settings();
    final txn = p['txn']! as String;
    final got = await fetch(txn);
    final now = _now;
    if (got.status == FetchStatus.ok) {
      final c = checkReceipt(
        got.receipt,
        txn: txn,
        receiverName: s.receiverName ?? '',
        receiverNumber: s.receiverNumber ?? '',
        plans: await plans(),
        maxAgeDays: s.maxAgeDays,
        now: now,
      );
      if (c.ok) {
        await _verify(
          id,
          how: 'receipt',
          plan: c.plan!,
          amountSantim: got.receipt!.amountSantim!,
          paidAt: got.receipt!.paidAt,
          by: 'receipt check',
        );
        return 'verified';
      }
      if (c.code != CheckCode.notFound) {
        await pool.execute(
          "UPDATE sub_payment SET status = 'flagged', reason_code = \$2, "
          'reason = \$3, amount_santim = \$4, paid_at = \$5, '
          'tries = tries + 1, checked_at = \$6 WHERE id = \$1',
          parameters: [
            id,
            c.code!.name,
            c.reason,
            got.receipt!.amountSantim,
            got.receipt!.paidAt,
            now,
          ],
        );
        return 'flagged';
      }
    }
    final old =
        force || now.difference(p['created_at']! as DateTime) >= flagAfter;
    final why = got.status == FetchStatus.unreachable
        ? 'The receipt page did not answer (${got.error ?? 'no answer'}).'
        : 'No telebirr receipt for this number yet.';
    await pool.execute(
      'UPDATE sub_payment SET status = \$2, reason_code = \$3, reason = \$4, '
      'tries = tries + 1, checked_at = \$5 WHERE id = \$1',
      parameters: [
        id,
        old ? 'flagged' : 'waiting',
        got.status == FetchStatus.unreachable ? 'unreachable' : 'notFound',
        old ? 'Not confirmed after 24 hours. $why' : why,
        now,
      ],
    );
    return old ? 'flagged' : 'waiting';
  }

  /// Every [recheckEvery]: waiting payments, oldest first.
  Future<int> recheckWaiting() async {
    final ids = await rows(
      pool,
      "SELECT id FROM sub_payment WHERE status = 'waiting' "
      'ORDER BY created_at LIMIT 50',
    );
    for (final r in ids) {
      await check(r['id']! as int);
    }
    return ids.length;
  }

  Future<void> _verify(
    int id, {
    required String how,
    required Plan plan,
    required int? amountSantim,
    required DateTime? paidAt,
    required String by,
  }) => pool.runTx((tx) async {
    final now = _now;
    final changed = await tx.execute(
      "UPDATE sub_payment SET status = 'verified', how = \$2, plan_id = \$3, "
      'months = \$4, amount_santim = COALESCE(\$5, amount_santim), '
      'paid_at = COALESCE(\$6, paid_at), reason_code = NULL, reason = NULL, '
      'checked_at = \$7, decided_at = \$7, decided_by = \$8 '
      "WHERE id = \$1 AND status IN ('waiting', 'flagged') RETURNING code_hash",
      parameters: [
        id,
        how,
        plan.id,
        plan.months,
        amountSantim,
        paidAt,
        now,
        by,
      ],
    );
    if (changed.isEmpty) throw StateError('already decided');
    await tx.execute(
      'INSERT INTO activation_code (code_hash, months, source, payment_id, '
      "created_at, created_by) VALUES (\$1, \$2, 'payment', \$3, \$4, \$5)",
      parameters: [changed.single.single, plan.months, id, now, by],
    );
  });

  /// The payer's view, by the token in their status link. Null when the
  /// link is not valid.
  Future<PaymentView?> byClaim(String token) async {
    if (token.length > 100) return null;
    final r = (await rows(
      pool,
      'SELECT p.id, p.status, p.months, p.amount_santim, p.reason_code, '
      'p.reason, a.used_at FROM sub_payment p LEFT JOIN activation_code a '
      'ON a.payment_id = p.id WHERE p.claim_hash = \$1',
      [hashToken(token)],
    )).firstOrNull;
    if (r == null) return null;
    final verified = r['status'] == 'verified';
    return PaymentView(
      status: r['status']! as String,
      months: r['months'] as int?,
      amountSantim: r['amount_santim'] as int?,
      reason: r['status'] == 'rejected' ? r['reason'] as String? : null,
      code: verified ? codeForClaim(token) : null,
      codeUsed: r['used_at'] != null,
    );
  }

  // ---------- operators ----------

  Future<List<Map<String, Object?>>> payments(String status) => rows(
    pool,
    'SELECT p.id, p.txn, p.status, p.how, p.plan_id, p.months, '
    'p.amount_santim, p.paid_at, p.reason_code, p.reason, p.tries, '
    'p.created_at, p.checked_at, p.decided_at, p.decided_by, a.used_at, '
    'a.used_by_tenant FROM sub_payment p LEFT JOIN activation_code a ON '
    'a.payment_id = p.id WHERE p.status = \$1 ORDER BY p.created_at DESC '
    'LIMIT 200',
    [status],
  );

  Future<Map<String, int>> counts() async => {
    for (final r in await rows(
      pool,
      'SELECT status, count(*)::int AS n FROM sub_payment GROUP BY status',
    ))
      r['status']! as String: r['n']! as int,
  };

  Future<void> approve(int id, String planId, {required String by}) async {
    final plan = (await plans(activeOnly: false))
        .where((p) => p.id == planId)
        .firstOrNull;
    if (plan == null) throw ArgumentError('Choose a plan.');
    try {
      await _verify(
        id,
        how: 'operator',
        plan: plan,
        amountSantim: null,
        paidAt: null,
        by: by,
      );
    } on StateError {
      throw ArgumentError('This payment was already decided.');
    }
  }

  Future<void> reject(int id, String reason, {required String by}) async {
    final why = reason.trim();
    if (why.isEmpty || why.length > 300) {
      throw ArgumentError('Write why (the payer sees it).');
    }
    final r = await pool.execute(
      "UPDATE sub_payment SET status = 'rejected', reason_code = 'operator', "
      'reason = \$2, decided_at = \$3, decided_by = \$4 WHERE id = \$1 AND '
      "status IN ('waiting', 'flagged')",
      parameters: [id, why, _now, by],
    );
    if (r.affectedRows == 0) {
      throw ArgumentError('This payment was already decided.');
    }
  }

  /// Reads the receipt again now (operator button).
  Future<String> recheck(int id) => check(id, force: true);

  /// A code made by an operator (a gift, a refund, a cash payment at the
  /// office). Returned once; only its hash is kept.
  Future<String> makeCode(
    int months, {
    required String by,
    String? note,
  }) async {
    if (months < 1 || months > 24) throw ArgumentError('1 to 24 months.');
    final code = randomCode();
    await pool.execute(
      'INSERT INTO activation_code (code_hash, months, source, note, '
      "created_at, created_by) VALUES (\$1, \$2, 'operator', \$3, \$4, \$5)",
      parameters: [
        codeHash(code),
        months,
        (note ?? '').trim().isEmpty ? null : note!.trim(),
        _now,
        by,
      ],
    );
    return code;
  }

  Future<List<Map<String, Object?>>> codes() => rows(
    pool,
    "SELECT left(code_hash, 8) AS ref, months, source, note, created_at, "
    'created_by, used_at, used_by_tenant, cancelled_at FROM activation_code '
    'ORDER BY created_at DESC LIMIT 200',
  );

  Future<void> cancelCode(String ref) async {
    if (!RegExp(r'^[0-9a-f]{8}$').hasMatch(ref)) throw ArgumentError('ref');
    await pool.execute(
      'UPDATE activation_code SET cancelled_at = \$2 WHERE left(code_hash, 8) '
      "= \$1 AND used_at IS NULL AND cancelled_at IS NULL AND source = "
      "'operator'",
      parameters: [ref, _now],
    );
  }

  // ---------- café side ----------

  /// Adds a code's months to [tenantId]. Null when the code is unknown,
  /// used or cancelled (one answer for all three).
  Future<DateTime?> redeem(
    String tenantId,
    String accountId,
    String typed,
  ) async {
    final code = normalizeCode(typed);
    if (code == null) return null;
    return pool.runTx((tx) async {
      final now = _now;
      final c = await tx.execute(
        'UPDATE activation_code SET used_at = \$2, used_by_tenant = \$3, '
        'used_by_account = \$4 WHERE code_hash = \$1 AND used_at IS NULL AND '
        'cancelled_at IS NULL RETURNING months',
        parameters: [hashToken(code), now, tenantId, accountId],
      );
      if (c.isEmpty) return null;
      final months = c.single.single! as int;
      final r = await tx.execute(
        'INSERT INTO tenant_subscription '
        '(tenant_id, paid_until, updated_at, paid_once) '
        'VALUES (\$1, \$2::timestamptz + make_interval(months => \$3::int), '
        '\$2, true) ON CONFLICT (tenant_id) DO UPDATE SET paid_until = '
        'GREATEST(tenant_subscription.paid_until, \$2::timestamptz) + '
        'make_interval(months => \$3::int), updated_at = \$2, '
        'paid_once = true RETURNING paid_until',
        parameters: [tenantId, now, months],
      );
      return (r.single.single! as DateTime).toUtc();
    });
  }

  Future<DateTime?> paidUntil(String tenantId) async =>
      ((await rows(
                pool,
                'SELECT paid_until FROM tenant_subscription '
                'WHERE tenant_id = \$1',
                [tenantId],
              )).firstOrNull?['paid_until']
              as DateTime?)
          ?.toUtc();

  /// The café's service now: trial, paid, ended or none.
  Future<Service> service(String tenantId, {Settings? known}) async {
    final r = (await rows(
      pool,
      'SELECT paid_until, paid_once FROM tenant_subscription '
      'WHERE tenant_id = \$1',
      [tenantId],
    )).firstOrNull;
    return Service.at(
      now: _now,
      until: (r?['paid_until'] as DateTime?)?.toUtc(),
      paidOnce: r?['paid_once'] == true,
      remindDays: (known ?? await settings()).remindDays,
    );
  }

  /// Cafés whose service ends within the reminder days, or ended in the
  /// last [endedListDays] days: the operator's "ending soon" list, soonest
  /// first. Cafés with no trial and no code are not listed.
  Future<List<Map<String, Object?>>> endingSoon({Settings? known}) async {
    final s = known ?? await settings();
    final now = _now;
    return rows(
      pool,
      'SELECT t.id, t.name, s.paid_until, s.paid_once, (SELECT '
      "string_agg(a.login, ', ' ORDER BY a.login) FROM web_account a "
      "WHERE a.tenant_id = t.id AND a.role = 'owner' AND NOT a.disabled) "
      'AS owners FROM tenant_subscription s JOIN tenant t ON t.id = '
      's.tenant_id WHERE s.paid_until > \$1 AND s.paid_until <= \$2 '
      'ORDER BY s.paid_until',
      [
        now.subtract(const Duration(days: endedListDays)),
        now.add(Duration(days: s.remindDays)),
      ],
    );
  }

  // ---------- account deletion requests (Google Play) ----------

  Future<void> requestDeletion({
    required String contact,
    String? cafe,
    String? reason,
  }) async {
    final c = contact.trim();
    if (c.isEmpty || c.length > 200) {
      throw ArgumentError('Enter your phone number or email.');
    }
    String? cut(String? s, int n) {
      final t = (s ?? '').trim();
      if (t.isEmpty) return null;
      return t.length > n ? t.substring(0, n) : t;
    }

    final open = await rows(
      pool,
      "SELECT 1 FROM deletion_request WHERE contact = \$1 AND status = 'new'",
      [c],
    );
    if (open.isNotEmpty) return; // already asked; same answer
    await pool.execute(
      'INSERT INTO deletion_request (contact, cafe, reason, created_at) '
      'VALUES (\$1, \$2, \$3, \$4)',
      parameters: [c, cut(cafe, 200), cut(reason, 500), _now],
    );
  }

  Future<List<Map<String, Object?>>> deletionRequests() => rows(
    pool,
    'SELECT id, contact, cafe, reason, status, created_at, done_at, done_by '
    "FROM deletion_request ORDER BY (status = 'new') DESC, created_at DESC "
    'LIMIT 300',
  );

  /// Marks a request handled; its contact is masked from then on.
  Future<void> closeDeletion(
    int id, {
    required bool done,
    required String by,
  }) async {
    final r = (await rows(
      pool,
      "SELECT contact FROM deletion_request WHERE id = \$1 AND status = 'new'",
      [id],
    )).firstOrNull;
    if (r == null) return;
    await pool.execute(
      'UPDATE deletion_request SET status = \$2, done_at = \$3, done_by = \$4, '
      'contact = \$5, reason = NULL WHERE id = \$1',
      parameters: [
        id,
        done ? 'done' : 'dismissed',
        _now,
        by,
        maskContact(r['contact']! as String),
      ],
    );
  }

  /// Handled deletion requests older than [deletionKeep] (daily job).
  Future<int> pruneDeletions() async {
    final r = await pool.execute(
      "DELETE FROM deletion_request WHERE status <> 'new' AND done_at < \$1",
      parameters: [_now.subtract(deletionKeep)],
    );
    return r.affectedRows;
  }
}

class PaymentView {
  const PaymentView({
    required this.status,
    this.months,
    this.amountSantim,
    this.reason,
    this.code,
    this.codeUsed = false,
  });
  final String status;
  final int? months;
  final int? amountSantim;
  final String? reason;
  final String? code;
  final bool codeUsed;
}

/// "owner@example.test" → "ow••••@example.test"; numbers as [maskNumber].
String maskContact(String c) {
  final at = c.indexOf('@');
  if (at > 0) {
    return '${c.substring(0, at < 2 ? at : 2)}••••${c.substring(at)}';
  }
  return maskNumber(c);
}
