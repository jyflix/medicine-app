import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

/// PBKDF2-HMAC-SHA256 of "password" with the salt "salt", from the published test vectors.
const _known = {
  1: '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
  2: 'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
  4096: 'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
};

void main() {
  const passwords = Passwords(rounds: 2);

  group('hash', () {
    test('is stored as rounds, a 16-byte salt and a 32-byte hash', () {
      final parts = const Passwords(rounds: 3).hash('secret1').split(':');
      expect(parts, hasLength(3));
      expect(parts[0], '3');
      expect(base64Decode(parts[1]), hasLength(16));
      expect(base64Decode(parts[2]), hasLength(32));
    });

    test('never repeats, even for the same password', () {
      final hashes = {for (var i = 0; i < 50; i++) passwords.hash('secret1')};
      expect(hashes, hasLength(50));
      expect(
        {for (final h in hashes) h.split(':')[1]},
        hasLength(50),
        reason: 'new salt each time',
      );
    });

    test('never contains the password', () {
      expect(passwords.hash('secret1'), isNot(contains('secret1')));
    });

    test('uses the random source it is given', () {
      expect(passwords.hash('secret1', Random(5)), passwords.hash('secret1', Random(5)));
      expect(passwords.hash('secret1', Random(5)), isNot(passwords.hash('secret1', Random(6))));
    });
  });

  group('matches', () {
    test('agrees with the published test vectors', () {
      _known.forEach((rounds, hex) {
        final bytes = Uint8List.fromList([
          for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
        ]);
        final stored = '$rounds:${base64Encode(utf8.encode('salt'))}:${base64Encode(bytes)}';
        expect(passwords.matches('password', stored), isTrue, reason: '$rounds rounds');
        expect(passwords.matches('Password', stored), isFalse, reason: '$rounds rounds');
      });
    });

    test('accepts only the exact password', () {
      final stored = passwords.hash('Secret 1');
      expect(passwords.matches('Secret 1', stored), isTrue);
      for (final wrong in ['secret 1', 'Secret1', 'Secret 1 ', ' Secret 1', 'Secret 11', '']) {
        expect(passwords.matches(wrong, stored), isFalse, reason: '"$wrong"');
      }
    });

    test('works for long passwords and every script', () {
      for (final password in [
        'a' * Passwords.maxLength,
        'correct horse battery staple ' * 40,
        'पासवर्ड१२३',
        'كلمة السر',
        '密码密码密码',
        'pill💊box🔑',
        'line\nbreak\tand\u0000zero',
      ]) {
        final stored = passwords.hash(password);
        expect(passwords.matches(password, stored), isTrue, reason: password);
        expect(passwords.matches('$password.', stored), isFalse, reason: password);
        expect(
          passwords.matches(password.substring(0, password.length - 1), stored),
          isFalse,
          reason: 'nothing may be cut off before hashing',
        );
      }
    });

    test('still works after the cost was raised', () {
      final old = const Passwords(rounds: 1).hash('secret1');
      expect(const Passwords(rounds: 50).matches('secret1', old), isTrue);
    });

    test('refuses a hash someone changed', () {
      final parts = passwords.hash('secret1').split(':');
      final other = passwords.hash('secret1').split(':');
      expect(passwords.matches('secret1', '3:${parts[1]}:${parts[2]}'), isFalse);
      expect(passwords.matches('secret1', '2:${other[1]}:${parts[2]}'), isFalse);
      expect(passwords.matches('secret1', '2:${parts[1]}:${other[2]}'), isFalse);
      final short = base64Encode(base64Decode(parts[2]).sublist(0, 31));
      expect(passwords.matches('secret1', '2:${parts[1]}:$short'), isFalse);
      expect(passwords.matches('secret1', '2:${parts[1]}:'), isFalse, reason: 'an empty hash');
    });

    test('never throws on a damaged record', () {
      final good = passwords.hash('secret1').split(':');
      for (final stored in [
        '',
        ':',
        '::',
        ':::',
        'secret1',
        '2',
        '2:',
        '2:${good[1]}',
        '${good.join(':')}:extra',
        'x:${good[1]}:${good[2]}',
        '0:${good[1]}:${good[2]}',
        '-1:${good[1]}:${good[2]}',
        '2.0:${good[1]}:${good[2]}',
        '2:not base64!:${good[2]}',
        '2:${good[1]}:not base64!',
        '2:%%%:%%%',
        '2:abc:abc',
        '2:${good[1]}:${base64Encode([...base64Decode(good[2]), 0])}',
        '2:${good[1]}:${base64Encode(base64Decode(good[2]).sublist(1))}',
        '2:${good[1]}:',
        '99999999999999999999999:${good[1]}:${good[2]}',
      ]) {
        expect(passwords.matches('secret1', stored), isFalse, reason: '"$stored"');
      }
    });

    test('gives up at once on a record that asks for years of work', () {
      final parts = passwords.hash('secret1').split(':');
      final watch = Stopwatch()..start();
      expect(passwords.matches('secret1', '9000000000000:${parts[1]}:${parts[2]}'), isFalse);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  test('the decoy matches nothing but costs the same to check', () {
    const slow = Passwords(rounds: 40);
    expect(slow.decoy.split(':').first, '40');
    expect(slow.decoy.length, slow.hash('secret1').length);
    for (final password in ['', 'secret1', '\u0000' * 32, 'a' * 200]) {
      expect(slow.matches(password, slow.decoy), isFalse);
    }
  });

  test('knows which passwords are too easy to guess', () {
    for (final weak in [
      '111111',
      'aaaaaaaa',
      '123456',
      '12345678',
      '987654',
      'abcdef',
      'FEDCBA',
      'password',
      'PassWord',
      'qwerty',
      'iloveyou',
      'abc123',
      '112233',
      '121212',
      '123321',
      'aabbcc',
      'Admin@123',
      'pass@123',
    ]) {
      expect(Passwords.isEasyToGuess(weak), isTrue, reason: weak);
    }
    for (final fine in [
      'secret1',
      'demo123',
      '135790',
      'mango tree',
      '112233x',
      'acegik',
      'पासवर्ड',
    ]) {
      expect(Passwords.isEasyToGuess(fine), isFalse, reason: fine);
    }
  });
}
