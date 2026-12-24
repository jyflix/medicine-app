import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Asks which of the customer's orders something is about, newest first.
Future<Order?> pickOrder(BuildContext context, {String title = 'Which order?'}) =>
    showAppSheet<Order>(
      context,
      title: title,
      tall: true,
      padding: EdgeInsets.zero,
      builder: (_) => const _OrderList(),
    );

class _OrderList extends ConsumerWidget {
  const _OrderList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(ordersProvider);
    final now = ref.watch(clockProvider)();
    return ListView.builder(
      primary: true,
      itemCount: orders.length,
      itemBuilder: (context, i) =>
          OrderRow(order: orders[i], now: now, onTap: () => Navigator.pop(context, orders[i])),
    );
  }
}

/// An order in one row, for choosing it.
class OrderRow extends StatelessWidget {
  const OrderRow({super.key, required this.order, required this.now, this.onTap, this.trailing});

  final Order order;
  final DateTime now;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => PanelRow(
    leading: order.lines.isEmpty ? null : MedicineArt.line(order.lines.first, size: 46),
    title: order.summary,
    subtitle: '${order.number}, ${dayLabel(order.createdAt, now)}, ${order.bill.total}',
    onTap: onTap,
    trailing: trailing,
  );
}
