import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Salted PBKDF2-HMAC-SHA256. Stored as `rounds:salt:hash` so the cost can be raised later.
final class Passwords {
  const Passwords({this.rounds = 1000});

  /// Low by default because demo accounts live on the device. A server uses many more.
  final int rounds;

  static const minLength = 6;

  String hash(String password, [Random? random]) {
    final source = random ?? Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => source.nextInt(256)));
    return '$rounds:${base64Encode(salt)}:${base64Encode(_derive(password, salt, rounds))}';
  }

  bool matches(String password, String stored) {
    final parts = stored.split(':');
    if (parts.length != 3) return false;
    final want = base64Decode(parts[2]);
    final got = _derive(password, base64Decode(parts[1]), int.parse(parts[0]));
    // Compares every byte so timing does not reveal how much matched.
    var diff = want.length ^ got.length;
    for (var i = 0; i < want.length && i < got.length; i++) {
      diff |= want[i] ^ got[i];
    }
    return diff == 0;
  }

  /// One 32-byte block is all SHA-256 needs here.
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
