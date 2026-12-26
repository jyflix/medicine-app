import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'order_strip.dart';
import 'product_card.dart';

/// What a conversation is about, above it: an order, a product, or both.
class AboutStrips extends ConsumerWidget {
  const AboutStrips(this.thread, {super.key, required this.role, this.numbered = true});

  final ChatThread thread;

  /// Who is looking.
  final Role role;

  /// Leave the number of the order out where the title says it already.
  final bool numbered;

  /// Whether there is anything to show on this phone.
  static bool isUseful(WidgetRef ref, ChatThread thread) =>
      ref.row(Col.orders, thread.orderId) != null ||
      ref.row(Col.products, thread.productId) != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.row(Col.orders, thread.orderId);
    final product = ref.row(Col.products, thread.productId);
    return LayoutBuilder(
      builder: (context, box) {
        final side = pageInset(box.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(side, Gap.xs, side, Gap.m),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: Gap.s,
            children: [
              if (order != null) OrderStrip(order, role: role, numbered: numbered),
              if (product != null) ProductStrip(product),
            ],
          ),
        );
      },
    );
  }
}
