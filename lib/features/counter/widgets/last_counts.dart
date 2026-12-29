import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'drawer_sums.dart';

/// The last two weeks of counting the drawer, the latest day first. Days without a count are in
/// it too, from the first count on.
class LastCounts extends StatefulWidget {
  const LastCounts(this.closes, {super.key, required this.before, required this.now});

  /// The latest first.
  final List<DayClose> closes;

  /// The day after the last one shown.
  final DateTime before;
  final DateTime now;

  @override
  State<LastCounts> createState() => _LastCountsState();
}

class _LastCountsState extends State<LastCounts> {
  static const _days = 14, _few = 5;

  bool _isAll = false;

  @override
  Widget build(BuildContext context) {
    final before = widget.before, byDay = {for (final c in widget.closes) c.day: c};
    final first = widget.closes.lastOrNull?.day;
    final days = [
      for (var i = 1; i <= _days; i++) DateTime(before.year, before.month, before.day - i),
    ]..removeWhere((day) => first == null || day.isBefore(first));
    if (days.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Gap.l),
        SectionTitle(
          'Earlier days',
          action: days.length <= _few
              ? null
              : _isAll
              ? 'Show less'
              : 'See all',
          onAction: () => setState(() => _isAll = !_isAll),
        ),
        const SizedBox(height: Gap.s),
        Stretch(
          child: PanelGroup(
            children: [
              for (final day in days.take(_isAll ? _days : _few)) _row(context, day, byDay[day]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, DateTime day, DayClose? close) {
    final title = dayLabel(day, widget.now);
    return PanelRow(
      key: ValueKey(day),
      title: title,
      subtitle: close == null ? null : '${close.counted}',
      trailing: close == null
          ? const Tag('Not counted', tone: Tone.plain)
          : close.difference.isZero
          ? Tag(close.verdict, tone: Tone.good, icon: Icons.check_rounded)
          : Tag(close.verdict, tone: Tone.warn),
      onTap: close == null
          ? null
          : () => showAppSheet<void>(
              context,
              title: title,
              // The rows bring their own margin, and stand below the title with it.
              padding: const EdgeInsets.symmetric(horizontal: _DayCount.edge),
              builder: (_) => _DayCount(close),
            ).ignore(),
    );
  }
}

/// All about one count.
class _DayCount extends StatelessWidget {
  const _DayCount(this.close);

  final DayClose close;

  static const edge = 2.0;

  @override
  Widget build(BuildContext context) {
    final fits = close.difference.isZero;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.page - edge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                close.verdict,
                style: context.text.displayMedium!.copyWith(
                  color: fits ? context.pal.good : context.pal.warn,
                ),
              ),
              if (close.byName.isNotEmpty) ...[
                const SizedBox(height: Gap.xs),
                Text('${close.byName}, ${clockLabel(close.at)}', style: context.text.bodySmall),
              ],
              if (close.note.isNotEmpty) ...[
                const SizedBox(height: Gap.l),
                Text(close.note, style: context.text.bodyLarge),
              ],
            ],
          ),
        ),
        const SizedBox(height: Gap.s),
        DrawerSums(close, isCounted: true),
      ],
    );
  }
}
