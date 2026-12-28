import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Money;

import '../theme/app_theme.dart';

/// A whole number that rolls like an odometer when it changes: up when it rises, down
/// when it falls. For counts, points and minutes. Use [RollingMoney] for prices.
class RollingNumber extends StatelessWidget {
  const RollingNumber({
    super.key,
    required this.value,
    this.style,
    this.prefix = '',
    this.suffix = '',
    this.minDigits = 1,
  });

  final int value;

  /// Laid over the surrounding text style. Defaults to a 16 px [numberStyle].
  final TextStyle? style;
  final String prefix;
  final String suffix;

  /// Fills up with zeros, so a clock can show 05. With 0, the number 0 shows nothing.
  final int minDigits;

  @override
  Widget build(BuildContext context) {
    final blank = value == 0 && minDigits == 0;
    return _Odometer(
      lead: blank ? '' : '${value < 0 ? '-' : ''}$prefix',
      figures: blank ? '' : Money.group(value.abs()).padLeft(minDigits, '0'),
      tail: blank ? '' : suffix,
      size: value.abs(),
      style: style,
    );
  }
}

/// An amount of money that rolls to its new value. For totals, prices and balances that
/// change while someone is looking.
class RollingMoney extends StatelessWidget {
  const RollingMoney({super.key, required this.value, this.style, this.compact = false});

  final Money value;

  /// Laid over the surrounding text style. Defaults to a 16 px [numberStyle].
  final TextStyle? style;

  /// The short form for tight spaces: ₹12.4K.
  final bool compact;

  static final _parts = RegExp(r'^(\D*)([\d.,]*)(.*)$');

  @override
  Widget build(BuildContext context) {
    final parts = _parts.firstMatch(compact ? value.compact : value.format())!;
    return _Odometer(
      lead: parts[1]!,
      figures: parts[2]!,
      tail: parts[3]!,
      size: value.minor.abs(),
      style: style,
    );
  }
}

/// One character of the number and what it counts. A digit's rank is its power of ten, so
/// it keeps its wheel while the number grows on its left.
typedef _Place = ({double rank, String face});

/// Draws [text] in one line. [lead], [tail] and every character of [figures] have a wheel each,
/// which turns when what stands on it changes.
class _Odometer extends StatefulWidget {
  const _Odometer({
    required this.lead,
    required this.figures,
    required this.tail,
    required this.size,
    required this.style,
  });

  final String lead;
  final String figures;
  final String tail;

  /// Decides which way to roll.
  final int size;
  final TextStyle? style;

  String get text => '$lead$figures$tail';

  List<_Place> get places {
    final point = figures.indexOf('.');
    final whole = point < 0 ? figures : figures.substring(0, point);
    var power = whole.replaceAll(',', '').length;
    return [
      if (lead.isNotEmpty) (rank: 1000, face: lead),
      for (final face in whole.split(''))
        (rank: face == ',' ? power - 0.5 : (--power).toDouble(), face: face),
      if (point >= 0)
        for (final (i, face) in figures.substring(point).split('').indexed)
          (rank: i == 0 ? -0.5 : -i.toDouble(), face: face),
      if (tail.isNotEmpty) (rank: -1000, face: tail),
    ];
  }

  @override
  State<_Odometer> createState() => _OdometerState();
}

class _OdometerState extends State<_Odometer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);

  /// Seconds of rolling so far. One clock turns every wheel.
  final _clock = ValueNotifier<double>(0);
  double _before = 0;

  /// Left to right, including those still rolling away.
  late List<_Wheel> _wheels = _still();

  List<_Wheel> _still() => [for (final place in widget.places) _Wheel(place)];

  @override
  void didUpdateWidget(_Odometer old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    if (Motion.reduced(context)) {
      _wheels = _still();
    } else {
      _roll(up: widget.size >= old.size);
    }
  }

  void _roll({required bool up}) {
    final now = _clock.value;
    final places = widget.places;
    for (final wheel in _wheels) {
      if (!places.any(wheel.fits)) wheel.roll(null, now, up: up);
    }
    for (final (order, place) in places.reversed.indexed) {
      var wheel = _wheels.where((w) => w.fits(place)).firstOrNull;
      if (wheel == null) {
        wheel = _Wheel.empty(place);
        final next = _wheels.indexWhere((w) => w.rank < place.rank);
        _wheels.insert(next < 0 ? _wheels.length : next, wheel);
      }
      wheel.roll(place.face, now, up: up, order: order);
    }
    if (_ticker.isActive) return;
    _before = now;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final now = _before + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    for (final wheel in _wheels) {
      wheel.step(now);
    }
    _wheels.removeWhere((w) => w.gone);
    if (_wheels.every((w) => w.resting)) _ticker.stop();
    _clock.value = now;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style ?? numberStyle(16));
    final glyphs = _Glyphs.of(style, MediaQuery.textScalerOf(context));
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      // An amount must never be cut short, so it shrinks when there is no room.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: CustomPaint(
          painter: _OdometerPainter(_wheels, glyphs, _clock),
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, line) => SizedBox(width: glyphs.widthOf(_wheels), child: line),
            // An invisible character gives the number the height and baseline of its text.
            child: Text('\u200B', style: style, maxLines: 1),
          ),
        ),
      ),
    );
  }
}

/// One place in the number: a wheel that turns from face to face. A comma or currency sign
/// is a wheel too, so it rolls in and out with the digits around it.
final class _Wheel {
  _Wheel(_Place place) : this._(place, place.face, 1);

  /// Out of sight, ready to roll in.
  _Wheel.empty(_Place place) : this._(place, null, 0);

  _Wheel._(this._place, String? face, double room)
    : isDigit = int.tryParse(_place.face) != null,
      room = _Sprung(room),
      _faces = {0: ?face};

  /// Most faces to pass on the way. Racing through all nine is only a flicker.
  static const _most = 3;

  final _Place _place;
  final bool isDigit;

  /// How far it has turned, in faces. 3.5 is halfway from face 3 to face 4.
  final turn = _Sprung(0);

  /// How much of its width it takes up, 0 to 1.
  final _Sprung room;

  /// What is written on each face. The others are empty.
  final Map<int, String> _faces;

  double get rank => _place.rank;
  String get mark => _place.face;
  bool get resting => turn.resting && room.resting;
  bool get gone => resting && room.end == 0;

  bool fits(_Place place) => rank == place.rank && (isDigit || _place.face == place.face);
  String? operator [](int face) => _faces[face];

  /// Turns to [to], or to an empty face when null. Units settle first and each neighbour a
  /// little later, the way a carry travels.
  void roll(String? to, double now, {required bool up, int order = 0}) {
    final at = turn.end.round();
    final from = _faces[at];
    final lag = math.min(order, 5) * 50;
    room.go(to == null ? 0 : 1, now, ms: 280 + lag, bounce: 0);
    if (from == to) return;
    final way = up ? 1 : -1;
    var steps = 1;
    if (isDigit && from != null && to != null) {
      final digit = int.parse(from);
      final apart = (int.parse(to) - digit) * way % 10;
      steps = math.min(apart, _most);
      for (var i = 1; i < steps; i++) {
        _faces[at + i * way] = '${(digit + way * (apart * i / steps).round()) % 10}';
      }
    }
    final end = at + steps * way;
    to == null ? _faces.remove(end) : _faces[end] = to;
    turn.go(end.toDouble(), now, ms: 400 + lag, bounce: to == null ? 0 : 0.2);
  }

  void step(double now) {
    turn.step(now);
    room.step(now);
    if (turn.resting) _faces.removeWhere((face, _) => face != turn.end);
  }
}

/// A value on a spring. Lighter than a controller each, as a price has up to ten wheels.
final class _Sprung {
  _Sprung(this.at) : end = at;

  double at;
  double end;
  double _speed = 0;
  double _since = 0;
  SpringSimulation? _run;

  bool get resting => _run == null;

  /// Keeps its speed, so quick changes flow into each other.
  void go(double to, double now, {required int ms, required double bounce}) {
    if (to == end) return;
    end = to;
    _since = now;
    _run = SpringSimulation(
      SpringDescription.withDurationAndBounce(
        duration: Duration(milliseconds: ms),
        bounce: bounce,
      ),
      at,
      to,
      _speed,
      snapToEnd: true,
      tolerance: const Tolerance(distance: 0.003, velocity: 0.05),
    );
  }

  void step(double now) {
    final run = _run;
    if (run == null) return;
    at = run.x(now - _since);
    _speed = run.dx(now - _since);
    if (run.isDone(now - _since)) _run = null;
  }
}

/// The characters of one text style, laid out once and shared by every number in it.
final class _Glyphs {
  _Glyphs._(this._style, this._scaler);

  factory _Glyphs.of(TextStyle style, TextScaler scaler) {
    // A style that fades between two colours is a new one every frame.
    if (_shelf.length > 30) _shelf.clear();
    return _shelf.putIfAbsent((style, scaler), () => _Glyphs._(style, scaler));
  }

  static final _shelf = <(TextStyle, TextScaler), _Glyphs>{};

  /// Steps from invisible to solid. Text cannot change its alpha once laid out, and a few
  /// ready-made shades are far cheaper than an opacity layer for every digit.
  static const shades = 6;

  final TextStyle _style;
  final TextScaler _scaler;
  final _made = <(String, int), TextPainter>{};

  TextPainter call(String face, [int shade = shades]) {
    final color = _style.color ?? Colors.black;
    return _made[(face, shade)] ??= TextPainter(
      text: TextSpan(
        text: face,
        style: _style.copyWith(color: color.withValues(alpha: color.a * shade / shades)),
      ),
      textDirection: TextDirection.ltr,
      textScaler: _scaler,
    )..layout();
  }

  /// Every digit gets the width of the widest one, so nothing shifts while it rolls.
  late final double _digit = [for (var d = 0; d < 10; d++) call('$d').width].reduce(math.max);
  late final double _size = _scaler.scale(_style.fontSize ?? 14);

  /// The middle of a digit, where the axle runs.
  late final double axle =
      call('0').computeDistanceToActualBaseline(TextBaseline.alphabetic) - _size * 0.35;

  /// From the axle to a face. A little more than half a digit, so two faces never touch.
  late final double radius = _size * 0.42;

  double roomFor(_Wheel wheel) =>
      (wheel.isDigit ? _digit : call(wheel.mark).width) * wheel.room.at.clamp(0.0, 1.0);

  double widthOf(List<_Wheel> wheels) => wheels.fold(0, (sum, w) => sum + roomFor(w));
}

/// Draws each wheel as a turning block, a quarter turn from one face to the next.
class _OdometerPainter extends CustomPainter {
  _OdometerPainter(this.wheels, this.glyphs, Listenable clock) : super(repaint: clock);

  final List<_Wheel> wheels;
  final _Glyphs glyphs;

  @override
  void paint(Canvas canvas, Size size) {
    var left = 0.0;
    for (final wheel in wheels) {
      final width = glyphs.roomFor(wheel);
      final front = wheel.turn.at.floor();
      for (final i in [front, front + 1]) {
        final face = wheel[i];
        final angle = (i - wheel.turn.at) * math.pi / 2;
        // A face flattens and fades as it turns away, so nothing needs to be clipped. A wheel
        // that is making room, or giving it up, shrinks as a whole.
        final height = math.cos(angle);
        final part = wheel.room.at.clamp(0.0, 1.0);
        final shade = ((height - 0.2) / 0.55 * part * _Glyphs.shades).round();
        if (face == null || shade <= 0) continue;
        final glyph = glyphs(face, math.min(shade, _Glyphs.shades));
        canvas
          ..save()
          ..translate(left + width / 2, glyphs.axle + glyphs.radius * math.sin(angle))
          ..scale(part, part * height);
        glyph.paint(canvas, Offset(-glyph.width / 2, -glyphs.axle));
        canvas.restore();
      }
      left += width;
    }
  }

  @override
  bool shouldRepaint(_OdometerPainter old) => wheels != old.wheels || glyphs != old.glyphs;
}
