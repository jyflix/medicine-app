// What the app says about an order: where it is, when it comes, what is still to be paid, and what
// went back.

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import 'layout.dart';
import 'order_parts.dart' show PayMethodWords;

/// Where an order is, the way a person would say it: "Kiran is 4 min away". The number is
/// apart, so it can roll while the words around it stay.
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
  /// The words with the number in its place: "Kiran is 4 min away".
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
  final rider = order.rider == null ? 'The rider' : firstNameOf(order.rider!.name);
  final arrival = arrivalWords(order, now);
  switch (order.status) {
    case OrderStatus.placed:
      return switch (rx) {
        RxNeed.another => tell('rx-no', 'We need another prescription'),
        RxNeed.check => tell('rx-wait', 'The pharmacist is checking your prescription', arrival),
        RxNeed.nothing => tell('placed', 'The pharmacy has your order', arrival),
      };
    case OrderStatus.accepted:
      if (order.offer case final offer?) {
        final missing = order.lineOf(offer.productId)?.name ?? 'Something';
        return tell('offer', 'Will something else do?', '$missing is out of stock.');
      }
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
      if (left <= 1) return tell('near', '$rider is nearly there', _toHaveReady(order));
      return (
        key: 'away',
        before: '$rider is ',
        number: left,
        after: ' min away',
        // The other door is why it takes that long.
        detail: [arrival, ?order.stopsLabel].join('. '),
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
        by == me ? 'You cancelled this order' : 'The pharmacy cancelled this order',
        order.cancelReason,
      );
    case OrderStatus.returned:
      return tell('returned', 'We could not deliver this order', order.cancelReason);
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
  return !due.isPositive
      ? 'Have your code ready'
      : order.payMethod == PayMethod.cash
      ? 'Have your code and ${_noteFor(order) ?? due} ready'
      : 'Have your code ready. You pay $due by ${order.payMethod.phrase}.';
}

String _toHandOver(Order order) {
  final due = dueAtTheDoor(order), note = _noteFor(order);
  return !due.isPositive
      ? 'Give your code to get the bag'
      : note != null
      ? 'Give your code and $note to get the bag and ${order.changeToBring} back'
      : order.payMethod == PayMethod.cash
      ? 'Give your code and $due to get the bag'
      : 'Give your code and pay $due by ${order.payMethod.phrase} to get the bag';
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
    return 'With you $day, ${clockLabel(slot.start)} to ${clockLabel(slot.end)}';
  }
  if (eta == null) return '';
  if (now.difference(eta).inMinutes >= 3) return 'Taking a little longer than planned';
  final at = order.arrivesAt(now)!;
  return DateUtils.isSameDay(at, now)
      ? 'With you around ${clockLabel(at)}'
      : 'With you ${midSentence(dayLabel(at, now))}, around ${clockLabel(at)}';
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

/// The first word of a name: "Kiran".
String firstNameOf(String name) => name.trim().split(RegExp(r'\s+')).first;

/// Where the money is of an order that did not reach them. Empty for any other.
String moneyWords(Order order) {
  final Order(:refunded, :bill, :payStatus, :status) = order;
  if (!status.isFailed) return '';
  final points = bill.pointsUsed > 0
      ? ' You have your ${count(bill.pointsUsed, 'point')} back too.'
      : '';
  if (refunded.isPositive) return '$refunded is back in your wallet.$points';
  return payStatus == PayStatus.paid ? '' : 'Nothing was charged.$points';
}

/// What went back of an order they have, the way its owner would say it: "₹40 back in cash".
String backWords(Refund back) {
  final Refund(:amount, :points, :how) = back;
  if (amount.isZero) return '${count(points, 'point')} back';
  final where = switch (how) {
    RefundWay.wallet => 'in your wallet',
    RefundWay.card => 'on your card',
    RefundWay.cash || RefundWay.upi => how.phrase,
  };
  return ['$amount back $where', if (points > 0) 'and ${count(points, 'point')}'].join(', ');
}

/// When that was, what it was for, and why.
String backDetail(Order order, Refund back, DateTime now) {
  final what = [for (final item in back.items) ?order.lineOf(item.productId)?.name];
  return [
    [dayLabel(back.at, now), if (what.isNotEmpty) 'for ${joinWords(what)}'].join(', '),
    if (back.reason.isNotEmpty) back.reason,
  ].join('. ');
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
      waits: true,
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
      child: Stretch(alignment: Alignment.topLeft, child: words),
    );
  }
}
