import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The box from the wholesaler. It opens, the next packs look out of it, and each that is
/// written down hops over to the shelf. Small, because the work is below it.
class BoxScene extends StatefulWidget {
  const BoxScene({super.key, required this.pictures, required this.unpacked});

  /// What was ordered, by product id, in the order it is worked through.
  final Map<String, Widget> pictures;

  /// The products that are written down.
  final Set<String> unpacked;

  static const height = 112.0;

  /// The size the pictures come in.
  static const picture = 42.0;

  @override
  State<BoxScene> createState() => _BoxSceneState();
}

class _BoxSceneState extends State<BoxScene> with TickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  /// For each product 0 in the box, 1 on the shelf.
  final _hops = <String, AnimationController>{};

  @override
  void initState() {
    super.initState();
    _meetAll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_open.isDismissed) return;
    Motion.reduced(context) ? _open.value = 1 : _open.forward().ignore();
  }

  @override
  void didUpdateWidget(BoxScene old) {
    super.didUpdateWidget(old);
    _meetAll();
    for (final MapEntry(key: id, value: hop) in _hops.entries) {
      final to = widget.unpacked.contains(id) ? 1.0 : 0.0;
      if (Motion.reduced(context)) {
        hop.value = to;
      } else {
        hop.animateTo(to).ignore();
      }
    }
  }

  /// Something that nobody ordered can turn up later.
  void _meetAll() {
    for (final id in widget.pictures.keys) {
      _hops.putIfAbsent(
        id,
        () =>
            AnimationController(
              vsync: this,
              duration: const Duration(milliseconds: 560),
              value: widget.unpacked.contains(id) ? 1 : 0,
            )..addStatusListener((status) {
              if (status.isCompleted) Haptics.tick();
            }),
      );
    }
  }

  @override
  void dispose() {
    _open.dispose();
    for (final hop in _hops.values) {
      hop.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = _Ink.of(context.pal);
    return ExcludeSemantics(
      child: SizedBox(
        height: BoxScene.height,
        child: LayoutBuilder(
          builder: (context, box) => AnimatedBuilder(
            animation: Listenable.merge([_open, ..._hops.values]),
            builder: (context, _) => _stage(box.maxWidth, ink),
          ),
        ),
      ),
    );
  }

  Widget _stage(double width, _Ink ink) {
    final open = _open.value;
    final from = _Spots.shelfFrom, to = width - 26;
    var shelved = 0.0;
    for (final id in widget.pictures.keys) {
      shelved += _hops[id]!.value;
    }
    // The shelf fills from its left end. When it is full, the packs move closer together.
    final apart = math.min(BoxScene.picture * 0.94, (to - from) / math.max(1, shelved));
    var before = 0.0, waiting = 0.0;
    final behind = <Widget>[], ahead = <Widget>[];
    for (final MapEntry(key: id, value: art) in widget.pictures.entries) {
      final hop = _hops[id]!.value;
      final rank = waiting, place = from + apart * (before + 0.5);
      before += hop;
      waiting += 1 - hop;
      // Deep in the box nobody sees it.
      if (hop == 0 && rank >= 3) continue;
      final pose = _Spots.pose(hop, rank, place, part(open, 0.45, 1, Motion.out));
      (pose.isBehind ? behind : ahead).add(
        Positioned(
          key: ValueKey(id),
          left: pose.at.dx - BoxScene.picture / 2,
          top: pose.at.dy - BoxScene.picture / 2,
          child: Transform.rotate(angle: pose.angle, child: art),
        ),
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: CustomPaint(painter: _Back(ink))),
        // What comes next stands in front of what comes later.
        ...behind.reversed,
        Positioned.fill(
          child: CustomPaint(painter: _Front(ink, part(open, 0.1, 0.75, Motion.pop))),
        ),
        ...ahead,
      ],
    );
  }
}

/// The box while it is shut, small enough for a card that leads to it.
class BoxMark extends StatelessWidget {
  const BoxMark({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _Mark(_Ink.of(context.pal)));
}

/// The shut box on the pale capsule that lies behind all pictures of the app.
class _Mark extends CustomPainter {
  const _Mark(this.ink);

  final _Ink ink;

  @override
  void paint(Canvas canvas, Size size) {
    const half = 47.0, tall = 30.0, round = Radius.circular(tall);
    canvas
      ..save()
      ..scale(size.width / 100, size.height / 100)
      ..place(50, 50, angle: -0.62)
      ..drawRRect(
        RRect.fromLTRBAndCorners(-half, -tall, 0.2, tall, topLeft: round, bottomLeft: round),
        Paint()..color = ink.inks.soft,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(-0.2, -tall, half, tall, topRight: round, bottomRight: round),
        Paint()..color = ink.inks.warm,
      )
      ..restore()
      ..pill(18, 78, 82, 81, ink.inks.mid)
      ..translate(50 - _Spots.boxX, 80 - _Spots.floor);
    _Front(ink, 0).paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Mark old) => old.ink.inks != ink.inks;
}

/// Where things are in the picture, in logical pixels. The box stands around [boxX], [half] of its
/// width to each side, from its [rim] down to the [floor]. The shelf is a [board] that begins at
/// [shelfFrom].
abstract final class _Spots {
  static const boxX = 64.0, floor = 99.0, half = 35.0, rim = 55.0, board = 82.0, shelfFrom = 128.0;

  /// How the next three look out of the box. The others are still at the bottom.
  static const _seats = [
    (at: Offset(-13, -6), angle: -0.16),
    (at: Offset(14, -9), angle: 0.2),
    (at: Offset(1, -4), angle: 0.02),
    (at: Offset(1, 30), angle: 0.0),
  ];

  /// Where a pack is. [hop] runs from 0 in the box to 1 on the shelf. [rank] is its turn among
  /// those that are still in the box, [place] its spot on the shelf, and [risen] how far the packs
  /// have come up since the box was opened, from 0 to 1. With `isBehind` the front of the box
  /// covers it.
  static ({Offset at, double angle, bool isBehind}) pose(
    double hop,
    double rank,
    double place,
    double risen,
  ) {
    final low = _seats[math.min(rank.floor(), 3)], high = _seats[math.min(rank.ceil(), 3)];
    final between = rank - rank.floor();
    final seat = const Offset(boxX, rim) + Offset.lerp(low.at, high.at, between)!;
    final inBox = Offset(seat.dx, lerpDouble(rim + 34, seat.dy, risen)!);
    final lean = lerpDouble(low.angle, high.angle, between)!;
    if (hop == 0) return (at: inBox, angle: lean, isBehind: true);
    // Up out of the box, over and down.
    final shelf = Offset(place, board - BoxScene.picture / 2);
    return (
      at: Offset(
        lerpDouble(inBox.dx, shelf.dx, Curves.easeInOutSine.transform(part(hop, 0.12, 1)))!,
        hop < 0.5
            ? lerpDouble(inBox.dy, 16, part(hop, 0, 0.5, Curves.easeOutCubic))!
            : lerpDouble(16, shelf.dy, part(hop, 0.5, 1, Curves.easeInQuad))!,
      ),
      angle: lean * (1 - hop) + 0.5 * toss(hop, 0, 1),
      isBehind: hop < 0.2,
    );
  }
}

/// The colours of the box, mixed from those of the theme.
final class _Ink {
  _Ink.of(Pal pal) : inks = pal.inks {
    final paper = Color.lerp(Color.lerp(pal.accent, pal.onAccent, 0.2), Colors.white, 0.3)!;
    side = Color.lerp(paper, pal.onAccent, 0.12)!;
    inside = Color.lerp(paper, pal.onAccent, 0.5)!;
    flap = Color.lerp(paper, Colors.white, 0.22)!;
    tape = Color.lerp(paper, Colors.white, 0.5)!;
  }

  final Inks inks;
  late final Color side, inside, flap, tape;
}

/// The pale capsule with a half for the box and one for the shelf, and the inside of the box.
class _Back extends CustomPainter {
  const _Back(this.ink);

  final _Ink ink;

  @override
  void paint(Canvas canvas, Size size) {
    const round = Radius.circular(BoxScene.height / 2), split = 114.0;
    final shelfTo = size.width - 20;
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          0,
          4,
          split - 1.5,
          BoxScene.height,
          topLeft: round,
          bottomLeft: round,
        ),
        Paint()..color = ink.inks.warm,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          split + 1.5,
          4,
          size.width,
          BoxScene.height,
          topRight: round,
          bottomRight: round,
        ),
        Paint()..color = ink.inks.soft,
      );
    for (final x in [_Spots.shelfFrom + 14, shelfTo - 26]) {
      canvas.stroke(
        track([Offset(x, _Spots.board + 2), Offset(x, _Spots.board + 15)]),
        ink.inks.mid,
        5,
      );
    }
    canvas
      ..pill(_Spots.shelfFrom - 4, _Spots.board, shelfTo - 6, _Spots.board + 7, ink.inks.a)
      ..gloss(_Spots.shelfFrom + 4, _Spots.board + 2.4, shelfTo * 0.6, _Spots.board + 2.4, 1.6)
      ..drawRRect(
        RRect.fromLTRBR(
          _Spots.boxX - _Spots.half + 2,
          _Spots.rim - 5,
          _Spots.boxX + _Spots.half - 2,
          _Spots.floor - 8,
          const Radius.circular(4),
        ),
        Paint()..color = ink.inside,
      );
  }

  @override
  bool shouldRepaint(_Back old) => old.ink.inks != ink.inks;
}

/// The front of the box with its two flaps.
class _Front extends CustomPainter {
  const _Front(this.ink, this.open);

  final _Ink ink;

  /// 0 shut, 1 with the flaps folded out.
  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    const half = _Spots.half, deep = _Spots.floor - _Spots.rim;
    canvas.place(_Spots.boxX, _Spots.rim);
    // Shut they meet in the middle. Open they hang over the sides.
    for (final side in const [-1.0, 1.0]) {
      canvas
        ..place(side * (half - 1), 0, angle: side * 2.5 * open)
        ..pill(side < 0 ? -2 : 1 - half, -4, side < 0 ? half - 1 : 2, 3, ink.flap)
        ..restore();
    }
    canvas
      ..drawRRect(
        RRect.fromLTRBR(-half, 0, half, deep, const Radius.circular(5)),
        Paint()..color = ink.side,
      )
      ..drawRect(const Rect.fromLTRB(-6, 0, 6, deep * 0.36), Paint()..color = ink.tape)
      ..capsule(half - 13, deep - 11, 15, -0.6, ink.inks.a, ink.inks.b)
      ..restore();
  }

  @override
  bool shouldRepaint(_Front old) => old.open != open || old.ink.inks != ink.inks;
}
