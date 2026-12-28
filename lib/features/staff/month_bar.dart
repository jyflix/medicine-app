import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/kit.dart';

/// Steps through the months, for a list or a report of one of them. Tapping the name in the
/// middle jumps further back.
class MonthBar extends StatelessWidget {
  const MonthBar({
    super.key,
    required this.month,
    required this.latest,
    this.earliest,
    required this.note,
    required this.onChanged,
  });

  /// Each is the first day of a month. There is nothing to see after [latest].
  final DateTime month, latest;

  /// There is nothing to see before this one either. Null when that is not known.
  final DateTime? earliest;

  /// What there is in it, such as "12 entries". Null while that is on its way.
  final String? note;
  final ValueChanged<DateTime> onChanged;

  DateTime _step(int by) => DateTime(month.year, month.month + by);

  Future<void> _choose(BuildContext context) async {
    final to = await showAppSheet<DateTime>(
      context,
      title: 'Choose a month',
      builder: (context) => _MonthChoice(month: month, latest: latest, earliest: earliest),
    );
    if (to != null) onChanged(to);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, name = monthLabel(month);
    return DecoratedBox(
      decoration: ShapeDecoration(color: pal.sunken, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            if (earliest?.isBefore(month) ?? true)
              RoundButton(
                icon: Icons.chevron_left_rounded,
                label: monthLabel(_step(-1)),
                onTap: () => onChanged(_step(-1)),
              )
            else
              const SizedBox.square(dimension: 48),
            Expanded(
              child: Pressable(
                onTap: () => _choose(context).ignore(),
                label: [name, ?note].join(', '),
                hint: 'Choose another month',
                shape: const StadiumBorder(),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    heightFactor: 1,
                    child: Swap(
                      child: Column(
                        key: ValueKey(month),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(name, textAlign: TextAlign.center, style: context.text.titleLarge),
                          Text(
                            // Keeps its line, so that the bar does not jump.
                            note ?? ' ',
                            textAlign: TextAlign.center,
                            style: context.text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (month.isBefore(latest))
              RoundButton(
                icon: Icons.chevron_right_rounded,
                label: monthLabel(_step(1)),
                onTap: () => onChanged(_step(1)),
              )
            else
              const SizedBox.square(dimension: 48),
          ],
        ),
      ),
    );
  }
}

/// The months to choose from, for a jump straight to one: all since [earliest] or, when that is not
/// known, those of this year and the two before.
class _MonthChoice extends StatelessWidget {
  const _MonthChoice({required this.month, required this.latest, required this.earliest});

  final DateTime month, latest;
  final DateTime? earliest;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var year = latest.year; year >= (earliest?.year ?? latest.year - 2); year--) ...[
        Text('$year', style: context.text.titleMedium),
        const SizedBox(height: Gap.s),
        ChoiceChips(
          wraps: true,
          options: [
            for (
              var m = year == earliest?.year ? earliest!.month : 1;
              m <= (year == latest.year ? latest.month : 12);
              m++
            )
              Choice(DateTime(year, m), monthLabel(DateTime(year, m)).split(' ').first),
          ],
          value: month,
          onChanged: (to) => Navigator.pop(context, to),
        ),
        const SizedBox(height: Gap.l),
      ],
    ],
  );
}
