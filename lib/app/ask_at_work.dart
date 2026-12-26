import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../core/services/alerts.dart';
import '../core/state/reads.dart';
import '../features/ride/rides.dart';
import 'open_path.dart';
import 'router.dart';

/// Whether something can come in at any moment for whoever is signed in. Never in the demo,
/// where people only look around.
final _atWorkProvider = Provider<bool>((ref) {
  if (ref.watch(backendProvider).isDemo) return false;
  return switch (ref.watch(roleProvider)) {
    Role.shopkeeper ||
    Role.admin => ref.row(Col.settings, 'shop')?.openOn(ref.watch(clockProvider)()) ?? false,
    Role.rider => ref.watch(onlineProvider),
    Role.support => true,
    _ => false,
  };
});

/// Asks people at work whether their phone may tell them about new work, see [askAtWork].
///
/// Opening the shop and going online ask by themselves. This is for everybody who comes to a
/// phone while work is under way, and for support, who have nothing to open.
class AskAtWork extends ConsumerStatefulWidget {
  const AskAtWork({super.key, required this.child});

  /// How long the page has to itself before it asks.
  static const pause = Duration(seconds: 3);

  final Widget child;

  @override
  ConsumerState<AskAtWork> createState() => _AskAtWorkState();
}

class _AskAtWorkState extends ConsumerState<AskAtWork> {
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    ref.listenManual(_atWorkProvider, (_, atWork) {
      _soon?.cancel();
      if (atWork) _wait();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  void _wait() => _soon = Timer(AskAtWork.pause, _ask);

  void _ask() {
    final pages = rootKey.currentState;
    if (pages == null || !_isFree) return _wait();
    askAtWork(pages.context).ignore();
  }

  /// Whether somebody looks at a tab, with nothing over it, and does not type.
  bool get _isFree {
    final router = ref.read(routerProvider), life = WidgetsBinding.instance.lifecycleState;
    return (life == null || life == AppLifecycleState.resumed) &&
        router.cover == null &&
        router.routerDelegate.currentConfiguration.matches.lastOrNull is ShellRouteMatch &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
