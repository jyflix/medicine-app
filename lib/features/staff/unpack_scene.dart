import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';

/// A bag that came back is emptied. It opens, the packs hop out, and each lands on the shelf or
/// in the bin. A pack that is sent to the other place hops across, and the bin only stands open
/// while it is needed. Once [isAway] turns true, its lid falls shut over what is thrown away.
///
/// It shows what the choices below it do, and says nothing by itself.
class UnpackScene extends StatefulWidget {
  const UnpackScene({
    super.key,
    required this.lines,
    required this.waste,
    this.isAway = false,
    required this.onAway,
  });

  final List<OrderLine> lines;

  /// The products that are thrown away.
  final Set<String> waste;
  final bool isAway;

  /// Called when everything is in its place.
  final VoidCallback onAway;

  @override
  State<UnpackScene> createState() => _UnpackSceneState();
}

class _UnpackSceneState extends State<UnpackScene> with TickerProviderStateMixin {
  /// Milliseconds: for the hop of one pack, until the bag begins to open, until it is open, and for
  /// the empty bag to leave.
  static const _hop = 440, _opens = 200, _open = 420, _leaves = 280;

  /// So long after one pack the next one jumps. Many of them have to hurry.
  late final int _gap = math.min(95, 480 ~/ math.max(1, widget.lines.length - 1));

  /// When the last pack has landed.
  late final int _landed = _open + _gap * (widget.lines.length - 1) + _hop;
  late final int _length = _landed + _leaves;

  late final _start = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _length),
  );
  late final _end = AnimationController(vsync: this, duration: const Duration(milliseconds: 720));
  late final _lid = AnimationController(vsync: this, duration: Motion.base);

  /// For each pack 0 on the shelf, 1 in the bin.
  late final _sides = [
    for (final line in widget.lines)
      AnimationController(
        vsync: this,
        duration: Motion.slow,
        value: widget.waste.contains(line.productId) ? 1 : 0,
      ),
  ];
  late final _arts = [for (final line in widget.lines) MedicineArt.line(line, size: _Spots.art)];
  late final _all = Listenable.merge([_start, _end, _lid, ..._sides]);

  /// How many landings have been felt so far.
  int _heard = 0;

  @override
  void initState() {
    super.initState();
    _start.addListener(_listen);
    _end.addStatusListener((status) {
      if (status.isCompleted) widget.onAway();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_start.isDismissed) return;
    if (Motion.reduced(context)) {
      _start.value = 1;
      _lid.value = widget.waste.isEmpty ? 0 : 1;
    } else {
      _start.forward().ignore();
    }
  }

  @override
  void didUpdateWidget(UnpackScene old) {
    super.didUpdateWidget(old);
    final still = Motion.reduced(context);
    for (final (i, line) in widget.lines.indexed) {
      final to = widget.waste.contains(line.productId) ? 1.0 : 0.0;
      if (still) {
        _sides[i].value = to;
      } else {
        _sides[i].animateTo(to).ignore();
      }
    }
    if (still) {
      _lid.value = widget.waste.isEmpty ? 0 : 1;
    } else if (_start.value > _open / _length) {
      _moveLid();
    }
    if (!widget.isAway || old.isAway) return;
    if (still) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onAway());
    } else {
      _end.forward().ignore();
    }
  }

  void _moveLid() => _lid.animateTo(widget.waste.isEmpty ? 0 : 1).ignore();

  /// A tick for each pack that lands. The bin opens as the first one leaves the bag.
  void _listen() {
    final now = _start.value * _length;
    if (now >= _open && _lid.isDismissed) _moveLid();
    final landed = [
      for (var i = 0; i < widget.lines.length; i++)
        if (now >= _open + _gap * i + _hop) i,
    ].length;
    if (landed > _heard) Haptics.tick();
    _heard = landed;
  }

  @override
  void dispose() {
    for (final one in [_start, _end, _lid, ..._sides]) {
      one.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = _Ink.of(context.pal);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final k = math.min(box.maxWidth / 100, 3.5);
          return Center(
            heightFactor: 1,
            child: SizedBox(
              width: 100 * k,
              height: _Spots.height * k,
              child: AnimatedBuilder(animation: _all, builder: (context, _) => _stage(k, ink)),
            ),
          );
        },
      ),
    );
  }

  Widget _stage(double k, _Ink ink) {
    final now = _start.value * _length;
    final bag = (
      open: part(now, _opens.toDouble(), _open.toDouble(), Motion.pop),
      gone: part(now, _landed - 60, _length.toDouble(), Motion.exit),
    );
    final lid = Motion.out.transform(_lid.value) * (1 - part(_end.value, 0.18, 0.5, _falls));
    // What stays on the shelf stands in its middle, and closes up when one leaves.
    final room = [for (final side in _sides) 1 - _Spots.across(side.value)];
    final total = room.fold(0.0, (sum, one) => sum + one);
    final apart = math.min(14.0, 40 / math.max(1, total));
    var taken = -total / 2;
    final behind = <Widget>[], ahead = <Widget>[];
    for (final (i, line) in widget.lines.indexed) {
      final jump = _open + _gap * i.toDouble();
      final place = _Spots.shelfX + apart * (taken + room[i] / 2);
      taken += room[i];
      final pose = _Spots.pose(
        i,
        place,
        out: part(now, jump, jump + _hop),
        side: _sides[i].value,
        end: _end.value,
      );
      (pose.isBehind ? behind : ahead).add(
        Positioned(
          key: ValueKey(line.productId),
          left: pose.at.dx * k - _Spots.art / 2,
          top: pose.at.dy * k - _Spots.art / 2,
          child: Transform.rotate(
            angle: pose.angle,
            child: Transform.scale(scale: pose.size * k / _Spots.art, child: _arts[i]),
          ),
        ),
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _Back(ink, k, bag: bag)),
        ),
        ...behind,
        Positioned.fill(
          child: CustomPaint(
            painter: _Front(ink, k, bag: bag, lid: lid),
          ),
        ),
        ...ahead,
      ],
    );
  }

  static const Curve _falls = _Falls();
}

/// Something that falls, and bounces once.
class _Falls extends Curve {
  const _Falls();

  @override
  double transformInternal(double t) =>
      t < 0.7 ? math.pow(t / 0.7, 2).toDouble() : 1 - 0.14 * toss(t, 0.7, 1);
}

/// How far the bag is open, and how much of it has gone, both from 0 to 1.
typedef _Bag = ({double open, double gone});

/// Where things stand, on a grid 100 wide.
abstract final class _Spots {
  static const height = 56.0;

  /// The size the pictures are drawn at, before they are scaled to fit.
  static const art = 46.0;

  static const board = 40.0, shelfX = 30.0, bagX = 50.0, floor = 51.0, binX = 80.0, rim = 28.0;
  static const _size = 15.5;

  /// How far a pack is over to the bin. The rest of its way it falls.
  static double across(double side) => Curves.easeInOutSine.transform(part(side, 0, 0.85));

  /// Where a pack is. [place] is where on the shelf it stands, or would. [out] runs from 0 in the
  /// bag to 1 where it lands, [side] from 0 on the shelf to 1 in the bin, and [end] while the lid
  /// falls shut. With `isBehind` the front of the bag or of the bin covers it.
  static ({Offset at, double angle, double size, bool isBehind}) pose(
    int i,
    double place, {
    required double out,
    required double side,
    required double end,
  }) {
    final settle = toss(end, 0.3 + 0.05 * i, 0.62 + 0.05 * i) * 3.2;
    final shelf = Offset(place, board - _size / 2);
    final bin = Offset(binX + const [-3.4, 3.6, 0.2][i % 3], rim - 1.5 - (i ~/ 3) * 1.2);
    final lean = const [-0.3, 0.34, 0.1][i % 3];

    // Across from one place to the other: up, over and down.
    final over = across(side);
    var at = Offset(
      lerpDouble(shelf.dx, bin.dx, over)!,
      side < 0.5
          ? lerpDouble(shelf.dy - settle, 9, part(side, 0, 0.5, Curves.easeOutCubic))!
          : lerpDouble(9, bin.dy, part(side, 0.5, 1, Curves.easeInQuad))!,
    );
    var angle = lean * over + 0.7 * lean.sign * toss(side, 0, 1);
    var size = lerpDouble(_size, 13.5, over)!;
    var isBehind = side > 0.88;

    if (out < 1) {
      // Straight up out of the bag, then down to its place.
      final up = part(out, 0, 0.42, Curves.easeOutCubic), down = part(out, 0.3, 1);
      final top = Offset(bagX, lerpDouble(floor - 11, 9, up)!);
      isBehind = out < 0.26 || isBehind && out > 0.9;
      at = Offset(
        lerpDouble(top.dx, at.dx, Curves.easeInOutSine.transform(down))!,
        lerpDouble(top.dy, at.dy, Curves.easeInQuad.transform(down))!,
      );
      angle += 0.6 * (at.dx < bagX ? -1 : 1) * toss(out, 0.1, 1);
      size *= lerpDouble(0.86, 1, up)!;
    }
    // Under the lid.
    if (side > 0.5) at += Offset(0, 11 * part(end, 0, 0.32, Curves.easeInQuad));
    return (at: at, angle: angle, size: size, isBehind: isBehind);
  }
}

final class _Ink {
  _Ink.of(Pal pal) : inks = pal.inks {
    paper = Color.lerp(Color.lerp(pal.accent, pal.onAccent, 0.2), Colors.white, 0.4)!;
    inside = Color.lerp(paper, pal.onAccent, 0.34)!;
    flap = Color.lerp(paper, Colors.white, 0.4)!;
    bin = Color.lerp(pal.muted, inks.warm, 0.28)!;
    lid = pal.muted;
    hollow = Color.lerp(pal.muted, Colors.black, 0.4)!;
  }

  final Inks inks;
  late final Color paper, inside, flap, bin, lid, hollow;
}

/// The pale capsule with a half for each place, the shelf, and the insides of bag and bin.
class _Back extends CustomPainter {
  const _Back(this.ink, this.k, {required this.bag});

  final _Ink ink;
  final double k;
  final _Bag bag;

  static const _split = 60.0;

  @override
  void paint(Canvas canvas, Size size) {
    const round = Radius.circular(24);
    canvas
      ..save()
      ..scale(k)
      ..drawRRect(
        RRect.fromLTRBAndCorners(0, 7, _split - 0.6, 55, topLeft: round, bottomLeft: round),
        Paint()..color = ink.inks.soft,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(_split + 0.6, 7, 100, 55, topRight: round, bottomRight: round),
        Paint()..color = ink.inks.warm,
      );
    // The shelf: a board on two brackets.
    for (final x in const [17.0, 43.0]) {
      canvas.stroke(
        track([Offset(x, _Spots.board + 1), Offset(x, _Spots.board + 7)]),
        ink.inks.mid,
        2.2,
      );
    }
    canvas
      ..pill(8, _Spots.board, 52, _Spots.board + 3.4, ink.inks.a)
      ..gloss(11, _Spots.board + 1.1, 24, _Spots.board + 1.1, 0.8)
      // The dark inside of the bin, over its rim.
      ..pill(_Spots.binX - 9.6, _Spots.rim - 1.6, _Spots.binX + 9.6, _Spots.rim + 3, ink.hollow);
    if (bag.gone < 1) {
      canvas.enterBag(bag);
      if (bag.open > 0) {
        canvas.drawRRect(
          RRect.fromLTRBR(-10, -23 - 4.5 * bag.open, 10, -14, const Radius.circular(1.6)),
          Paint()..color = ink.inside,
        );
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Back old) => true;
}

/// The bin with its lid, and the front of the bag.
class _Front extends CustomPainter {
  const _Front(this.ink, this.k, {required this.bag, required this.lid});

  final _Ink ink;
  final double k;
  final _Bag bag;

  /// 0 shut, 1 wide open.
  final double lid;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(k)
      ..place(_Spots.binX, _Spots.rim);
    _bin(canvas);
    canvas.restore();
    if (bag.gone < 1) {
      canvas.enterBag(bag);
      _bag(canvas);
      canvas.restore();
    }
    canvas.restore();
  }

  void _bin(Canvas canvas) {
    const deep = 21.0;
    canvas.drawPath(
      softPolygon(const [Offset(-10, 0), Offset(10, 0), Offset(8, deep), Offset(-8, deep)], 2.4),
      Paint()..color = ink.bin,
    );
    for (final x in const [-4.2, 0.0, 4.2]) {
      canvas.line(x, 5.5, x * 0.84, deep - 5, kShade, 1.5);
    }
    canvas
      // Its hinge is on the right, away from where things come flying in.
      ..place(10.6, -1.2, angle: 1.95 * lid)
      ..pill(-22, -1.8, 0.6, 1.6, ink.lid)
      ..pill(-13.6, -3.6, -7.8, -1.2, ink.lid)
      ..gloss(-19.5, -0.6, -12, -0.6, 0.8)
      ..restore();
  }

  void _bag(Canvas canvas) {
    final open = bag.open, up = 5 * open;
    const teeth = 7, half = 10.4, shut = 22.0;
    final sheet = Path()
      ..moveTo(-9.6, 0)
      ..quadraticBezierTo(-11.6, 0, -11.6, -2)
      ..lineTo(-half, -shut - up);
    for (var i = 0; i < teeth && up > 0; i++) {
      const step = half * 2 / teeth;
      sheet
        ..lineTo(-half + step * (i + 0.5), -shut - up + math.min(1.8, up))
        ..lineTo(-half + step * (i + 1), -shut - up);
    }
    sheet
      ..lineTo(half, -shut)
      ..lineTo(11.6, -2)
      ..quadraticBezierTo(11.6, 0, 9.6, 0)
      ..close();
    canvas
      ..fill(sheet, ink.paper)
      ..drawRRect(
        RRect.fromLTRBR(-6.6, -14.4, 6.6, -4.4, const Radius.circular(2)),
        Paint()..color = Colors.white,
      )
      ..capsule(0, -9.4, 7, -0.6, ink.inks.a, ink.inks.b);
    if (open < 1) {
      canvas
        ..pivot(0, -shut, sy: 1 - open)
        ..drawRRect(
          RRect.fromLTRBR(-half, -shut, half, -shut + 5, const Radius.circular(1.2)),
          Paint()..color = ink.flap,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Front old) => true;
}

extension on Canvas {
  /// The bag's own place, with the middle of its bottom edge at the origin. Empty, it is folded
  /// flat and pulled away.
  void enterBag(_Bag bag) {
    save();
    translate(_Spots.bagX, _Spots.floor + 14 * bag.gone);
    scale(1 + 0.08 * bag.gone, math.max(0.04, 1 - 0.96 * bag.gone));
  }
}
