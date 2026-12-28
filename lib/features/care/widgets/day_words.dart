import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/dose_languages.dart';
import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';
import '../../common/every_minute.dart';
import '../../common/in_language.dart';
import 'letters.dart';

/// What the words beside the ring say: a small line, the main one, when, the details, those once
/// more in the language of whoever takes it, and who that is.
typedef _Words = ({
  String over,
  String main,
  String soon,
  String more,
  (DoseLanguage, String)? again,
  String whom,
});

/// The day in words. For today that is what to take next and how soon, minute by minute, and
/// once the time has come the button to take it.
class DayWords extends StatelessWidget {
  const DayWords({
    super.key,
    required this.doses,
    required this.day,
    required this.today,
    required this.centred,
    required this.onToday,
    required this.onTake,
  });

  /// The doses of [day] as the ring beside this shows them, so both change together.
  final List<Dose> doses;
  final DateTime day, today;
  final bool centred;

  /// Goes back to today, from any other day.
  final VoidCallback onToday;

  /// Takes what is due. `from` is the middle of the button on the screen.
  final void Function(List<Dose> due, Offset from) onTake;

  @override
  Widget build(BuildContext context) => EveryMinute<DateTime>(
    read: minuteOf,
    builder: (context, now) => Consumer(
      builder: (context, ref, _) {
        List<Dose> dosesOn(DateTime day) => day == this.day ? doses : ref.watch(dosesProvider(day));
        if (day != today) return _Lines(_otherDay(now), centred: centred, onToday: onToday);
        final next = upNext(now, dosesOn);
        // What was taken a moment ago is in the words until the ring has counted it.
        final open = {
          for (final d in ref.watch(dosesProvider(day)))
            if (d.isOpen) d.id,
        };
        final due = [...next.where((d) => open.contains(d.id))];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: centred ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            _Lines(_today(now, next, ref.watch(meProvider)), centred: centred, onToday: null),
            Unfold(
              child: next.firstOrNull?.isNow(now) ?? false
                  ? Padding(
                      key: ValueKey(next.first.dueAt),
                      padding: EdgeInsets.only(top: centred ? 14 : 10),
                      child: _TakeButton(
                        takeWords(math.max(1, due.length)),
                        small: !centred,
                        gone: due.isEmpty,
                        onTake: (from) => onTake(due, from),
                      ),
                    )
                  : null,
            ),
          ],
        );
      },
    ),
  );

  _Words _today(DateTime now, List<Dose> next, AppUser? me) {
    final first = next.firstOrNull;
    if (first != null && dayOf(first.dueAt) == today) {
      final r = first.reminder, wait = first.dueAt.difference(now), one = next.length == 1;
      final reads = me == null || !one ? null : personOf(me, r.patientId).reads;
      return (
        over: first.isNow(now) ? 'Time for' : 'Next',
        main: _named(next),
        // The button says "now".
        soon: first.isNow(now)
            ? ''
            : wait < const Duration(hours: 3)
            ? 'in ${spanLabel(wait)}'
            : 'at ${clockLabel(first.dueAt)}',
        more: one ? doseWords(r) : '',
        again: switch (reads == null
            ? null
            : first.isNow(now)
            ? dueNowIn(reads, r)
            : doseIn(reads, r)) {
          null => null,
          final words => (reads!, words),
        },
        whom: one ? forWhom(me, r) : '',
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
      again: null,
      whom: '',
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
        again: null,
        whom: '',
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
      again: null,
      whom: '',
    );
  }

  static String _named(List<Dose> doses) => doses.length == 1
      ? doses.first.reminder.medicine
      : '${doses.first.reminder.medicine} and ${doses.length - 1} more';
}

/// Takes what is due. The grains spring out of it, and it is gone with them. Its room stays until
/// the words have changed, so nothing moves under the finger.
class _TakeButton extends StatelessWidget {
  const _TakeButton(this.label, {required this.small, required this.gone, required this.onTake});

  final String label;
  final bool small, gone;

  /// With the middle of the button on the screen.
  final ValueChanged<Offset> onTake;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: gone,
    child: ExcludeSemantics(
      excluding: gone,
      child: Springy(
        target: gone ? 1 : 0,
        builder: (context, t, button) => Opacity(
          opacity: (1 - t * 1.6).clamp(0, 1),
          child: Transform.scale(scaleX: 1 - 0.7 * t, scaleY: 1 - 0.3 * t, child: button),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          // The words above it are not a part of its name.
          child: Semantics(
            container: true,
            child: CapsuleButton(
              label: label,
              small: small,
              celebrate: false,
              onPressed: () {
                final box = context.findRenderObject()! as RenderBox;
                onTake(box.localToGlobal(box.size.center(Offset.zero)));
              },
            ),
          ),
        ),
      ),
    ),
  );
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
    final (:over, :main, :soon, :more, :again, :whom) = words;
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
          key: ValueKey((over, main, more, again, whom)),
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
            if (again case (final language, final words)) InLanguage(language, words, align: align),
            if (whom.isNotEmpty) Text(whom, textAlign: align, style: context.text.bodySmall),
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
