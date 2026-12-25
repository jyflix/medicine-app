import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../../staff/decisions.dart';
import '../../staff/every_minute.dart';
import '../../staff/large_text.dart';
import '../../staff/order_sheets.dart';
import '../../staff/order_steps.dart';
import '../../staff/prescriptions.dart';
import '../../staff/riders_here.dart';
import 'wait_ring.dart';

/// One order in the shop's lists. Its foot holds the one thing to do with it next, or says
/// who is at work.
class OrderCard extends ConsumerWidget {
  const OrderCard(this.order, {super.key, this.isNew = false});

  final Order order;

  /// It stands among the new orders, which are all equally far. What is in it says more than
  /// that, and is enough to say yes without opening it.
  final bool isNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = ref.watch(prescriptionNowProvider(order.prescriptionId));
    final find = ref.watch(findProductProvider);
    final step = NextStep.of(order, rxGateOf(order, rx, ref.watch(roleProvider), find), find);
    void open() => context.push<void>(Paths.shopOrder(order.id)).ignore();
    return EveryMinute(
      since: order.createdAt,
      builder: (context, now) {
        final tile = OrderTile(
          order: order,
          now: now,
          showCustomer: true,
          showContents: isNew,
          onTap: open,
        );
        if (!order.status.isOpen) return tile;
        // The foot is a neighbour of the tile and not a part of it: a tap on its button
        // must not press the whole card, and it has to be read out on its own.
        return Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              tile,
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
                child: _Foot(order: order, step: step, now: now, onOpen: open),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The code the rider asks for, where the button was. It lights up as soon as they are here.
class _Code extends StatelessWidget {
  const _Code(this.code, {required this.isAsked});

  final String code;
  final bool isAsked;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Semantics(
      label: 'The code is ${code.split('').join(', ')}',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: Motion.reduced(context) ? Duration.zero : Motion.base,
        curve: Motion.out,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: isAsked ? pal.accent : pal.sunken,
        ),
        child: Center(
          widthFactor: 1,
          child: MediaQuery.withNoTextScaling(
            child: Text(
              code,
              style: numberStyle(
                26,
                color: isAsked ? pal.onAccent : pal.ink,
              ).copyWith(letterSpacing: 5),
            ),
          ),
        ),
      ),
    );
  }
}

class _Foot extends ConsumerWidget {
  const _Foot({required this.order, required this.step, required this.now, required this.onOpen});

  final Order order;
  final NextStep step;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final large = isLargeText(context);
    final button = switch (step) {
      NextStep.wait when order.status == OrderStatus.packed && order.pickupCode != null => _Code(
        order.pickupCode!,
        isAsked: order.riderHereAt != null,
      ),
      NextStep.wait => null,
      NextStep.accept => CapsuleButton(
        label: step.label,
        expand: large,
        // The card flying off says that it worked.
        celebrate: false,
        onPressed: () => ref.read(decisionsProvider.notifier).accept(context, order),
      ),
      NextStep.check => CapsuleButton(
        label: step.label,
        onPressed: () => openPrescription(context, order.prescriptionId!, fromOrder: true),
      ),
      NextStep.pack ||
      NextStep.swap ||
      NextStep.takeOff => CapsuleButton(label: step.label, expand: large, onPressed: onOpen),
      NextStep.give => CapsuleButton(
        label: step.label,
        expand: large,
        onPressed: () => giveToRider(context, order).ignore(),
      ),
    };
    final lead = switch (order.status) {
      OrderStatus.placed => WaitRing(since: order.createdAt, size: 52),
      _ when order.rider != null => Avatar(
        name: order.rider!.name,
        tint: tintOf(order.rider!.id),
        size: 40,
      ),
      _ => null,
    };
    final words = Text(_words(), style: context.text.bodySmall!.copyWith(color: context.pal.ink));

    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Gap.m,
        children: [
          Row(
            children: [
              if (lead != null) ...[lead, const SizedBox(width: 12)],
              Expanded(child: words),
            ],
          ),
          ?button,
        ],
      );
    }
    return Row(
      children: [
        if (lead != null) ...[lead, const SizedBox(width: 12)],
        // That button needs all the room there is, and says enough.
        if (step == NextStep.check)
          Expanded(child: button!)
        else ...[
          Expanded(child: words),
          if (button != null) ...[const SizedBox(width: 12), button],
        ],
      ],
    );
  }

  String _words() {
    final rider = order.rider == null ? null : firstNameOf(order.rider!.name, unknown: 'The rider');
    return switch (order.status) {
      _ when step == NextStep.takeOff => 'Something in it stays in the shop',
      OrderStatus.placed when step == NextStep.wait => 'Waiting for another prescription',
      OrderStatus.placed => slotLabel(order.slot, now),
      _ when step == NextStep.swap => 'Something in it is recalled',
      _ when order.riderHereAt != null => hereLabel(order, now),
      OrderStatus.accepted when order.offer != null => '${customerOf(order)} has not answered yet',
      OrderStatus.accepted when order.packedCount > 0 =>
        '${order.packedCount} of ${order.lines.length} in the bag',
      OrderStatus.accepted when order.isScheduled => slotLabel(order.slot, now),
      OrderStatus.accepted when rider != null => '$rider is on the way to you',
      OrderStatus.accepted => 'Nothing in the bag yet',
      OrderStatus.packed when rider != null => '$rider is coming to collect it',
      OrderStatus.packed => switch (order.timeOf(OrderStatus.packed)) {
        null => 'Packed',
        final at => 'Packed ${midSentence(agoLabel(at, now))}',
      },
      OrderStatus.arrived => '${rider ?? 'The rider'} is at the door',
      _ => switch (order.eta?.difference(now)) {
        final left? when left.inSeconds > 45 =>
          '${rider ?? 'The rider'} will be there in ${spanLabel(left + const Duration(seconds: 30))}',
        _ => '${rider ?? 'The rider'} is nearly there',
      },
    };
  }
}
