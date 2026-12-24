import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// The paper bag an order is packed into. A ticked item leaves its place in the list, flies
/// in an arc over the rim and drops in, and the bag stands a little fuller. When everything
/// is inside, the bag folds shut by itself. Unticking takes the pack out again.
///
/// It needs room above and below: packs fly in from the list underneath, so nothing around
/// it may clip.
class PackingBag extends StatefulWidget {
  const PackingBag({
    super.key,
    required this.order,
    required this.packed,
    required this.spotOf,
    this.onShut,
  });

  final Order order;

  /// The items that are ticked.
  final Set<String> packed;

  /// Where an item's picture is in the list, on the screen. Null when it is out of sight.
  final Rect? Function(String productId) spotOf;

  /// Called when the bag has folded shut, and with false when it opens again.
  final ValueChanged<bool>? onShut;

  @override
  State<PackingBag> createState() => _PackingBagState();
}

class _PackingBagState extends State<PackingBag> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final _World _world = _World(widget.order.lines, widget.packed);
  Duration _before = Duration.zero;
  bool _told = false;

  @override
  void initState() {
    super.initState();
    _told = _world.isShut;
  }

  @override
  void didUpdateWidget(PackingBag old) {
    super.didUpdateWidget(old);
    _world.follow(widget.order.lines, widget.packed, _spotIn);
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
    _ticker.dispose();
    _world.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = _Ink.of(context.pal);
    return Semantics(
      container: true,
      label: widget.packed.length == widget.order.lines.length
          ? 'Everything is in the bag'
          : '${widget.packed.length} of ${count(widget.order.lines.length, 'item')} in the bag',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return AnimatedBuilder(
            animation: _world,
            builder: (context, label) {
              final bag = _Bag(_world, size);
              Widget show(_Pack p) => _place(p, bag);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: CustomPaint(painter: _Back(bag, ink))),
                  for (final p in _world.packs)
                    if (!p.isAhead && !_world.isHidden(p)) show(p),
                  Positioned.fill(child: CustomPaint(painter: _Front(bag, ink))),
                  Positioned(
                    left: bag.label.dx,
                    top: bag.label.dy,
                    child: FractionalTranslation(
                      translation: const Offset(-0.5, -0.5),
                      child: Transform.scale(scale: bag.k / _Bag.most, child: label),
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
  _World(List<OrderLine> lines, Set<String> packed) {
    for (final l in lines.where((l) => packed.contains(l.productId))) {
      packs.add(_Pack(l, seat: _seats++, inside: true));
    }
    _total = lines.length;
    _settle();
    finish();
  }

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
  bool get _closing => _total > 0 && packs.where((p) => p.goingIn).length == _total;
  bool get isShut => _closing && fold >= 1;

  bool get resting =>
      packs.every((p) => !p.flying && p.under.resting) &&
      full.resting &&
      squash.resting &&
      sinceLanding > 0.5 &&
      fold == (_closing ? 1 : 0);

  /// Packs at the bottom are only there in the mind.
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

// ── What it looks like ──────────────────────────────────────────────────────

/// The bag at one moment. It is drawn in units of which it is about 55 high when open, with
/// the origin in the middle of its bottom edge.
final class _Bag {
  _Bag(_World world, this.size)
    : full = world.full.at,
      squash = world.squash.at,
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
  const _Back(this.bag, this.ink);

  final _Bag bag;
  final _Ink ink;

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
    canvas
      ..restore()
      ..pill(-31, -0.6, 31, 1.8, ink.inks.mid)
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
    canvas.restore();
    if (bag.puff > 0 && bag.puff < 1) _sparks(canvas);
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
