import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/state/reads.dart';
import '../../core/state/store.dart';
import 'chats.dart';

// What this phone has written and the pharmacy does not have yet: messages on their way, and
// drafts that nobody has sent.

/// A message somebody sent from this phone. It shows at once, while it is on its way, and
/// stays to be sent again when it did not get through.
@immutable
final class Outgoing {
  const Outgoing({
    required this.key,
    required this.text,
    required this.photo,
    required this.productId,
    required this.at,
    required this.after,
    this.why,
    this.done = false,
  });

  final String key;
  final String text;
  final String? photo, productId;
  final DateTime at;

  /// The last message there was when this one went out.
  final String? after;

  /// Why it did not get through. Null while it is on its way.
  final String? why;

  /// The pharmacy has it.
  final bool done;

  bool get failed => why != null;

  Outgoing _now({String? why, bool done = false}) => Outgoing(
    key: key,
    text: text,
    photo: photo,
    productId: productId,
    at: at,
    after: after,
    why: why,
    done: done,
  );
}

/// The messages this phone has sent to a conversation since the app was opened.
final outboxProvider = NotifierProvider.family<Outbox, List<Outgoing>, String>(Outbox.new);

/// Sends messages to one conversation, one after another. It remembers them until the app is
/// closed or somebody else signs in.
final class Outbox extends Notifier<List<Outgoing>> {
  Outbox(this.threadId);

  final String threadId;
  static int _count = 0;

  /// One after another, so they arrive in the order they were written.
  Future<void> _lane = Future.value();

  @override
  List<Outgoing> build() {
    // Whoever signs in next has nothing to do with them.
    ref.watch(sessionProvider.select((s) => s?.userId));
    return const [];
  }

  /// Completes with whether it got through. The words name the product with [productId], because
  /// not everybody sees its card.
  Future<bool> send({String text = '', String? photo, String? productId}) {
    final thread = ref.read(backendProvider).db.find(Col.threads, threadId);
    final one = Outgoing(
      key: 'sent ${_count++}',
      text: text.trim(),
      photo: photo,
      productId: productId,
      at: ref.read(clockProvider)(),
      after: thread?.last?.id,
    );
    state = [...state, one];
    return _post(one);
  }

  /// Sends the very same message again. If it had arrived after all, it stays one message.
  void retry(Outgoing one) {
    _put(one._now());
    _post(one).ignore();
  }

  void drop(Outgoing one) => state = [...state.where((o) => o.key != one.key)];

  Future<bool> _post(Outgoing one) {
    final sent = _lane.then((_) async {
      if (!ref.mounted) return false;
      try {
        await ref
            .read(apiProvider)
            .sendMessage(threadId, text: one.text, photo: one.photo, productId: one.productId);
        _put(one._now(done: true));
        return true;
      } on Object catch (error) {
        _put(one._now(why: error is AppFault ? error.message : 'Please try again.'));
        return false;
      }
    });
    _lane = sent;
    return sent;
  }

  void _put(Outgoing one) {
    if (!ref.mounted) return;
    state = [for (final o in state) o.key == one.key ? one : o];
  }
}

/// What to show of a conversation: its messages, then those that are still on their way.
/// A message from this phone keeps its key when it arrives, so its bubble stays where it is.
({List<Say> says, Map<String, Outgoing> pending}) saysOf(
  ChatThread thread,
  List<Outgoing> outbox, {
  required AppUser me,
}) {
  final messages = thread.messages, keys = <String, String>{};
  final pending = <Outgoing>[];
  for (final o in outbox) {
    final from = messages.indexWhere((m) => m.id == o.after) + 1;
    final arrived = messages
        .skip(from)
        .where((m) => m.senderId == me.id && m.text == o.text && m.photo == o.photo)
        .where((m) => !keys.containsKey(m.id))
        .firstOrNull;
    if (arrived != null) {
      keys[arrived.id] = o.key;
    } else if (!o.done) {
      pending.add(o);
    }
  }
  return (
    says: [
      for (final m in messages) (key: keys[m.id] ?? m.id, message: m),
      for (final o in pending)
        (
          key: o.key,
          message: ChatMessage(
            id: o.key,
            senderId: me.id,
            senderName: me.name,
            senderRole: me.role,
            text: o.text,
            photo: o.photo,
            productId: o.productId,
            at: o.at,
          ),
        ),
    ],
    pending: {for (final o in pending) o.key: o},
  );
}

/// What somebody began to write and has not sent.
typedef ChatDraft = ({String text, String? photo});

/// The drafts of whoever is signed in, one for each conversation.
final class Drafts {
  const Drafts(this._store);

  final Store _store;

  String _key(String threadId) => 'draft.$threadId';

  ChatDraft read(String threadId) {
    try {
      final saved = asJson(jsonDecode(_store.read(_key(threadId)) ?? '{}'));
      return (text: saved.str('text', or: ''), photo: saved.strOrNull('photo'));
    } on FormatException {
      return (text: '', photo: null);
    }
  }

  void write(String threadId, ChatDraft draft) {
    final empty = draft.text.trim().isEmpty && draft.photo == null;
    _store.write(
      _key(threadId),
      empty ? null : jsonEncode({'text': draft.text, 'photo': ?draft.photo}),
    );
  }
}
