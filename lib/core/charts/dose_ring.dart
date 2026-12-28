import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import '../widgets/capsule.dart' show CheckPainter;
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import 'chart_base.dart';

export 'chart_base.dart' show DayDoses;

/// The small jump of a capsule clicking shut, [seconds] after it did. Peaks near 0.5.
double _click(double seconds) => seconds <= 0 ? 0 : math.sin(seconds * 16) * math.exp(-seconds * 8);

/// The clock behind [DoseRing] and [WeekStrip] runs for one [Motion.scene] and counts in
/// seconds, so every part can place itself on it.
extension on AnimationController {
  double get seconds => value * Motion.scene.inMilliseconds / 1000;
}

/// Today's medicines as a ring of capsules, one for each dose.
///
/// Taking a dose pours colour into the next capsule until it clicks shut; the last one
/// sends a ripple round the ring. Taking one back drains it. Skipped doses thin out to a
/// line at the end of the ring, so the others keep their places. All it needs for that are
/// new numbers.
///
/// ```dart
/// DoseRing(taken: 2, skipped: 0, total: 4)
/// ```
class DoseRing extends StatefulWidget {
  const DoseRing({
    super.key,
    required this.taken,
    required this.skipped,
    required this.total,
    this.size = 176,
    this.center,
  });

  final int taken;
  final int skipped;

  /// All doses due today. Zero means nothing to take.
  final int total;
  final double size;

  /// Replaces the count in the middle.
  final Widget? center;

  @override
  State<DoseRing> createState() => _DoseRingState();
}

class _DoseRingState extends State<DoseRing> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: Motion.scene)..addListener(_watch);
  late _Pour _pour;
  late RingShape _shape = RingShape(widget.size, _doses);

  /// What the middle says. Counts up as a dose lands, not as it is tapped.
  late int _count = widget.taken;
  bool _started = false;
  bool _landed = false;

  int get _doses => math.max(0, math.max(widget.total, widget.taken + widget.skipped));
  bool get _all => _doses > 0 && widget.taken >= _doses;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play(first: true);
  }

  @override
  void didUpdateWidget(DoseRing old) {
    super.didUpdateWidget(old);
    final resized = old.size != widget.size, cut = _shape.count != _doses;
    if (resized || cut) _shape = RingShape(widget.size, _doses);
    if (cut || old.taken != widget.taken || old.skipped != widget.skipped) _play(first: cut);
  }

  void _play({required bool first}) {
    final now = _clock.seconds;
    _pour = _Pour(
      count: _doses,
      from: first ? 0 : _pour.level(now),
      to: math.max(0, widget.taken).toDouble(),
      thinFrom: first ? 0 : _pour.thin(now),
      thinTo: math.max(0, widget.skipped).toDouble(),
      quiet: first,
    );
    _landed = false;
    if (first || _pour.to <= _pour.from) _count = widget.taken;
    if (Motion.reduced(context)) {
      _clock.value = 1;
      _watch();
    } else {
      _clock.forward(from: 0);
    }
  }

  /// The count changes, and the phone clicks, at the moment the capsule does.
  void _watch() {
    if (_landed || _pour.quiet || _pour.to <= _pour.from) return;
    if (_clock.seconds < _pour.landing(widget.taken - 1)) return;
    _landed = true;
    _all ? Haptics.success() : Haptics.snap();
    if (_count != widget.taken) setState(() => _count = widget.taken);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  String get _words => switch (_doses) {
    0 => 'No doses due',
    final n => [
      '${widget.taken} of $n ${n == 1 ? 'dose' : 'doses'} taken',
      if (widget.skipped > 0) '${widget.skipped} skipped',
    ].join(', '),
  };

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: _words,
    child: SizedBox.square(
      dimension: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _DosePainter(shape: _shape, pour: _pour, clock: _clock, pal: context.pal),
            ),
          ),
          SizedBox.square(
            dimension: _shape.hole * 1.45,
            child:
                widget.center ??
                ExcludeSemantics(
                  child: Center(
                    child: _Tally(
                      taken: _count,
                      doses: _doses,
                      roomy: widget.size >= 110,
                      check: _check,
                      clock: _clock,
                    ),
                  ),
                ),
          ),
        ],
      ),
    ),
  );

  /// How much of the check is drawn. It follows the ripple, and stays whole while it
  /// leaves because a dose was taken back.
  double _check() => _pour.to < _pour.count
      ? 1
      : ((_clock.seconds - _pour.landing(_doses - 1) - 0.1) / 0.28).clamp(0.0, 1.0);
}

/// The count in the middle of a [DoseRing], or a check once everything is taken.
class _Tally extends StatelessWidget {
  const _Tally({
    required this.taken,
    required this.doses,
    required this.roomy,
    required this.check,
    required this.clock,
  });

  final int taken, doses;

  /// Whether there is space for words under the number.
  final bool roomy;
  final double Function() check;
  final Listenable clock;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final all = doses > 0 && taken >= doses;
    final words = switch (doses) {
      0 => 'Nothing due',
      _ when all => 'All taken',
      _ => 'of $doses taken',
    };
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (doses > 0)
            Swap(
              child: all
                  ? AnimatedBuilder(
                      key: const ValueKey('all'),
                      animation: clock,
                      builder: (context, _) => CustomPaint(
                        size: Size.square(roomy ? 48 : 36),
                        painter: CheckPainter(t: check(), color: pal.primaryText),
                      ),
                    )
                  : Text(
                      roomy ? '$taken' : '$taken/$doses',
                      key: ValueKey(taken),
                      style: numberStyle(roomy ? 44 : 22, color: pal.ink),
                    ),
            ),
          if (roomy)
            Swap(
              child: Text(words, key: ValueKey(words), style: context.text.bodySmall),
            ),
        ],
      ),
    );
  }
}

/// One run of the ring: how far the liquid is and when each capsule clicks shut. Levels
/// count in doses, so 1.5 is one full capsule and one half full.
@immutable
final class _Pour {
  const _Pour({
    required this.count,
    required this.from,
    required this.to,
    required this.thinFrom,
    required this.thinTo,
    required this.quiet,
  });

  final int count;
  final double from, to;

  /// Skipped doses, counted from the end of the ring.
  final double thinFrom, thinTo;

  /// The first time round. No sparks, no haptics.
  final bool quiet;

  /// Seconds the liquid takes.
  double get _length => quiet ? 0.52 : (to > from ? 0.46 : 0.32);

  /// Moves at once, and still has speed when it reaches the end. That is what clicks.
  static const _flow = Cubic(0.35, 0.3, 0.6, 0.78);

  double level(double s) => lerpDouble(from, to, _flow.transform((s / _length).clamp(0, 1)))!;
  double thin(double s) =>
      lerpDouble(thinFrom, thinTo, Motion.out.transform((s / 0.4).clamp(0, 1)))!;

  /// When dose [i] is full, in seconds. Never, when this run does not fill it.
  double landing(int i) {
    if (to < i + 1 || from >= i + 1) return from >= i + 1 && to >= i + 1 ? -9 : 99;
    var low = 0.0, high = _length;
    // The curve only rises, so halving finds the moment. Close enough is one frame.
    while (high - low > 0.004) {
      final middle = (low + high) / 2;
      level(middle) >= i + 1 - 0.004 ? high = middle : low = middle;
    }
    return high;
  }

  /// How far dose [i] is from its resting size at [s].
  double jump(int i, double s) {
    final own = _click(s - landing(i));
    if (count < 2 || to < count || from >= count) return own;
    return own + _click(s - landing(count - 1) - 0.1 - 0.22 * i / count) * 0.8;
  }

  @override
  bool operator ==(Object other) =>
      other is _Pour &&
      other.count == count &&
      other.from == from &&
      other.to == to &&
      other.thinFrom == thinFrom &&
      other.thinTo == thinTo &&
      other.quiet == quiet;

  @override
  int get hashCode => Object.hash(count, from, to, thinFrom, thinTo, quiet);
}

/// The capsules of a ring such as [DoseRing], bent round its middle and counted clockwise from
/// the top. Worked out once for its size and their number.
final class RingShape {
  RingShape(this.size, this.count) : middle = Offset(size / 2, size / 2) {
    final edge = size / 2 - math.max(3, size * 0.03);
    final least = math.max(1, count);
    // Many doses make thinner capsules, so each still reads as one.
    thick = math.min(size * 0.135, math.pi * 2 * edge * 0.86 / least * 0.62);
    radius = edge - thick / 2;
    final gap = (count == 1 ? thick * 0.5 : math.max(2.5, thick * 0.17)) / radius;
    span = math.pi * 2 / least;
    sweep = span - gap;
    first = -math.pi / 2 + gap / 2;
  }

  final double size;
  final int count;
  final Offset middle;

  /// In pixels: how thick a capsule is, and how far its middle line is from [middle]. In radians:
  /// how far apart two capsules start, how long one is, and where the first one starts.
  late final double thick, radius, span, sweep, first;
  late final List<Path> capsules = [for (var i = 0; i < count; i++) _bend(i, thick)];
  late final List<Path> _shines = [for (var i = 0; i < count; i++) _shine(i)];

  /// Everything but the ring moved towards the light: what is left of a capsule after
  /// clipping is its soft underside.
  late final Path _under = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Rect.fromCircle(center: middle, radius: size))
    ..addOval(Rect.fromCircle(center: _lit(0.18), radius: radius + thick / 2))
    ..addOval(Rect.fromCircle(center: _lit(0.18), radius: radius - thick / 2));

  /// The radius of the free room inside the ring.
  double get hole => radius - thick / 2;

  /// The angle at which capsule [i] starts, in radians.
  double start(int i) => first + span * i;

  /// The middle of capsule [i].
  Offset heart(int i) => middle + Offset.fromDirection(start(i) + sweep / 2, radius);

  /// Where the colour pours into capsule [i].
  Offset mouth(int i) =>
      middle +
      Offset.fromDirection(-math.pi / 2 + math.pi * 2 * (i + 0.22) / math.max(1, count), radius);

  static const _light = -math.pi * 3 / 4;

  Offset _lit(double share) => middle + Offset.fromDirection(_light, thick * share);

  Path _bend(int i, double thick) =>
      bentCapsule(middle, radius: radius, thick: thick, start: start(i), sweep: sweep);

  /// A [share] of capsule [i], on both sides of its middle.
  Path _short(int i, double share) => bentCapsule(
    middle,
    radius: radius,
    thick: thick,
    start: start(i) + sweep * (1 - share) / 2,
    sweep: sweep * share,
  );

  /// The bright line that runs along the side of each capsule facing the light.
  Path _shine(int i) {
    final inset = thick * 0.42 / radius;
    final from = start(i) + inset, long = sweep - inset * 2;
    if (long <= 0) return Path();
    final steps = math.max(2, (long * radius / 5).ceil());
    return Path()..addPolygon([
      for (var k = 0; k <= steps; k++)
        () {
          final angle = from + long * k / steps;
          return middle +
              Offset.fromDirection(angle, radius + thick * 0.27 * math.cos(angle - _light));
        }(),
    ], false);
  }

  /// A skipped dose on its way from capsule to thin line.
  Path thinned(int i, double t) => _bend(i, lerpDouble(thick, math.max(3, thick * 0.2), t)!);

  /// The part of the ring between two angles, a little wider than the capsules it is
  /// clipped to. [wave] and [bulge] bend its far edge like the front of a liquid.
  Path slice(double from, double to, {double wave = 0, double bulge = 0}) {
    final outer = radius + thick / 2 + 2, inner = radius - thick / 2 - 2;
    final along = Offset.fromDirection(to), forward = Offset(-along.dy, along.dx);
    final a = middle + along * lerpDouble(outer, inner, 0.33)! + forward * (bulge + wave);
    final b = middle + along * lerpDouble(outer, inner, 0.67)! + forward * (bulge - wave);
    final end = middle + along * inner;
    return Path()
      ..arcTo(Rect.fromCircle(center: middle, radius: outer), from, to - from, true)
      ..cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy)
      ..arcTo(Rect.fromCircle(center: middle, radius: inner), to, from - to, false)
      ..close();
  }

  /// Draws capsule [i] with [full] of it poured in, first one half in its colour, then the other.
  /// [at] is the time in seconds, which sways the liquid while it runs. Once it is full, [since] is
  /// how many seconds ago it clicked shut, and [jump] how far it is from its resting size. One that
  /// is still stretching into its place has [reach] of its length.
  void paintCapsule(
    Canvas canvas,
    int i, {
    required (Color, Color) halves,
    double full = 1,
    double at = 0,
    double since = 1,
    double jump = 0,
    double reach = 1,
  }) {
    final from = start(i), heart = this.heart(i);
    canvas.save();
    if (jump.abs() > 0.002) {
      canvas
        ..translate(heart.dx, heart.dy)
        ..scale(1 + jump * 0.2)
        ..translate(-heart.dx, -heart.dy);
    }
    canvas
      ..save()
      ..clipPath(reach < 1 ? _short(i, reach) : capsules[i]);
    // Slack while it moves, flat again as it settles.
    final slack = full < 1 ? math.sin(full * math.pi) : 0.0;
    final wave = math.sin(at * 17) * thick * 0.42 * slack;
    final bulge = thick * 0.2 * slack;
    final front = from + sweep * full, seam = from + sweep / 2;
    // The first half pours in, then the second.
    canvas.drawPath(
      full <= 0.5 ? slice(from, front, wave: wave, bulge: bulge) : slice(from, seam),
      Paint()..color = halves.$1,
    );
    if (full > 0.5) {
      canvas.drawPath(slice(seam, front, wave: wave, bulge: bulge), Paint()..color = halves.$2);
    }
    if (full >= 1) {
      canvas.drawPath(_under, Paint()..color = Colors.black.withValues(alpha: 0.1));
    }
    canvas.restore();
    // The shine comes on as the capsule clicks shut.
    final shine = full < 1 ? 0.0 : (since / 0.2).clamp(0.0, 1.0);
    if (shine > 0) {
      canvas.drawPath(
        _shines[i],
        Paint()
          ..color = Colors.white.withValues(alpha: 0.42 * shine)
          ..style = PaintingStyle.stroke
          ..strokeWidth = thick * 0.1
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }
}

class _DosePainter extends CustomPainter {
  _DosePainter({required this.shape, required this.pour, required this.clock, required this.pal})
    : super(repaint: clock);

  final RingShape shape;
  final _Pour pour;
  final AnimationController clock;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final s = clock.seconds;
    if (shape.count == 0) {
      canvas.drawCircle(
        shape.middle,
        shape.radius,
        Paint()
          ..color = pal.line
          ..style = PaintingStyle.stroke
          ..strokeWidth = shape.thick * 0.4,
      );
      return;
    }
    final level = pour.level(s), thin = pour.thin(s);
    for (var i = 0; i < shape.count; i++) {
      final full = (level - i).clamp(0.0, 1.0);
      final gone = (thin - (shape.count - 1 - i)).clamp(0.0, 1.0) * (1 - full);
      if (full < 1) {
        canvas.drawPath(
          gone == 0 ? shape.capsules[i] : shape.thinned(i, gone),
          Paint()..color = Color.lerp(pal.track, pal.past, gone)!,
        );
      }
      if (full > 0) {
        shape.paintCapsule(
          canvas,
          i,
          halves: (pal.primary, pal.accent),
          full: full,
          at: s,
          since: s - pour.landing(i),
          jump: pour.jump(i, s),
        );
      }
    }
    if (!pour.quiet && pour.to > pour.from) _sparks(canvas, s);
  }

  static final _specks = [
    for (var i = 0, r = math.Random(7); i < 8; i++)
      (
        along: (i + 0.5) / 8 * 2 - 1 + (r.nextDouble() - 0.5) * 0.2,
        far: 0.6 + r.nextDouble() * 0.7,
        size: 0.1 + r.nextDouble() * 0.07,
      ),
  ];

  /// A few specks fly off the capsule that has clicked shut.
  void _sparks(Canvas canvas, double s) {
    final i = pour.to.round() - 1;
    if (i < 0 || i >= shape.count) return;
    final t = (s - pour.landing(i)) / 0.5;
    if (t <= 0 || t >= 1) return;
    final out = Motion.out.transform(t), mid = shape.start(i) + shape.sweep / 2;
    for (final (k, speck) in _specks.indexed) {
      final angle = mid + speck.along * math.min(shape.sweep / 2, 0.7);
      canvas.drawCircle(
        shape.middle +
            Offset.fromDirection(angle, shape.radius + shape.thick * (0.5 + out * speck.far)),
        shape.thick * speck.size * (1 - t),
        Paint()..color = k.isEven ? pal.primary : pal.accent,
      );
    }
  }

  @override
  bool shouldRepaint(_DosePainter old) => shape != old.shape || pour != old.pour || pal != old.pal;
}

/// Seven days as seven small capsules, filled by how much was taken. A day with every
/// dose taken gets both colours. Sits above a day's list of reminders to move between
/// days.
///
/// ```dart
/// WeekStrip(
///   days: week,
///   selected: day,
///   onPick: (day) => setState(() => this.day = day),
/// )
/// ```
class WeekStrip extends StatefulWidget {
  const WeekStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.onPick,
    this.today,
  });

  /// Oldest first, usually Monday to Sunday.
  final List<DayDoses> days;
  final DateTime selected;
  final ValueChanged<DateTime> onPick;

  /// Later days stay quiet. Defaults to today's date.
  final DateTime? today;

  @override
  State<WeekStrip> createState() => _WeekStripState();
}

class _WeekStripState extends State<WeekStrip> with TickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: Motion.scene);

  // Both ends of the marker, measured in days.
  late final _left = AnimationController.unbounded(vsync: this, value: _index.toDouble());
  late final _right = AnimationController.unbounded(vsync: this, value: _index.toDouble());
  List<double> _from = const [];
  bool _started = false;

  static final _front = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 260),
    bounce: 0.12,
  );
  static final _tail = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 440),
    bounce: 0.24,
  );
  static final _short = DateFormat.E();

  static DateTime _date(DateTime day) => DateTime(day.year, day.month, day.day);

  /// Which day is selected, or -1 when it is in another week.
  int get _index => widget.days.indexWhere((d) => _date(d.day) == _date(widget.selected));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(WeekStrip old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.days, widget.days)) {
      _from = [for (var i = 0; i < old.days.length; i++) _level(i, old.days[i].share)];
      _play();
    }
    final to = _index.toDouble();
    if (old.selected == widget.selected || to < 0) return;
    if (Motion.reduced(context) || _right.value < 0) {
      _left.value = _right.value = to;
      return;
    }
    final onward = to > _right.value;
    springTo(_left, to, onward ? _tail : _front);
    springTo(_right, to, onward ? _front : _tail);
  }

  void _play() => Motion.reduced(context) ? _clock.value = 1 : _clock.forward(from: 0);

  /// The first time, days fill one after another.
  double _wait(int i) => _from.isEmpty ? 0.04 * math.min(i, 8) : 0;

  /// Seconds since day [i] began to change.
  double _since(int i) => math.max(0, _clock.seconds - _wait(i));

  double _level(int i, double to) {
    final t = (_since(i) / 0.5).clamp(0.0, 1.0);
    return lerpDouble(i < _from.length ? _from[i] : 0, to, Motion.out.transform(t))!;
  }

  @override
  void dispose() {
    _clock.dispose();
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final today = _date(widget.today ?? DateTime.now());
    final scaler = MediaQuery.textScalerOf(context);
    final small = context.text.labelSmall!.copyWith(fontWeight: FontWeight.w500);
    final number = numberStyle(14, weight: FontWeight.w500);
    // Names and numbers each shrink together, so the capsules stay on one line.
    final names = [for (final day in widget.days) _short.format(day.day)];
    final nameWidth = widestOf(names, small, scaler);
    final numberWidth = widestOf(
      const ['28'],
      number.copyWith(fontWeight: FontWeight.w700),
      scaler,
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: _HoldPainter(
          left: _left,
          right: _right,
          count: widget.days.length,
          color: pal.soft,
        ),
        child: Row(
          children: [
            for (final (i, day) in widget.days.indexed)
              Expanded(
                child: () {
                  final on = i == _index, ahead = _date(day.day).isAfter(today);
                  final moves = i >= _from.length || _from[i] != day.share;
                  return Pressable(
                    onTap: () {
                      if (!on) Haptics.tick();
                      widget.onPick(day.day);
                    },
                    label: day.spokenOn(today),
                    selected: on,
                    haptic: false,
                    depth: 0.92,
                    shape: const StadiumBorder(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 7,
                        children: [
                          EvenLabel(
                            names[i],
                            width: nameWidth,
                            style: small.copyWith(color: on ? pal.onSoft : pal.muted),
                          ),
                          CustomPaint(
                            size: const Size(26, 52),
                            painter: _DayPainter(
                              level: () => _level(i, day.share),
                              // A day that was full already stays still.
                              since: () => moves ? _since(i) - 0.3 : 9,
                              slack: () =>
                                  moves ? math.sin(_since(i) * 15) * math.exp(-_since(i) * 4) : 0,
                              held: () => (1 - ((_left.value + _right.value) / 2 - i).abs()).clamp(
                                0.0,
                                1.0,
                              ),
                              due: day.total > 0,
                              done: day.isDone,
                              ahead: ahead,
                              pal: pal,
                              moves: Listenable.merge([_clock, _left, _right]),
                            ),
                          ),
                          EvenLabel(
                            '${day.day.day}',
                            width: numberWidth,
                            style: number.copyWith(
                              fontWeight: _date(day.day) == today ? FontWeight.w700 : null,
                              color: on
                                  ? pal.onSoft
                                  : _date(day.day) == today
                                  ? pal.ink
                                  : pal.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }(),
              ),
          ],
        ),
      ),
    );
  }
}

/// The soft shape behind the selected day. Its front hurries ahead and its tail follows.
class _HoldPainter extends CustomPainter {
  _HoldPainter({required this.left, required this.right, required this.count, required this.color})
    : super(repaint: Listenable.merge([left, right]));

  final Animation<double> left, right;
  final int count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 0 || right.value < -0.5) return;
    final slot = size.width / count, wide = math.min(slot - 2, 56.0);
    final a = (left.value + 0.5) * slot - wide / 2, b = (right.value + 0.5) * slot + wide / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(math.min(a, b - wide * 0.8), 0, b, size.height),
        Radius.circular(wide / 2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_HoldPainter old) => count != old.count || color != old.color;
}

/// One day of a [WeekStrip]: a standing capsule and the level inside it.
class _DayPainter extends CustomPainter {
  _DayPainter({
    required this.level,
    required this.since,
    required this.slack,
    required this.held,
    required this.due,
    required this.done,
    required this.ahead,
    required this.pal,
    required Listenable moves,
  }) : super(repaint: moves);

  final double Function() level;

  /// Seconds since a full day clicked shut.
  final double Function() since;

  /// How far the liquid leans, -1 to 1.
  final double Function() slack;

  /// How much of the marker is behind it, 0 to 1.
  final double Function() held;
  final bool due, done, ahead;
  final Pal pal;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size, r = size.width / 2;
    if (!due) {
      // Nothing due is a small resting pill, not an empty capsule.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: box.center, width: r, height: 5),
          const Radius.circular(2.5),
        ),
        Paint()..color = pal.past,
      );
      return;
    }
    final now = level(), after = done ? since() : 0.0;
    final jump = done ? _click(after) : 0.0;
    final shape = RRect.fromRectAndRadius(box, Radius.circular(r));
    canvas.save();
    if (jump.abs() > 0.002) {
      canvas
        ..translate(r, box.center.dy)
        ..scale(1 + jump * 0.2)
        ..translate(-r, -box.center.dy);
    }
    // On the marker the empty part takes the card's colour, or it would melt into it.
    final empty = Color.lerp(
      ahead ? Color.lerp(pal.track, pal.surface, 0.5) : pal.track,
      pal.surface,
      held(),
    )!;
    final cap = Motion.out.transform((after / 0.3).clamp(0, 1)), seam = box.center.dy * cap;
    if (now < 1) canvas.drawRRect(shape, Paint()..color = empty);
    if (now > 0) {
      final top = box.bottom - box.height * now, lean = now < 1 ? slack() * 4 : 0.0;
      // Each colour covers only its own part, so none shows at the other's edge.
      final high = math.max(top + lean, seam), low = math.max(top - lean, seam);
      canvas
        ..save()
        ..clipRRect(shape)
        ..drawPath(
          Path()
            ..moveTo(0, high)
            ..cubicTo(r * 0.7, low, r * 1.3, high, size.width, low)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height)
            ..close(),
          Paint()..color = pal.primary,
        );
      if (cap > 0) {
        canvas
          ..drawRect(Rect.fromLTRB(0, 0, size.width, seam), Paint()..color = pal.accent)
          ..drawRect(
            Rect.fromLTRB(size.width - r * 0.36, 0, size.width, size.height),
            Paint()..color = Colors.black.withValues(alpha: 0.1 * cap),
          );
      }
      canvas.restore();
      if (cap > 0) {
        canvas.drawLine(
          Offset(r * 0.46, r * 0.72),
          Offset(r * 0.46, size.height - r * 0.72),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.42 * cap)
            ..strokeWidth = r * 0.2
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    canvas.restore();
  }

  // Reads the level as it is now, so a rebuilt day always needs a fresh look.
  @override
  bool shouldRepaint(_DayPainter old) => true;
}
