import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import '../widgets/toast.dart';
import 'spot_art.dart';

/// The neighbourhood pharmacy, with [name] on its sign. Shows customers at a glance
/// whether the shop is open. For the shopkeeper's own switch use [ShopShutter].
///
/// Changing [open] between 0 and 1 rolls the shutter there with its own weight: it is
/// pulled up in one go, or drops and bounces once. Small steps are followed exactly, so
/// it can also be driven by a scroll position.
class ShopFront extends StatefulWidget {
  const ShopFront({
    super.key,
    required this.open,
    required this.name,
    this.height = 240,
    this.onTap,
  });

  /// 0 is shut, 1 is open.
  final double open;
  final String name;

  /// It takes the width it is given, up to 1.7 times this.
  final double height;
  final VoidCallback? onTap;

  @override
  State<ShopFront> createState() => _ShopFrontState();
}

class _ShopFrontState extends State<ShopFront> with TickerProviderStateMixin {
  late final _works = _Works(this, widget.open);

  @override
  void didUpdateWidget(ShopFront old) {
    super.didUpdateWidget(old);
    if (old.open == widget.open) return;
    _works.still = Motion.reduced(context);
    (widget.open - _works.roll.value).abs() < 0.12
        ? _works.pull(widget.open)
        : _works.send(widget.open);
  }

  @override
  void dispose() {
    _works.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = '${widget.name}, ${widget.open >= 0.5 ? 'open' : 'closed'}';
    final view = _ShopView(works: _works, name: widget.name, height: widget.height);
    return widget.onTap == null
        ? Semantics(image: true, label: label, child: view)
        : Pressable(onTap: widget.onTap, depth: 0.98, label: label, child: view);
  }
}

/// How the shopkeeper opens and closes the shop: pull the shutter up or down, or tap its
/// handle. The state changes when the shutter lands. If [onChanged] throws, the shutter
/// goes back and the reason is shown.
///
/// To a screen reader it is a switch.
class ShopShutter extends StatefulWidget {
  const ShopShutter({
    super.key,
    required this.open,
    required this.name,
    required this.onChanged,
    this.height = 260,
  });

  final bool open;
  final String name;
  final Future<void> Function(bool open) onChanged;
  final double height;

  @override
  State<ShopShutter> createState() => _ShopShutterState();
}

class _ShopShutterState extends State<ShopShutter> with TickerProviderStateMixin {
  late final _works = _Works(this, widget.open ? 1 : 0, onStop: Haptics.snap);
  final _shaker = GlobalKey<ShakerState>();

  /// Where the finger has pulled the shutter to, before the ends push back.
  double? _pull;
  int _slat = 0;
  bool _busy = false;
  bool _focused = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _works.still = Motion.reduced(context);
  }

  @override
  void didUpdateWidget(ShopShutter old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open && _pull == null && !_busy) _works.send(widget.open ? 1 : 0);
  }

  @override
  void dispose() {
    _works.dispose();
    super.dispose();
  }

  void _drag(double dy, double travel) {
    final pull = _pull = _pull! - dy / travel;
    _works.pull(pull > 1 ? 1 + (pull - 1) * 0.2 : math.max(0, pull));
    // One tick for every slat that goes by.
    final slat = (_works.roll.value * _Plan.slats).round();
    if (slat != _slat) Haptics.tick();
    _slat = slat;
  }

  void _release(double velocity) {
    final up = velocity.abs() > 1.1 ? velocity > 0 : _works.roll.value > 0.5;
    _pull = null;
    unawaited(_set(up, velocity: velocity));
  }

  Future<void> _set(bool open, {double velocity = 0}) async {
    _works.send(open ? 1 : 0, velocity: velocity);
    if (open == widget.open) return;
    setState(() => _busy = true);
    try {
      await widget.onChanged(open);
    } on Object catch (error) {
      if (!mounted) return;
      _works.send(widget.open ? 1 : 0);
      _shaker.currentState?.play();
      showFault(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggle() {
    if (!_busy) unawaited(_set(!widget.open));
  }

  @override
  Widget build(BuildContext context) {
    return Shaker(
      key: _shaker,
      child: Semantics(
        container: true,
        label: '${widget.name}, open for orders',
        toggled: widget.open,
        enabled: !_busy,
        onTap: _busy ? null : _toggle,
        child: FocusableActionDetector(
          onShowFocusHighlight: (f) => setState(() => _focused = f),
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _toggle())},
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: RoundedRectangleBorder(
                borderRadius: Corner.large,
                side: _focused
                    ? BorderSide(color: context.pal.primaryText, width: 2.5)
                    : BorderSide.none,
              ),
            ),
            child: _ShopView(
              works: _works,
              name: widget.name,
              height: widget.height,
              busy: _busy,
              control: (plan) => _grip(plan),
            ),
          ),
        ),
      ),
    );
  }

  /// The part you can take hold of: whatever is down of the shutter, and its handle.
  Widget _grip(_Plan plan) => AnimatedBuilder(
    animation: _works.roll,
    builder: (context, child) {
      final handle = plan.handleAt(_works.roll.value);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: Rect.fromLTRB(
              plan.shutterLeft * plan.unit,
              _Plan.awningEdge * plan.unit,
              (plan.wide - plan.shutterLeft) * plan.unit,
              math.min(plan.size.height, (handle.dy + 14) * plan.unit + 12),
            ),
            child: child!,
          ),
        ],
      );
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _toggle,
      onVerticalDragStart: _busy
          ? null
          : (_) {
              _pull = _works.roll.value.clamp(0, 1);
              _slat = (_pull! * _Plan.slats).round();
              _works.roll.stop();
            },
      onVerticalDragUpdate: _busy ? null : (d) => _drag(d.delta.dy, plan.travel),
      onVerticalDragEnd: _busy ? null : (d) => _release(-(d.primaryVelocity ?? 0) / plan.travel),
      onVerticalDragCancel: () {
        if (_pull != null) _release(0);
      },
    ),
  );
}

/// The moving parts of the shop. One sets off the next: the shutter rolls, the lights
/// follow it, and when it lands the signs swing.
final class _Works {
  _Works(TickerProvider vsync, double open, {this.onStop})
    : _lit = open > _dusk,
      _shut = open <= 0,
      roll = AnimationController.unbounded(vsync: vsync, value: open),
      light = AnimationController(
        vsync: vsync,
        value: open > _dusk ? 1 : 0,
        duration: Motion.slow,
        reverseDuration: Motion.quick,
      ),
      board = AnimationController.unbounded(vsync: vsync, value: open <= 0 ? 1 : 0),
      sway = AnimationController.unbounded(vsync: vsync, value: 0) {
    roll.addListener(_follow);
  }

  static const _dusk = 0.3;
  static final _hoist = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 620),
    bounce: 0.34,
  );
  static final _hang = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 640),
    bounce: 0.74,
  );

  /// Called when the shutter hits the ground or the top.
  final VoidCallback? onStop;

  /// How far up the shutter is, a little past 1 when it bumps the top.
  final AnimationController roll;

  /// The lights inside, 0 to 1.
  final AnimationController light;

  /// The closed sign, 0 tucked behind the awning to 1 hanging down.
  final AnimationController board;

  /// How far everything that hangs is swung out, in radians.
  final AnimationController sway;

  /// Jump to the end of every movement.
  bool still = false;
  bool _lit;
  bool _shut;
  bool _stopped = true;

  Listenable get all => Listenable.merge([roll, light, board, sway]);

  /// Puts the shutter exactly here, as a finger does.
  void pull(double to) => roll.value = to;

  /// Lets the shutter go. It falls or is hoisted to [to].
  void send(double to, {double velocity = 0}) {
    if (still) {
      roll.value = to;
      return;
    }
    _stopped = false;
    final from = roll.value;
    roll
        .animateWith(
          to < from
              ? _Drop(from: from, floor: to, velocity: math.min(velocity, 1))
              : SpringSimulation(_hoist, from, to, velocity, snapToEnd: true),
        )
        .ignore();
  }

  void _follow() {
    final p = roll.value;
    if (_lit != p > _dusk) {
      _lit = !_lit;
      if (still) {
        light.value = _lit ? 1 : 0;
      } else {
        _lit ? light.forward() : light.reverse();
      }
    }
    if (!_shut && p <= 0.004) {
      _shut = true;
      _move(board, 1, Motion.bouncy);
      if (!still) sway.animateWith(SpringSimulation(_hang, sway.value, 0, 1.5));
    } else if (_shut && p > 0.1) {
      _shut = false;
      _move(board, 0, Motion.snappy);
    }
    if (!_stopped && (p <= 0.004 || p >= 0.996)) {
      _stopped = true;
      onStop?.call();
    }
  }

  void _move(AnimationController part, double to, SpringDescription spring) => still
      ? part.value = to
      : part.animateWith(SpringSimulation(spring, part.value, to, part.velocity, snapToEnd: true));

  void dispose() {
    roll.dispose();
    light.dispose();
    board.dispose();
    sway.dispose();
  }
}

/// Falls under its own weight and bounces, the way a heavy shutter lands.
class _Drop extends Simulation {
  _Drop({required double from, required double floor, required double velocity}) : _floor = floor {
    // Height above the floor is h + v t - g t² / 2.
    final h = from - floor;
    final first = (velocity + math.sqrt(velocity * velocity + 2 * _weight * h)) / _weight;
    _hops.add((start: 0, h: h, v: velocity, end: first));
    var speed = (_weight * first - velocity) * _bounce;
    while (speed > 0.2) {
      final start = _hops.last.end;
      _hops.add((start: start, h: 0, v: speed, end: start + 2 * speed / _weight));
      speed *= _bounce;
    }
  }

  /// In shutter heights per second squared.
  static const _weight = 10.5;
  static const _bounce = 0.27;

  final double _floor;
  final _hops = <({double start, double h, double v, double end})>[];

  @override
  double x(double time) {
    for (final hop in _hops) {
      if (time < hop.end) {
        final t = time - hop.start;
        return _floor + math.max(0, hop.h + hop.v * t - _weight * t * t / 2);
      }
    }
    return _floor;
  }

  @override
  double dx(double time) {
    for (final hop in _hops) {
      if (time < hop.end) return hop.v - _weight * (time - hop.start);
    }
    return 0;
  }

  @override
  bool isDone(double time) => time >= _hops.last.end;
}

class _ShopView extends StatefulWidget {
  const _ShopView({
    required this.works,
    required this.name,
    required this.height,
    this.control,
    this.busy = false,
  });

  final _Works works;
  final String name;
  final double height;

  /// Lies on top and handles touch. Also draws the handle.
  final Widget Function(_Plan plan)? control;
  final bool busy;

  @override
  State<_ShopView> createState() => _ShopViewState();
}

class _ShopViewState extends State<_ShopView> {
  _Plan? _plan;

  @override
  void dispose() {
    _plan?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final handle = widget.control != null;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(math.min(box.maxWidth, widget.height * 1.7), widget.height);
          var plan = _plan;
          if (plan == null || !plan.fits(size, widget.name, pal)) {
            plan?.dispose();
            plan = _plan = _Plan(size, widget.name, pal);
          }
          return Center(
            heightFactor: 1,
            child: SizedBox.fromSize(
              size: size,
              child: Stack(
                children: [
                  RepaintBoundary(
                    child: Ambient(
                      playing: widget.busy,
                      builder: (context, seconds, _) => CustomPaint(
                        size: size,
                        painter: _ShopPainter(
                          plan!,
                          widget.works,
                          handle: handle,
                          part: widget.busy ? CapsuleLoader.pose(seconds % 1.25).split : 0,
                        ),
                      ),
                    ),
                  ),
                  if (widget.control != null) Positioned.fill(child: widget.control!(plan)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Where everything stands, worked out once for a size, a name and a theme. The shop is
/// drawn 260 units high; wider shops get a wider window and more awning.
final class _Plan {
  _Plan(this.size, this.name, this.pal) : unit = math.min(size.height / 260, size.width / 280) {
    wide = size.width / unit;
    final stripes = ((wide - 44) / 25 / 2).round() * 2 + 1;
    final step = (wide - 44) / stripes, stepTop = (wide - 76) / stripes;
    for (var i = 0; i < stripes; i++) {
      final l = 22 + i * step, t = 38 + i * stepTop;
      (i.isEven ? awningA : awningB)
        ..moveTo(t, 90)
        ..lineTo(t + stepTop, 90)
        ..lineTo(l + step, awningEdge)
        ..arcToPoint(Offset(l, awningEdge), radius: Radius.circular(step / 2))
        ..close();
    }
    awning = Solid(Path.combine(PathOperation.union, awningA, awningB), depth: 3.4);
    facade = Solid(
      Path()..addRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(30, 30, wide - 30, 248),
          topLeft: const Radius.circular(20),
          topRight: const Radius.circular(20),
          bottomLeft: const Radius.circular(3),
          bottomRight: const Radius.circular(3),
        ),
      ),
      depth: 0.1,
    );
    cornice = Solid.round(22, 22, wide - 22, 37, 7.5, depth: 3);
    sign = Solid.round(48, 45, wide - 48, 81, 18, depth: 4);
    door = Rect.fromLTRB(wide - 118, 130, wide - 58, 248);
    window = Rect.fromLTRB(56, 126, wide - 128, 208);
    title = _fit(name, wide - 48 - 48 - 40 - 28, pal.onPrimary);
    closed = _text('Closed', 13.5, pal.onAccent);
    openSign = _text('Open', 8.5, inks.a);
  }

  static const slats = 12;

  /// Where the awning's scallops begin.
  static const awningEdge = 122.0;
  static const _down = 245.0, _up = 139.0;
  static const _bunch = 24.0, _top = 118.0;

  final Size size;
  final String name;
  final Pal pal;
  late final Inks inks = pal.inks;

  /// Pixels per unit.
  final double unit;

  /// Width in units.
  late final double wide;
  final awningA = Path(), awningB = Path();
  late final Solid awning, facade, cornice, sign;
  late final Rect door, window;
  late final TextPainter title, closed, openSign;

  double get shutterLeft => 47;

  /// Pixels the shutter moves between shut and open.
  double get travel => (_down - _up) * unit;

  bool fits(Size size, String name, Pal pal) =>
      this.size == size && this.name == name && this.pal == pal;

  /// Bottom edge of the shutter.
  double edge(double roll) => slatAt(_down + (_up - _down) * roll);

  /// Slats crowd together as they reach the roll behind the awning.
  static double slatAt(double y) {
    const knee = _top + _bunch;
    return y > knee ? y : _top + _bunch * math.exp((y - knee) / _bunch);
  }

  /// The handle sits on the shutter when it is down and hangs from it when it is up.
  Offset handleAt(double roll) =>
      Offset(wide / 2, edge(roll) + lerpDouble(-17, 21, roll.clamp(0, 1))!);

  static TextPainter _text(String text, double size, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: numberStyle(size, color: color),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout();

  /// Shrinks long names a little before cutting them off.
  static TextPainter _fit(String text, double width, Color color) {
    final natural = _text(text, 18, color);
    if (natural.width <= width) return natural;
    final size = math.max(12.5, 18 * width / natural.width - 0.1);
    natural.dispose();
    return _text(text, size, color)..layout(maxWidth: width);
  }

  void dispose() {
    title.dispose();
    closed.dispose();
    openSign.dispose();
  }
}

class _ShopPainter extends CustomPainter {
  _ShopPainter(this.plan, this.works, {required this.handle, required this.part})
    : super(repaint: works.all);

  final _Plan plan;
  final _Works works;
  final bool handle;

  /// How far the halves of the handle are apart while waiting.
  final double part;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = plan.inks, pal = plan.pal, wide = plan.wide;
    final night = pal.isDark;
    final roll = works.roll.value, sway = works.sway.value;
    // Old tubes blink once before they stay on.
    final light = works.light.status == AnimationStatus.forward
        ? const Interval(0, 0.22).transform(works.light.value) -
              toss(works.light.value, 0.24, 0.52) * 0.5
        : works.light.value;
    final wall = night
        ? Color.lerp(pal.surface, ink.a, 0.2)!
        : Color.lerp(pal.surface, ink.a, 0.16)!;
    final trim = night ? Color.lerp(ink.a, ink.deep, 0.45)! : ink.a;
    canvas
      ..save()
      ..scale(plan.unit);

    // The street.
    canvas
      ..pill(0, 246, wide, 254, pal.line)
      ..pill(40, 246, wide - 40, 254, Color.lerp(pal.line, ink.b, 0.55 * light.clamp(0, 1))!)
      ..solid(plan.facade, wall)
      ..solid(plan.cornice, trim);

    _inside(canvas, ink, trim, light.clamp(0, 1), night);
    _shutter(canvas, ink, pal, roll, sway);

    // The awning throws its shadow on whatever is below it.
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(30, 100, wide - 30, 160))
      ..translate(0, 6)
      ..fill(plan.awning.shape, const Color(0x1F000000))
      ..restore();
    _closedSign(canvas, ink, sway);
    if (handle) _handle(canvas, ink, roll);
    canvas
      ..fill(plan.awningA, ink.a)
      ..fill(plan.awningB, ink.paper)
      ..fill(plan.awning.under, kShade)
      ..drawRect(
        Rect.fromLTRB(22, _Plan.awningEdge - 0.8, wide - 22, _Plan.awningEdge + 0.8),
        Paint()..color = kShade,
      )
      ..pill(34, 86, wide - 34, 94, trim);

    // The name.
    canvas
      ..solid(plan.sign, ink.a)
      ..save()
      ..clipPath(plan.sign.shape)
      ..drawRect(
        const Rect.fromLTRB(48, 45, 92, 81),
        Paint()..color = Color.lerp(Color.lerp(ink.b, ink.deep, 0.28), ink.b, light.clamp(0, 1))!,
      )
      ..fill(plan.sign.under, kShade)
      ..restore()
      ..pill(69, 53, 75, 73, pal.onAccent)
      ..pill(62, 60, 82, 66, pal.onAccent);
    plan.title.paint(
      canvas,
      Offset(92 + (wide - 48 - 92 - plan.title.width) / 2 - 3, 63 - plan.title.height / 2),
    );

    _bladeSign(canvas, ink, pal, light.clamp(0, 1), sway);
    _plant(canvas, ink, pal, sway);
    canvas.restore();
  }

  void _inside(Canvas canvas, Inks ink, Color trim, double light, bool night) {
    final door = plan.door, window = plan.window, wide = plan.wide;
    final glass = Color.lerp(ink.paper, ink.b, 0.42)!;
    canvas
      ..drawRect(Rect.fromLTRB(46, 100, wide - 46, 248), Paint()..color = trim)
      ..drawRRect(RRect.fromRectAndRadius(window, const Radius.circular(5)), Paint()..color = glass)
      ..save()
      ..clipRect(window);
    for (final (row, y) in const [166.0, 206.0].indexed) {
      canvas.drawRect(Rect.fromLTRB(window.left, y, window.right, y + 3), Paint()..color = trim);
      final count = (window.width / 21).floor();
      final space = window.width / count;
      for (var i = 0; i < count; i++) {
        canvas.place(window.left + space * (i + 0.5), y, size: 1.12);
        paintGood(canvas, ink, i * 2 + row + i ~/ 3);
        canvas.restore();
      }
    }
    canvas
      ..restore()
      ..drawRRect(
        RRect.fromRectAndCorners(
          door,
          topLeft: const Radius.circular(8),
          topRight: const Radius.circular(8),
        ),
        Paint()..color = Color.lerp(trim, ink.deep, 0.35)!,
      )
      ..drawRRect(
        RRect.fromLTRBR(door.left + 7, door.top + 7, door.right - 7, 224, const Radius.circular(4)),
        Paint()..color = glass,
      );
    if (light < 1) {
      canvas.drawRect(
        Rect.fromLTRB(46, 100, wide - 46, 248),
        Paint()..color = ink.deep.withValues(alpha: 0.72 * (1 - light)),
      );
    }
    canvas
      ..pill(door.left + 11, 178, door.left + 15, 204, ink.b)
      ..pill(door.center.dx - 17, 148, door.center.dx + 17, 163, ink.paper);
    plan.openSign.paint(
      canvas,
      Offset(door.center.dx - plan.openSign.width / 2, 155.5 - plan.openSign.height / 2),
    );
  }

  void _shutter(Canvas canvas, Inks ink, Pal pal, double roll, double sway) {
    final wide = plan.wide, edge = plan.edge(roll);
    final metal = pal.isDark
        ? Color.lerp(pal.sunken, ink.a, 0.22)!
        : Color.lerp(pal.line, ink.a, 0.12)!;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(46, 100, wide - 46, 250))
      ..drawRect(Rect.fromLTRB(46, 100, wide - 46, edge), Paint()..color = metal);
    const tall = (_Plan._down - 100) / _Plan.slats;
    final flat = _Plan._down + (_Plan._up - _Plan._down) * roll;
    var below = edge;
    for (var i = 1; i <= _Plan.slats + 2; i++) {
      // Landing makes the slats shiver.
      final y = _Plan.slatAt(flat - i * tall) + sway * 8 * math.sin(i * 1.7);
      final gap = below - y;
      if (gap < 0.6) break;
      canvas
        ..drawRect(
          Rect.fromLTRB(46, below - math.min(2.4, gap * 0.24), wide - 46, below),
          Paint()..color = const Color(0x24000000),
        )
        ..drawRect(
          Rect.fromLTRB(46, y + gap * 0.12, wide - 46, y + gap * 0.12 + math.min(2, gap * 0.18)),
          Paint()..color = Colors.white.withValues(alpha: pal.isDark ? 0.12 : 0.5),
        );
      below = y;
    }
    canvas
      ..pill(44, edge - 3.6, wide - 44, edge + 3.6, Color.lerp(metal, ink.deep, 0.45)!)
      ..restore();
  }

  void _closedSign(Canvas canvas, Inks ink, double sway) {
    final out = works.board.value;
    if (out < 0.01) return;
    final x = plan.wide / 2;
    canvas
      ..pivot(x, 112, angle: sway, dy: (out - 1) * 74)
      ..stroke(track([Offset(x - 26, 116), Offset(x - 26, 164)]), ink.deep, 2)
      ..stroke(track([Offset(x + 26, 116), Offset(x + 26, 164)]), ink.deep, 2)
      ..place(x, 176)
      ..solid(_board, ink.b)
      ..gloss(-28, -9.6, 12, -9.6, 2.2);
    plan.closed.paint(canvas, Offset(-plan.closed.width / 2, -plan.closed.height / 2 + 0.5));
    canvas
      ..restore()
      ..restore();
  }

  void _handle(Canvas canvas, Inks ink, double roll) {
    final at = plan.handleAt(roll), edge = plan.edge(roll);
    final gap = part * 5;
    canvas
      ..stroke(track([Offset(at.dx, edge), Offset(at.dx, at.dy)]), ink.deep, 4)
      ..place(at.dx, at.dy);
    for (final left in [true, false]) {
      const cap = Radius.circular(14);
      final lip = Radius.circular(gap);
      final box = left
          ? Rect.fromLTRB(-34 - gap, -14, 0.2 - gap, 14)
          : Rect.fromLTRB(gap, -14, 34 + gap, 14);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          box,
          topLeft: left ? cap : lip,
          bottomLeft: left ? cap : lip,
          topRight: left ? lip : cap,
          bottomRight: left ? lip : cap,
        ),
        Paint()..color = left ? ink.a : ink.b,
      );
    }
    canvas
      ..place(16 + gap, 0, angle: math.pi * roll.clamp(0, 1))
      ..stroke(
        track(const [Offset(-5.4, 2.7), Offset(0, -2.7), Offset(5.4, 2.7)]),
        plan.pal.onAccent,
        3,
      )
      ..restore()
      ..restore();
  }

  void _bladeSign(Canvas canvas, Inks ink, Pal pal, double light, double sway) {
    final x = plan.wide - 15;
    canvas
      ..pill(plan.wide - 34, 44, plan.wide - 4, 47.6, Color.lerp(ink.deep, ink.a, 0.3)!)
      ..pivot(x, 46, angle: sway * 1.4)
      ..stroke(track([Offset(x, 46), Offset(x, 54)]), Color.lerp(ink.deep, ink.a, 0.3)!, 2)
      ..place(x, 71)
      ..solid(_blade, Color.lerp(ink.mid, ink.b, light)!)
      ..restore()
      ..capsule(x, 71, 19, -math.pi / 4, ink.a, ink.paper)
      ..restore();
  }

  void _plant(Canvas canvas, Inks ink, Pal pal, double sway) {
    final leaf = pal.good;
    canvas.save();
    for (final (i, (angle, long)) in const [
      (-0.95, 26.0),
      (0.9, 27.0),
      (-0.5, 36.0),
      (0.46, 38.0),
      (-0.02, 45.0),
    ].indexed) {
      canvas
        ..place(20, 224, angle: angle + sway * (0.5 + i * 0.12))
        ..pill(-4.8, -long, 4.8, 4, leaf)
        ..pill(0, -long + 3, 4.8, 4, kShade)
        ..restore();
    }
    canvas
      ..restore()
      ..solid(_pot, ink.b)
      ..pill(4, 219, 36, 227, ink.b)
      ..pill(6, 227, 34, 229, kShade);
  }

  @override
  bool shouldRepaint(_ShopPainter old) =>
      plan != old.plan || works != old.works || handle != old.handle || part != old.part;
}

final _board = Solid.round(-38, -14.5, 38, 14.5, 14.5, depth: 3.4);
final _blade = Solid.round(-15, -17, 15, 17, 9, depth: 3);
final _pot = Solid(
  softPolygon(const [Offset(6.5, 222), Offset(33.5, 222), Offset(30, 248), Offset(10, 248)], 4),
);
