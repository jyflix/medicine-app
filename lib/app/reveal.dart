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
      _doors(canvas, screen, 0, away: away, lip: 36 * math.sin(math.pi * t.clamp(0, 1)));
    } else if (from case final from?) {
      final grow = Motion.out.transform(t);
      // Grown past the edges, so the round ends have left the screen when it lands.
      final full = screen.inflate(size.longestSide * 0.04);
      final box = Rect.lerp(from, full, grow)!;
      _doors(canvas, box, box.height / 2 * (1 - grow * grow));
    } else {
      final away = (1 - Motion.travel.transform(t)) * (size.width / 2 + 40);
      _doors(canvas, screen, 0, away: away, lip: 36 * (1 - t));
    }
  }

  /// Two halves meeting in the middle, with the brand capsule across the seam in
  /// swapped colours. When the halves part, the capsule parts with them.
  void _doors(Canvas canvas, Rect box, double round, {double away = 0, double lip = 0}) {
    final r = Radius.circular(round), l = Radius.circular(lip);
    final mid = box.center.dx;
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          box.left - away,
          box.top,
          mid - away + 0.4,
          box.bottom,
          topLeft: r,
          bottomLeft: r,
          topRight: l,
          bottomRight: l,
        ),
        Paint()..color = a,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          mid + away,
          box.top,
          box.right + away,
          box.bottom,
          topRight: r,
          bottomRight: r,
          topLeft: l,
          bottomLeft: l,
        ),
        Paint()..color = b,
      );
    final h = math.min(box.height * 0.16, 64.0);
    final cap = Radius.circular(h / 2);
    final long = h * 1.15;
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          mid - away - long,
          box.center.dy - h / 2,
          mid - away + 0.4,
          box.center.dy + h / 2,
          topLeft: cap,
          bottomLeft: cap,
        ),
        Paint()..color = b,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          mid + away,
          box.center.dy - h / 2,
          mid + away + long,
          box.center.dy + h / 2,
          topRight: cap,
          bottomRight: cap,
        ),
        Paint()..color = a,
      );
  }

  @override
  bool shouldRepaint(_DoorsPainter old) => true;
}

/// Where a widget is on screen, for [RevealHostState.doors].
Rect globalRect(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}
