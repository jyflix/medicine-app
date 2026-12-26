import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'order_steps.dart';

/// The way to the notifications. It rings gently whenever a new order comes in. The phone
/// already gives a tap for the notice itself, so the bell keeps still in the hand.
class NoticeBell extends ConsumerStatefulWidget {
  const NoticeBell({super.key});

  @override
  ConsumerState<NoticeBell> createState() => _NoticeBellState();
}

class _NoticeBellState extends ConsumerState<NoticeBell> with SingleTickerProviderStateMixin {
  late final _ring = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  /// When the latest of them came in.
  static DateTime? _newest(List<Order> orders) =>
      orders.isEmpty ? null : orders.map((o) => o.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);

  @override
  Widget build(BuildContext context) {
    ref.listen(openByStageProvider.select((s) => _newest(s[Stage.fresh]!)), (before, now) {
      // Accepting the newest one leaves an older one, which is no news.
      if (now == null || (before != null && !now.isAfter(before))) return;
      final age = ref.read(clockProvider)().difference(now);
      if (age < const Duration(seconds: 20) && !Motion.reduced(context)) _ring.forward(from: 0);
    });
    return AnimatedBuilder(
      animation: _ring,
      builder: (context, child) => Transform.rotate(
        angle: _ring.isAnimating ? 0.42 * wobble(_ring.value * 1.3, speed: 20, fade: 3.4) : 0,
        child: child,
      ),
      child: RoundButton(
        icon: Icons.notifications_none_rounded,
        label: 'Notifications',
        badge: ref.watch(unreadNoticesProvider),
        onTap: () => context.push<void>(Paths.notices).ignore(),
      ),
    );
  }
}
