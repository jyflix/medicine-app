import 'package:pharmacy_core/pharmacy_core.dart';

import 'limits.dart';
import 'passwords.dart';
import 'photos.dart';
import 'sessions.dart';
import 'shop.dart';

/// Which arguments of a call are passwords: one to check, and one to set.
const _passwordsIn = <String, ({String? check, String? set})>{
  'changePassword': (check: 'current', set: 'next'),
  'deleteAccount': (check: 'password', set: null),
  'createStaff': (check: null, set: 'password'),
  'resetPassword': (check: null, set: 'next'),
};

/// Calls that prove with a code from the order that the goods really change hands.
const _withCode = {'pickUp', 'deliver'};

/// What a call with a key was answered, or is about to be.
typedef _Answer = ({String method, DateTime at, Future<Reply<Object?>> reply});

/// Runs what phones ask for.
final class Calls {
  Calls(this._shop, this._photos, this._hasher, this._limits, {this._shared = const {}}) {
    _shop.books.answers.forEach((id, a) {
      final reply = (result: a['result'], seq: a.integer('seq'));
      _answers[id] = (method: a.str('method'), at: a.date('at'), reply: Future.value(reply));
    });
  }

  final Shop _shop;
  final Photos _photos;
  final Hasher _hasher;
  final Limits _limits;

  /// Accounts that many people use at the same time. In a real shop there are none.
  final Set<String> _shared;

  // ── Signing in ────────────────────────────────────────────────────────────

  /// Checks the password, and signs its owner in on one more device.
  Future<Session> signIn(String login, String password) async {
    final reply = await _withPasswords(
      () => _start(_shop.engine.signIn(login, password)),
      id: _shop.engine.findByLogin(login)?.id,
      typed: password,
    );
    return reply.result;
  }

  /// Creates an account and signs it in.
  Future<Session> signUp(SignUp form) async {
    final reply = await _withPasswords(
      () => _start(_shop.engine.signUp(form)),
      next: form.password,
    );
    return reply.result;
  }

  Session _start(AppUser user) =>
      Session(userId: user.id, role: user.role, token: _shop.sessions.start(user.id));

  // ── Calls ─────────────────────────────────────────────────────────────────

  /// How long a call with a key is remembered.
  static const _memory = Duration(minutes: 10);

  /// The latest calls with a key, by person and key.
  final _answers = <String, _Answer>{};

  /// Runs [method] for [me]. With a [key] it runs only once, however often it is sent: a phone
  /// that did not hear back can ask again without ordering twice. Looking something up twice
  /// does no harm, and what is found can be too much to remember.
  Future<Reply<Object?>> run(SignedIn me, String method, Json args, {String? key}) {
    if (key == null || Engine.lookups.contains(method)) return _run(me, method, args);
    if (key.isEmpty || key.length > 100) {
      throw const AppFault('bad-input', 'The key must have 1 to 100 characters.');
    }
    final now = _shop.now();
    _answers.removeWhere((id, answer) {
      final isOld = now.difference(answer.at) > _memory;
      if (isOld) _shop.books.answers.remove(id);
      return isOld;
    });

    final id = '${me.userId} $key';
    if (_answers[id] case final first?) {
      if (first.method == method) return first.reply;
      throw const AppFault('bad-input', 'That key was used for another call.');
    }
    final reply = _run(
      me,
      method,
      args,
      // Saved together with the change, so that it is known even after a restart.
      also: (result, seq) => _shop.books.answers[id] = {
        'method': method,
        'at': now.millisecondsSinceEpoch,
        'result': result,
        'seq': seq,
      },
    );
    _answers[id] = (method: method, at: now, reply: reply);
    reply.then<void>(
      (_) {},
      onError: (Object error) {
        // When the rules said no they would say so again. Otherwise another try may help.
        if (error is! AppFault || error.code == 'signed-out') _answers.remove(id);
      },
    );
    return reply;
  }

  Future<Reply<Object?>> _run(
    SignedIn me,
    String method,
    Json args, {
    void Function(Object? result, int seq)? also,
  }) {
    Object? work() {
      // They may have been signed out while the call was on its way.
      if (!_shop.sessions.has(me)) throw const AppFault.signedOut();
      _checkPhotos(me, args);
      _checkShared(me, method, args);
      final job = '${me.userId} ${args['id']}';
      // Even the right code has to wait, or the answer would give it away.
      if (_withCode.contains(method)) _limits.codes.check(job);
      try {
        return _shop.engine.run(me.userId, method, args);
      } on AppFault catch (e) {
        if (e.code == 'bad-code') _limits.codes.add(job);
        rethrow;
      }
    }

    if (Engine.lookups.contains(method)) return _shop.look(work, by: me);
    final passwords = _passwordsIn[method];
    if (passwords == null) {
      return _shop.change(work, by: me, soft: method == 'moveRider', also: also);
    }
    _limits.passwords.take(me.userId);
    String? text(String? name) => switch (args[name]) {
      final String typed => typed,
      _ => null,
    };
    return _withPasswords(
      work,
      id: passwords.check == null ? null : me.userId,
      typed: text(passwords.check),
      next: text(passwords.set),
      by: me,
      also: also,
    );
  }

  /// In the demo, whoever deletes an account, blocks it or changes how it signs in would lock out
  /// everybody else who wants to try it.
  void _checkShared(SignedIn me, String method, Json args) {
    final account = switch (method) {
      'changePassword' || 'deleteAccount' => me.userId,
      'updateProfile' when _hasNewNumber(me, args) => me.userId,
      'resetPassword' || 'setUserStatus' => args['id'],
      _ => null,
    };
    if (_shared.contains(account)) {
      throw const AppFault(
        'shared',
        'Everybody who tries the app uses this account, so it stays as it is. Create one of your '
            'own for this, with any number that begins with 55500.',
      );
    }
  }

  bool _hasNewNumber(SignedIn me, Json args) => switch (args['phone']) {
    final String phone => phoneKey(phone) != phoneKey(_shop.userOf(me).phone),
    _ => false,
  };

  /// Only people who may see a photo can pass it on. Otherwise, putting the id of someone
  /// else's prescription into a chat message would be a way to open it.
  void _checkPhotos(SignedIn me, Json args) {
    final who = _shop.userOf(me);
    if (who.status == UserStatus.blocked) return; // The engine is about to tell them so.
    final many = args['photos'];
    for (final photo in [args['photo'], if (many is List<Object?>) ...many]) {
      if (photo is! String || photo.isEmpty || photo.startsWith('sample:')) continue;
      if (!_photos.canSee(who, photo)) {
        throw const AppFault('bad-input', 'Upload the photo again.');
      }
    }
  }

  // ── Passwords ─────────────────────────────────────────────────────────────

  /// Runs [work], in which the engine checks the password [typed] for the account [id], or
  /// stores a hash of the password [next], or both.
  ///
  /// The engine does either on the spot. With a hash that is safe to keep, everybody else would
  /// have to wait for a second. So the slow part is done beforehand on another
  /// thread, and the engine gets a stand-in that it can check in no time: a quick hash of what
  /// was typed if that was right, or one that nothing matches. A hash that the engine makes is
  /// a quick one too, and the strong one takes its place before anything is saved.
  Future<Reply<T>> _withPasswords<T>(
    T Function() work, {
    String? id,
    String? typed,
    String? next,
    SignedIn? by,
    void Function(T result, int seq)? also,
  }) async {
    final vault = _shop.books.vault;
    final stored = vault[id];
    final isRight = typed != null && await _hasher.matches(typed, stored);
    final strong = next == null ? null : await _hasher.hash(next);

    return _shop.change(
      () => _shop.engine.transact(() {
        final real = vault[id];
        // Somebody may have changed it while this one was being checked.
        final standIn = isRight && real == stored ? quickPasswords.hash(typed) : '';
        if (id != null) vault[id] = standIn;
        final before = {...vault};
        final result = work();
        for (final MapEntry(key: owner, value: hash) in vault.entries.toList()) {
          if (hash != before[owner]) vault[owner] = strong!;
        }
        if (id != null && vault[id] == standIn) vault[id] = real!;
        return result;
      }),
      by: by,
      also: also,
    );
  }
}
