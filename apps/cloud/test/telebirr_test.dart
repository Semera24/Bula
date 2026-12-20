// The telebirr receipt checker, with a MADE-UP receipt page only
// (fixtures/telebirr-receipt.fixture.html, from Weraje Ale's tests). No
// network.
import 'dart:io';

import 'package:bula_cloud/src/telebirr.dart';
import 'package:test/test.dart';

final fixture = File('test/fixtures/telebirr-receipt.fixture.html')
    .readAsStringSync();

/// The fixture with other values (all made up).
String receipt({
  String txn = 'DLK0TEST01',
  String amount = '300 Birr',
  String date = '20-12-2026 10:15:00',
  String name = 'Test Company PLC',
  String acct = '2519****0099',
  String status = 'Completed',
}) => fixture
    .replaceFirst('DLK0TEST01', txn)
    .replaceFirst('<td>300 Birr</td>', '<td>$amount</td>')
    .replaceFirst('20-12-2026 10:15:00', date)
    .replaceFirst('  Test Company PLC ', name)
    .replaceFirst('2519****0099', acct)
    .replaceFirst('<td>Completed</td>', '<td>$status</td>');

/// A telebirr SMS as an owner would paste it (made up), balance included.
String sms(String txn) =>
    'Dear Customer, You have transferred ETB 300.00 to Test Company PLC '
    '(2519****0099) on 20/12/2026 10:15:00. Your transaction number is $txn. '
    'The service fee is ETB 0.00. Your current E-Money Account balance is '
    'ETB 4,321.98. To download your payment information please click this '
    'link: https://transactioninfo.ethiotelecom.et/receipt/$txn Thank you '
    'for using telebirr';

const plans = [
  Plan(id: 'm1', months: 1, amountSantim: 30000),
  Plan(id: 'm3', months: 3, amountSantim: 85000),
];

void main() {
  test('transaction number from SMS, link, typed text', () {
    expect(extractTxn(sms('DLK0TEST01')), 'DLK0TEST01');
    expect(
      extractTxn('https://transactioninfo.ethiotelecom.et/receipt/DLK0TEST02'),
      'DLK0TEST02',
    );
    expect(extractTxn('  dlk0test03 '), 'DLK0TEST03');
    expect(
      extractTxn('You paid 300 Birr by transaction number DLK0TEST04 thanks'),
      'DLK0TEST04',
    );
    expect(
      extractTxn('ETB 300.00 to Test Company DLK0TEST05 balance ETB 12.00'),
      'DLK0TEST05',
    );
    expect(extractTxn('hello, I paid'), isNull);
    expect(extractTxn('0911000001'), isNull, reason: 'a phone number');
    expect(extractTxn(''), isNull);
    expect(extractTxn(null), isNull);
  });

  test('reads every field from the made-up receipt', () {
    final r = parseReceipt(fixture)!;
    expect(r.txn, 'DLK0TEST01');
    expect(r.payerName, 'Test Payer One');
    expect(r.creditedName, 'Test Company PLC');
    expect(r.creditedLast4, '0099');
    expect(r.status, 'Completed');
    expect(r.amountSantim, 30000);
    expect(r.paidAt, DateTime.utc(2026, 12, 20, 7, 15), reason: 'UTC+3');
    expect(r.reason, '0911000001');
  });

  test('robust to one-line HTML, extra rows and comma amounts', () {
    final squeezed = receipt(amount: '1,350.50   Birr')
        .replaceAll(RegExp(r'\s*\n\s*'), '')
        .replaceFirst(
          '<table class="info">',
          '<table class="info"><tr><td>Extra row</td><td>x</td></tr>',
        );
    final r = parseReceipt(squeezed)!;
    expect(r.amountSantim, 135050);
    expect(r.creditedName, 'Test Company PLC');
    expect(r.txn, 'DLK0TEST01');
  });

  test('an error page is not a receipt', () {
    expect(
      parseReceipt('<html><body><h1>Transaction not found</h1></body></html>'),
      isNull,
    );
    expect(parseReceipt(''), isNull);
  });

  test('amounts and dates without floating point', () {
    expect(amountToSantim('385 Birr'), 38500);
    expect(amountToSantim('0.1 ETB'), 10);
    expect(amountToSantim('1,234.05 birr'), 123405);
    expect(amountToSantim('12.345 Birr'), isNull);
    expect(amountToSantim('Birr'), isNull);
    expect(receiptDate('31-02-2026 10:00:00'), isNull);
    expect(receiptDate('01-01-2026 02:00:00'), DateTime.utc(2025, 12, 31, 23));
    expect(formatSantim(30000), '300.00');
    expect(formatSantim(5), '0.05');
  });

  test('checks: receiver, amount = a plan price, status, date window', () {
    final now = DateTime.utc(2026, 12, 21, 9);
    Check check(String html) => checkReceipt(
      parseReceipt(html),
      txn: 'DLK0TEST01',
      receiverName: 'Test Company PLC',
      receiverNumber: '0911000099',
      plans: plans,
      maxAgeDays: 3,
      now: now,
    );
    final ok = check(fixture);
    expect(ok.ok, isTrue);
    expect(ok.plan!.id, 'm1');
    expect(check(receipt(name: 'Test  company plc')).ok, isTrue);
    expect(check(receipt(name: 'Other Shop')).code, CheckCode.wrongReceiver);
    expect(check(receipt(acct: '2519****7777')).code, CheckCode.wrongReceiver);
    expect(check(receipt(amount: '299 Birr')).code, CheckCode.wrongAmount);
    expect(check(receipt(amount: '850 Birr')).plan!.months, 3);
    expect(check(receipt(status: 'Failed')).code, CheckCode.notCompleted);
    expect(check(receipt(date: '10-12-2026 10:15:00')).code, CheckCode.tooOld);
    expect(check(receipt(date: '22-12-2026 10:15:00')).code, CheckCode.badDate);
    expect(check(receipt(txn: 'DLK0OTHER1')).code, CheckCode.notFound);
    expect(check('<p>nothing</p>').code, CheckCode.notFound);
  });

  test('masking', () {
    expect(maskNumber('0911000099'), '09••••0099');
    expect(maskNumber('123'), '••••');
    expect(maskNumber(''), '');
  });
}
