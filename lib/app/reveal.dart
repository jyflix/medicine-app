import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../core/services/haptics.dart';
import '../core/theme/app_theme.dart';

/// Covers the whole app for the two moments that change everything at once: switching
/// the theme, and stepping into or out of a role.
class RevealHost extends StatefulWidget {
  const RevealHost({super.key, required this.child});

  final Widget child;

  static RevealHostState of(BuildContext context) =>
      context.findAncestorStateOfType<RevealHostState>()!;

  @override
  State<RevealHost> createState() => RevealHostState();
}

class RevealHostState extends State<RevealHost> with SingleTickerProviderStateMixin {
  final _screen = GlobalKey();
  late final _run = AnimationController(vsync: this);
  CustomPainter? _cover;

  /// Something is already covering the screen.
  bool get busy => _cover != null;

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  /// Applies [change], then lets the new look grow in a circle from [from], as if the
  /// old one were peeled away. [from] is in global coordinates.
  Future<void> peel({required Offset from, required VoidCallback change}) async {
    if (busy || Motion.reduced(context)) return change();
    final screen = _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final before = await screen.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    if (!mounted) return change();
    _run
      ..value = 0
      ..duration = const Duration(milliseconds: 640);
    setState(() => _cover = _PeelPainter(before, from, _run));
    change();
    await _run.forward();
    if (mounted) setState(() => _cover = null);
    before.dispose();
  }

  /// Steps into a role. The capsule at [from] grows until its halves fill the screen,
  /// [work] runs behind them, and they part like doors onto the new screen. Without
  /// [from] the doors close in from the sides, which is how you step out again.
  ///
  /// If [work] throws, the doors go back the way they came and the error is passed on.
  Future<void> doors({
    Rect? from,
    required Color a,
    required Color b,
    required Future<void> Function() work,
  }) async {
    if (busy || Motion.reduced(context)) return work();
    final opening = ValueNotifier(false);
    _run
      ..value = 0
      ..duration = Duration(milliseconds: from == null ? 420 : 560);
    setState(() => _cover = _DoorsPainter(run: _run, opening: opening, from: from, a: a, b: b));
    try {
      await _run.forward();
      Haptics.snap();
      await work();
      // One beat with the doors shut, so the new screen is ready behind them.
      await Future<void>.delayed(const Duration(milliseconds: 260));
      if (!mounted) return;
      opening.value = true;
      _run
        ..value = 0
        ..duration = const Duration(milliseconds: 620);
      await _run.forward();
    } on Object {
      if (mounted) await _run.reverse();
      rethrow;
    } finally {
      if (mounted) setState(() => _cover = null);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    children: [
      RepaintBoundary(key: _screen, child: widget.child),
      if (_cover case final cover?)
        Positioned.fill(
          child: AbsorbPointer(
            child: RepaintBoundary(child: CustomPaint(painter: cover)),
          ),
        ),
    ],
  );
}

class _PeelPainter extends CustomPainter {
  _PeelPainter(this.before, this.from, this.run) : super(repaint: run);

  final ui.Image before;
  final Offset from;
  final Animation<double> run;

  @override
  void paint(Canvas canvas, Size size) {
    final reach = [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ].map((corner) => (corner - from).distance).reduce(math.max);
    final hole = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: from, radius: reach * Motion.travel.transform(run.value)));
    canvas
      ..clipPath(hole)
      ..drawImageRect(
        before,
        Offset.zero & Size(before.width.toDouble(), before.height.toDouble()),
        Offset.zero & size,
        Paint(),
      );
  }

  @override
  bool shouldRepaint(_PeelPainter old) => before != old.before;
}

class _DoorsPainter extends CustomPainter {
  _DoorsPainter({
    required this.run,
    required this.opening,
    required this.from,
    required this.a,
    required this.b,
  }) : super(repaint: run);

  final Animation<double> run;
  final ValueNotifier<bool> opening;
  final Rect? from;
  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final t = run.value;
    final screen = Offset.zero & size;
    if (opening.value) {
      final away = Motion.travel.transform(t) * (size.width / 2 + 40);
      paintDoors(canvas, screen, a, b, away: away, lip: 36 * math.sin(math.pi * t.clamp(0, 1)));
    } else if (from case final from?) {
      final grow = Motion.out.transform(t);
      // Grown past the edges, so the round ends have left the screen when it lands.
      final full = screen.inflate(size.longestSide * 0.04);
      final box = Rect.lerp(from, full, grow)!;
      paintDoors(canvas, box, a, b, round: box.height / 2 * (1 - grow * grow));
    } else {
      final away = (1 - Motion.travel.transform(t)) * (size.width / 2 + 40);
      paintDoors(canvas, screen, a, b, away: away, lip: 36 * (1 - t));
    }
  }

  @override
  bool shouldRepaint(_DoorsPainter old) => true;
}

/// Half the length of the capsule that sits across the doors, in heights.
const kDoorCapsule = 1.15;

/// Height of that capsule on a screen of [height].
double doorCapsuleHeight(double height) => math.min(height * 0.16, 64);

/// Two halves meeting in the middle, with the brand capsule across the seam in swapped
/// colours. When the halves move [away] from each other, the capsule parts with them.
void paintDoors(
  Canvas canvas,
  Rect box,
  Color a,
  Color b, {
  double round = 0,
  double away = 0,
  double lip = 0,
}) {
  final r = Radius.circular(round), l = Radius.circular(lip);
  final mid = box.center.dx, y = box.center.dy;
  final h = doorCapsuleHeight(box.height), long = h * kDoorCapsule;
  final cap = Radius.circular(h / 2);
  void left(double from, double top, double bottom, Radius end, Radius seam, Color color) =>
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          from - away,
          top,
          // A hair past the seam, so no gap shows while the doors are shut.
          mid - away + (away == 0 ? 0.4 : 0),
          bottom,
          topLeft: end,
          bottomLeft: end,
          topRight: seam,
          bottomRight: seam,
        ),
        Paint()..color = color,
      );
  void right(double to, double top, double bottom, Radius end, Radius seam, Color color) =>
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          mid + away,
          top,
          to + away,
          bottom,
          topRight: end,
          bottomRight: end,
          topLeft: seam,
          bottomLeft: seam,
        ),
        Paint()..color = color,
      );
  left(box.left, box.top, box.bottom, r, l, a);
  right(box.right, box.top, box.bottom, r, l, b);
  left(mid - long, y - h / 2, y + h / 2, cap, Radius.zero, b);
  right(mid + long, y - h / 2, y + h / 2, cap, Radius.zero, a);
}

/// Where a widget is on screen, for [RevealHostState.doors].
Rect globalRect(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}
