import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/dose_languages.dart';
import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../common/dose_capsule.dart';
import '../../common/doses.dart';
import '../../common/every_minute.dart';
import '../../common/in_language.dart';
import '../../common/one_line.dart';
import 'letters.dart';
import 'row_button.dart';
import 'small_button.dart';

/// How a dose that can be answered stands to the clock, and whether its time has just come.
typedef _Moment = ({Timing timing, bool isNow});

/// One dose of the day: when it is due and for whom, the medicine and how much of it, and a round
/// button that ticks it off. Its capsule, in the colours of the medicine, can be tapped or pulled
/// apart as well.
class DoseRow extends StatefulWidget {
  const DoseRow({
    super.key,
    required this.dose,
    required this.person,
    required this.onAnswer,
    this.showPerson = true,
    this.asks = false,
    this.locked = false,
  });

  final Dose dose;

  /// Who takes it, and whether to say so. With a single person there is nobody to tell apart.
  final Person? person;
  final bool showPerson;

  /// Shows its buttons without being asked, for a dose that was missed.
  final bool asks;

  /// On a day that has not come yet nothing can be ticked off.
  final bool locked;

  /// The answer, or null to take it back. `from` is the middle of the capsule on the screen.
  final void Function(DoseState? answer, Offset from) onAnswer;

  @override
  State<DoseRow> createState() => DoseRowState();
}

/// Pulls the capsule of a [DoseRow] apart and puts it together again. A list reaches it through a
/// [GlobalKey], to [answer] for the dose or to [ask].
class DoseRowState extends State<DoseRow> with TickerProviderStateMixin {
  /// Pixels between the halves while a finger, or the spring after it, holds them.
  late final _gap = AnimationController.unbounded(vsync: this, value: 0);

  /// From a capsule at 0 to what is left of it at 1: a check, or a thin line when skipped.
  late final _pop = AnimationController(
    vsync: this,
    value: widget.dose.isOpen ? 0 : 1,
    duration: const Duration(milliseconds: 640),
    reverseDuration: const Duration(milliseconds: 380),
  );
  final _capsule = GlobalKey();

  /// Keeps the words as they move into and out of what makes them a button, so that they fade.
  final _words = GlobalKey();

  /// Kept while the capsule comes back, so it returns the way it went.
  late bool _skipped = widget.dose.isSkipped;

  /// How far apart the halves were when the capsule burst.
  double _burstAt = 0;
  bool _choices = false;

  /// Pulled far enough that letting go counts.
  bool _armed = false;

  /// How far the finger has pulled, in pixels. [_gap] follows it, and holds back from 90 on.
  double _pulled = 0;

  /// Pixels from which letting go counts as taken.
  static const _enough = 54.0;

  bool get _live => widget.dose.isOpen && !widget.locked;

  @override
  void didUpdateWidget(DoseRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final open = widget.dose.isOpen;
    if (!open) _skipped = widget.dose.isSkipped;
    if (oldWidget.dose.isOpen == open) return;
    _choices = _armed = false;
    _pulled = 0;
    if (Motion.reduced(context)) {
      _gap.value = 0;
      _pop.value = open ? 0 : 1;
    } else if (open) {
      _gap.value = 0;
      _pop.reverse();
    } else {
      _burstAt = _gap.value;
      _pop.forward();
      _spring(0);
    }
  }

  /// Lets go of the halves, and of the words they pushed aside.
  void _spring(double speed) =>
      _gap.animateWith(SpringSimulation(Motion.bouncy, _gap.value, 0, speed, snapToEnd: true));

  @override
  void dispose() {
    _gap.dispose();
    _pop.dispose();
    super.dispose();
  }

  /// Answers for this dose, as its own buttons would.
  void answer(DoseState? answer) {
    final box = _capsule.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || widget.locked) return;
    answer == null ? Haptics.tick() : Haptics.snap();
    final middle = Offset((CapsuleSize.long + math.max(0, _gap.value)) / 2, box.size.height / 2);
    widget.onAnswer(answer, box.localToGlobal(middle));
  }

  void _take() => answer(DoseState.taken);

  /// Shows its choices, as a tap on it does.
  void ask() {
    if (_live && !_choices) setState(() => _choices = true);
  }

  void _pull(DragUpdateDetails drag) {
    _pulled += drag.delta.dx;
    // Gives way easily until it counts, and then holds back.
    _gap.value = _pulled < 90 ? math.max(0, _pulled) : 90 + (_pulled - 90) * 0.25;
    final armed = _pulled >= _enough;
    if (armed == _armed) return;
    Haptics.tick();
    setState(() => _armed = armed);
  }

  void _letGo(double speed) {
    final takes = _armed || (speed > 700 && _pulled > 18);
    _pulled = 0;
    setState(() => _armed = false);
    if (takes) return _take();
    Motion.reduced(context) ? _gap.value = 0 : _spring(speed / 6);
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    // The same widgets before and after the answer, so that the buttons fold away.
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragStart: live ? (_) => _gap.stop() : null,
      onHorizontalDragUpdate: live ? _pull : null,
      onHorizontalDragEnd: live ? (d) => _letGo(d.primaryVelocity ?? 0) : null,
      onHorizontalDragCancel: live ? () => _letGo(0) : null,
      child: EveryMinute<_Moment?>(
        read: (now) =>
            live ? (timing: widget.dose.timing(now), isNow: widget.dose.isNow(now)) : null,
        builder: _row,
      ),
    );
  }

  void _toggle() => setState(() => _choices = !_choices);

  /// [moment] is null when there is nothing to answer.
  Widget _row(BuildContext context, _Moment? moment) {
    final dose = widget.dose, large = context.largeLetters, end = _end(moment);
    final facts = ClipRect(
      key: _words,
      child: Padding(
        padding: EdgeInsets.fromLTRB(_side, large ? 60 : 12, 0, 12),
        child: _facts(context, moment),
      ),
    );
    final spoken = [
      dose.reminder.medicine,
      if (widget.person case final p? when widget.showPerson) p.isMe ? 'for you' : 'for ${p.name}',
      if (dose.isOpen) ...[
        doseWords(dose.reminder),
        'due at ${clockLabel(dose.dueAt)}',
      ] else
        dose.outcome,
    ].join(', ');
    // One that asks has its buttons right below.
    final body = moment != null && !widget.asks
        ? Pressable(
            onTap: _toggle,
            depth: 0.985,
            label: spoken,
            hint: _choices ? 'Hides the choices' : 'Shows what you can do',
            child: facts,
          )
        : Semantics(container: true, label: spoken, excludeSemantics: true, child: facts);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Row(
              crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                Expanded(child: body),
                if (large) const SizedBox(width: _side) else _place(end),
              ],
            ),
            Positioned(
              left: _side,
              top: large ? 8 : 0,
              bottom: large ? null : 0,
              // Screen readers have the buttons for this.
              child: ExcludeSemantics(
                child: Center(
                  widthFactor: 1,
                  heightFactor: large ? 1 : null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Long before its time a stray tap should not count as taken.
                    onTap: moment == null
                        ? null
                        : (moment.timing == Timing.early ? _toggle : _take),
                    child: _picture(context),
                  ),
                ),
              ),
            ),
            if (large) Positioned(top: 8, right: 0, child: _place(end)),
          ],
        ),
        Unfold(child: moment != null && (widget.asks || _choices) ? _buttons(moment.timing) : null),
      ],
    );
  }

  /// From the edge of the panel to what is in it.
  static const _side = 18.0;

  /// The button at the end of the row, or the empty margin where there is none.
  Widget _place(Widget? end) => Padding(
    padding: EdgeInsets.only(left: end == null ? 0 : 4, right: end == null ? 0 : 14),
    child: Swap(
      child: end ?? const SizedBox(width: _side, height: RowButton.room),
    ),
  );

  /// Ticks it off, or takes that back.
  Widget? _end(_Moment? moment) {
    final medicine = widget.dose.reminder.medicine;
    Widget tick(RowTone tone, String label, VoidCallback onTap) => RowButton(
      key: const ValueKey('tick'),
      icon: Icons.check_rounded,
      tone: tone,
      label: label,
      haptic: false,
      onTap: onTap,
    );
    if (!widget.dose.isOpen) {
      return widget.locked
          ? null
          : RowButton(
              key: const ValueKey('undo'),
              icon: Icons.undo_rounded,
              tone: RowTone.plain,
              label: 'Undo, $medicine',
              haptic: false,
              onTap: () => answer(null),
            );
    }
    if (moment == null || widget.asks) return null;
    return switch (moment.timing) {
      // Too early to count at once, so it only opens the choices, as the row itself does.
      Timing.early => ExcludeSemantics(
        key: const ValueKey('early'),
        child: tick(RowTone.quiet, 'Take $medicine', _toggle),
      ),
      Timing.due => tick(moment.isNow ? RowTone.strong : RowTone.soft, 'Take $medicine', _take),
      Timing.late => tick(RowTone.warn, '$medicine was taken', _take),
    };
  }

  /// The words beside the capsule, where the half that is being pulled pushes them along. Very
  /// large ones go under it.
  Widget _facts(BuildContext context, _Moment? moment) {
    final pal = context.pal, dose = widget.dose, r = dose.reminder, open = dose.isOpen;
    final reads = open ? widget.person?.reads : null;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Text(
                clockLabel(dose.dueAt),
                style: numberStyle(
                  14,
                  color: !open
                      ? pal.muted
                      : moment?.timing == Timing.late
                      ? pal.warn
                      : pal.primaryText,
                ),
              ),
              if (widget.person case final p? when widget.showPerson) PersonLine(p),
            ],
          ),
        ),
        const SizedBox(height: 3),
        OneLine(
          r.medicine,
          style: context.text.titleMedium!.copyWith(color: open ? pal.ink : pal.muted),
        ),
        Swap(
          alignment: Alignment.topLeft,
          child: OneLine(
            _armed
                ? 'Let go to take it'
                : open
                ? doseWords(r)
                : wholeTimes(dose.outcome),
            key: ValueKey((_armed, open, dose.outcome)),
            style: context.text.bodySmall!,
            least: 1,
          ),
        ),
        Unfold(
          alignment: Alignment.topLeft,
          child: switch (reads == null ? null : doseIn(reads, r)) {
            null => null,
            final words => InLanguage(reads!, words, key: ValueKey(words)),
          },
        ),
      ],
    );
    if (context.largeLetters) return words;
    return Row(
      children: [
        const SizedBox(width: CapsuleSize.long + 14),
        Expanded(
          child: AnimatedBuilder(
            animation: _gap,
            builder: (_, child) => Transform.translate(offset: Offset(_gap.value, 0), child: child),
            child: words,
          ),
        ),
      ],
    );
  }

  Widget _picture(BuildContext context) {
    final r = widget.dose.reminder, pal = context.pal;
    return AnimatedBuilder(
      key: _capsule,
      animation: Listenable.merge([_gap, _pop]),
      builder: (context, _) => CustomPaint(
        size: const Size(CapsuleSize.long, 48),
        painter: DoseCapsulePainter(
          a: Color(r.colorA),
          b: Color(r.colorB),
          gap: _pop.isDismissed ? _gap.value : _burstAt,
          pop: _pop.value,
          skipped: _skipped,
          pocket: pal.soft,
          check: pal.primaryText,
          line: pal.past,
          faint: widget.locked,
        ),
      ),
    );
  }

  Widget _buttons(Timing timing) => Padding(
    key: const ValueKey('buttons'),
    padding: const EdgeInsets.fromLTRB(_side, 2, _side, 12),
    child: AnswerButtons(
      take: switch (timing) {
        Timing.early => 'Take early',
        Timing.due => 'Take now',
        Timing.late => 'Taken',
      },
      skip: timing == Timing.late ? 'Skipped' : 'Skip',
      urges: timing != Timing.early,
      onAnswer: answer,
    ),
  );
}

/// Taken or skipped, side by side, or one above the other when letters are very large.
class AnswerButtons extends StatelessWidget {
  const AnswerButtons({
    super.key,
    required this.take,
    required this.skip,
    this.urges = true,
    required this.onAnswer,
  });

  final String take, skip;

  /// Whether taking it is what should happen now, so that its button stands out.
  final bool urges;
  final ValueChanged<DoseState> onAnswer;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      SmallButton(
        take,
        icon: Icons.check_rounded,
        tone: urges ? ButtonTone.primary : ButtonTone.soft,
        expand: true,
        onPressed: () => onAnswer(DoseState.taken),
      ),
      SmallButton(skip, expand: true, onPressed: () => onAnswer(DoseState.skipped)),
    ];
    return context.largeLetters
        ? Column(spacing: 10, children: buttons)
        : Row(spacing: 10, children: [for (final b in buttons) Expanded(child: b)]);
  }
}

/// Who something is for: a small face and the first name.
class PersonLine extends StatelessWidget {
  const PersonLine(this.person, {super.key});

  final Person person;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      ExcludeSemantics(
        child: Avatar(name: person.name, tint: person.tint, size: 20),
      ),
      Flexible(
        child: Text(
          person.isMe ? 'You' : givenNameOf(person.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelMedium!.copyWith(color: context.pal.muted),
        ),
      ),
    ],
  );
}
