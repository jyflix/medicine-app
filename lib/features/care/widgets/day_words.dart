import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../doses.dart';
import 'letters.dart';
import 'ticking.dart';

/// What the words beside the ring say: a small line, the main one, when, and the details.
typedef _Words = ({String over, String main, String soon, String more});

/// The day in words. For today that is what to take next and how soon, minute by minute.
class DayWords extends StatelessWidget {
  const DayWords({
    super.key,
    required this.doses,
    required this.day,
    required this.today,
    required this.centred,
    required this.onToday,
  });

  /// The doses of [day] as the ring beside this shows them, so both change together.
  final List<Dose> doses;
  final DateTime day, today;
  final bool centred;

  /// Goes back to today, from any other day.
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) => Ticking<DateTime>(
    read: minuteOf,
    builder: (context, now) => Consumer(
      builder: (context, ref, _) {
        List<Dose> dosesOn(DateTime day) => day == this.day ? doses : ref.watch(dosesProvider(day));
        final words = day == today ? _today(now, dosesOn, ref.watch(meProvider)) : _otherDay(now);
        return _Lines(words, centred: centred, onToday: day == today ? null : onToday);
      },
    ),
  );

  _Words _today(DateTime now, List<Dose> Function(DateTime) dosesOn, AppUser? me) {
    final next = upNext(now, dosesOn);
    final first = next.firstOrNull;
    if (first != null && dayOf(first.dueAt) == today) {
      final r = first.reminder, wait = first.dueAt.difference(now);
      final whom = forWhom(me, r);
      return (
        over: wait <= Duration.zero ? 'Time for' : 'Next',
        main: _named(next),
        soon: wait <= Duration.zero
            ? 'now'
            : wait < const Duration(hours: 3)
            ? 'in ${spanLabel(wait)}'
            : 'at ${clockLabel(first.dueAt)}',
        more: next.length > 1 ? '' : [doseWords(r), if (whom.isNotEmpty) whom].join('\n'),
      );
    }
    final after = first == null ? '' : 'Next: ${_named(next)} ${whenWords(first.dueAt, now)}';
    final open = doses.where((d) => d.isOpen).length;
    return (
      over: '',
      main: doses.isEmpty
          ? 'Nothing due today'
          : open > 0
          ? 'Nothing more is due today'
          : doses.every((d) => d.isTaken)
          ? 'All done for today'
          : 'Done for today',
      soon: '',
      more: open > 0 ? '${count(open, 'dose has', 'doses have')} no answer yet.' : after,
    );
  }

  _Words _otherDay(DateTime now) {
    final day = tally(this.day, doses);
    if (this.day.isAfter(today)) {
      return (
        over: '',
        main: doses.isEmpty ? 'Nothing due' : count(doses.length, 'dose'),
        soon: '',
        more: doses.isEmpty
            ? ''
            : 'From ${clockLabel(doses.first.dueAt)}. You can tick them off on the day.',
      );
    }
    // How many were taken is in the ring.
    final open = day.total - day.taken - day.skipped;
    return (
      over: '',
      main: day.total == 0
          ? 'Nothing was due'
          : open > 0
          ? '$open without an answer'
          : day.skipped > 0
          ? '${day.skipped} skipped'
          : 'Nothing missed',
      soon: '',
      more: open == 0
          ? ''
          : [
              if (day.skipped > 0) '${day.skipped} skipped.',
              'You can still tick ${open == 1 ? 'it' : 'them'} off.',
            ].join('\n'),
    );
  }

  static String _named(List<Dose> doses) => doses.length == 1
      ? doses.first.reminder.medicine
      : '${doses.first.reminder.medicine} and ${doses.length - 1} more';
}

class _Lines extends StatelessWidget {
  const _Lines(this.words, {required this.centred, required this.onToday});

  final _Words words;
  final bool centred;
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final align = centred ? TextAlign.center : TextAlign.start;
    final (:over, :main, :soon, :more) = words;
    return Semantics(
      container: true,
      child: AnimatedSwitcher(
        duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
        // One leaves before the next arrives: large words on top of each other are a smudge.
        switchInCurve: const Interval(0.4, 1, curve: Motion.out),
        switchOutCurve: const Interval(0.7, 1),
        layoutBuilder: (current, previous) => Stack(
          alignment: centred ? Alignment.center : Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, shown) => FadeTransition(
          opacity: shown,
          child: SlideTransition(
            position: shown.drive(Tween(begin: const Offset(0, 0.08), end: Offset.zero)),
            child: child,
          ),
        ),
        child: Column(
          // Minutes tick in place. Anything else is news and slides in.
          key: ValueKey((over, main, more)),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: centred ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            if (over.isNotEmpty)
              Text(over, style: context.text.labelMedium!.copyWith(color: pal.muted)),
            Text(
              main,
              textAlign: align,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: context.text.headlineSmall,
            ),
            if (soon.isNotEmpty)
              Text(
                soon,
                textAlign: align,
                style: numberStyle(20, weight: FontWeight.w600, color: pal.primaryText),
              ),
            if (more.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(wholeTimes(more), textAlign: align, style: context.text.bodySmall),
            ],
            if (onToday case final back?)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Pressable(
                  onTap: back,
                  shape: const StadiumBorder(),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      widthFactor: 1,
                      heightFactor: 1,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Back to today',
                        style: context.text.labelLarge!.copyWith(color: pal.primaryText),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
