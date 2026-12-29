import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/decisions.dart';
import '../../staff/large_text.dart';
import '../../staff/minute_builder.dart';
import '../../staff/one_line.dart';
import '../../staff/order_sheets.dart';
import '../../staff/order_steps.dart';
import '../../staff/prescriptions.dart';
import '../../staff/riders_here.dart';
import 'pack_stack.dart';
import 'wait_ring.dart';

/// One order in the shop's lists: who it is for, what it comes to and the packs in it. At its foot
/// is the one thing to do with it next, or the rider who has it. An order that is over is only a
/// row.
class OrderCard extends ConsumerWidget {
  const OrderCard(this.order, {super.key, this.pictures = true});

  final Order order;

  /// Whether its packs are to be seen. Where a card has little height it can do without them.
  final bool pictures;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() => context.push<void>(Paths.shopOrder(order.id)).ignore();
    if (!order.status.isOpen) return _Over(order, onTap: open);
    final rx = ref.watch(prescriptionNowProvider(order.prescriptionId));
    final find = ref.watch(findProductProvider);
    final step = NextStep.of(order, rxGateOf(order, rx, ref.watch(roleProvider), find), find);
    return MinuteBuilder(
      since: order.createdAt,
      builder: (context, now) {
        final note = _Note.of(context, order, step, now);
        // The foot is a neighbour of the rest and not a part of it: a tap on its button must not
        // press the whole card, and it has to be read out on its own.
        return Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Pressable(
                onTap: open,
                depth: 0.985,
                label: _aloud(order, [
                  order.summary,
                  if (order.byPhone) 'by phone',
                  order.status == OrderStatus.placed
                      ? 'waiting for ${spanLabel(now.difference(order.createdAt))}'
                      : order.status.labelFor(order, staff: true),
                  ?note?.label,
                ]),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _NameAndAmount(order),
                      if (pictures) ...[
                        const SizedBox(height: Gap.m),
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: PackStack(
                                  order.lines,
                                  ticks: order.status == OrderStatus.accepted,
                                ),
                              ),
                            ),
                            if (order.status == OrderStatus.placed) ...[
                              const SizedBox(width: Gap.m),
                              WaitRing(since: order.createdAt, size: 52),
                            ],
                          ],
                        ),
                      ],
                      if (note != null) ...[const SizedBox(height: 14), note],
                    ],
                  ),
                ),
              ),
              if (_foot(context, ref, step, now) case final foot?)
                Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: foot),
            ],
          ),
        );
      },
    );
  }

  Widget? _foot(BuildContext context, WidgetRef ref, NextStep step, DateTime now) {
    void open() => context.push<void>(Paths.shopOrder(order.id)).ignore();
    return switch (step) {
      NextStep.accept => CapsuleButton(
        label: step.label,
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
      NextStep.takeOff => CapsuleButton(label: step.label, onPressed: open),
      NextStep.give => CapsuleButton(
        label: step.label,
        onPressed: () => giveToRider(context, order).ignore(),
      ),
      NextStep.wait when order.rider != null => _Rider(order, now: now),
      NextStep.wait => null,
    };
  }
}

/// How an order reads aloud. Its number is what people say to each other about it.
String _aloud(Order order, List<String> facts) =>
    [_nameOf(order), ...facts, order.number, order.bill.total.format()].join(', ');

String _nameOf(Order order) => order.customer.name.isEmpty ? walkInCustomer : order.customer.name;

class _NameAndAmount extends StatelessWidget {
  const _NameAndAmount(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) {
    final large = isLargeText(context);
    final who = Row(
      children: [
        Flexible(
          child: large
              ? Text(_nameOf(order), style: context.text.titleLarge)
              : OneLine(_nameOf(order), style: context.text.titleLarge!),
        ),
        if (order.byPhone) ...[
          const SizedBox(width: Gap.s),
          const IconWell(Icons.phone_rounded, size: 26),
        ],
      ],
    );
    final amount = Text('${order.bill.total}', style: numberStyle(20, color: context.pal.ink));
    return large
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [who, amount])
        : Row(
            children: [
              Expanded(child: who),
              const SizedBox(width: Gap.m),
              amount,
            ],
          );
  }
}

/// What is special about an order, in a few words. Most have nothing.
class _Note extends StatelessWidget {
  const _Note(this.label, this.icon, {this.tone, this.isUrgent = false});

  static _Note? of(BuildContext context, Order order, NextStep step, DateTime now) {
    final isNew = order.status == OrderStatus.placed;
    final isOpen = order.status == OrderStatus.accepted;
    return switch (step) {
      NextStep.takeOff => const _Note(
        'Counter sale only',
        Icons.storefront_rounded,
        tone: Tone.warn,
      ),
      NextStep.swap => const _Note('Recalled item', Icons.campaign_rounded, tone: Tone.bad),
      NextStep.wait when isNew => const _Note(
        'Waiting for new prescription',
        Icons.hourglass_empty_rounded,
        tone: Tone.plain,
      ),
      _ when isOpen && order.riderHereAt != null => _Note(
        hereLabel(order, now),
        Icons.two_wheeler_rounded,
        isUrgent: true,
      ),
      _ when isOpen && order.offer != null => const _Note(
        'Waiting for reply',
        Icons.chat_bubble_outline_rounded,
        tone: Tone.plain,
      ),
      _ when isOpen && order.rider != null => _Note(
        '${firstNameOf(order.rider!.name, unknown: 'The rider')} is coming',
        Icons.two_wheeler_rounded,
      ),
      _ when order.isScheduled && (isNew || isOpen) => _Note(
        slotLabel(order.slot, now),
        Icons.schedule_rounded,
      ),
      _ => null,
    };
  }

  final String label;
  final IconData icon;
  final Tone? tone;

  /// Somebody stands there and waits.
  final bool isUrgent;

  @override
  Widget build(BuildContext context) => Tag(
    label,
    icon: icon,
    tone: tone,
    color: isUrgent ? context.pal.accent : null,
    ink: isUrgent ? context.pal.onAccent : null,
  );
}

/// Who brings the order: how far they are, and the code they ask for as long as the bag is here.
class _Rider extends ConsumerWidget {
  const _Rider(this.order, {required this.now});

  final Order order;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rider = order.rider!, code = order.pickupCode;
    final name = firstNameOf(rider.name, unknown: 'The rider');
    final isHere = order.riderHereAt != null;
    final words = switch (order.status) {
      OrderStatus.packed => isHere ? hereLabel(order, now) : '$name is coming',
      OrderStatus.arrived => '$name is at the door',
      _ => switch (watchTimeLeft(ref, order)) {
        final left? => '$name is $left away',
        _ => '$name is nearly there',
      },
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.pal.sunken,
        borderRadius: BorderRadius.circular(Corner.m),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Avatar(name: rider.name, tint: tintOf(rider.id), size: 40),
            ),
            const SizedBox(width: Gap.m),
            Expanded(
              child: WholeWords(child: Text(words, style: context.text.titleSmall)),
            ),
            if (order.status == OrderStatus.packed && code != null) ...[
              const SizedBox(width: Gap.m),
              _Code(code, isAsked: isHere),
            ],
          ],
        ),
      ),
    );
  }
}

/// The code the rider asks for. It lights up as soon as they are here.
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
        height: 40,
        padding: const EdgeInsets.fromLTRB(16, 0, 13, 0),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: isAsked ? pal.accent : pal.surface,
        ),
        child: Center(
          widthFactor: 1,
          child: MediaQuery.withNoTextScaling(
            child: Text(
              code,
              style: numberStyle(
                22,
                color: isAsked ? pal.onAccent : pal.ink,
              ).copyWith(letterSpacing: 3),
            ),
          ),
        ),
      ),
    );
  }
}

/// An order that is over: who it was for, how it ended and what it came to.
class _Over extends StatelessWidget {
  const _Over(this.order, {required this.onTap});

  final Order order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, state = order.status.labelFor(order, staff: true);
    final wentWrong = order.status != OrderStatus.delivered;
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 18, 14),
      label: _aloud(order, [state, order.summary]),
      child: Row(
        children: [
          PackPair(order.lines),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OneLine(_nameOf(order), style: context.text.titleMedium!),
                Text(
                  state,
                  style: context.text.bodySmall!.copyWith(color: wentWrong ? pal.bad : null),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.m),
          Text(
            '${order.bill.total}',
            style: numberStyle(17, color: wentWrong ? pal.muted : pal.ink),
          ),
        ],
      ),
    );
  }
}
