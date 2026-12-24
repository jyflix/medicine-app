import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'layout.dart';

/// Where an order is, the way a person would say it: "Kiran is 4 min away". The number is
/// apart, so it can roll while the words around it stay.
typedef Story = ({
  /// Changes when the story does, not when only its number does.
  String key,
  String before,
  int? number,
  String after,
  String detail,
});

extension StoryWords on Story {
  String get headline => '$before${number ?? ''}$after';
}

/// Tells where [order] is. [rx] is the prescription behind it, if there is one, and [me] the
/// id of whoever reads this.
Story storyOf(Order order, {required DateTime now, required String me, Prescription? rx}) {
  Story tell(String key, String headline, [String detail = '']) =>
      (key: key, before: headline, number: null, after: '', detail: detail);
  final rider = order.rider == null ? 'The rider' : firstNameOf(order.rider!.name);
  final arrival = arrivalWords(order, now);
  switch (order.status) {
    case OrderStatus.placed:
      return switch (order.needsRx ? rx?.status : null) {
        RxStatus.rejected => tell('rx-no', 'We need another prescription'),
        RxStatus.pending => tell(
          'rx-wait',
          'The pharmacist is checking your prescription',
          arrival,
        ),
        _ => tell('placed', 'The pharmacy has your order', arrival),
      };
    case OrderStatus.accepted:
      if (order.packedCount == 0) return tell('accepted', 'Your order is being packed', arrival);
      return (
        key: 'packing',
        before: '',
        number: order.packedCount,
        after: ' of ${count(order.lines.length, 'item')} packed',
        detail: arrival,
      );
    case OrderStatus.packed:
      final early =
          order.isScheduled && order.slot!.start.difference(now) > const Duration(hours: 1);
      if (early) return tell('ready', 'Your bag is packed and ready', arrival);
      return order.rider == null
          ? tell('packed', 'Your bag is packed, waiting for a rider', arrival)
          : tell('collecting', '$rider is coming for your bag', arrival);
    case OrderStatus.pickedUp:
      final left = minutesLeft(order, now);
      if (left == null || left > 90) return tell('riding', '$rider has your bag', arrival);
      if (left <= 1) return tell('near', '$rider is nearly there', 'Have your code ready');
      return (key: 'away', before: '$rider is ', number: left, after: ' min away', detail: arrival);
    case OrderStatus.arrived:
      return tell('door', '$rider is at your door', 'Give your code to get the bag');
    case OrderStatus.delivered:
      final at = order.timeOf(OrderStatus.delivered) ?? order.updatedAt;
      return tell('delivered', 'Delivered', dayTimeLabel(at, now));
    case OrderStatus.cancelled:
      final by = order.events.lastOrNull?.byUserId ?? '';
      return tell(
        'cancelled',
        by == me ? 'You cancelled this order' : 'The pharmacy cancelled this order',
        order.cancelReason,
      );
    case OrderStatus.returned:
      return tell('returned', 'We could not deliver this order', order.cancelReason);
  }
}

/// Whole minutes until the order should be there, at least 1. Null when nobody knows, or
/// when that moment has clearly passed.
int? minutesLeft(Order order, DateTime now) {
  final left = order.eta?.difference(now);
  if (left == null || left < const Duration(minutes: -3)) return null;
  return left.isNegative ? 1 : (left.inSeconds / 60).ceil().clamp(1, 1 << 20);
}

/// When it should arrive. Says so when that has passed, instead of naming a time that is gone.
String arrivalWords(Order order, DateTime now) {
  final slot = order.slot, eta = order.eta;
  if (order.isScheduled && slot != null && now.isBefore(slot.end)) {
    final day = midSentence(dayLabel(slot.start, now));
    return 'With you $day, ${clockLabel(slot.start)} to ${clockLabel(slot.end)}';
  }
  if (eta == null) return '';
  if (now.difference(eta).inMinutes >= 3) return 'Taking a little longer than planned';
  return DateUtils.isSameDay(eta, now)
      ? 'With you around ${clockLabel(eta)}'
      : 'With you ${midSentence(dayLabel(eta, now))}, around ${clockLabel(eta)}';
}

/// How much of the road to the door the rider has done, 0 to 1.
double rideShare(Order order, GeoPoint shop) {
  if (order.status == OrderStatus.arrived) return 1;
  final at = order.riderAt, door = order.address?.at;
  if (at == null || door == null) return 0;
  final plane = MapPlane(shop);
  final road = order.path.length > 1 ? order.path : [shop, door];
  final track = MapTrack([for (final p in road) plane.at(p)]);
  if (track.length < 1) return 1;
  return (track.nearest(plane.at(at)).along / track.length).clamp(0.0, 1.0);
}

String firstNameOf(String name) => name.trim().split(RegExp(r'\s+')).first;

/// Where the money of a finished order is now. Empty when there is nothing to say.
String moneyWords(Order order) {
  final Order(:refunded, :bill, :payStatus, :status) = order;
  final points = status.isFailed && bill.pointsUsed > 0
      ? ' You have your ${count(bill.pointsUsed, 'point')} back too.'
      : '';
  if (refunded.isPositive) {
    final what = status.isFailed || refunded >= bill.total
        ? '$refunded is'
        : '$refunded of this order is';
    return '$what back in your wallet.$points';
  }
  return status.isFailed && payStatus != PayStatus.paid ? 'Nothing was charged.$points' : '';
}

/// A headline that moves on with the order: its number rolls, and when the story changes the
/// old words make way for the new ones.
class StoryHeadline extends StatelessWidget {
  const StoryHeadline(this.story, {super.key, required this.style});

  final Story story;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final (:key, :before, :number, :after, :detail) = story;
    final words = Swap(
      alignment: Alignment.topLeft,
      child: SizedBox(
        key: ValueKey(key),
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                // Names can be long.
                final style = unbroken(context, story.headline, this.style, box.maxWidth);
                return SizedBox(
                  width: evenWidth(context, story.headline, style, box.maxWidth),
                  child: Text.rich(
                    TextSpan(
                      text: before,
                      children: [
                        if (number != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            // The line it stands in already grows with the text size.
                            child: MediaQuery.withNoTextScaling(
                              child: RollingNumber(
                                value: number,
                                style: style.copyWith(color: context.pal.primaryText),
                              ),
                            ),
                          ),
                        TextSpan(text: after),
                      ],
                    ),
                    style: style,
                  ),
                );
              },
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(detail, style: context.text.bodyMedium!.copyWith(color: context.pal.muted)),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      header: true,
      liveRegion: true,
      excludeSemantics: true,
      label: '${story.headline}. $detail',
      // A size change without any duration ends in the middle of layout, which is an error.
      child: Motion.reduced(context)
          ? words
          : AnimatedSize(
              duration: Motion.base,
              curve: Motion.out,
              alignment: Alignment.topLeft,
              child: words,
            ),
    );
  }
}
