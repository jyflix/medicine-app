import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../doses.dart';
import 'letters.dart';
import 'small_button.dart';
import 'ticking.dart';

/// One dose of the day: a capsule in its medicine's colours that is pulled apart when the dose
/// is taken. Tap the capsule, drag it open, or use the buttons under it.
class DoseRow extends StatefulWidget {
  const DoseRow({
    super.key,
    required this.dose,
    required this.person,
    required this.onAnswer,
    this.showPerson = true,
    this.asks = false,
    this.leads = false,
    this.locked = false,
    this.settled = false,
  });

  final Dose dose;

  /// Who takes it, and whether to say so. With a single person there is nobody to tell apart.
  final Person? person;
  final bool showPerson;

  /// Shows its buttons without being asked, for a dose that is due or was missed.
  final bool asks;

  /// The dose somebody most likely came here for. Its button is the loud one on the page.
  final bool leads;

  /// On a day that has not come yet, or long after it, nothing can be ticked off.
  final bool locked;

  /// Answered some time ago, so taking it back is not what anybody came for.
  final bool settled;

  /// The answer, or null to take it back. [from] is the middle of the capsule on the screen.
  final void Function(DoseState? answer, Offset from) onAnswer;

  @override
  State<DoseRow> createState() => DoseRowState();
}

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
  double _pulled = 0;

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
      child: Ticking<Timing?>(read: (now) => live ? widget.dose.timing(now) : null, builder: _row),
    );
  }

  /// [timing] is null when there is nothing to answer.
  Widget _row(BuildContext context, Timing? timing) {
    final dose = widget.dose, opens = timing != null && !widget.asks;
    void toggle() => setState(() => _choices = !_choices);
    final facts = ClipRect(
      key: _words,
      child: Padding(padding: const EdgeInsets.fromLTRB(18, 12, 12, 12), child: _facts(context)),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            if (opens)
              Pressable(
                onTap: toggle,
                depth: 0.985,
                label: spoken,
                hint: _choices ? 'Hides the choices' : 'Shows what you can do',
                child: facts,
              )
            else if (dose.isOpen)
              Semantics(container: true, label: spoken, excludeSemantics: true, child: facts)
            else
              facts,
            Positioned(
              left: 18,
              top: 12,
              // Screen readers have the buttons for this.
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Long before its time a stray tap should not count as taken.
                  onTap: timing == null ? null : (timing == Timing.early ? toggle : _take),
                  child: _picture(context),
                ),
              ),
            ),
          ],
        ),
        Unfold(child: timing != null && (widget.asks || _choices) ? _buttons(timing) : null),
      ],
    );
  }

  /// The words beside the capsule, where the half that is being pulled pushes them along. Large
  /// ones go under it.
  Widget _facts(BuildContext context) {
    final pal = context.pal, dose = widget.dose, r = dose.reminder;
    final undo = Pressable(
      onTap: () => answer(null),
      label: 'Undo, ${r.medicine}',
      shape: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          'Undo',
          style: context.text.labelMedium!.copyWith(
            color: widget.settled ? pal.muted : pal.primaryText,
          ),
        ),
      ),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          r.medicine,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: context.text.titleMedium!.copyWith(color: dose.isOpen ? pal.ink : pal.muted),
        ),
        const SizedBox(height: 1),
        Swap(
          alignment: Alignment.topLeft,
          child: Text(
            _armed
                ? 'Let go to mark it taken'
                : dose.isOpen
                ? doseWords(r)
                : wholeTimes(dose.outcome),
            key: ValueKey((_armed, dose.isOpen, dose.outcome)),
            style: context.text.bodySmall,
          ),
        ),
        if (widget.person case final p? when widget.showPerson)
          Padding(padding: const EdgeInsets.only(top: 5), child: PersonLine(p)),
      ],
    );
    final end = Swap(
      alignment: Alignment.centerRight,
      child: dose.isOpen
          ? Padding(
              key: const ValueKey('time'),
              padding: const EdgeInsets.only(right: 6),
              child: AnimatedBuilder(
                animation: _gap,
                builder: (_, child) =>
                    Opacity(opacity: (1 - _gap.value / 36).clamp(0, 1), child: child),
                child: Text(
                  clockLabel(dose.dueAt),
                  style: numberStyle(15, weight: FontWeight.w600, color: pal.ink),
                ),
              ),
            )
          : KeyedSubtree(key: const ValueKey('undo'), child: undo),
    );
    if (context.largeLetters) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(alignment: Alignment.centerRight, heightFactor: 1, child: end),
          ),
          const SizedBox(height: 2),
          words,
        ],
      );
    }
    return Row(
      children: [
        const SizedBox(width: CapsuleSize.long + 14),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: AnimatedBuilder(
                animation: _gap,
                builder: (_, child) =>
                    Transform.translate(offset: Offset(_gap.value, 0), child: child),
                child: words,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        end,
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

  Widget _buttons(Timing timing) {
    final late = timing == Timing.late, person = widget.person;
    final who = person == null || person.isMe ? 'you' : firstWord(person.name);
    return Padding(
      key: const ValueKey('buttons'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (timing != Timing.due)
            Text(
              late
                  ? 'Did $who take it?'
                  : wholeTimes('This one is due at ${clockLabel(widget.dose.dueAt)}.'),
              style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
            ),
          AnswerButtons(
            take: switch (timing) {
              Timing.early => 'Took it early',
              Timing.due => 'Take now',
              Timing.late => 'Took it',
            },
            skip: late ? 'Skipped' : 'Skip',
            loud: widget.leads,
            onAnswer: answer,
          ),
        ],
      ),
    );
  }
}

/// Taken or skipped, side by side, or one above the other when the words are large.
class AnswerButtons extends StatelessWidget {
  const AnswerButtons({
    super.key,
    required this.take,
    required this.skip,
    required this.loud,
    required this.onAnswer,
  });

  final String take, skip;

  /// Whether this is what somebody came to the page for.
  final bool loud;
  final ValueChanged<DoseState> onAnswer;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      SmallButton(take, loud: loud, expand: true, onPressed: () => onAnswer(DoseState.taken)),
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
          person.isMe ? 'You' : firstWord(person.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelMedium!.copyWith(color: context.pal.muted),
        ),
      ),
    ],
  );
}

/// The measures of a dose's capsule.
abstract final class CapsuleSize {
  static const thick = 28.0;

  /// The proportions every capsule in the app has.
  static const long = thick * 2.3;
}

/// A capsule on its side that can be pulled open, burst, thinned out and put back together.
class DoseCapsulePainter extends CustomPainter {
  const DoseCapsulePainter({
    required this.a,
    required this.b,
    this.gap = 0,
    this.pop = 0,
    this.skipped = false,
    required this.pocket,
    required this.check,
    required this.line,
    this.faint = false,
  });

  final Color a, b;

  /// Pixels between the halves. The left one stays where it is.
  final double gap;

  /// 0 is the capsule, 1 is what is left of it.
  final double pop;
  final bool skipped;

  /// The empty place a taken capsule leaves, and the check in it.
  final Color pocket, check;

  /// The thin line a skipped one leaves.
  final Color line;

  /// Still sealed: a dose of a day that has not come.
  final bool faint;

  static const _thick = CapsuleSize.thick, _long = CapsuleSize.long;

  /// How far a kit capsule opens at a split of 1, as a share of its length.
  static const _reach = 0.42;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(0, (size.height - _thick) / 2);
    if (pop <= 0) {
      _whole(canvas, gap, faint ? 0.5 : 1);
    } else if (skipped) {
      _thinned(canvas, Motion.travel.transform(pop));
    } else {
      _pocket(canvas);
      _burst(canvas);
    }
    canvas.restore();
  }

  void _whole(Canvas canvas, double gap, double opacity) => CapsulePainter(
    a: a,
    b: b,
    split: gap / (_long * _reach),
    grains: (gap / 20).clamp(0, 1),
    opacity: opacity,
  ).paint(canvas, Size(_long + gap, _thick));

  /// Both halves swing outwards, drop and fade.
  void _burst(Canvas canvas) {
    // First they are flung open, so a quick tap also shows the capsule coming apart.
    final open = Motion.out.transform((pop / 0.24).clamp(0, 1));
    final wide = lerpDouble(gap, math.max(gap, 26), open)!;
    final fall = ((pop - 0.12) / 0.56).clamp(0.0, 1.0);
    if (fall >= 1) return;
    final fade = 1 - Curves.easeIn.transform(((fall - 0.25) / 0.75).clamp(0, 1));
    final drop = fall * fall * 40 - math.sin(fall * math.pi) * 9;
    _half(canvas, Offset(_long / 4 - fall * 12, _thick / 2 + drop), -fall * 1.1, fade, left: true);
    _half(
      canvas,
      Offset(_long * 0.75 + wide + fall * 16, _thick / 2 + drop * 0.9),
      fall * 1.3,
      fade,
      left: false,
    );
  }

  /// One half, turned round its own middle. The kit draws both at once, so the other is cut off.
  void _half(Canvas canvas, Offset middle, double angle, double opacity, {required bool left}) {
    const apart = _long * _reach, whole = _long + apart;
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(angle)
      ..translate((left ? 1 : -1) * (_long / 4 + apart / 2), 0)
      ..clipRect(
        left
            ? const Rect.fromLTRB(-whole, -_thick, 0, _thick)
            : const Rect.fromLTRB(0, -_thick, whole, _thick),
      )
      ..translate(-whole / 2, -_thick / 2);
    CapsulePainter(a: a, b: b, split: 1, opacity: opacity).paint(canvas, const Size(whole, _thick));
    canvas.restore();
  }

  void _pocket(Canvas canvas) {
    final grow = ((pop - 0.3) / 0.45).clamp(0.0, 1.0);
    if (grow <= 0) return;
    final scale = lerpDouble(0.5, 1, Motion.pop.transform(grow))!;
    const middle = Offset(_long / 2, _thick / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: middle, width: _long * scale, height: _thick * scale),
        const Radius.circular(_thick / 2),
      ),
      Paint()..color = pocket.withValues(alpha: pocket.a * grow),
    );
    const mark = Size.square(22);
    canvas
      ..save()
      ..translate(middle.dx - mark.width / 2, middle.dy - mark.height / 2);
    CheckPainter(t: ((pop - 0.46) / 0.42).clamp(0, 1), color: check).paint(canvas, mark);
    canvas.restore();
  }

  void _thinned(Canvas canvas, double t) {
    if (t < 1) {
      canvas
        ..save()
        ..translate(0, _thick / 2)
        ..scale(1, lerpDouble(1, 0.18, t)!)
        ..translate(0, -_thick / 2);
      _whole(canvas, 0, 1 - t);
      canvas.restore();
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(_long / 2, _thick / 2),
          width: lerpDouble(_long, 26, t)!,
          height: 5,
        ),
        const Radius.circular(2.5),
      ),
      Paint()..color = line.withValues(alpha: line.a * t),
    );
  }

  @override
  bool shouldRepaint(DoseCapsulePainter old) =>
      a != old.a ||
      b != old.b ||
      gap != old.gap ||
      pop != old.pop ||
      skipped != old.skipped ||
      pocket != old.pocket ||
      check != old.check ||
      line != old.line ||
      faint != old.faint;
}
