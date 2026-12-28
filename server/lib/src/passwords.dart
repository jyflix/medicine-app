import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'limits.dart';

/// What the engine itself hashes with, on the thread that serves everybody.
const quickPasswords = Passwords(rounds: 1);

/// Checks and makes password hashes on other threads. One takes about a second, which is what
/// makes guessing slow, and nobody else should have to wait for that.
final class Hasher {
  /// 600,000 rounds are what OWASP recommends for this kind of hash:
  /// https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html
  Hasher({Passwords strong = const Passwords(rounds: 600000), int? atOnce})
    // One processor stays free for everything else.
    : this._(strong, atOnce ?? max(1, Platform.numberOfProcessors - 1));

  Hasher._(this.strong, this._free) : _longestQueue = 6 * _free;

  /// How passwords are kept.
  final Passwords strong;

  /// How many may wait: six for each processor. Sign-ins beyond that would only time out on the
  /// phone, which gives up after 15 seconds.
  final int _longestQueue;

  int _free;
  final _waiting = Queue<Completer<void>>();

  /// Whether [stored] was made from [password]. Takes as long when there is nothing [stored],
  /// so the time does not tell who has an account.
  Future<bool> matches(String password, String? stored) {
    final strong = this.strong;
    return _inTurn(() => Isolate.run(() => strong.matches(password, stored ?? strong.decoy)));
  }

  /// A hash of [password] that is safe to keep.
  Future<String> hash(String password) {
    final strong = this.strong;
    return _inTurn(() => Isolate.run(() => strong.hash(password)));
  }

  /// Runs [work] as soon as a processor is free for it, first come, first served.
  Future<T> _inTurn<T>(Future<T> Function() work) async {
    if (_free > 0) {
      _free--;
    } else {
      if (_waiting.length >= _longestQueue) throw const SlowDown(Duration(seconds: 5));
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    try {
      return await work();
    } finally {
      _waiting.isEmpty ? _free++ : _waiting.removeFirst().complete();
    }
  }
}
