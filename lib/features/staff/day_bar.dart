import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'day_calendar.dart';
import 'past_orders.dart';
import 'sales_figures.dart';
import 'step_bar.dart';

/// "Today", "Yesterday", "Wed, 10 Jun", or "10 Jun 2025" when it was not this year.
String shortDay(DateTime day, DateTime now) => switch (dayLabel(day, now)) {
  final near && ('Today' || 'Yesterday') => near,
  _ when day.year != now.year => fullDateLabel(day),
  _ => '${weekdayShort(day.weekday)}, ${dateLabel(day, now)}',
};

/// Chooses the day that a page is about: arrows for the ones beside it, a calendar behind the name,
/// and a button that comes up to lead back to today. Where a page has a list of all days, a cross
/// leads there.
class DayBar extends ConsumerWidget {
  const DayBar({super.key, required this.day, required this.onChanged, this.onAll});

  /// The day on show, given by its first moment.
  final DateTime day;
  final ValueChanged<DateTime> onChanged;

  /// Leaves the choice of a day. Null where a page is always about one.
  final VoidCallback? onAll;

  Future<void> _choose(BuildContext context) async {
    final to = await showDayCalendar(context, day: day);
    if (to != null) onChanged(to);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)(), today = dayOf(now);
    final first = ref.watch(firstDayProvider) ?? today;
    StepTo step(int by) {
      final to = daysAfter(day, by);
      return (name: shortDay(to, now), go: () => onChanged(to));
    }

    return Row(
      children: [
        Expanded(
          child: StepBar(
            at: day,
            name: shortDay(day, now),
            hint: 'Opens the calendar',
            onChoose: () => _choose(context).ignore(),
            back: day.isAfter(first) ? step(-1) : null,
            on: day.isBefore(today) ? step(1) : null,
          ),
        ),
        if (onAll != null) ...[
          const SizedBox(width: Gap.s),
          RoundButton(icon: Icons.close_rounded, label: 'All days', onTap: onAll),
        ] else
          Stretch(
            alignment: Alignment.centerRight,
            child: day == today
                ? const SizedBox(height: 48)
                : Padding(
                    padding: const EdgeInsets.only(left: Gap.s),
                    child: CapsuleButton(
                      label: 'Today',
                      tone: ButtonTone.soft,
                      small: true,
                      expand: false,
                      onPressed: () => onChanged(today),
                    ),
                  ),
          ),
      ],
    );
  }
}
