import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// Two weeks of counting the drawer: a coin for every evening, and words only for the evenings on
/// which it did not fit.
class LastCounts extends StatelessWidget {
  const LastCounts(this.closes, {super.key, required this.before, required this.now});

  final List<DayClose> closes;

  /// The first day that is not shown any more.
  final DateTime before;
  final DateTime now;

  static const _days = 14;

  @override
  Widget build(BuildContext context) {
    final byDay = {for (final c in closes) c.day: c};
    final days = [
      for (var i = _days; i > 0; i--) DateTime(before.year, before.month, before.day - i),
    ];
    final counted = [for (final day in days) ?byDay[day]];
    final odd = [...counted.where((c) => !c.difference.isZero)].reversed;
    final fitted = counted.length - odd.length;
    return PanelGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Row(
                  spacing: 4,
                  children: [
                    for (final day in days) Expanded(child: Center(child: _Coin(byDay[day]))),
                  ],
                ),
              ),
              const SizedBox(height: Gap.m),
              Text(
                counted.isEmpty
                    ? 'Nobody has counted it in this time.'
                    : odd.isEmpty
                    ? 'It fitted every time.'
                    : 'It fitted on $fitted of ${count(counted.length, 'evening')}.',
                style: context.text.bodyMedium,
              ),
            ],
          ),
        ),
        for (final c in odd)
          PanelRow(
            key: ValueKey(c.id),
            title: '${dayLabel(c.day, now)}, ${c.verdict}',
            subtitle: c.note.isEmpty ? null : c.note,
          ),
      ],
    );
  }
}

/// One evening: a coin with a check, a hollow one when it did not fit, a dot without a count.
class _Coin extends StatelessWidget {
  const _Coin(this.close);

  final DayClose? close;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, close = this.close;
    final fits = close != null && close.difference.isZero;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 24),
      child: AspectRatio(
        aspectRatio: 1,
        child: close == null
            ? Center(
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: ShapeDecoration(color: pal.line, shape: const CircleBorder()),
                ),
              )
            : DecoratedBox(
                decoration: ShapeDecoration(
                  color: fits ? pal.soft : null,
                  shape: CircleBorder(
                    side: fits ? BorderSide.none : BorderSide(color: pal.warn, width: 2),
                  ),
                ),
                child: fits
                    ? FittedBox(
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Icon(Icons.check_rounded, color: pal.onSoft),
                        ),
                      )
                    : null,
              ),
      ),
    );
  }
}
