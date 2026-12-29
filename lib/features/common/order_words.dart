// What the app says about an order: where it is, when it comes, what is still to be paid, and what
// went back.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import 'layout.dart';
import 'order_parts.dart' show PayMethodWords;

/// Where an order is, in a few words: "Arriving in 4 min". The number is apart, so it can roll
/// while the words around it stay.
typedef Story = ({
  /// Changes when the story does, not when only its number does.
  String key,
  String before,
  int? number,
  String after,

  /// A smaller line below the headline. Often empty.
  String detail,
});

/// A [Story] in one piece.
extension StoryWords on Story {
  /// The words with the number in its place: "Arriving in 4 min".
  String get headline => '$before${number ?? ''}$after';
}

/// Tells where [order] is. [rx] is what has to happen with its prescription, and [me] the id of
/// whoever reads this.
Story storyOf(
  Order order, {
  required DateTime now,
  required String me,
  RxNeed rx = RxNeed.nothing,
}) {
  Story tell(String key, String headline, [String detail = '']) =>
      (key: key, before: headline, number: null, after: '', detail: detail);
  final rider = order.rider == null ? 'The rider' : givenNameOf(order.rider!.name);
  final arrival = arrivalWords(order, now);
  switch (order.status) {
    case OrderStatus.placed:
      return switch (rx) {
        RxNeed.another => tell('rx-no', 'New prescription needed'),
        RxNeed.check => tell('rx-wait', 'Prescription under review', arrival),
        RxNeed.nothing => tell('placed', 'Order placed', arrival),
      };
    case OrderStatus.accepted:
      if (order.offer case final offer?) {
        final missing = order.lineOf(offer.productId)?.name ?? 'Something';
        return tell('offer', 'Item not available', '$missing is out of stock');
      }
      if (order.packedCount == 0) return tell('accepted', 'Packing your order', arrival);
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
      return early || order.rider == null
          ? tell('packed', 'Order packed', arrival)
          : tell('collecting', '$rider is picking up your order', arrival);
    case OrderStatus.pickedUp:
      final left = minutesLeft(order, now), onTheWay = '$rider picked up your order';
      if (left == null || left > 90) return tell('riding', onTheWay, arrival);
      if (left <= 1) return tell('near', 'Arriving now', _toHaveReady(order));
      return (
        key: 'away',
        before: 'Arriving in ',
        number: left,
        after: ' min',
        // The other door is why it takes that long.
        detail: order.stopsLabel ?? onTheWay,
      );
    case OrderStatus.arrived:
      return tell('door', '$rider is at your door', _toHandOver(order));
    case OrderStatus.delivered:
      final at = order.timeOf(OrderStatus.delivered) ?? order.updatedAt;
      return tell('delivered', 'Delivered', dayTimeLabel(at, now));
    case OrderStatus.cancelled:
      final by = order.events.lastOrNull?.byUserId ?? '';
      return tell(
        'cancelled',
        by == me ? 'Cancelled by you' : 'Cancelled by the pharmacy',
        order.cancelReason,
      );
    case OrderStatus.returned:
      return tell('returned', 'Delivery failed', order.cancelReason);
  }
}

/// What is still to be paid when the bag is handed over, however it is paid. The rider is asked
/// for the same amount.
Money dueAtTheDoor(Order order) =>
    order.status.isOpen && order.payStatus == PayStatus.due ? order.bill.payable : Money.zero;

/// What they said they would hand over, where the rider has to give something back.
Money? _noteFor(Order order) => order.changeToBring.isPositive ? order.payWith : null;

String _toHaveReady(Order order) {
  final due = dueAtTheDoor(order);
  return due.isPositive && order.payMethod == PayMethod.cash
      ? 'Keep your code and ${_noteFor(order) ?? due} ready'
      : 'Keep your code ready';
}

String _toHandOver(Order order) {
  final due = dueAtTheDoor(order);
  return !due.isPositive
      ? 'Share your code to get your order'
      : order.payMethod == PayMethod.cash
      ? 'Share your code and pay ${_noteFor(order) ?? due}'
      : 'Share your code and pay $due by ${order.payMethod.phrase}';
}

/// Whole minutes until the order should be there, at least 1. Null when nobody knows, or
/// when that moment has clearly passed.
int? minutesLeft(Order order, DateTime now) {
  final planned = order.eta;
  if (planned == null || planned.difference(now) < const Duration(minutes: -3)) return null;
  final left = order.arrivesAt(now)!.difference(now);
  return left.isNegative ? 1 : (left.inSeconds / 60).ceil().clamp(1, 1 << 20);
}

/// When it should arrive. Says so when that has passed, instead of naming a time that is gone.
String arrivalWords(Order order, DateTime now) {
  final slot = order.slot, eta = order.eta;
  if (order.isScheduled && slot != null && now.isBefore(slot.end)) {
    final day = midSentence(dayLabel(slot.start, now));
    return 'Arriving $day, ${clockLabel(slot.start)} to ${clockLabel(slot.end)}';
  }
  if (eta == null) return '';
  if (now.difference(eta).inMinutes >= 3) return 'Running a little late';
  final at = order.arrivesAt(now)!;
  return DateUtils.isSameDay(at, now)
      ? 'Arriving by ${clockLabel(at)}'
      : 'Arriving ${midSentence(dayLabel(at, now))} by ${clockLabel(at)}';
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

/// Where the money is of an order that did not reach them. Empty for any other.
String moneyWords(Order order) {
  final Order(:refunded, :payStatus, :status) = order;
  if (!status.isFailed) return '';
  if (refunded.isPositive) return '$refunded refunded';
  return payStatus == PayStatus.paid ? '' : 'You were not charged';
}

/// What went back of an order they have: "₹40 refunded".
String backWords(Refund back) =>
    back.amount.isPositive ? '${back.amount} refunded' : '${count(back.points, 'point')} returned';

/// Where it went and when, and why if somebody wrote that down.
String backDetail(Refund back, DateTime now) {
  final day = midSentence(dayLabel(back.at, now));
  final where = switch (back.how) {
    _ when back.amount.isZero => 'To your account',
    RefundWay.wallet => 'To your wallet',
    RefundWay.card => 'To your card',
    RefundWay.cash => 'In cash',
    RefundWay.upi => 'By UPI',
  };
  final points = back.amount.isPositive && back.points > 0
      ? ' with ${count(back.points, 'point')}'
      : '';
  return ['$where$points, $day', if (back.reason.isNotEmpty) back.reason].join('\n');
}

/// A headline that moves on with the order: its number rolls, and when the story changes the
/// old words make way for the new ones.
class StoryHeadline extends StatelessWidget {
  const StoryHeadline(this.story, {super.key, required this.style, this.centred = false});

  final Story story;
  final TextStyle style;

  /// For a page on which everything stands in the middle.
  final bool centred;

  @override
  Widget build(BuildContext context) {
    final (:key, :before, :number, :after, :detail) = story;
    final side = centred ? Alignment.topCenter : Alignment.topLeft;
    final align = centred ? TextAlign.center : TextAlign.start;
    final words = Swap(
      waits: true,
      alignment: side,
      child: SizedBox(
        key: ValueKey(key),
        width: double.infinity,
        child: Column(
          crossAxisAlignment: centred ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                // Names can be long.
                final style = unbroken(context, story.headline, this.style, box.maxWidth);
                // Every rolling digit takes the room of the widest one.
                final widest = story.headline.replaceAll(RegExp('[0-9]'), '0');
                return SizedBox(
                  width: evenWidth(context, widest, style, box.maxWidth),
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
                    textAlign: align,
                    style: style,
                  ),
                );
              },
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 4),
              EvenText(
                detail,
                centred: centred,
                style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
              ),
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
      child: Stretch(alignment: side, child: words),
    );
  }
}
