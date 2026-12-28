import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/doses.dart';
import '../../common/every_minute.dart';
import 'dose_row.dart';
import 'letters.dart';

/// Moves from one day to another in the direction somebody looked: later days come in from the
/// right, earlier ones from the left.
class DaySlide extends StatelessWidget {
  const DaySlide({super.key, required this.day, required this.onward, required this.child});

  final DateTime day;

  /// Whether [day] comes after the one that was on show before.
  final bool onward;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = Motion.reduced(context);
    final slide = AnimatedSwitcher(
      duration: Motion.base,
      // The day that leaves is gone early, so that two lists are never read through each other.
      switchInCurve: const Interval(0.2, 1, curve: Motion.out),
      switchOutCurve: const Interval(0.5, 1),
      layoutBuilder: (current, previous) => Stack(
        clipBehavior: Clip.none,
        children: [
          for (final p in previous) _part(p, leaving: true),
          if (current != null) _part(current),
        ],
      ),
      transitionBuilder: (child, shown) {
        final far = (child.key == ValueKey(day)) == onward ? 72.0 : -72.0;
        return FadeTransition(
          opacity: shown,
          child: AnimatedBuilder(
            animation: shown,
            builder: (_, child) => Transform.translate(
              offset: Offset(still ? 0 : far * (1 - shown.value), 0),
              child: child,
            ),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(day), child: child),
    );
    return Stretch(clipBehavior: Clip.none, child: slide);
  }

  /// What leaves does not hold the space open. Both have the same widgets around them, or the day
  /// that leaves would start again.
  static Widget _part(Widget child, {bool leaving = false}) => Positioned(
    key: child.key,
    top: leaving ? 0 : null,
    left: leaving ? 0 : null,
    right: leaving ? 0 : null,
    child: IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(excluding: leaving, child: child),
    ),
  );
}

/// The doses of one day, by the part of the day they belong to.
class DayList extends ConsumerStatefulWidget {
  const DayList({super.key, required this.day, required this.today, required this.onAnswer});

  final DateTime day, today;
  final void Function(Dose dose, DoseState? answer, Offset from) onAnswer;

  @override
  ConsumerState<DayList> createState() => DayListState();
}

/// Holds on to the rows of a [DayList]. A page reaches it through a [GlobalKey], to bring the next
/// dose into sight with [reveal], or to ask whether one is there with [shows].
class DayListState extends ConsumerState<DayList> {
  final _rows = <String, GlobalKey<DoseRowState>>{};

  /// What was already answered when somebody came here. A part of today with nothing else in
  /// it is folded into one line, so that the next dose is in sight.
  late final Set<String> _settled = {
    for (final d in ref.read(dosesProvider(widget.day)))
      if (!d.isOpen) d.id,
  };
  final _unfolded = <DayPart>{};

  /// When the doses are due that have their button beside the ring, if there are any now.
  DateTime? _above(List<Dose> doses, DateTime now) {
    if (widget.day != widget.today) return null;
    final next = doses.where((d) => d.isOpen && !d.isLate(now)).firstOrNull;
    return next != null && next.isNow(now) ? next.dueAt : null;
  }

  /// Doses that want an answer here: due soon, or missed.
  List<Dose> _asked(List<Dose> doses, DateTime now) {
    if (widget.day.isAfter(widget.today)) return const [];
    final above = _above(doses, now);
    return [...doses.where((d) => d.isOpen && d.timing(now) != Timing.early && d.dueAt != above)];
  }

  /// Brings the first dose without an answer to the upper part of the screen, with its choices.
  void reveal() {
    final now = ref.read(clockProvider)();
    final open = [...ref.read(dosesProvider(widget.day)).where((d) => d.isOpen)];
    final first = open.where((d) => d.timing(now) != Timing.early).firstOrNull;
    final row = _rows[(first ?? open.firstOrNull)?.id];
    if (first != null) row?.currentState?.ask();
    Scrollable.ensureVisible(
      row?.currentContext ?? context,
      alignment: 0.12,
      duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
      curve: Motion.travel,
    ).ignore();
  }

  /// Whether the row of [dose], and the Undo in it, is on the screen.
  bool shows(Dose dose) {
    final box = _rows[dose.id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final top = box.localToGlobal(Offset.zero).dy;
    final edge = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).bottom;
    return top > 0 && top + box.size.height < edge;
  }

  /// One after another, so the ring fills like a glass.
  Future<void> _answerAll(List<Dose> doses, DoseState answer) async {
    for (final d in doses) {
      if (!mounted) return;
      _rows[d.id]?.currentState?.answer(answer);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  @override
  Widget build(BuildContext context) {
    final doses = ref.watch(dosesProvider(widget.day));
    final parts = <(DayPart, List<Dose>)>[];
    for (final d in doses) {
      if (parts.lastOrNull?.$1 == d.part) {
        parts.last.$2.add(d);
      } else {
        parts.add((d.part, [d]));
      }
    }
    final fresh = doses.isNotEmpty && ref.rows(Col.doses).isEmpty;
    return EveryMinute<String>(
      read: (now) => [for (final d in _asked(doses, now)) d.id].join(' '),
      builder: (context, ids) {
        final asked = ids.split(' ').toSet();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fresh && !widget.day.isAfter(widget.today))
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.l),
                child: Text(
                  'When you take a dose, tap its capsule or pull it apart.',
                  style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
                ),
              ),
            for (final (part, doses) in parts) _part(part, doses, asked),
            PanelGroup(
              children: [
                PanelRow(
                  icon: Icons.alarm_rounded,
                  title: 'All reminders',
                  subtitle: 'Change, pause or share them, and see the month.',
                  onTap: () => context.push<void>(Paths.reminders).ignore(),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _part(DayPart part, List<Dose> doses, Set<String> asked) {
    final folds =
        widget.day == widget.today && doses.every((d) => !d.isOpen && _settled.contains(d.id));
    final open = !folds || _unfolded.contains(part);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (folds)
          Pressable(
            onTap: () => setState(() => open ? _unfolded.remove(part) : _unfolded.add(part)),
            depth: 0.985,
            hint: open ? 'Hides these doses' : 'Shows these doses',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: _PartTitle(part, done: doses, open: open),
            ),
          )
        else
          _PartTitle(part),
        Unfold(
          child: open
              ? Padding(
                  key: const ValueKey('doses'),
                  padding: EdgeInsets.only(top: folds ? 0 : 10, bottom: folds ? 10 : 20),
                  child: _panel(doses, asked),
                )
              : null,
        ),
      ],
    );
  }

  Widget _panel(List<Dose> doses, Set<String> asked) {
    final me = ref.watch(meProvider);
    // Somebody who only looks after themselves needs no names.
    final shared = ref.watch(
      remindersProvider.select(
        (all) => me != null && all.any((r) => !personOf(me, r.patientId).isMe),
      ),
    );
    final together = [...doses.where((d) => asked.contains(d.id))];
    final all = together.length == 2 ? 'both' : 'all ${together.length}';
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final (i, d) in doses.indexed) ...[
            if (i > 0) const Divider(indent: 18, endIndent: 18),
            DoseRow(
              key: _rows[d.id] ??= GlobalKey(),
              dose: d,
              person: me == null ? null : personOf(me, d.reminder.patientId),
              showPerson: shared,
              asks: together.length == 1 && asked.contains(d.id),
              locked: widget.day.isAfter(widget.today),
              settled: _settled.contains(d.id),
              onAnswer: (answer, from) => widget.onAnswer(d, answer, from),
            ),
          ],
          Unfold(
            child: together.length < 2
                ? null
                : Padding(
                    key: const ValueKey('together'),
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
                    child: EveryMinute<bool>(
                      read: (now) => together.every((d) => d.isLate(now)),
                      builder: (context, late) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (late)
                            Padding(
                              padding: const EdgeInsets.only(bottom: Gap.s),
                              child: Text('Were these taken?', style: context.text.titleSmall),
                            ),
                          AnswerButtons(
                            take: '${late ? 'Took' : 'Take'} $all',
                            skip: '${late ? 'Skipped' : 'Skip'} $all',
                            onAnswer: (answer) => _answerAll(together, answer).ignore(),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The name of a part of the day. When it is over, also how it went.
class _PartTitle extends StatelessWidget {
  const _PartTitle(this.part, {this.done, this.open = true});

  final DayPart part;
  final List<Dose>? done;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, done = this.done;
    final name = Semantics(
      header: true,
      child: Text(part.label, style: context.text.titleSmall!.copyWith(color: pal.muted)),
    );
    final taken = done?.where((d) => d.isTaken).length ?? 0;
    final result = done == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_rounded, size: 17, color: pal.primaryText),
              const SizedBox(width: 5),
              Text(
                taken == done.length ? '$taken taken' : '$taken of ${done.length} taken',
                style: context.text.bodySmall,
              ),
            ],
          );
    final below = context.largeLetters;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          SkyMark(part, color: pal.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, if (below) ?result],
            ),
          ),
          if (result != null) ...[
            if (!below) result,
            const SizedBox(width: 6),
            FoldArrow(open: open, size: 20),
          ],
        ],
      ),
    );
  }
}

/// The sky in a part of the day: a rising sun, a high one, a setting one and the moon.
class SkyMark extends StatelessWidget {
  const SkyMark(this.part, {super.key, required this.color, this.size = 22});

  final DayPart part;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: _SkyPainter(part, color)),
  );
}

/// Draws a [SkyMark] on a field of 22 by 22 and scales it to its size.
class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.part, this.color);

  final DayPart part;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 22);
    final fill = Paint()..color = color;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.9;
    void ray(Offset sun, double turns, double from) => canvas.drawLine(
      sun + Offset.fromDirection(turns * math.pi * 2, from),
      sun + Offset.fromDirection(turns * math.pi * 2, from + 1.9),
      line,
    );
    void across(double y, double half) =>
        canvas.drawLine(Offset(11 - half, y), Offset(11 + half, y), line);

    switch (part) {
      case DayPart.morning:
        const sun = Offset(11, 14.2);
        canvas.drawArc(Rect.fromCircle(center: sun, radius: 4.6), math.pi, math.pi, true, fill);
        for (final turns in [0.55, 0.65, 0.75, 0.85, 0.95]) {
          ray(sun, turns, 7);
        }
        across(17.4, 8);
      case DayPart.afternoon:
        const sun = Offset(11, 11);
        canvas.drawCircle(sun, 4.3, fill);
        for (var i = 0; i < 8; i++) {
          ray(sun, i / 8, 7);
        }
      case DayPart.evening:
        const sun = Offset(11, 11.6);
        canvas.drawArc(Rect.fromCircle(center: sun, radius: 5.8), math.pi, math.pi, true, fill);
        across(14.8, 8);
        across(18.4, 4);
      case DayPart.night:
        final moon = Path()
          ..addOval(Rect.fromCircle(center: const Offset(10.4, 11.4), radius: 7.6));
        final bite = Path()..addOval(Rect.fromCircle(center: const Offset(14.2, 8.4), radius: 6.6));
        canvas.drawPath(Path.combine(PathOperation.difference, moon, bite), fill);
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => part != old.part || color != old.color;
}
