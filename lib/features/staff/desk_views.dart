import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'desk.dart';
import 'minute_builder.dart';

/// Whoever asked, on everything that stands for their ticket. It travels along when the
/// ticket is opened, and back.
class TicketFace extends ConsumerWidget {
  const TicketFace(this.ticket, {super.key, this.size = 44});

  final ChatThread ticket;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asker = ref.row(Col.users, ticket.customerId);
    Widget face(double size) => Avatar(
      name: ticket.customerName,
      tint: asker?.tint ?? tintOf(ticket.customerId),
      size: size,
    );
    if (Motion.reduced(context)) return face(size);
    return Hero(
      tag: ('face', ticket.id),
      createRectTween: (from, to) => MaterialRectCenterArcTween(begin: from, end: to),
      // The letters need a Material above them, and there is none between two pages.
      flightShuttleBuilder: (_, _, _, _, _) => Material(
        type: MaterialType.transparency,
        child: FittedBox(child: face(size)),
      ),
      child: face(size),
    );
  }
}

/// How long somebody has waited, on the edge of the button that ends it.
class WaitingPill extends StatelessWidget {
  const WaitingPill(this.waited, {super.key});

  final Duration waited;

  @override
  Widget build(BuildContext context) => Semantics(
    // On its own, so that it is read after the button and not before it.
    container: true,
    label: 'waiting for ${spanLabel(waited)}',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: context.pal.bg, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Tag(
          waited.inMinutes < 1 ? 'Now' : spanLabel(waited),
          tone: toneOfWaiting(waited),
          icon: Icons.schedule_rounded,
        ),
      ),
    ),
  );
}

/// Writes to whoever an order is for. When they have asked something about it, it answers
/// them there, and says how long they have waited.
class WriteButton extends ConsumerWidget {
  const WriteButton(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asked = ref.watch(askedAboutProvider)[order.id], since = asked?.waitingSince;
    if (since == null) {
      return CapsuleButton(
        label: 'Message',
        icon: Icons.chat_bubble_rounded,
        celebrate: false,
        onPressed: () => openConversation(context, ref, order),
      );
    }
    return MinuteBuilder(
      since: since,
      builder: (context, now) {
        final waited = now.difference(since);
        return MergeSemantics(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              CapsuleButton(
                label: 'Reply',
                icon: Icons.reply_rounded,
                celebrate: false,
                onPressed: () => openConversation(context, ref, order),
              ),
              PositionedDirectional(
                top: 0,
                end: 18,
                // More than half of it is above the edge at every size of text, clear of the words.
                child: FractionalTranslation(
                  translation: const Offset(0, -0.6),
                  child: IgnorePointer(child: WaitingPill(waited)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
