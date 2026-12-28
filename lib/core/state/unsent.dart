import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What is done with an "Undo" next to it goes out a few seconds later, and until then only this
/// phone knows of it. Whoever holds something back like that leaves the way to send it here.
/// Signing out calls them all first, because nobody may send it afterwards.
final unsentProvider = Provider((ref) => <Future<void> Function()>{});

/// For providers that hold something back, see [unsentProvider].
extension Unsent on Ref {
  /// Lets [send] be called before the account is gone, for as long as this provider lives.
  void sendsBeforeLeaving(Future<void> Function() send) {
    final all = read(unsentProvider)..add(send);
    onDispose(() => all.remove(send));
  }
}
