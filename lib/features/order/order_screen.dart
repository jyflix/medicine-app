import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/backend/backend.dart' show Link;
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'widgets/live_order.dart';
import 'widgets/past_order.dart';

/// One order: live on the map while it is on its way, and a calm page about it afterwards.
class OrderScreen extends ConsumerStatefulWidget {
  const OrderScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends ConsumerState<OrderScreen> {
  /// Whether it was on its way when it was first seen here. Decided once, so the page does
  /// not turn into another one when the order ends.
  bool? _live;

  @override
  void didUpdateWidget(OrderScreen old) {
    super.didUpdateWidget(old);
    if (widget.id != old.id) _live = null;
  }

  void _back() =>
      Navigator.canPop(context) ? Navigator.pop(context) : context.go(Paths.customerOrders);

  @override
  Widget build(BuildContext context) {
    final order = ref.row(Col.orders, widget.id);
    final live = order == null ? null : _live ??= order.status.isOpen;
    return PopScope(
      // Opened from a notification there is nothing behind this page.
      canPop: Navigator.canPop(context),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) context.go(Paths.customerOrders);
      },
      child: switch (order) {
        null => _NotHere(onBack: _back),
        final order when live! => LiveOrder(order, key: ValueKey(order.id)),
        final order => PastOrder(order, key: ValueKey(order.id), onBack: _back),
      },
    );
  }
}

class _NotHere extends ConsumerWidget {
  const _NotHere({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppPage(
    title: 'Order',
    onBack: onBack,
    children: [
      if (ref.watch(linkProvider) == Link.connecting)
        const LoadingState(label: 'Looking for your order')
      else
        EmptyState(
          art: const Spot(SpotKind.orders),
          title: 'This order is no longer here',
          body: 'It may belong to another account, or it was removed.',
          action: 'See your orders',
          onAction: () => context.go(Paths.customerOrders),
        ),
    ],
  );
}
