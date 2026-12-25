import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whatever can still be taken back is only known to this phone. Everything that holds something
/// back like that puts its way of sending it here, for those few seconds that end too early:
/// afterwards nobody may, so it has to go before somebody signs out.
final unsentProvider = Provider((ref) => <Future<void> Function()>{});

extension Unsent on Ref {
  /// Lets [send] be called before the account is gone, for as long as this provider lives.
  void sendsBeforeLeaving(Future<void> Function() send) {
    final all = read(unsentProvider)..add(send);
    onDispose(() => all.remove(send));
  }
}
