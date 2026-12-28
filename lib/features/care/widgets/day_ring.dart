import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A place in a [DayRing]: one dose, in the colours of its medicine. `isSet` says whether there is
/// a reminder for it. Without one the place is empty.
typedef DaySeat = ({String id, (Color, Color) halves, bool isSet});

/// Everything somebody takes in a day, as a ring of capsules in the order in which they are due.
///
/// What is set already pours in as the ring comes into sight. A place that is set later has had
/// its capsule thrown in: it clicks into place, and the last one sends a ripple round the ring.
/// When the order changes, the capsules run round to their new places.
class DayRing extends StatefulWidget {
  const DayRing({
    super.key,
    required this.seats,
    required this.size,
    required this.words,
    this.center,
  });

  /// The earliest dose of the day first.
  final List<DaySeat> seats;
  final double size;

  /// Read aloud instead of the picture.
  final String words;
  final Widget? center;

  @override
  State<DayRing> createState() => DayRingState();
}

/// What a place shows: nothing, a capsule that poured in as the ring came into sight, one that was
/// thrown in, or one that runs empty because its reminder is gone.
enum _How { empty, poured, dropped, drained }

/// What happened last to a place, and in which second.
typedef _Change = ({_How how, double at});

/// One capsule on its way to another place in the ring.
typedef _Move = ({double from, double to, double at});

/// Moves the capsules of a [DayRing]. A page that throws one in asks it through a [GlobalKey] where
/// the seat is, with [placeOf], and how [thick] the capsules are.
class DayRingState extends State<DayRing> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);

  /// Seconds since the ring was first on show, while something in it moves.
  final _now = ValueNotifier<double>(0);

  /// The seconds that earlier runs of [_ticker] lasted, and the second at which it may stop.
  double _before = 0, _until = 0;

  /// The second in which the last empty place was taken. Infinity until then.
  double _closed = double.infinity;

  late RingShape _shape = RingShape(widget.size, widget.seats.length);
  final _changes = <String, _Change>{};
  final _moves = <String, _Move>{};
  bool _started = false;

  /// How many seconds a capsule takes to pour in, to move to another place, to stretch into its
  /// own, and to come to rest.
  static const _pouring = 0.4, _moving = 0.5, _stretching = 0.16, _settling = 0.9;

  /// How thick its capsules are.
  double get thick => _shape.thick;

  /// Where the middle of the seat with this [id] is on the screen, and which way the ring runs
  /// there. Null while the ring is not on show.
  (Offset, double)? placeOf(String id) {
    final i = widget.seats.indexWhere((seat) => seat.id == id);
    final box = context.findRenderObject();
    if (i < 0 || box is! RenderBox || !box.attached || !box.hasSize) return null;
    return (box.localToGlobal(_shape.heart(i)), _shape.start(i) + _shape.sweep / 2 + math.pi / 2);
  }

  void _tick(Duration passed) {
    _now.value = _before + passed.inMicroseconds / 1e6;
    if (_now.value < _until) return;
    _ticker.stop();
    _before = _now.value;
  }

  void _run(double seconds) {
    _until = math.max(_until, _now.value + seconds);
    if (!_ticker.isActive) _ticker.start().ignore();
  }

  double _place(String id) => switch (_moves[id]) {
    null => 0,
    final m => lerpDouble(
      m.from,
      m.to,
      Motion.travel.transform(((_now.value - m.at) / _moving).clamp(0, 1)),
    )!,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _follow(first: true);
  }

  @override
  void didUpdateWidget(DayRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final other = oldWidget.seats.length != widget.seats.length;
    if (other || oldWidget.size != widget.size) {
      _shape = RingShape(widget.size, widget.seats.length);
    }
    if (!listEquals(oldWidget.seats, widget.seats)) _follow(first: other);
  }

  /// Starts everything that is different now. With another number of places, or the [first] time,
  /// everybody is in place at once.
  void _follow({bool first = false}) {
    final still = Motion.reduced(context), now = _now.value;
    var poured = 0, dropped = false;
    for (final (i, seat) in widget.seats.indexed) {
      final before = _changes[seat.id]?.how, id = seat.id;
      final had = before == _How.poured || before == _How.dropped;
      if (still) {
        _changes[id] = (how: seat.isSet ? _How.dropped : _How.empty, at: now - 9);
      } else if (before == null) {
        _changes[id] = seat.isSet
            ? (how: _How.poured, at: now + 0.1 + 0.07 * poured++)
            : (how: _How.empty, at: now);
      } else if (seat.isSet != had) {
        dropped = seat.isSet;
        _changes[id] = (how: seat.isSet ? _How.dropped : _How.drained, at: now);
      }
      final from = first || still || before == null ? i.toDouble() : _place(id);
      _moves[id] = (from: from, to: i.toDouble(), at: now);
    }
    _closed = dropped && widget.seats.every((s) => s.isSet) ? now : double.infinity;
    if (still) {
      // Painted once more, as it is now.
      _now.value += 0.001;
    } else {
      _run(_pouring + _settling + 0.07 * poured);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: widget.words,
    child: SizedBox.square(
      dimension: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _DayPainter(this, widget.seats, _shape, context.pal),
            ),
          ),
          if (widget.center case final center?)
            SizedBox.square(
              dimension: _shape.hole * 1.45,
              child: ExcludeSemantics(child: Center(child: center)),
            ),
        ],
      ),
    ),
  );
}

class _DayPainter extends CustomPainter {
  _DayPainter(this.ring, this.seats, this.shape, this.pal) : super(repaint: ring._now);

  final DayRingState ring;
  final List<DaySeat> seats;
  final RingShape shape;
  final Pal pal;

  /// Moves at once, and still has speed when it reaches the end. That is what clicks.
  static const _flow = Cubic(0.35, 0.3, 0.6, 0.78);

  /// The small jump of a capsule clicking shut, [seconds] after it did.
  static double _click(double seconds) =>
      seconds <= 0 ? 0 : math.sin(seconds * 16) * math.exp(-seconds * 8);

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, seat) in seats.indexed) {
      canvas
        ..save()
        ..translate(shape.middle.dx, shape.middle.dy)
        ..rotate((ring._place(seat.id) - i) * shape.span)
        ..translate(-shape.middle.dx, -shape.middle.dy);
      _seat(canvas, i, seat.halves, ring._changes[seat.id]!);
      canvas.restore();
    }
  }

  void _seat(Canvas canvas, int i, (Color, Color) halves, _Change change) {
    final now = ring._now.value, s = now - change.at;
    final flown = _flow.transform((s / DayRingState._pouring).clamp(0, 1));
    final full = switch (change.how) {
      _How.empty => 0.0,
      _How.poured => flown,
      _How.dropped => 1.0,
      _How.drained => 1 - flown,
    };
    final fell = change.how == _How.dropped;
    // What is thrown in has the usual length. In a ring of few it stretches to fill its place.
    final least = math.min(1.0, shape.thick * 2.3 / (shape.sweep * shape.radius));
    final reach = fell
        ? lerpDouble(least, 1, Motion.out.transform((s / DayRingState._stretching).clamp(0, 1)))!
        : 1.0;
    if (full < 1 || reach < 1) {
      canvas.drawPath(shape.capsules[i], Paint()..color = pal.track);
    }
    if (full <= 0) return;
    shape.paintCapsule(
      canvas,
      i,
      halves: halves,
      full: full,
      at: now,
      since: s - (fell ? DayRingState._stretching : DayRingState._pouring),
      jump:
          (fell ? _click(s) : 0) +
          _click(now - ring._closed - 0.14 - 0.24 * i / seats.length) * 0.8,
      reach: reach,
    );
    if (fell) _sparks(canvas, i, halves, s / 0.5);
  }

  static final _specks = [
    for (var i = 0, r = math.Random(7); i < 8; i++)
      (
        along: (i + 0.5) / 8 * 2 - 1 + (r.nextDouble() - 0.5) * 0.2,
        far: 0.6 + r.nextDouble() * 0.7,
        size: 0.1 + r.nextDouble() * 0.07,
      ),
  ];

  /// A few specks fly off a capsule that has just clicked into place.
  void _sparks(Canvas canvas, int i, (Color, Color) halves, double t) {
    if (t <= 0 || t >= 1) return;
    final out = Motion.out.transform(t), mid = shape.start(i) + shape.sweep / 2;
    for (final (k, speck) in _specks.indexed) {
      canvas.drawCircle(
        shape.middle +
            Offset.fromDirection(
              mid + speck.along * math.min(shape.sweep / 2, 0.7),
              shape.radius + shape.thick * (0.5 + out * speck.far),
            ),
        shape.thick * speck.size * (1 - t),
        Paint()..color = k.isEven ? halves.$1 : halves.$2,
      );
    }
  }

  @override
  bool shouldRepaint(_DayPainter old) =>
      !listEquals(seats, old.seats) || shape != old.shape || pal != old.pal;
}
