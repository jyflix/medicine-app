import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/pickers.dart';
import '../../staff/coupon_words.dart';

/// The first and the last day of a coupon, and a few usual lengths to choose from.
class CouponDates extends ConsumerWidget {
  const CouponDates({super.key, required this.coupon, required this.now, required this.onChanged});

  final Coupon coupon;
  final DateTime now;
  final void Function(DateTime from, DateTime to) onChanged;

  static const _lengths = [(7, '1 week'), (14, '2 weeks'), (30, '30 days'), (90, '90 days')];

  /// The evening of a day. The date on the ticket is then a day on which it still works.
  static DateTime evening(DateTime day) => DateTime(day.year, day.month, day.day, 23, 59);

  /// The last evening of a coupon that starts on [from] and runs for [days] days.
  static DateTime endAfter(DateTime from, int days) =>
      evening(DateTime(from.year, from.month, from.day + days - 1));

  int get _days {
    final from = coupon.startsAt, to = coupon.lastDay;
    return DateTime.utc(
          to.year,
          to.month,
          to.day,
        ).difference(DateTime.utc(from.year, from.month, from.day)).inDays +
        1;
  }

  Future<void> _pickStart(BuildContext context) async {
    final day = await pickDay(
      context,
      start: coupon.startsAt,
      first: coupon.startsAt.isBefore(now) ? dayOf(coupon.startsAt) : dayOf(now),
      last: DateTime(now.year + 2),
    );
    if (day == null) return;
    // It keeps its length, so that nobody has to set the end as well.
    onChanged(day, endAfter(day, _days));
  }

  Future<void> _pickEnd(BuildContext context) async {
    final day = await pickDay(
      context,
      start: coupon.lastDay,
      first: dayOf(coupon.startsAt),
      last: DateTime(now.year + 3),
    );
    if (day != null) onChanged(coupon.startsAt, evening(day));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = _days;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelGroup(
          children: [
            PanelRow(
              icon: Icons.play_arrow_rounded,
              title: 'First day',
              value: dayLabel(coupon.startsAt, now),
              onTap: () => _pickStart(context),
            ),
            PanelRow(
              icon: Icons.stop_rounded,
              title: 'Last day',
              value: dayLabel(coupon.lastDay, now),
              onTap: () => _pickEnd(context),
            ),
          ],
        ),
        const SizedBox(height: Gap.s),
        ChoiceChips<int>(
          options: [for (final (days, label) in _lengths) Choice(days, label)],
          value: days,
          onChanged: (days) => onChanged(coupon.startsAt, endAfter(coupon.startsAt, days)),
          wraps: true,
        ),
      ],
    );
  }
}
