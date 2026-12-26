import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';
import 'dose_row.dart';

/// How well the reminders were kept: the last 30 days in one number, and every month as a
/// calendar whose days open.
class History extends ConsumerStatefulWidget {
  const History({super.key, required this.today});

  final DateTime today;

  @override
  ConsumerState<History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<History> {
  /// Months back from this one.
  int _back = 0;
  DateTime? _picked;

  DateTime get _month => DateTime(widget.today.year, widget.today.month - _back);

  void _turn(int months) => setState(() {
    _back -= months;
    _picked = null;
  });

  @override
  Widget build(BuildContext context) {
    final today = widget.today, kept = ref.watch(keptProvider(today)), month = _month;
    final first = ref.watch(firstDayProvider(today));
    final day = _picked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.m,
      children: [
        const SectionTitle('How it went'),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: _Kept(kept)),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(left: 18, right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Swap(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          monthLabel(month),
                          key: ValueKey(month),
                          style: context.text.titleMedium,
                        ),
                      ),
                    ),
                    _Turn(
                      icon: Icons.chevron_left_rounded,
                      label: 'The month before',
                      onTap: month.isAfter(first) ? () => _turn(-1) : null,
                    ),
                    _Turn(
                      icon: Icons.chevron_right_rounded,
                      label: 'The next month',
                      onTap: _back > 0 ? () => _turn(1) : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                // Leaves each of the seven days as wide as a finger needs.
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: HeatGrid.month(
                  label: 'Medicines in ${monthLabel(month)}',
                  month: month,
                  days: ref.watch(monthProvider((month: month, today: today))),
                  today: today,
                  selected: day,
                  onPick: (day) => setState(() => _picked = day == _picked ? null : day),
                ),
              ),
              Unfold(
                child: day == null ? null : _Day(day, today: today, key: ValueKey(day)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "92% of doses taken in the last 30 days".
class _Kept extends StatelessWidget {
  const _Kept(this.kept);

  final DayDoses kept;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    if (kept.total == 0) {
      return Text(
        'Tick doses off as you take them, and this calendar shows how it goes.',
        style: context.text.bodyMedium!.copyWith(color: pal.muted),
      );
    }
    final open = kept.total - kept.taken - kept.skipped;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            children: [
              RollingNumber(
                value: kept.taken * 100 ~/ kept.total,
                suffix: '%',
                style: numberStyle(44, weight: FontWeight.w700, color: pal.ink),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Text('of doses taken', style: context.text.titleMedium),
              ),
            ],
          ),
          Text(
            [
              'In the last 30 days: ${kept.taken} taken',
              if (kept.skipped > 0) '${kept.skipped} skipped',
              if (open > 0) '$open without an answer',
            ].join(', '),
            style: context.text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    label: label,
    shape: const CircleBorder(),
    child: SizedBox.square(
      dimension: 48,
      child: Icon(icon, color: onTap == null ? context.pal.line : context.pal.ink),
    ),
  );
}

/// One day of the calendar, where what was forgotten can still be ticked off.
class _Day extends ConsumerWidget {
  const _Day(this.day, {super.key, required this.today});

  final DateTime day, today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doses = ref.watch(dosesProvider(day)), me = ref.watch(meProvider);
    final shared = me != null && doses.any((d) => !personOf(me, d.reminder.patientId).isMe);
    final now = ref.watch(clockProvider)();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 2),
          child: Text(dayTitle(day, today), style: context.text.titleMedium),
        ),
        if (doses.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Text('Nothing was due.', style: context.text.bodySmall),
          ),
        for (final d in doses)
          DoseRow(
            key: ValueKey(d.id),
            dose: d,
            person: me == null ? null : personOf(me, d.reminder.patientId),
            showPerson: shared,
            locked: day.isAfter(today) || d.isOpen && now.difference(d.dueAt) >= markDosesFor,
            settled: true,
            onAnswer: (answer, _) =>
                attempt(context, () => ref.read(answersProvider.notifier).give(d, answer)).ignore(),
          ),
      ],
    );
  }
}

/// The last 30 days as if they were one, without what is still to come today.
final keptProvider = Provider.autoDispose.family<DayDoses, DateTime>((ref, today) {
  final now = ref.watch(clockProvider)();
  final doses = [
    for (var i = 0; i < 30; i++)
      ...ref
          .watch(dosesProvider(DateTime(today.year, today.month, today.day - i)))
          .where((d) => !d.isOpen || d.isLate(now)),
  ];
  return tally(today, doses);
});

/// The days of a month on which something was or will be due.
final monthProvider = Provider.autoDispose
    .family<List<DayDoses>, ({DateTime month, DateTime today})>((ref, at) {
      final month = at.month, end = DateTime(month.year, month.month + 1, 0).day;
      return [
        for (var d = 1; d <= end; d++)
          if (tally(
                DateTime(month.year, month.month, d),
                ref.watch(dosesProvider(DateTime(month.year, month.month, d))),
              )
              case final day when day.total > 0)
            day,
      ];
    });

/// The day of the first reminder, before which there is nothing to look back on.
final firstDayProvider = Provider.autoDispose.family<DateTime, DateTime>(
  (ref, today) => [
    for (final r in ref.watch(remindersProvider)) dayOf(r.createdAt),
    for (final log in ref.rows(Col.doses)) dayOf(log.dueAt),
  ].fold(today, (first, day) => day.isBefore(first) ? day : first),
);
