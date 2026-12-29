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
import '../../common/one_line.dart';
import 'dose_row.dart' show PersonLine;
import 'letters.dart';
import 'small_button.dart';

/// What the words beside the ring say: a small line with whoever it is about, the main one, when,
/// one more, and that once more in the language of whoever takes it.
typedef _Words = ({
  String over,
  Person? whom,
  String main,
  String soon,
  String more,
  (DoseLanguage, String)? again,
});

/// The day in a few words. For today that is what to take next and how soon, minute by minute,
/// and once the time has come the button to take it.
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
        if (day != today) return _Lines(_otherDay(), centred: centred, onToday: onToday);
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
      final isNow = first.isNow(now);
      final people = me == null
          ? const <Person>{}
          : {for (final d in next) personOf(me, d.reminder.patientId)};
      final whom = people.length == 1 ? people.single : null;
      final reads = one && isNow ? whom?.reads : null;
      return (
        over: isNow ? 'Due now' : 'Next',
        whom: whom == null || whom.isMe ? null : whom,
        main: r.medicine,
        // The button says "now".
        soon: isNow
            ? ''
            : wait < const Duration(hours: 3)
            ? 'in ${spanLabel(wait)}'
            : clockLabel(first.dueAt),
        more: !one
            ? 'and ${next.length - 1} more'
            : isNow
            ? doseWords(r)
            : '',
        again: switch (reads == null ? null : dueNowIn(reads, r)) {
          null => null,
          final words => (reads!, words),
        },
      );
    }
    final missed = doses.where((d) => d.isOpen).length;
    return _plain(
      doses.isEmpty
          ? 'No doses today'
          : missed > 0
          ? '$missed missed'
          : 'All done',
      first == null
          ? ''
          : 'Next: ${midSentence(dayLabel(first.dueAt, now))}, ${clockLabel(first.dueAt)}',
    );
  }

  _Words _otherDay() {
    final day = tally(this.day, doses), open = day.total - day.taken - day.skipped;
    return switch (day.total) {
      0 => _plain('No doses'),
      final all when this.day.isAfter(today) => _plain(
        count(all, 'dose'),
        'From ${clockLabel(doses.first.dueAt)}',
      ),
      // How many were taken is in the ring.
      _ when open > 0 => _plain('$open missed'),
      _ when day.skipped > 0 => _plain('${day.skipped} skipped'),
      _ => _plain('All taken'),
    };
  }

  static _Words _plain(String main, [String more = '']) =>
      (over: '', whom: null, main: main, soon: '', more: more, again: null);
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
              icon: Icons.check_rounded,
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
    final (:over, :whom, :main, :soon, :more, :again) = words;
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
          key: ValueKey((over, main, more, again, whom?.id)),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: centred ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            if (over.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: Gap.s,
                    children: [
                      Text(over, style: context.text.labelMedium!.copyWith(color: pal.muted)),
                      if (whom != null) PersonLine(whom),
                    ],
                  ),
                ),
              ),
            OneLine(main, style: context.text.headlineSmall!, least: 0.8, align: align),
            if (soon.isNotEmpty)
              Text(
                soon,
                textAlign: align,
                style: numberStyle(16, weight: FontWeight.w600, color: pal.primaryText),
              ),
            if (more.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: InParts(wholeTimes(more), style: context.text.bodySmall!, align: align),
              ),
            if (again case (final language, final words)) InLanguage(language, words, align: align),
            if (onToday case final back?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: SmallButton('Today', icon: Icons.today_rounded, onPressed: back),
              ),
          ],
        ),
      ),
    );
  }
}
