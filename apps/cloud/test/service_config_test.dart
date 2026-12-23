// The café service state (trial, paid, ended) and the production guard.
// No database.
import 'package:bula_cloud/bula_cloud.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 23, 12);

  Service at(Duration? left, {bool paid = false, int remind = 7}) => Service.at(
    now: now,
    until: left == null ? null : now.add(left),
    paidOnce: paid,
    remindDays: remind,
  );

  test('days left count a started day; reminders from remindDays', () {
    expect(at(const Duration(days: 14)).daysLeft, 14);
    expect(at(const Duration(days: 14)).remind, isFalse);
    expect(at(const Duration(days: 7, minutes: 1)).daysLeft, 8);
    expect(at(const Duration(days: 7, minutes: 1)).remind, isFalse);
    expect(at(const Duration(days: 7)).remind, isTrue);
    expect(at(const Duration(minutes: 1)).daysLeft, 1);
    expect(at(const Duration(minutes: 1)).state, ServiceState.trial);
    expect(at(const Duration(days: 3), paid: true).state, ServiceState.active);
    expect(at(const Duration(days: 3), remind: 2).remind, isFalse);
  });

  test('ended at the exact end; none without a date; both remind', () {
    final ended = at(Duration.zero, paid: true);
    expect(ended.state, ServiceState.ended);
    expect(ended.daysLeft, 0);
    expect(ended.remind, isTrue);
    expect(at(const Duration(days: -30)).state, ServiceState.ended);
    final none = at(null);
    expect(none.state, ServiceState.none);
    expect(none.remind, isTrue);
    expect(none.toJson(), {
      'state': 'none',
      'until': null,
      'days_left': 0,
      'remind': true,
    });
  });

  group('BULA_PRODUCTION', () {
    final good = {
      'BULA_API_USER': 'bula_api',
      'BULA_API_PASSWORD': 'x' * 24,
      'PGUSER': 'bula_owner',
      'PGPASSWORD': 'y' * 24,
      'BULA_PUBLIC_URL': 'https://bula.example.test',
      'BULA_TRUST_PROXY': 'true',
      'BULA_PRODUCTION': 'true',
    };

    test('good settings start', () {
      final c = CloudConfig.fromEnv(good);
      expect(c.production, isTrue);
      expect(c.productionProblems(), isEmpty);
    });

    test('off by default: test settings still work', () {
      final c = CloudConfig.fromEnv({
        'BULA_API_USER': 'bula_api',
        'BULA_API_PASSWORD': 'short',
        'BULA_SECURE_COOKIES': 'false',
      });
      expect(c.production, isFalse);
      expect(c.productionProblems(), hasLength(4));
    });

    for (final (change, problem) in [
      ({'BULA_SECURE_COOKIES': 'false'}, 'BULA_SECURE_COOKIES'),
      ({'BULA_PUBLIC_URL': 'http://bula.example.test'}, 'BULA_PUBLIC_URL'),
      ({'BULA_PUBLIC_URL': ''}, 'BULA_PUBLIC_URL'),
      ({'BULA_API_PASSWORD': 'only-fifteen-ch'}, 'BULA_API_PASSWORD'),
      ({'PGUSER': 'bula_api'}, 'BULA_API_USER'),
      ({'BULA_TRUST_PROXY': 'false'}, 'BULA_TRUST_PROXY'),
    ]) {
      test('refuses ${change.keys.single}=${change.values.single}', () {
        expect(
          () => CloudConfig.fromEnv({...good, ...change}),
          throwsA(
            isA<ConfigError>().having(
              (e) => e.message,
              'message',
              allOf(contains(problem), isNot(contains('x' * 16))),
            ),
          ),
        );
      });
    }
  });
}
