// Who is asking, for rate limits and lockouts (behind Caddy and without).
import 'package:bula_cloud/src/http_util.dart';
import 'package:test/test.dart';

void main() {
  const proxy = '172.18.0.3';

  test('without the proxy setting, the connection address counts', () {
    expect(addressFrom(['203.0.113.9'], '198.51.100.7'), '198.51.100.7');
  });

  test('behind the proxy, each client gets its own address', () {
    expect(
      addressFrom(['203.0.113.9'], proxy, trustProxy: true),
      '203.0.113.9',
    );
    expect(
      addressFrom(['203.0.113.10'], proxy, trustProxy: true),
      '203.0.113.10',
    );
  });

  test('a forged first entry is ignored: Caddy adds the real one last', () {
    expect(
      addressFrom(['10.0.0.1, 203.0.113.9'], proxy, trustProxy: true),
      '203.0.113.9',
    );
    expect(
      addressFrom(['10.0.0.1', '203.0.113.9'], proxy, trustProxy: true),
      '203.0.113.9',
    );
  });

  test('no or junk header behind the proxy falls back to the connection', () {
    expect(addressFrom(null, proxy, trustProxy: true), proxy);
    expect(addressFrom([' '], proxy, trustProxy: true), proxy);
    expect(addressFrom(['x' * 80], proxy, trustProxy: true), proxy);
  });

  test('rate limits are per client behind the proxy', () {
    final limit = RateLimiter(2, const Duration(minutes: 10), DateTime.now);
    final a = addressFrom(['203.0.113.9'], proxy, trustProxy: true);
    final b = addressFrom(['203.0.113.10'], proxy, trustProxy: true);
    expect(
      [limit.allow(a), limit.allow(a), limit.allow(a)],
      [true, true, false],
    );
    expect(limit.allow(b), isTrue, reason: 'another client is not locked out');
  });
}
