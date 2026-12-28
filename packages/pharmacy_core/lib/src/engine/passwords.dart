import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Salted PBKDF2-HMAC-SHA256. Stored as `rounds:salt:hash` so the cost can be raised later.
final class Passwords {
  const Passwords({this.rounds = 1000});

  /// Low by default because demo accounts live on the device. A server uses many more.
  final int rounds;

  /// The shortest password that somebody can choose, in characters.
  static const minLength = 6;

  /// The longest password that somebody can choose, in characters.
  static const maxLength = 128;

  /// Far above any sensible cost. A damaged record could otherwise ask for years of work.
  static const _mostRounds = 10000000;

  /// What everybody tries first, in small letters.
  static const _triedFirst = {
    '1234567890',
    '123123',
    '1q2w3e4r',
    '1qaz2wsx',
    'abc123',
    'abcd1234',
    'admin123',
    'admin@123',
    'asdfgh',
    'india123',
    'india@123',
    'iloveyou',
    'p@ssw0rd',
    'pass@123',
    'passw0rd',
    'password',
    'password1',
    'password123',
    'password@123',
    'qwerty',
    'qwerty123',
    'qwertyuiop',
    'welcome',
    'welcome1',
    'welcome@123',
  };

  /// What to store for [password]. The salt comes from [random], or from a secure source without
  /// one.
  String hash(String password, [Random? random]) {
    final source = random ?? Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => source.nextInt(256)));
    return '$rounds:${base64Encode(salt)}:${base64Encode(_derive(password, salt, rounds))}';
  }

  /// Matches nothing, but takes as long to check as a real hash. Checking it for an unknown
  /// account keeps the reply time from giving away who has one.
  String get decoy => '$rounds:${base64Encode(Uint8List(16))}:${base64Encode(Uint8List(32))}';

  /// Whether [stored] was made from [password]. A damaged [stored] matches nothing.
  bool matches(String password, String stored) {
    final parts = stored.split(':');
    final rounds = parts.length == 3 ? int.tryParse(parts[0]) : null;
    if (rounds == null || rounds < 1 || rounds > _mostRounds) return false;
    final Uint8List salt, want;
    try {
      salt = base64Decode(parts[1]);
      want = base64Decode(parts[2]);
    } on FormatException {
      return false;
    }
    final got = _derive(password, salt, rounds);
    // Compares every byte so timing does not reveal how much matched.
    var diff = want.length ^ got.length;
    for (var i = 0; i < want.length && i < got.length; i++) {
      diff |= want[i] ^ got[i];
    }
    return diff == 0;
  }

  /// Made of neighbours, such as 111111, 123456, fedcba or 112233, or one that everybody
  /// tries first.
  static bool isEasyToGuess(String password) {
    final typed = password.toLowerCase();
    final units = typed.codeUnits;
    final steps = [for (var i = 1; i < units.length; i++) units[i] - units[i - 1]];
    return steps.every((s) => s.abs() < 2) || _triedFirst.contains(typed);
  }

  /// The PBKDF2 key of [password]. One block of 32 bytes is enough, which is what SHA-256 gives.
  static Uint8List _derive(String password, Uint8List salt, int rounds) {
    final mac = Hmac(sha256, utf8.encode(password));
    var u = mac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = Uint8List.fromList(u);
    for (var i = 1; i < rounds; i++) {
      u = mac.convert(u).bytes;
      for (var b = 0; b < out.length; b++) {
        out[b] ^= u[b];
      }
    }
    return out;
  }
}
