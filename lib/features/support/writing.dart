import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/backend/local_backend.dart';
import '../../core/state/reads.dart';

// Who is busy with an answer. The people of the demo say so themselves, and they are done in the
// moment the answer is there. A server does not tell, so with one nobody ever seems to write.

/// Everybody who is writing, by the conversation.
final _writersProvider = NotifierProvider<_Writers, Map<String, Writer>>(_Writers.new);

/// Follows [LocalBackend.writers].
final class _Writers extends Notifier<Map<String, Writer>> {
  @override
  Map<String, Writer> build() {
    final backend = ref.watch(backendProvider);
    if (backend is! LocalBackend) return const {};
    final from = backend.writers;
    void copy() => state = from.value;
    from.addListener(copy);
    ref.onDispose(() => from.removeListener(copy));
    return from.value;
  }
}

/// What somebody does at work who is writing in this conversation right now. Null when nobody is.
/// Whoever has something new to read has stopped, even if they have not noticed it yet.
final writerProvider = Provider.autoDispose.family<Role?, String>((ref, threadId) {
  final writer = ref.watch(_writersProvider.select((all) => all[threadId]));
  if (writer == null || writer.role == ref.watch(roleProvider)) return null;
  final last = ref.row(Col.threads, threadId)?.last?.id;
  return writer.after == last ? writer.role : null;
});
