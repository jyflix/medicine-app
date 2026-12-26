import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/layout.dart';
import '../../common/on_paper.dart';
import '../../common/order_words.dart';
import 'order_again.dart';
import 'order_sections.dart';

/// An order from before, or something bought at the counter: what was in it, what it cost, and
/// what can still be done with it.
class PastOrder extends ConsumerWidget {
  const PastOrder(this.order, {super.key, required this.onBack});

  final Order order;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider)?.userId ?? '';
    final now = ref.watch(clockProvider)();
    final ended = order.timeOf(order.status) ?? order.updatedAt;
    // The line under the title is one line, however large its words are.
    final when = context.roomy ? dayTimeLabel(ended, now) : dayLabel(ended, now);
    final arrived = order.status == OrderStatus.delivered;
    final starts = ref.watch(startsAfterProvider(order.id));
    return AppPage(
      title: 'Order ${order.number}',
      subtitle: '${order.status.labelFor(order)} ${midSentence(when)}',
      onBack: onBack,
      gap: 0,
      bottom: CapsuleButton(
        label: 'Order again',
        icon: Icons.replay_rounded,
        onPressed: () => orderAgain(context, ref, order),
      ),
      children: [
        Part(arrived && !order.isCounter && order.rating == null ? HowWasIt(order) : null),
        Part(
          orderEnding(
            context,
            order,
            now: now,
            story: storyOf(order, now: now, me: me),
          ),
        ),
        InTheBag(order),
        const SizedBox(height: Gap.l),
        // The medicines are here. Taking them is what comes next.
        Part(starts == null ? null : PanelGroup(children: [StartRow(starts.$1, starts.$2)])),
        OrderBill(order),
        const SizedBox(height: Gap.l),
        Part(orderFacts(context, ref, order)),
        OrderActions(order),
        const SizedBox(height: Gap.l),
        // Nothing came to a door, so there is no way it took.
        if (!order.isCounter)
          Part(
            Panel(
              child: OrderTimeline(order: order, me: me, now: now),
            ),
          ),
        Part(order.rating == null ? null : HowWasIt(order)),
      ],
    );
  }
}
