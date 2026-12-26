import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

/// One device that somebody is signed in on.
final class SignedIn {
  const SignedIn({required this.id, required this.userId, required this.seenAt});

  factory SignedIn.fromJson(String id, Json j) =>
      SignedIn(id: id, userId: j.str('userId'), seenAt: j.date('seenAt'));

  /// Made from the token, which itself is never written down: nobody can sign in with what
  /// they find in a backup.
  final String id;
  final String userId;

  /// Brought up to date about once a day.
  final DateTime seenAt;

  Json toJson() => {'userId': userId, 'seenAt': seenAt.millisecondsSinceEpoch};
}

/// Who is signed in, and on how many devices.
final class Sessions {
  Sessions(this._all, this._now);

  static const lifetime = Duration(days: 60);
  static const perPerson = 10;

  final Map<String, SignedIn> _all;
  final DateTime Function() _now;
  final _random = Random.secure();

  static String _idOf(String token) => sha256.convert(utf8.encode(token)).toString();

  /// Signs [userId] in on one more device and returns the token for it. When there are too many,
  /// the one that was not used for the longest time is signed out.
  String start(String userId) {
    final mine = _all.values.where((s) => s.userId == userId).toList();
    if (mine.length >= perPerson) {
      _all.remove(mine.reduce((a, b) => b.seenAt.isBefore(a.seenAt) ? b : a).id);
    }
    final bytes = List.generate(32, (_) => _random.nextInt(256));
    final token = base64UrlEncode(bytes).replaceAll('=', '');
    final id = _idOf(token);
    _all[id] = SignedIn(id: id, userId: userId, seenAt: _now());
    return token;
  }

  /// The session that [token] belongs to, or null when it is not valid (any more).
  SignedIn? find(String token) => seen(_idOf(token));

  /// Notes that a session is still in use, which keeps it going for another [lifetime].
  SignedIn? seen(String id) {
    final session = _all[id];
    if (session == null) return null;
    final now = _now();
    final quiet = now.difference(session.seenAt);
    if (quiet > lifetime) return null;
    if (quiet < const Duration(days: 1)) return session;
    return _all[id] = SignedIn(id: id, userId: session.userId, seenAt: now);
  }

  bool has(SignedIn session) => _all.containsKey(session.id);

  void end(SignedIn session) => _all.remove(session.id);

  void endWhere(bool Function(SignedIn) test) => _all.removeWhere((_, s) => test(s));

  void endExpired() => endWhere((s) => _now().difference(s.seenAt) > lifetime);
}
