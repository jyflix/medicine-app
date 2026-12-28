import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/doses.dart';
import 'letters.dart';

/// The next date of a refill plan and the three after it, as leaves of a calendar. The first
/// can be moved, and the others follow.
class ComingDates extends StatelessWidget {
  const ComingDates({
    super.key,
    required this.next,
    required this.every,
    required this.now,
    required this.onPick,
  });

  final DateTime next, now;

  /// Days from one date to the next.
  final int every;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final dates = [
      for (var i = 0; i < 4; i++) DateTime(next.year, next.month, next.day + i * every),
    ];
    // Large letters leave no room for four leaves side by side.
    if (context.largeLetters) {
      return PanelGroup(
        children: [
          PanelRow(title: dayTitle(next, now), subtitle: 'Next', onTap: onPick),
          for (final d in dates.skip(1)) PanelRow(title: dayTitle(d, now), subtitle: 'Then'),
        ],
      );
    }
    return Panel(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          for (final (i, day) in dates.indexed)
            Expanded(
              child: i == 0
                  ? Pressable(
                      onTap: onPick,
                      label: 'Next on ${dayTitle(day, now)}',
                      hint: 'Changes the date',
                      child: _Leaf(day, first: true),
                    )
                  : Semantics(
                      container: true,
                      label: 'Then ${dayTitle(day, now)}',
                      excludeSemantics: true,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              color: i == 1 ? pal.line.withValues(alpha: 0) : pal.line,
                            ),
                          ),
                        ),
                        child: _Leaf(day),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class _Leaf extends StatelessWidget {
  const _Leaf(this.day, {this.first = false});

  final DateTime day;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final small = context.text.labelMedium!.copyWith(color: first ? pal.onSoft : pal.muted);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(color: first ? pal.soft : null, borderRadius: Corner.medium),
      child: Column(
        children: [
          Swap(
            child: Text(
              dateLabel(day, day).split(' ').last,
              key: ValueKey(day.month),
              style: small,
            ),
          ),
          RollingNumber(
            value: day.day,
            style: numberStyle(30, weight: FontWeight.w700, color: first ? pal.onSoft : pal.ink),
          ),
          Swap(
            child: Text(weekdayShort(day.weekday), key: ValueKey(day.weekday), style: small),
          ),
          if (first)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Icon(Icons.edit_calendar_rounded, size: 17, color: pal.onSoft),
            )
          else
            const SizedBox(height: 21),
        ],
      ),
    );
  }
}
