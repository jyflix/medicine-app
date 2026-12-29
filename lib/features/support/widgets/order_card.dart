import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/order_parts.dart' show PackStack;
import '../../staff/one_line.dart';
import '../../staff/words.dart';
import '../orders.dart';

/// One order in the lists of support: whose it is, what is in it and how far it is. Below that is
/// what is wrong with it. An order that is over is only a row.
class SupportOrderCard extends StatelessWidget {
  const SupportOrderCard(
    this.order, {
    super.key,
    required this.now,
    this.troubles = const [],
    this.named = true,
    this.dated = false,
  });

  final Order order;
  final DateTime now;
  final List<Trouble> troubles;

  /// Whether it says whose it is. On the page of that customer it says where it is instead, or
  /// when it was.
  final bool named;

  /// Whether a finished one says its day, for lists that have no headings with the days.
  final bool dated;

  @override
  Widget build(BuildContext context) {
    final refund = order.refunded.isPositive ? '${order.refunded} refunded' : null;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      onTap: () => context.push<void>(Paths.supportOrder(order.id)).ignore(),
      label: [
        order.customer.name,
        order.status.labelFor(order, staff: true),
        for (final t in troubles) t.words,
        ?refund,
        order.summary,
        if (order.byPhone) 'by phone',
        order.number,
        order.bill.total.format(),
      ].join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (order.status.isOpen)
            _Open(order, now: now, named: named)
          else
            _Over(order, now: now, named: named, dated: dated),
          if (refund != null)
            Padding(
              // Below the words, which begin after the picture.
              padding: EdgeInsetsDirectional.only(
                top: Gap.s,
                start: order.status.isOpen || !context.roomy ? 0 : _Over.indent,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Tag(refund, tone: Tone.plain, icon: Icons.undo_rounded),
              ),
            ),
          for (final t in troubles)
            Padding(
              padding: const EdgeInsets.only(top: Gap.m),
              child: _Notice(t),
            ),
        ],
      ),
    );
  }
}

/// An order that somebody waits for: a name and an amount, and the packs beside the state.
class _Open extends StatelessWidget {
  const _Open(this.order, {required this.now, required this.named});

  final Order order;
  final DateTime now;
  final bool named;

  @override
  Widget build(BuildContext context) {
    final title = Row(
      children: [
        Flexible(
          child: OneLine(
            named ? order.customer.name : asLine(whereabouts(order)),
            style: context.text.titleLarge!,
          ),
        ),
        if (order.byPhone) ...[
          const SizedBox(width: Gap.s),
          const IconWell(Icons.phone_rounded, size: 26),
        ],
      ],
    );
    final amount = Text('${order.bill.total}', style: numberStyle(20, color: context.pal.ink));
    final packs = PackStack(order.lines, size: 50);
    final state = named ? StatusTag(order, staff: true) : _promise();
    if (!context.roomy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Gap.s,
        children: [title, amount, ?state],
      );
    }
    return Column(
      spacing: Gap.m,
      children: [
        Row(
          children: [
            Expanded(child: title),
            const SizedBox(width: Gap.m),
            amount,
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: Gap.m,
          children: [
            packs,
            if (state != null) Flexible(child: state),
          ],
        ),
      ],
    );
  }

  /// When it will be there, for a card that says how far it is on top.
  Widget? _promise() {
    final slot = order.slot;
    if (slot == null) return null;
    return Tag(
      order.isScheduled ? slotLabel(slot, now) : 'By ${clockLabel(slot.end)}',
      icon: Icons.schedule_rounded,
    );
  }
}

/// An order that is over: whose it was, how it ended and what it came to.
class _Over extends StatelessWidget {
  const _Over(this.order, {required this.now, required this.named, required this.dated});

  /// Where its words begin.
  static const indent = _picture + _gap, _picture = 48.0, _gap = 16.0;

  final Order order;
  final DateTime now;
  final bool named, dated;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, wentWrong = order.status.isFailed;
    final day = dayLabel(order.createdAt, now), state = order.status.labelFor(order, staff: true);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OneLine(named ? order.customer.name : day, style: context.text.titleMedium!),
        OneLine(
          named && dated ? '$state ${midSentence(day)}' : state,
          style: context.text.bodySmall!.copyWith(color: wentWrong ? pal.bad : null),
        ),
      ],
    );
    final amount = Text(
      '${order.bill.total}',
      style: numberStyle(17, color: wentWrong ? pal.muted : pal.ink),
    );
    if (!context.roomy) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [words, amount]);
    }
    return Row(
      children: [
        PackStack(order.lines, size: _picture, most: 1),
        const SizedBox(width: _gap),
        Expanded(child: words),
        const SizedBox(width: Gap.m),
        amount,
      ],
    );
  }
}

/// Something about an order that somebody should know, across the foot of its card.
class _Notice extends StatelessWidget {
  const _Notice(this.what);

  final Trouble what;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink) = switch (what.tone) {
      Tone.bad => (pal.badSoft, pal.bad),
      Tone.warn => (pal.warnSoft, pal.warn),
      Tone.good => (pal.goodSoft, pal.good),
      Tone.plain => (pal.soft, pal.onSoft),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: back, borderRadius: Corner.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.m, vertical: 10),
        child: Row(
          spacing: Gap.s,
          children: [
            Icon(what.icon, size: 18, color: ink),
            Expanded(
              child: Text(
                what.words,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium!.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
