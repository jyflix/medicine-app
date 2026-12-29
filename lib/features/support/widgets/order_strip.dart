import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_words.dart' show StoryWords, rideShare, storyOf;
import '../../staff/minute_builder.dart';
import '../../staff/pack_chips.dart';
import '../../staff/words.dart';

/// The order a conversation is about: where it is right now, in a line that opens it.
class OrderStrip extends ConsumerWidget {
  const OrderStrip(
    this.order, {
    super.key,
    required this.role,
    this.numbered = true,
    this.onItem,
    this.item,
  });

  final Order order;

  /// Who is looking.
  final Role role;

  /// Leave the number out where the title says it already.
  final bool numbered;

  /// Shows what was in the bag instead of the road, which says nothing more once the order is
  /// at the door. Gets the place of the line that was tapped.
  final ValueChanged<int>? onItem;

  /// The line that something is being done with.
  final int? item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider.select((s) => s.at));
    return MinuteBuilder(
      builder: (context, now) {
        final words = _wordsFor(ref, now);
        final line = Row(
          children: [
            Expanded(
              child: !context.roomy
                  ? _Large(number: numbered ? order.number : null, words: words)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 7,
                      children: [
                        Row(
                          spacing: Gap.s,
                          children: [
                            if (numbered) Text(order.number, style: context.text.titleSmall),
                            Expanded(
                              child: Swap(
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  words,
                                  key: ValueKey(words),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: numbered
                                      ? context.text.bodySmall
                                      : context.text.titleSmall,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (onItem == null)
                          OrderTrack(
                            status: order.status,
                            ride: rideShare(order, shop),
                            compact: true,
                            startsHere: true,
                          ),
                      ],
                    ),
            ),
            const SizedBox(width: Gap.s),
            Icon(Icons.chevron_right_rounded, color: context.pal.muted),
          ],
        );
        return Panel(
          radius: Corner.m,
          padding: const EdgeInsets.fromLTRB(16, 11, 10, 11),
          onTap: () => context.push<void>(Paths.orderFor(role, order.id)).ignore(),
          label: 'Order ${order.number}, $words. Opens the order',
          nested: onItem != null,
          child: onItem == null
              ? line
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Gap.s,
                  children: [
                    ExcludeSemantics(child: line),
                    ExcludeSemantics(child: Text('Refund an item', style: context.text.bodySmall)),
                    Semantics(
                      container: true,
                      explicitChildNodes: true,
                      label: 'Refund an item',
                      child: ChoiceChips<int>(
                        options: packChoices(context, order, packs: order.packsLeft),
                        value: item,
                        wraps: true,
                        onChanged: onItem,
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  String _wordsFor(WidgetRef ref, DateTime now) => switch (role) {
    Role.customer => storyOf(
      order,
      now: now,
      me: order.customer.id,
      rx: ref.watch(rxNeedProvider(order.id)),
    ).headline,
    Role.rider => switch (order.status) {
      OrderStatus.pickedUp => 'You have the bag',
      OrderStatus.arrived => 'You are at the door',
      OrderStatus.packed => 'Packed, ready to collect',
      _ => asLine(whereabouts(order)),
    },
    _ => asLine(whereabouts(order)),
  };
}

/// Very large letters need the room of the little road, which says nothing that the words
/// do not say.
class _Large extends StatelessWidget {
  const _Large({required this.number, required this.words});

  final String? number;
  final String words;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        if (number != null) TextSpan(text: '$number  ', style: context.text.titleSmall),
        TextSpan(text: words, style: number == null ? context.text.titleSmall : null),
      ],
    ),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: context.text.bodySmall,
  );
}
