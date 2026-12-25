import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'coupon_words.dart';
import 'ticket_paper.dart';

/// The ticket as customers will get it. It follows every letter and every amount: figures
/// roll, and the code is stamped on letter by letter.
class LiveTicket extends StatelessWidget {
  const LiveTicket(this.coupon, {super.key, required this.now});

  final Coupon coupon;
  final DateTime now;

  /// Everything on it, to be read aloud.
  static String spoken(Coupon c, DateTime now) =>
      'The ticket so far. ${c.worth}. ${c.details} ${c.datesOn(now)}. '
      '${c.code.isEmpty ? 'No code yet' : 'Code ${c.code}'}';

  @override
  Widget build(BuildContext context) => TicketPaper(
    hangs: true,
    words: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TicketWorth(coupon),
        const SizedBox(height: 2),
        AnimatedSize(
          duration: Motion.reduced(context) ? Duration.zero : Motion.base,
          curve: Motion.out,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: double.infinity,
            child: Text(coupon.details, style: context.text.bodySmall),
          ),
        ),
        const SizedBox(height: 10),
        TicketDates(coupon.datesOn(now)),
      ],
    ),
    stub: Column(
      mainAxisSize: MainAxisSize.min,
      children: [const TicketUse(), StampedCode(coupon.code)],
    ),
  );
}

/// The days a ticket is good for.
class TicketDates extends StatelessWidget {
  const TicketDates(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(Icons.event_rounded, size: 17, color: context.pal.ink),
      const SizedBox(width: 6),
      Expanded(
        child: Swap(
          alignment: Alignment.centerLeft,
          child: Text(words, key: ValueKey(words), style: context.text.labelMedium),
        ),
      ),
    ],
  );
}

/// The button of the customer's ticket, as a picture.
class TicketUse extends StatelessWidget {
  const TicketUse({super.key});

  @override
  Widget build(BuildContext context) =>
      Text('Use', style: context.text.headlineSmall!.copyWith(color: context.pal.onAccent));
}

/// What a ticket gives, in large figures that roll when they change.
class TicketWorth extends StatelessWidget {
  const TicketWorth(this.coupon, {super.key});

  final Coupon coupon;

  @override
  Widget build(BuildContext context) {
    final style = context.text.headlineMedium!;
    return Swap(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        key: ValueKey(coupon.kind),
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: switch (coupon.kind) {
          CouponKind.percent => RollingNumber(value: coupon.value, suffix: '% off', style: style),
          CouponKind.flat => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RollingMoney(value: Money(coupon.value), style: style),
              Text(' off', style: style),
            ],
          ),
          CouponKind.freeDelivery => Text('Free delivery', style: style),
        },
      ),
    );
  }
}

/// A code on a stub. Each new letter comes down like a rubber stamp.
class StampedCode extends StatelessWidget {
  const StampedCode(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) {
    final style = numberStyle(
      12.5,
      weight: FontWeight.w600,
      color: context.pal.onAccent,
    ).copyWith(letterSpacing: 0.4);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (code.isEmpty) Text('Code', style: style),
          for (final (i, letter) in code.split('').indexed)
            Springy(
              key: ValueKey('$i$letter'),
              from: 0,
              target: 1,
              spring: Motion.bouncy,
              builder: (context, t, child) => Opacity(
                opacity: (t * 2).clamp(0, 1),
                child: Transform.scale(scale: 1.9 - 0.9 * t, child: child),
              ),
              child: Text(letter, style: style),
            ),
        ],
      ),
    );
  }
}
