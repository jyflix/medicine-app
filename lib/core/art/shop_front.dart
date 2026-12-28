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

/// The neighbourhood pharmacy, with [name] on its sign. Shows at a glance whether the
/// shop is open. The shopkeeper's own switch is [ShopShutter].
///
/// Changing [open] between 0 and 1 rolls the shutter there with its own weight: it is
/// pulled up in one go, or drops and bounces. Small steps are followed exactly, so it can
/// also be driven by a scroll position.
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

  /// The shop fills the width it is given, up to 1.7 times this. In a very narrow place
  /// it is less tall instead of squeezed.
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

/// The shopkeeper's switch for the shop: pull the shutter up or down, or tap its handle.
///
/// [onChanged] is called as soon as the choice is made, and the handle keeps working until
/// it completes. If it throws, the shutter goes back and the reason is shown. Update
/// [open] when the change is stored. To a screen reader this is a switch.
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

  /// Sized like [ShopFront.height].
  final double height;

  @override
  State<ShopShutter> createState() => _ShopShutterState();
}

class _ShopShutterState extends State<ShopShutter> with TickerProviderStateMixin {
  late final _works = _Works(this, widget.open ? 1 : 0, onEnd: Haptics.snap);
  final _shaker = GlobalKey<ShakerState>();

  /// Where the finger has pulled the shutter to, before the top pushes back.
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
    if (old.open != widget.open && _pull == null) _works.send(widget.open ? 1 : 0);
  }

  @override
  void dispose() {
    _works.dispose();
    super.dispose();
  }

  void _grab() {
    final at = _pull = _works.hold();
    _slat = (at * _Plan.slats).round();
  }

  void _drag(double up) {
    final pull = _pull = _pull! + up;
    _works.pull(pull > 1 ? 1 + (pull - 1) * 0.2 : math.max(0, pull));
    final slat = (_works.roll.value * _Plan.slats).round();
    if (slat == _slat) return;
    _slat = slat;
    Haptics.tick();
  }

  /// [velocity] is in shutter heights per second, upwards.
  void _release(double velocity) {
    _pull = null;
    final open = velocity.abs() > 1.1 ? velocity > 0 : _works.roll.value > 0.5;
    unawaited(_set(open, velocity: velocity));
  }

  void _toggle() {
    if (_busy || _pull != null) return;
    Haptics.tap();
    unawaited(_set(!widget.open));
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

  @override
  Widget build(BuildContext context) => Shaker(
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
            grip: _grip,
          ),
        ),
      ),
    ),
  );

  /// The part you can take hold of: the curtain while it is down, only the handle once it
  /// is up, so the rest of the shop still scrolls the page.
  Widget _grip(_Plan plan) => AnimatedBuilder(
    animation: _works.roll,
    builder: (context, hold) => Stack(
      children: [Positioned.fromRect(rect: plan.grip(_works.roll.value), child: hold!)],
    ),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _toggle,
      onVerticalDragStart: _busy ? null : (_) => _grab(),
      onVerticalDragUpdate: _busy ? null : (d) => _drag(-d.delta.dy / plan.travel),
      onVerticalDragEnd: _busy ? null : (d) => _release(-(d.primaryVelocity ?? 0) / plan.travel),
      onVerticalDragCancel: () {
        if (_pull != null) _release(0);
      },
    ),
  );
}

/// The moving parts of the shop. One sets off the next: the shutter rolls, the lights
/// follow it, and when it lands everything that hangs swings.
final class _Works {
  _Works(TickerProvider vsync, double open, {this.onEnd})
    : _end = open <= 0 ? 0 : (open >= 1 ? 1 : null),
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

  /// The lights go on once the shutter is this far up.
  static const _dusk = 0.3;
  static final _hoist = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 780),
    bounce: 0.34,
  );
  static final _hang = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 640),
    bounce: 0.74,
  );

  /// Called when the shutter hits the ground or the top.
  final VoidCallback? onEnd;

  /// How far up the shutter is, a little past 1 when it bumps the top.
  final AnimationController roll;
  final AnimationController light;

  /// The closed sign, 0 tucked behind the awning to 1 hanging down.
  final AnimationController board;

  /// How far everything that hangs is swung out, in radians.
  final AnimationController sway;

  late final Listenable all = Listenable.merge([roll, light, board, sway]);

  /// Jump to the end of every movement.
  bool still = false;

  /// The end the shutter was last seen at, until it is well clear of it.
  int? _end;
  double? _goal;

  /// Where the shutter was a moment ago, and how fast it will be when it lands.
  double _before = 0;
  double _impact = 0;

  /// How bright it is inside. Old tubes blink once before they stay on.
  double get glow {
    final t = light.value;
    return light.status == AnimationStatus.forward
        ? part(t, 0, 0.22) - toss(t, 0.24, 0.52) * 0.5
        : t;
  }

  /// Catches the shutter where it is.
  double hold() {
    _goal = null;
    _impact = 0;
    roll.stop();
    return roll.value.clamp(0, 1);
  }

  /// Puts the shutter exactly here, as a finger does.
  void pull(double to) {
    _goal = null;
    roll.value = to;
  }

  /// Lets go of the shutter, so it falls or is hoisted to [to].
  void send(double to, {double? velocity}) {
    if (_goal == to) return;
    _goal = to;
    if (still) {
      roll.value = to;
      return;
    }
    final from = roll.value, v = (velocity ?? roll.velocity).clamp(-4.0, 4.0);
    if (to < from) {
      final drop = _Drop(from, to, v);
      _impact = drop.impact;
      roll.animateWith(drop);
    } else {
      roll.animateWith(SpringSimulation(_hoist, from, to, v, snapToEnd: true));
    }
  }

  /// Runs at every move of the shutter. Switches the lights, and sees when it reaches one of its
  /// ends or leaves it.
  void _follow() {
    final p = roll.value;
    // It hits the ground between two frames, so the first one going up again counts too.
    final landed = p <= 0.004 || (_goal == 0 && p > _before && p < 0.1);
    _before = p;
    if (light.isForwardOrCompleted != p > _dusk) {
      if (still) {
        light.value = p > _dusk ? 1 : 0;
      } else {
        p > _dusk ? light.forward() : light.reverse();
      }
    }
    if (_end case final end? when (p - end).abs() > 0.1) {
      if (end == 0) _move(board, 0, Motion.snappy);
      _end = null;
    }
    if (_end != null || !(landed || p >= 0.996)) return;
    _end = landed ? 0 : 1;
    onEnd?.call();
    if (!landed) return;
    _move(board, 1, Motion.bouncy);
    if (still) return;
    // The harder it lands, the more everything swings.
    final thud = (_impact / 4).clamp(0.3, 1.0) * 1.5;
    sway.animateWith(SpringSimulation(_hang, sway.value, 0, thud, snapToEnd: true));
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

/// Falls under its own weight and bounces, the way a heavy shutter lands. Springs cannot
/// do this: they slow down before the ground.
class _Drop extends Simulation {
  _Drop(double from, this.floor, double velocity) {
    // Within one hop the height above the floor is h + v t - g t² / 2.
    final h = from - floor, v = math.min(velocity, 1.0);
    final land = (v + math.sqrt(v * v + 2 * _weight * h)) / _weight;
    _hops.add((start: 0, h: h, v: v, end: land));
    impact = _weight * land - v;
    for (var up = impact * _bounce; up > 0.2; up *= _bounce) {
      final start = _hops.last.end;
      _hops.add((start: start, h: 0, v: up, end: start + 2 * up / _weight));
    }
  }

  /// In shutter heights per second squared.
  static const _weight = 10.5;
  static const _bounce = 0.27;

  final double floor;

  /// How fast it hits the floor, in shutter heights per second.
  late final double impact;
  final _hops = <({double start, double h, double v, double end})>[];

  @override
  double x(double time) {
    if (isDone(time)) return floor;
    final hop = _hops.firstWhere((hop) => time < hop.end), t = time - hop.start;
    return floor + math.max(0, hop.h + hop.v * t - _weight * t * t / 2);
  }

  @override
  double dx(double time) {
    if (isDone(time)) return 0;
    final hop = _hops.firstWhere((hop) => time < hop.end);
    return hop.v - _weight * (time - hop.start);
  }

  @override
  bool isDone(double time) => time >= _hops.last.end;
}

class _ShopView extends StatefulWidget {
  const _ShopView({
    required this.works,
    required this.name,
    required this.height,
    this.grip,
    this.busy = false,
  });

  final _Works works;
  final String name;
  final double height;

  /// Lies on top and takes the touches. With it, the shutter gets a handle.
  final Widget Function(_Plan plan)? grip;
  final bool busy;

  @override
  State<_ShopView> createState() => _ShopViewState();
}

class _ShopViewState extends State<_ShopView> {
  _Plan? _plan;

  _Plan _fit(double width, double height, Pal pal) {
    final old = _plan;
    if (old != null && old.fits(width, height, widget.name, pal)) return old;
    old?.dispose();
    return _plan = _Plan(width, height, widget.name, pal);
  }

  @override
  void dispose() {
    _plan?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        final width = math.min(box.maxWidth, widget.height * 1.7);
        final plan = _fit(width, widget.height, context.pal);
        _ShopPainter shop([double apart = 0]) =>
            _ShopPainter(plan, widget.works, handle: widget.grip != null, apart: apart);
        return Center(
          heightFactor: 1,
          child: SizedBox.fromSize(
            size: plan.size,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: Springy(
                    target: widget.busy ? 1 : 0,
                    builder: (context, wait, _) => wait < 0.01
                        ? CustomPaint(painter: shop())
                        : Ambient(
                            rest: CapsuleLoader.period * 0.3,
                            builder: (context, seconds, _) => CustomPaint(
                              painter: shop(
                                CapsuleLoader.pose(seconds / CapsuleLoader.period % 1).split * wait,
                              ),
                            ),
                          ),
                  ),
                ),
                ?widget.grip?.call(plan),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Where everything stands, worked out once for a size, a name and a theme. The shop is
/// drawn [_tall] units high. A wider one gets more awning and more shelves.
final class _Plan {
  _Plan(double width, this.height, this.name, this.pal)
    : unit = math.min(height / _tall, width / 280) {
    size = Size(width, _tall * unit);
    wide = width / unit;
    // Always a white stripe in the middle, so the ends of the handle stand on colour.
    final stripes = (((wide - 44) / 25 - 3) / 4).round() * 4 + 3;
    final step = (wide - 44) / stripes, stepTop = (wide - 76) / stripes;
    for (var i = 0; i < stripes; i++) {
      final l = 22 + i * step, top = 38 + i * stepTop;
      stripe[i % 2]
        ..moveTo(top, 68)
        ..lineTo(top + stepTop, 68)
        ..lineTo(l + step, _hem)
        ..arcToPoint(Offset(l, _hem), radius: Radius.circular(step / 2))
        ..close();
    }
    awning = Solid(Path.combine(PathOperation.union, stripe[0], stripe[1]), depth: 3.4);
    cornice = Solid.round(22, 2, wide - 22, 14, 6, depth: 2.6);
    sign = Solid.round(48, 23, wide - 48, 59, 18);
    const cap = Radius.circular(18);
    halves = (
      RRect.fromLTRBAndCorners(48, 23, 92.3, 59, topLeft: cap, bottomLeft: cap),
      RRect.fromLTRBAndCorners(92, 23, wide - 48, 59, topRight: cap, bottomRight: cap),
    );
    window = RRect.fromLTRBR(56, 104, wide - 130, 204, const Radius.circular(5));
    door = Rect.fromLTRB(wide - 120, 106, wide - 58, _street);
    title = _fit(name, wide - 164, pal.onPrimary);
    closed = _set('Closed', 13.5, pal.onAccent);
    welcome = _set('Open', 10, inks.deep);
  }

  static const slats = 12;
  static const _tall = 234.0, _street = 226.0;

  /// Where the scallops of the awning begin.
  static const _hem = 100.0;

  /// The bottom edge of the shutter when shut and when open.
  static const _down = 223.0, _up = 117.0;

  /// Slats pile up here, behind the awning.
  static const _drum = 96.0, _pile = 24.0;

  final double height;
  final String name;
  final Pal pal;
  late final Inks inks = pal.inks;

  /// Pixels per unit.
  final double unit;
  late final Size size;

  /// Width in units.
  late final double wide;
  final stripe = [Path(), Path()];
  late final Solid awning, cornice, sign;
  late final (RRect, RRect) halves;
  late final RRect window;
  late final Rect door;
  late final TextPainter title, closed, welcome;

  /// Pixels between shut and open.
  double get travel => (_down - _up) * unit;

  bool fits(double width, double height, String name, Pal pal) =>
      size.width == width && this.height == height && this.name == name && this.pal == pal;

  /// Follows a point on the curtain up. Near the drum it slows down, because the slats
  /// there are already crowding together.
  static double climb(double y) {
    const knee = _drum + _pile;
    return y > knee ? y : _drum + _pile * math.exp((y - knee) / _pile);
  }

  /// The bottom edge of the shutter before crowding, for [climb].
  double flat(double roll) => _down + (_up - _down) * roll;

  /// The handle rides on the shutter, a little above its edge, and ends up in front of the
  /// awning.
  Offset handle(double roll) =>
      Offset(wide / 2, climb(flat(roll)) - lerpDouble(27, 31, roll.clamp(0, 1))!);

  /// The part to take hold of, in pixels.
  Rect grip(double roll) {
    final up = roll.clamp(0.0, 1.0), at = handle(roll);
    final reach = lerpDouble(wide / 2 - 46, 58, up)!;
    return Rect.fromLTRB(
      (at.dx - reach) * unit,
      lerpDouble(_hem, at.dy - 26, up)! * unit,
      (at.dx + reach) * unit,
      math.min(size.height, (at.dy + 30) * unit),
    );
  }

  static TextPainter _set(String text, double size, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: numberStyle(size, color: color),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout();

  /// Shrinks a long name a little before cutting it off.
  static TextPainter _fit(String text, double width, Color color) {
    final natural = _set(text, 18, color);
    if (natural.width <= width) return natural;
    final size = math.max(12.5, 18 * width / natural.width - 0.1);
    natural.dispose();
    return _set(text, size, color)..layout(maxWidth: width);
  }

  void dispose() {
    title.dispose();
    closed.dispose();
    welcome.dispose();
  }
}

class _ShopPainter extends CustomPainter {
  _ShopPainter(this.plan, this.works, {required this.handle, required this.apart})
    : super(repaint: works.all);

  final _Plan plan;
  final _Works works;
  final bool handle;

  /// How far the halves of the handle are pulled apart, while waiting.
  final double apart;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = plan.inks, pal = plan.pal, wide = plan.wide;
    final glow = works.glow, sway = works.sway.value;
    final trim = pal.isDark ? Color.lerp(ink.a, ink.deep, 0.45)! : ink.a;
    final cross = Color.lerp(ink.a, pal.onAccent, glow)!;
    canvas
      ..save()
      ..scale(plan.unit)
      // The street, with the light from the shop on it.
      ..pill(0, 224, wide, 232, pal.line)
      ..pill(40, 224, wide - 40, 232, Color.lerp(pal.line, ink.b, glow * 0.55)!)
      ..drawRect(
        Rect.fromLTRB(30, 10, wide - 30, _Plan._street),
        Paint()..color = Color.lerp(pal.surface, ink.a, pal.isDark ? 0.2 : 0.16)!,
      )
      ..solid(plan.cornice, trim);
    _inside(canvas, ink, trim, glow);
    _shutter(canvas, ink, sway);
    // The awning throws its shadow on whatever hangs below it.
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(30, 90, wide - 30, 140))
      ..translate(0, 6)
      ..fill(plan.awning.shape, const Color(0x1F000000))
      ..restore();
    if (works.board.value > 0.01) _closed(canvas, ink, sway);
    canvas
      ..fill(plan.stripe[0], ink.a)
      ..fill(plan.stripe[1], ink.paper)
      ..fill(plan.awning.under, kShade)
      ..drawRect(
        Rect.fromLTRB(22, _Plan._hem - 0.8, wide - 22, _Plan._hem + 0.8),
        Paint()..color = kShade,
      )
      ..pill(34, 64, wide - 34, 72, trim)
      // The sign is a capsule: a lit cross in one half, the name in the other.
      ..drawRRect(plan.halves.$1, Paint()..color = Color.lerp(ink.mid, ink.b, glow)!)
      ..drawRRect(plan.halves.$2, Paint()..color = ink.a)
      ..fill(plan.sign.under, kShade)
      ..pill(69, 31, 75, 51, cross)
      ..pill(62, 38, 82, 44, cross);
    plan.title.paint(
      canvas,
      Offset((wide + 38 - plan.title.width) / 2, 40.4 - plan.title.height / 2),
    );
    _streetSign(canvas, ink, glow, sway);
    _plant(canvas, ink, sway);
    if (handle) _handle(canvas, ink);
    canvas.restore();
  }

  void _inside(Canvas canvas, Inks ink, Color trim, double glow) {
    final door = plan.door, window = plan.window;
    final glass = Color.lerp(ink.paper, ink.b, 0.42)!, dim = Color.lerp(trim, ink.deep, 0.35)!;
    final room = Rect.fromLTRB(46, 80, plan.wide - 46, _Plan._street);
    // A narrow shop has shelves only.
    final counter = window.width < 120 ? 0.0 : math.min(72.0, window.width * 0.49);
    final shelf = window.width - counter - 10, count = shelf ~/ 26;
    canvas
      ..drawRect(room, Paint()..color = trim)
      ..drawRRect(window, Paint()..color = glass)
      ..save()
      ..clipRRect(window);
    for (final (row, y) in const [150.0, 199.0].indexed) {
      canvas.pill(window.left + 5, y, window.left + 5 + shelf, y + 3, trim);
      for (var i = 0; i < count; i++) {
        canvas.place(window.left + 5 + shelf / count * (i + 0.5), y, size: 1.32);
        paintGood(canvas, ink, i + row * 2);
        canvas.restore();
      }
    }
    if (counter > 0) {
      final x = window.right - counter / 2 + 1;
      // The pharmacist was under the counter and comes up with the lights.
      final hiding = 1 - part(glow, 0.3, 1, Curves.easeOutBack);
      canvas.place(x, 148 + hiding * 46, size: 1.16);
      paintPharmacist(canvas, ink, tilt: hiding * 0.3);
      canvas.restore();
    }
    canvas.restore();
    if (counter > 0) {
      final left = window.right - counter;
      canvas
        ..drawRRect(
          RRect.fromLTRBAndCorners(
            left + 6,
            176,
            window.right + 0.5,
            204.5,
            bottomRight: const Radius.circular(5),
          ),
          Paint()..color = dim,
        )
        ..drawRRect(
          RRect.fromLTRBAndCorners(
            left + 1,
            172,
            window.right,
            179,
            topLeft: const Radius.circular(3.5),
            bottomLeft: const Radius.circular(3.5),
          ),
          Paint()..color = ink.b,
        )
        ..capsule(window.right - counter / 2 + 1, 191, 18, 0, ink.b, ink.paper);
    }
    canvas
      ..drawRRect(
        RRect.fromRectAndCorners(
          door,
          topLeft: const Radius.circular(8),
          topRight: const Radius.circular(8),
        ),
        Paint()..color = dim,
      )
      ..drawRRect(
        RRect.fromLTRBR(door.left + 7, door.top + 7, door.right - 7, 204, const Radius.circular(4)),
        Paint()..color = glass,
      );
    if (glow < 1) {
      canvas.drawRect(room, Paint()..color = ink.deep.withValues(alpha: 0.72 * (1 - glow)));
    }
    canvas
      ..pill(door.left + 11.5, 156, door.left + 16, 184, ink.b)
      ..pill(door.center.dx - 19, 128, door.center.dx + 19, 145, ink.paper);
    plan.welcome.paint(
      canvas,
      Offset(door.center.dx - plan.welcome.width / 2, 136.5 - plan.welcome.height / 2),
    );
  }

  void _shutter(Canvas canvas, Inks ink, double sway) {
    const slat = (_Plan._down - 78) / _Plan.slats;
    // Half a unit wider than the shop, so nothing of it shows at the sides.
    final pal = plan.pal, l = 45.5, r = plan.wide - 45.5;
    final flat = plan.flat(works.roll.value), edge = _Plan.climb(flat);
    final metal = pal.isDark
        ? Color.lerp(pal.line, ink.a, 0.3)!
        : Color.lerp(pal.line, ink.a, 0.12)!;
    final shine = Paint()..color = Colors.white.withValues(alpha: pal.isDark ? 0.14 : 0.5);
    final shade = Paint()..color = const Color(0x24000000);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(l, 80, r, _Plan._street + 2))
      ..drawRect(Rect.fromLTRB(l, 80, r, edge), Paint()..color = metal);
    var below = edge;
    for (var i = 1; i <= _Plan.slats + 2; i++) {
      // Landing makes the curtain rattle.
      final y = _Plan.climb(flat - i * slat) + sway * 8 * math.sin(i * 1.7);
      final gap = below - y;
      if (gap < 0.6) break;
      final bright = y + gap * 0.12;
      canvas
        ..drawRect(Rect.fromLTRB(l, below - math.min(2.4, gap * 0.24), r, below), shade)
        ..drawRect(Rect.fromLTRB(l, bright, r, bright + math.min(2, gap * 0.18)), shine);
      below = y;
    }
    canvas
      ..pill(l - 2, edge - 3.6, r + 2, edge + 3.6, Color.lerp(metal, ink.deep, 0.45)!)
      ..restore();
  }

  void _closed(Canvas canvas, Inks ink, double sway) {
    final x = plan.wide / 2;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, 80, plan.wide, 224))
      ..pivot(x, 90, angle: sway, dy: (works.board.value - 1) * 74)
      ..line(x - 26, 90, x - 26, 142, ink.deep, 2)
      ..line(x + 26, 90, x + 26, 142, ink.deep, 2)
      ..place(x, 154)
      ..solid(_board, ink.b)
      ..gloss(-26, -9.4, 8, -9.4, 2);
    plan.closed.paint(canvas, Offset(-plan.closed.width / 2, 0.5 - plan.closed.height / 2));
    canvas
      ..restore()
      ..restore()
      ..restore();
  }

  /// A white grip with a capsule on it, whose arrow says which way it goes.
  void _handle(Canvas canvas, Inks ink) {
    final roll = works.roll.value, at = plan.handle(roll);
    final gap = apart * 6;
    const cap = Radius.circular(12);
    final lip = Radius.circular(gap);
    canvas
      ..place(at.dx, at.dy)
      ..fill(_gripCast, const Color(0x1F000000))
      ..solid(_gripPlate, ink.paper)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          -31,
          -12,
          0.2 - gap,
          12,
          topLeft: cap,
          bottomLeft: cap,
          topRight: lip,
          bottomRight: lip,
        ),
        Paint()..color = ink.a,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          gap,
          -12,
          31,
          12,
          topLeft: lip,
          bottomLeft: lip,
          topRight: cap,
          bottomRight: cap,
        ),
        Paint()..color = ink.b,
      )
      ..place(15 + gap / 2, 0, angle: math.pi * roll.clamp(0, 1))
      ..stroke(_arrow, plan.pal.onAccent, 2.8)
      ..restore()
      ..restore();
  }

  void _streetSign(Canvas canvas, Inks ink, double glow, double sway) {
    final x = plan.wide - 15, iron = Color.lerp(ink.deep, ink.a, 0.3)!;
    canvas
      ..pill(x - 19, 22, x + 11, 25.6, iron)
      ..pivot(x, 24, angle: sway * 1.4)
      ..line(x, 24, x, 34, iron, 2)
      ..place(x, 49)
      ..solid(_plate, Color.lerp(ink.mid, ink.b, glow)!)
      ..capsule(0, 0, 19, -math.pi / 4, ink.a, ink.paper)
      ..restore()
      ..restore();
  }

  void _plant(Canvas canvas, Inks ink, double sway) {
    for (final (i, (angle, long)) in _leaves.indexed) {
      canvas
        ..place(20, 202, angle: angle + sway * (0.5 + i * 0.12))
        ..scale(long * 0.68, long)
        ..fill(_leaf, plan.pal.good)
        ..fill(_leafShade, kShade)
        ..restore();
    }
    canvas
      ..solid(_pot, ink.b)
      ..pill(4, 197, 36, 205, ink.b)
      ..pill(6, 205, 34, 207, kShade);
  }

  @override
  bool shouldRepaint(_ShopPainter old) =>
      plan != old.plan || works != old.works || handle != old.handle || apart != old.apart;
}

final _board = Solid.round(-38, -14.5, 38, 14.5, 14.5, depth: 3.4);
final _plate = Solid.round(-15, -17, 15, 17, 9, depth: 3);
final _gripPlate = Solid.round(-35, -16, 35, 16, 16, depth: 3);
final _gripCast = _gripPlate.shape.shift(const Offset(1.5, 5));
final _arrow = track(const [Offset(-5, 2.5), Offset(0, -2.5), Offset(5, 2.5)]);
final _pot = Solid(
  softPolygon(const [Offset(6.5, 200), Offset(33.5, 200), Offset(30, 226), Offset(10, 226)], 4),
);

/// One leaf, one unit long, growing up from the origin.
final _leaf = Path()
  ..quadraticBezierTo(0.42, -0.5, 0, -1)
  ..quadraticBezierTo(-0.42, -0.5, 0, 0);
final _leafShade = Path()
  ..quadraticBezierTo(0.42, -0.5, 0, -1)
  ..close();

/// The angle and the length of each leaf of the plant.
const _leaves = [(-1.0, 28.0), (0.95, 29.0), (-0.52, 39.0), (0.48, 41.0), (-0.02, 49.0)];
