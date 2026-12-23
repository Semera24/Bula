// PBKDF2-HMAC-SHA-256 against published test vectors, and the unlock-phrase
// key used for the hub database (D-43).
import 'dart:convert';

import 'package:hub_core/hub_core.dart';
import 'package:test/test.dart';

String hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final p = utf8.encode('password'), s = utf8.encode('salt');

  test('published PBKDF2-HMAC-SHA256 vectors', () {
    expect(
      hex(pbkdf2HmacSha256(p, s, 1)),
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    );
    expect(
      hex(pbkdf2HmacSha256(p, s, 2)),
      'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    );
    expect(
      hex(pbkdf2HmacSha256(p, s, 4096)),
      'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
    );
  });

  test('longer than one block', () {
    expect(
      hex(
        pbkdf2HmacSha256(
          utf8.encode('passwordPASSWORDpassword'),
          utf8.encode('saltSALTsaltSALTsaltSALTsaltSALTsalt'),
          4096,
          length: 40,
        ),
      ),
      '348c89dbcbd32b2f32d814b8116e84cf2b17347ebc1800181c4e2a1fb8dd53e1'
      'c635518c7dac47e9',
    );
  });

  test('phrase key: same phrase and salt agree, others differ', () {
    final salt = List<int>.generate(16, (i) => i);
    final a = storeKeyFromPhrase('made-up phrase', salt, iterations: 1000);
    expect(a, hasLength(32));
    expect(
      sameBytes(
        a,
        storeKeyFromPhrase('made-up phrase', salt, iterations: 1000),
      ),
      isTrue,
    );
    expect(
      sameBytes(
        a,
        storeKeyFromPhrase('made-up phrasE', salt, iterations: 1000),
      ),
      isFalse,
    );
    expect(
      sameBytes(
        a,
        storeKeyFromPhrase('made-up phrase', [
          ...salt.skip(1),
          99,
        ], iterations: 1000),
      ),
      isFalse,
    );
  });

  test('bad arguments are refused', () {
    expect(() => pbkdf2HmacSha256(p, s, 0), throwsArgumentError);
    expect(() => pbkdf2HmacSha256(p, s, 1, length: 0), throwsArgumentError);
  });

  test('HMAC-SHA256 (RFC 4231 case 2)', () {
    expect(
      hex(
        hmacSha256(
          utf8.encode('Jefe'),
          utf8.encode('what do ya want for nothing?'),
        ),
      ),
      '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
    );
  });
}
