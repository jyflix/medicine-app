import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

// The bag scene of an order. `_World` moves everything on one clock: the packs, and how the bag
// gives, fills and folds. `_Bag` works out the shape of the bag at one moment, and `_Back` and
// `_Front` paint it with the packs between them. `_Ride` is the scooter that fetches it at the end.

/// The paper bag an order is packed into. A ticked item leaves its place in the list, flies
/// in an arc over the rim and drops in, and the bag stands a little fuller. When everything
/// is inside, the bag folds shut by itself. Unticking takes the pack out again. At last the
/// rider's scooter fetches it.
///
/// It needs room above and below: packs fly in from the list underneath, so nothing around
/// it may clip.
class PackingBag extends StatefulWidget {
  const PackingBag({
    super.key,
    required this.order,
    required this.packed,
    required this.spotOf,
    this.isHeldOpen = false,
    this.onShut,
    this.leaves = false,
    this.onGone,
  });

  final Order order;

  /// The items that are ticked.
  final Set<String> packed;

  /// Where an item's picture is in the list, on the screen. Null when it is out of sight.
  final Rect? Function(String productId) spotOf;

  /// Somebody has opened it once more, so it stays that way although everything is inside.
  final bool isHeldOpen;

  /// Called when the bag has folded shut, and with false when it opens again.
  final ValueChanged<bool>? onShut;

  /// The rider has given the right code. Turning it true brings the scooter in, the bag jumps
  /// into its box, and they ride off.
  final bool leaves;

  /// Called when they pull away. Nothing has to wait for the rest.
  final VoidCallback? onGone;

  @override
  State<PackingBag> createState() => _PackingBagState();
}

class _PackingBagState extends State<PackingBag> with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final _ride = AnimationController(vsync: this, duration: _Ride.length);
  double _rideBefore = 0;
  late final _World _world = _World(widget.order.lines, widget.packed, held: widget.isHeldOpen);
  Duration _before = Duration.zero;
  bool _told = false;

  @override
  void initState() {
    super.initState();
    _told = _world.isShut;
    _ride.addListener(_onRide);
  }

  @override
  void didUpdateWidget(PackingBag old) {
    super.didUpdateWidget(old);
    if (widget.leaves && !old.leaves) _ride.forward(from: _rideBefore = 0);
    _world
      ..held = widget.isHeldOpen
      ..follow(widget.order.lines, widget.packed, _spotIn);
    if (Motion.reduced(context)) {
      _world.finish();
      _tell();
      return;
    }
    if (!_world.resting && !_ticker.isActive) {
      _before = Duration.zero;
      _ticker.start();
    }
  }

  /// Where an item's picture is, seen from the bag.
  Rect? _spotIn(String id) {
    final spot = widget.spotOf(id);
    final box = context.findRenderObject();
    if (spot == null || box is! RenderBox || !box.hasSize) return null;
    return spot.shift(-box.localToGlobal(Offset.zero));
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _before).inMicroseconds / Duration.microsecondsPerSecond;
    _before = elapsed;
    final landed = _world.landed;
    // A phone that hiccups should not see things jump through each other.
    _world.step(math.min(dt, 0.1));
    if (_world.landed > landed) Haptics.tick();
    _tell();
    if (_world.resting) _ticker.stop();
  }

  void _onRide() {
    final now = _ride.value;
    bool passes(double moment) => _rideBefore < _Ride.share(moment) && now >= _Ride.share(moment);
    if (passes(_Ride.shuts)) Haptics.snap();
    if (passes(_Ride.goes)) widget.onGone?.call();
    _rideBefore = now;
  }

  void _tell() {
    if (_told == _world.isShut) return;
    _told = _world.isShut;
    if (_told) Haptics.snap();
    final tell = widget.onShut;
    if (tell == null) return;
    // The page around it may be in the middle of building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) tell(_world.isShut);
    });
  }

  @override
  void dispose() {
    _ride.dispose();
    _ticker.dispose();
    _world.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = _Ink.of(pal), look = ScooterLook.of(pal);
    final screen = MediaQuery.sizeOf(context).width;
    return Semantics(
      container: true,
      liveRegion: widget.leaves,
      label: widget.leaves
          ? 'The rider has the bag'
          : widget.packed.length == widget.order.lines.length
          ? 'Everything is in the bag'
          : '${widget.packed.length} of ${count(widget.order.lines.length, 'item')} in the bag',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return AnimatedBuilder(
            animation: Listenable.merge([_world, _ride]),
            builder: (context, label) {
              final ride = widget.leaves ? _Ride(_ride.value, size, screen) : null;
              final bag = _Bag(_world, size, crouch: ride?.crouch ?? 0);
              final front = _Front(bag, ink);
              Widget show(_Pack p) => _place(p, bag);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(painter: _Back(bag, ink, road: ride?.road ?? 0)),
                  ),
                  if (ride != null)
                    Positioned.fill(child: CustomPaint(painter: _Fetch(ride, look, front))),
                  for (final p in _world.packs)
                    if (!p.isAhead && !_world.isHidden(p)) show(p),
                  if (ride == null || !ride.isIn)
                    Positioned.fill(
                      child: Transform(
                        origin: bag.point(0, 0),
                        transform: ride?.jump(bag) ?? Matrix4.identity(),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(child: CustomPaint(painter: front)),
                            Positioned(
                              left: bag.label.dx,
                              top: bag.label.dy,
                              child: FractionalTranslation(
                                translation: const Offset(-0.5, -0.5),
                                child: Transform.scale(scale: bag.k / _Bag.most, child: label),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final p in _world.packs)
                    if (p.isAhead) show(p),
                ],
              );
            },
            child: _Label(world: _world, order: widget.order),
          );
        },
      ),
    );
  }

  Widget _place(_Pack p, _Bag bag) {
    final pose = p.pose(bag);
    return Positioned(
      key: ValueKey(p.line.productId),
      left: pose.at.dx - _Pack.size / 2,
      top: pose.at.dy - _Pack.size / 2,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: pose.angle,
          child: Transform.scale(scale: pose.scale, child: p.art),
        ),
      ),
    );
  }
}

/// What is written on the bag: whose it is and how far the packing has come.
class _Label extends StatelessWidget {
  const _Label({required this.world, required this.order});

  final _World world;
  final Order order;

  static const _ink = Color(0xFF1B2430), _quiet = Color(0xFF5B6572);

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: SizedBox(
      width: 66,
      height: 54,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            order.number,
            maxLines: 1,
            style: numberStyle(10.5, weight: FontWeight.w600, color: _quiet),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ListenableBuilder(
              listenable: world,
              builder: (context, _) => Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  RollingNumber(
                    value: world.landed,
                    style: numberStyle(26, color: _ink).copyWith(height: 1.15),
                  ),
                  Text(
                    ' of ${order.lines.length}',
                    style: numberStyle(13, weight: FontWeight.w600, color: _quiet),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

// ── What moves ──────────────────────────────────────────────────────────────

/// A value that follows its goal on a spring.
final class _Spring {
  _Spring(this.at, {this.pull = 220, this.drag = 19}) : goal = at;

  double at, goal, speed = 0;
  final double pull, drag;

  bool get resting => (goal - at).abs() < 0.002 && speed.abs() < 0.02;

  void step(double dt) {
    speed += ((goal - at) * pull - speed * drag) * dt;
    at += speed * dt;
    if (resting) finish();
  }

  void finish() {
    at = goal;
    speed = 0;
  }
}

/// One item on its way between the list and the bag.
final class _Pack {
  _Pack(this.line, {required this.seat, required bool inside})
    : way = inside ? 1.0 : 0.0,
      goingIn = inside;

  /// The size of the picture in the list. In the bag it is scaled to fit.
  static const size = 52.0;

  /// Up to here it rises in front of the bag. After that it falls in behind the front.
  static const _over = 0.6;

  /// How long the flight between the list and the bag takes.
  static const _seconds = 0.58;

  final OrderLine line;
  late final Widget art = MedicineArt.line(line, size: size);

  /// Decides which side of the bag it lands on, so that neighbours do not hide each other.
  final int seat;

  /// 0 in the list, 1 in the bag.
  double way;
  bool goingIn;

  /// The place in the list it leaves from or goes back to.
  Rect? spot;

  /// How many packs lie on top of it.
  final under = _Spring(0, pull: 150, drag: 17);

  bool get inside => way >= 1;
  bool get outside => way <= 0;
  bool get flying => goingIn ? !inside : !outside;
  bool get isAhead => way < _over;

  void step(double dt) {
    if (flying) way = (way + (goingIn ? dt : -dt) / _seconds).clamp(0.0, 1.0);
    under.step(dt);
  }

  ({Offset at, double angle, double scale}) pose(_Bag bag) {
    final fits = _Bag.packSize * bag.k / size;
    final lean = const [-0.25, 0.28, 0.04][seat % 3];
    final rest = bag.point(const [-9.6, 9.2, -0.6][seat % 3], bag.rimAt + _above(bag));
    if (inside) return (at: rest, angle: lean, scale: fits);

    // Out of sight in the list, it comes up from below the bag.
    final from = spot?.center ?? Offset(rest.dx, bag.size.height + size);
    // As high as it can go without disappearing under the title.
    final top = math.max(bag.point(0, bag.rimAt + 15).dy, size * fits * 0.62);
    final x = lerpDouble(from.dx, rest.dx, Curves.easeInOutSine.transform(part(way, 0, 0.8)))!;
    final y = isAhead
        ? lerpDouble(from.dy, top, Curves.easeOutCubic.transform(way / _over))!
        : lerpDouble(top, rest.dy, Curves.easeInQuad.transform(part(way, _over, 1)))!;
    final bigger = 1 + 0.16 * math.sin(math.pi * part(way, 0, 0.7));
    return (
      at: Offset(x, y),
      angle: lean * part(way, 0.1, 1) + 0.5 * lean.sign * math.sin(math.pi * way),
      scale: lerpDouble(1, fits, Curves.easeInOut.transform(part(way, 0.15, 0.9)))! * bigger,
    );
  }

  /// How far its middle is above the rim: the last one in stands out the most.
  double _above(_Bag bag) {
    final n = under.at;
    final up = n < 1 ? lerpDouble(3.4, -2.2, n)! : lerpDouble(-2.2, -5.4, math.min(1, n - 1))!;
    return up - 10 * part(n, 2, 3) - 17 * Curves.easeIn.transform(part(bag.fold, 0, 0.3));
  }
}

/// Everything that moves in the scene, on one clock.
final class _World extends ChangeNotifier {
  _World(List<OrderLine> lines, Set<String> packed, {required this.held}) {
    for (final l in lines.where((l) => packed.contains(l.productId))) {
      packs.add(_Pack(l, seat: _seats++, inside: true));
    }
    _total = lines.length;
    _settle();
    finish();
  }

  /// Whether it stays open even when it is full.
  bool held;

  final packs = <_Pack>[];
  int _seats = 0;
  int _total = 0;

  /// 0 empty, 1 with everything in it.
  final full = _Spring(0, pull: 160, drag: 13);

  /// Above 0 it is pressed flat, below 0 stretched. Each landing gives it a push.
  final squash = _Spring(0, pull: 420, drag: 15);

  /// 0 open, 1 folded over with the sticker on.
  double fold = 0;

  /// A short breath between the last pack and the fold.
  double _hold = 0;

  /// Seconds since something fell in.
  double sinceLanding = 10;

  static const _foldSeconds = 0.95;

  int get landed => packs.where((p) => p.inside && p.goingIn).length;
  bool get _closing => !held && _total > 0 && packs.where((p) => p.goingIn).length == _total;
  bool get isShut => _closing && fold >= 1;

  bool get resting =>
      packs.every((p) => !p.flying && p.under.resting) &&
      full.resting &&
      squash.resting &&
      sinceLanding > 0.5 &&
      fold == (_closing ? 1 : 0);

  /// Whether a pack lies so deep in the bag, or under its folded top, that it is not drawn.
  bool isHidden(_Pack p) => p.inside && (p.under.at > 2.9 || fold > 0.4);

  void follow(List<OrderLine> lines, Set<String> packed, Rect? Function(String id) spotOf) {
    final here = {for (final l in lines) l.productId};
    _total = lines.length;
    packs.removeWhere((p) => !here.contains(p.line.productId));
    for (final p in packs) {
      final wanted = packed.contains(p.line.productId);
      if (wanted == p.goingIn) continue;
      p
        ..goingIn = wanted
        ..spot = spotOf(p.line.productId);
    }
    final known = {for (final p in packs) p.line.productId};
    for (final l in lines) {
      if (known.contains(l.productId) || !packed.contains(l.productId)) continue;
      packs.add(
        _Pack(l, seat: _seats++, inside: false)
          ..goingIn = true
          ..spot = spotOf(l.productId),
      );
    }
    _settle();
    notifyListeners();
  }

  /// Tells everything where it should end up.
  void _settle() {
    final inside = [...packs.where((p) => p.inside)];
    for (final (i, p) in inside.indexed) {
      p.under.goal = (inside.length - 1 - i).toDouble();
    }
    full.goal = _total == 0 ? 0 : inside.length / _total;
  }

  void step(double seconds) {
    // Springs only behave in small steps.
    for (var left = seconds; left > 0; left -= 1 / 120) {
      _step(math.min(left, 1 / 120));
    }
    packs.removeWhere((p) => p.outside && !p.goingIn);
    notifyListeners();
  }

  void _step(double dt) {
    sinceLanding += dt;
    for (final p in [...packs]) {
      final wasIn = p.inside;
      // The bag has to open before anything can come out of it.
      if (!p.goingIn && p.inside && fold > 0.25) continue;
      p.step(dt);
      if (p.inside == wasIn) continue;
      if (p.inside) {
        // The last one in lies on top.
        packs
          ..remove(p)
          ..add(p);
        squash.speed += 7;
        sinceLanding = 0;
      } else {
        squash.speed -= 4;
      }
      _settle();
    }
    full.step(dt);
    squash.step(dt);
    final done = _closing && packs.every((p) => p.inside);
    _hold = done ? _hold + dt : 0;
    if (done && _hold > 0.16) {
      fold = math.min(1, fold + dt / _foldSeconds);
    } else if (!_closing) {
      fold = math.max(0, fold - dt * 2.4 / _foldSeconds);
    }
  }

  /// Puts everything where it would come to rest.
  void finish() {
    for (final p in packs) {
      p.way = p.goingIn ? 1 : 0;
    }
    packs.removeWhere((p) => p.outside);
    _settle();
    for (final p in packs) {
      p.under.finish();
    }
    full.finish();
    squash.finish();
    fold = _closing ? 1 : 0;
    sinceLanding = 10;
    notifyListeners();
  }
}

/// The scooter that fetches the bag, at one moment. It comes in from the left behind the
/// counter, its box snaps up the bag, and it rides off to the right.
final class _Ride {
  _Ride(double value, this.size, this.screen) : now = value * length.inMilliseconds;

  static const length = Duration(milliseconds: 1240);

  /// When things happen, in milliseconds.
  static const _stops = 400.0, _jumps = 350.0, _lands = 660.0, shuts = 750.0, goes = 1060.0;

  static double share(double moment) => moment / length.inMilliseconds;

  final double now;
  final Size size;

  /// How wide the phone is. The bag stands in the middle of it.
  final double screen;

  /// Pixels per unit of the scooter.
  late final double s = math.min(1.08, (size.height - _Bag._ground - 6) / ScooterPainter.height);

  /// How wide the box opens. At 1 a bag would not fit through.
  static const _wide = 1.5;

  /// The middle of the open box and the bag's bottom in it, in units of the scooter, and how
  /// large the bag is there.
  static const _box = Offset(-92, -84), _fits = 0.76;

  /// The road is where the counter is.
  double get _ground => size.height - _Bag._ground;

  /// The middle between the wheels.
  late final double x = () {
    final stop = size.width / 2 - (_box.dx + 5) * s, half = screen / 2;
    return stop -
        (stop - size.width / 2 + half + 110 * s) * (1 - part(now, 0, _stops, Curves.easeOutCubic)) +
        (half + 130 * s) * part(now, shuts + 10, 1240, Curves.easeInQuad);
  }();

  /// The line under the bag runs out to both sides and is a road for a moment.
  double get road => part(now, 0, 260, Motion.out);

  double get crouch => 0.5 * toss(now, _jumps - 110, _jumps + 20);

  double get _hop => part(now, _jumps, _lands);

  /// Whether it has begun to fall into the box. From then on the scooter draws it, because one half
  /// of the box is in front of it.
  bool get isIn => _hop > 0.7;

  /// The bottom of the bag, seen from the middle between the wheels, in units of the scooter.
  Offset get _bagAt {
    final from = Offset((size.width / 2 - x) / s, 0), t = _hop;
    return Offset.lerp(from, _box, t)!.translate(0, -4 * 84 * t * (1 - t));
  }

  double get _turn => -0.3 * math.sin(math.pi * _hop);

  /// Takes the bag from its place on the counter up into the air.
  Matrix4 jump(_Bag bag) {
    final at = _bagAt * s;
    final fits = lerpDouble(1, _fits * s / bag.k, Curves.easeInOut.transform(part(_hop, 0, 0.7)))!;
    return Matrix4.translationValues(at.dx + x - size.width / 2, at.dy, 0)
      ..rotateZ(_turn)
      ..scaleByDouble(fits, fits, 1, 1);
  }

  void paint(Canvas canvas, ScooterLook look, _Front bag) {
    final open = _wide * (part(now, 170, 390, Motion.pop) - part(now, shuts - 90, shuts));
    // As the box closes the bag goes with the half that moves.
    final tucked = part(now, shuts - 90, shuts);
    final landed = now > _lands ? wobble((now - _lands) / 1000, speed: 26, fade: 9) : 0.0;
    canvas
      ..save()
      ..translate(x, _ground)
      ..scale(s);
    ScooterPainter(
      look: look,
      cargo: !isIn
          ? null
          : (canvas) {
              final at = Offset.lerp(_bagAt, _box + const Offset(19, 2), tucked)!;
              final fits = lerpDouble(_fits, 0.6, tucked)!;
              canvas
                ..translate(at.dx - ScooterPainter.backSeat.dx, at.dy - ScooterPainter.backSeat.dy)
                ..rotate(_turn)
                ..scale(fits);
              bag.draw(canvas);
            },
      pose: ScooterPose(
        wheels: x / s / ScooterPainter.wheelRadius,
        lean: 0.9 * toss(now, _stops - 200, _stops + 160) - 1.1 * toss(now, shuts, shuts + 420),
        squash: 1.2 * landed,
        foot: part(now, _stops - 60, _stops + 40) - part(now, shuts, shuts + 90),
        wind: 1 - part(now, _stops - 160, _stops + 60) + part(now, shuts + 60, shuts + 260),
        time: now / 1000,
        open: math.max(0, open),
      ),
    ).draw(canvas);
    canvas.restore();
  }
}

class _Fetch extends CustomPainter {
  const _Fetch(this.ride, this.look, this.bag);

  final _Ride ride;
  final ScooterLook look;
  final _Front bag;

  @override
  void paint(Canvas canvas, Size size) => ride.paint(canvas, look, bag);

  @override
  bool shouldRepaint(_Fetch old) => true;
}

// ── What it looks like ──────────────────────────────────────────────────────

/// The bag at one moment. It is drawn in units of which it is about 55 high when open, with
/// the origin in the middle of its bottom edge.
final class _Bag {
  _Bag(_World world, this.size, {double crouch = 0})
    : full = world.full.at,
      squash = world.squash.at + crouch,
      fold = world.fold,
      puff = part(world.sinceLanding, 0, 0.42),
      k = math.min(most, (size.height - _ground - 4) / 73);

  /// Pixels per unit at full size.
  static const most = 2.7;
  static const packSize = 20.0;
  static const _ground = 12.0;

  final Size size;
  final double full, squash, fold, puff, k;

  /// How far the top has turned over, as an angle in half turns.
  late final double turn = Curves.easeInOutSine.transform(part(fold, 0.26, 0.68));

  /// Where it folds, and how much is above that.
  late final double shut = lerpDouble(38, 42.5, full)!;
  static const strip = 12.5;

  late final double top = lerpDouble(20.4, 23, full)!;
  late final double foot = lerpDouble(18.6, 20.8, full)!;
  late final double belly = lerpDouble(0, 2.2, full)!;

  /// The rim above the fold, or below it once it has turned over.
  late final double lift = strip * math.cos(math.pi * turn);
  late final double rimAt = shut + math.max(0, lift);

  double get sx => 1 + 0.35 * squash;
  double get sy => 1 - 0.45 * squash;

  /// A spot on the bag in pixels of the scene, [y] counted upwards.
  Offset point(double x, double y) =>
      Offset(size.width / 2 + x * k * sx, size.height - _ground - y * k * sy);

  /// Low enough to stay clear of the top when that folds over.
  static const labelAt = 16.4;

  Offset get label => point(0, labelAt);

  void enter(Canvas canvas, {bool squashed = true}) => canvas
    ..save()
    ..translate(size.width / 2, size.height - _ground)
    ..scale(k * (squashed ? sx : 1), k * (squashed ? sy : 1));
}

final class _Ink {
  _Ink.of(Pal pal) : inks = pal.inks {
    paper = Color.lerp(Color.lerp(pal.accent, pal.onAccent, 0.2), Colors.white, 0.4)!;
    inside = Color.lerp(paper, pal.onAccent, 0.34)!;
    flap = Color.lerp(paper, Colors.white, 0.4)!;
    crease = pal.onAccent.withValues(alpha: 0.16);
  }

  final Inks inks;
  late final Color paper, inside, flap, crease;
}

/// The pale capsule everything stands in front of, and the inside of the bag.
class _Back extends CustomPainter {
  const _Back(this.bag, this.ink, {this.road = 0});

  final _Bag bag;
  final _Ink ink;

  /// How far the line it stands on runs out to the edges.
  final double road;

  @override
  void paint(Canvas canvas, Size size) {
    bag.enter(canvas, squashed: false);
    canvas.place(0, -28.5, angle: -0.62);
    for (final (left, color) in [(true, ink.inks.soft), (false, ink.inks.warm)]) {
      const r = Radius.circular(22);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          left ? -39 : -0.1,
          -22,
          left ? 0.1 : 39,
          22,
          topLeft: left ? r : Radius.zero,
          bottomLeft: left ? r : Radius.zero,
          topRight: left ? Radius.zero : r,
          bottomRight: left ? Radius.zero : r,
        ),
        Paint()..color = color,
      );
    }
    final line = lerpDouble(31, 420 / bag.k, road)!;
    canvas
      ..restore()
      ..pill(-line, -0.6, line, 1.8, ink.inks.mid)
      ..restore();

    if (bag.turn >= 0.5) return;
    bag.enter(canvas);
    canvas
      ..drawRRect(
        RRect.fromLTRBR(
          -bag.top + 0.9,
          -bag.shut - math.max(0, bag.lift) - 4.4 * math.cos(math.pi * bag.turn),
          bag.top - 0.9,
          6 - bag.shut,
          const Radius.circular(1.8),
        ),
        Paint()..color = ink.inside,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Back old) => true;
}

/// The front of the bag, its label, the strip that folds over and the sticker on it.
class _Front extends CustomPainter {
  const _Front(this.bag, this.ink);

  final _Bag bag;
  final _Ink ink;

  static final _shade = Paint()..color = Colors.black.withValues(alpha: 0.09);

  @override
  void paint(Canvas canvas, Size size) {
    bag.enter(canvas);
    draw(canvas);
    canvas.restore();
    if (bag.puff > 0 && bag.puff < 1) _sparks(canvas);
  }

  /// The bag in its own units, with the middle of its bottom edge at the origin.
  void draw(Canvas canvas) {
    final fill = Paint();
    final up = math.max(0.0, bag.lift);
    final sheet = _sheet(up);
    canvas
      ..drawPath(sheet, fill..color = ink.paper)
      ..save()
      ..clipPath(sheet)
      // The side that lies in the shade.
      ..drawPath(
        track([
          Offset(bag.top * 0.66, -bag.shut - strip),
          Offset(bag.foot * 0.62 + bag.belly, -bag.shut * 0.45),
          Offset(bag.foot * 0.6, 4),
          const Offset(40, 4),
          Offset(40, -bag.shut - strip),
        ])..close(),
        _shade,
      )
      ..restore();
    // An empty bag still shows how it was folded.
    if (bag.full < 0.6) {
      final crease = ink.crease.withValues(alpha: ink.crease.a * (1 - bag.full / 0.6));
      canvas
        ..line(-bag.foot + 1.4, -1.2, -bag.foot * 0.45, -9.5, crease, 0.7)
        ..line(bag.foot * 0.34, -9.5, -bag.foot * 0.45, -9.5, crease, 0.7);
    }
    canvas
      ..place(0, -_Bag.labelAt, angle: -0.03)
      ..drawRRect(
        RRect.fromLTRBR(-13.2, -10.4, 13.2, 11.2, const Radius.circular(3.4)),
        Paint()..color = Colors.black.withValues(alpha: 0.07),
      )
      ..drawRRect(
        RRect.fromLTRBR(-13.2, -11, 13.2, 10.4, const Radius.circular(3.4)),
        fill..color = Colors.white,
      )
      ..restore();
    if (bag.lift < 0) {
      canvas
        ..drawPath(_flap(1.3 - bag.lift), _shade)
        ..drawPath(_flap(-bag.lift), fill..color = ink.flap);
    }
    final sticker = Motion.pop.transform(part(bag.fold, 0.7, 1));
    if (sticker > 0) {
      canvas
        ..place(0, -bag.shut + strip * 0.62, angle: -0.5, size: sticker)
        ..capsule(0, 0, 15.5, 0, ink.inks.a, ink.inks.b)
        ..restore();
    }
  }

  static const strip = _Bag.strip;

  /// Three short strokes that fly up out of the bag when something lands in it.
  void _sparks(Canvas canvas) {
    final t = bag.puff, size = math.sin(math.pi * t);
    for (final (i, angle) in const [-2.45, -1.57, -0.7].indexed) {
      final way = Offset.fromDirection(angle) * bag.k;
      final from = bag.point(math.cos(angle) * 15, bag.rimAt + 4) + way * (4 + 11 * t);
      canvas.drawLine(
        from,
        from + way * 4 * size,
        Paint()
          ..color = i == 1 ? ink.inks.b : ink.inks.a
          ..strokeWidth = 2.2 * bag.k * math.min(1, size * 1.6)
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  /// Runs along a zigzag edge from left to right.
  void _teeth(Path path, double y, double tip) {
    const teeth = 9;
    final step = bag.top * 2 / teeth;
    for (var i = 0; i < teeth; i++) {
      path
        ..lineTo(-bag.top + step * (i + 0.5), y + tip)
        ..lineTo(-bag.top + step * (i + 1), y);
    }
  }

  Path _sheet(double up) {
    final _Bag(:top, :foot, :belly, :shut) = bag;
    final path = Path()
      ..moveTo(-foot + 3.6, 0)
      ..quadraticBezierTo(-foot - 0.2, 0, -foot - 0.3, -4)
      ..quadraticBezierTo(-(top + foot) / 2 - belly * 2, -shut * 0.5, -top, -shut)
      ..lineTo(-top, -shut - up);
    if (up > 0) _teeth(path, -shut - up, math.min(2, up));
    return path
      ..lineTo(top, -shut)
      ..quadraticBezierTo((top + foot) / 2 + belly * 2, -shut * 0.5, foot + 0.3, -4)
      ..quadraticBezierTo(foot + 0.2, 0, foot - 3.6, 0)
      ..close();
  }

  Path _flap(double down) {
    final path = Path()
      ..moveTo(-bag.top, -bag.shut)
      ..lineTo(-bag.top, -bag.shut + down);
    _teeth(path, -bag.shut + down, math.min(2, down));
    return path
      ..lineTo(bag.top, -bag.shut)
      ..close();
  }

  @override
  bool shouldRepaint(_Front old) => true;
}
