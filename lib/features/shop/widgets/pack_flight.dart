import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// Where a flying pack comes down.
abstract interface class PackCatcher {
  /// The middle of the place it settles in. Null while its page is not the one on show.
  Offset? get mouth;

  /// A pack is on its way, so the news about the basket can wait for it.
  void expectPack();

  /// The pack has landed.
  void catchPack();
}

/// Throws things into the basket, so the person sees where they went. The kit's [FlyToCart]
/// sends a capsule in the medicine's colours. This is the very picture that was tapped, and
/// it ends as the top one on the basket bar.
///
/// Nothing flies when less movement is asked for or when no basket is on show, so never wait
/// for it.
abstract final class PackFlight {
  /// The basket bars of all open pages. The last one that is on show catches the pack.
  static final _catchers = <PackCatcher>[];

  /// A basket bar joins when it appears, and has to [leave] when it goes.
  static void join(PackCatcher catcher) => _catchers.add(catcher);
  static void leave(PackCatcher catcher) => _catchers.remove(catcher);

  /// Lifts [product] off the [MedicineTile] at [tile], as large as it is drawn there.
  static void launch(BuildContext tile, Product product) {
    final box = tile.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final size = MatrixUtils.transformRect(box.getTransformTo(null), box.paintBounds).width * 0.82;
    toss(
      tile,
      art: MedicineArt.product(product, size: size, onWell: true),
      size: Size.square(size),
      grains: [Color(product.colorA), Color(product.colorB)],
    );
  }

  /// Throws [art] from the middle of the widget at [from]. It starts at an angle of [turn].
  /// Says whether it took off.
  static bool toss(
    BuildContext from, {
    required Widget art,
    required Size size,
    required List<Color> grains,
    double turn = 0,
  }) {
    final overlay = Overlay.maybeOf(from, rootOverlay: true);
    final catcher = _catchers.where((c) => c.mouth != null).lastOrNull;
    final to = catcher?.mouth;
    final box = from.findRenderObject();
    if (overlay == null || catcher == null || to == null || Motion.reduced(from)) return false;
    if (box is! RenderBox || !box.hasSize || size.isEmpty) return false;
    final start = box.localToGlobal(box.size.center(Offset.zero));
    catcher.expectPack();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _Flight(
        art: art,
        size: size,
        grains: grains,
        turn: turn,
        start: start,
        to: to,
        catcher: catcher,
        onDone: () {
          entry
            ..remove()
            ..dispose();
        },
      ),
    );
    overlay.insert(entry);
    return true;
  }
}

class _Flight extends StatefulWidget {
  const _Flight({
    required this.art,
    required this.size,
    required this.grains,
    required this.turn,
    required this.start,
    required this.to,
    required this.catcher,
    required this.onDone,
  });

  final Widget art;
  final Size size;
  final List<Color> grains;
  final double turn;
  final Offset start;
  final Offset to;
  final PackCatcher catcher;
  final VoidCallback onDone;

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  /// How large it is once it lies on the basket bar.
  static const _small = 31.0;

  /// How long the grains it kicks up are in the air.
  static const _splash = 460;

  /// Followed all the way, because the page may still be moving under it.
  late Offset _end = widget.to;

  /// Milliseconds in the air. A longer way takes longer, but never so long that it is in the way.
  late final double _air = (440 + (_end - widget.start).distance * 0.3).clamp(500, 680);
  late final _run = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _air.round() + _splash),
  );
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _run
      ..addListener(_watch)
      ..addStatusListener((status) {
        if (status.isCompleted) widget.onDone();
      })
      ..forward();
  }

  double get _t => _run.value * (_air + _splash) / _air;

  void _watch() {
    if (_landed) return;
    _end = widget.catcher.mouth ?? _end;
    if (_t < 1) return;
    _landed = true;
    Haptics.tick();
    widget.catcher.catchPack();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  /// A real throw: even speed sideways, while its own weight slows it on the way up and
  /// speeds it up on the way down.
  Offset _place(double t) {
    final start = widget.start;
    final far = (_end - start).distance;
    final peak = math.min(start.dy, _end.dy) - (30 + far * 0.09).clamp(38.0, 84.0);
    // Stays on the screen when it is thrown from the very top.
    final top = math.max(peak, math.min(56, math.min(start.dy, _end.dy) - 8));
    final up = math.sqrt(math.max(0, start.dy - top)), down = math.sqrt(_end.dy - top);
    // The height it falls from its peak, on a clock that runs from -up to +down.
    final clock = -up + (up + down) * t;
    return Offset(start.dx + (_end.dx - start.dx) * t, top + clock * clock);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final side = _end.dx >= widget.start.dx ? 1 : -1;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _run,
        builder: (context, art) {
          final t = _t;
          if (t >= 1) {
            return CustomPaint(
              size: Size.infinite,
              painter: _SplashPainter(
                at: _end,
                t: ((t - 1) * _air / _splash).clamp(0, 1),
                colors: [...widget.grains, context.pal.accent],
              ),
            );
          }
          final at = _place(t);
          final lift = math.sin(math.pi * math.min(t * 1.6, 1));
          final scale = (1 + 0.14 * lift) + (_small / size.longestSide - 1) * math.pow(t, 1.7);
          return Stack(
            children: [
              Positioned.fromRect(
                rect: Rect.fromCenter(center: at, width: size.width, height: size.height),
                child: Transform.scale(
                  scale: scale,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.translate(
                        offset: Offset(0, size.height * 0.2 * lift),
                        child: _Shade(size: size.shortestSide * 0.56, depth: 0.22 * lift),
                      ),
                      // Leans back as it leaves and forward as it comes down.
                      Transform.rotate(
                        angle: widget.turn * (1 - t) - side * 0.36 * math.sin(2 * math.pi * t),
                        child: art,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        child: widget.art,
      ),
    );
  }
}

/// The shadow that falls away under a pack in the air.
class _Shade extends StatelessWidget {
  const _Shade({required this.size, required this.depth});

  final double size;
  final double depth;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: depth.clamp(0, 1)),
          blurRadius: size * 0.42,
        ),
      ],
    ),
    child: SizedBox.square(dimension: size),
  );
}

/// The grains that jump out of the basket as a pack drops in.
class _SplashPainter extends CustomPainter {
  const _SplashPainter({required this.at, required this.t, required this.colors});

  final Offset at;
  final double t;
  final List<Color> colors;

  static final _grains = [
    for (var i = 0, r = math.Random(11); i < 9; i++)
      (
        // Spread like a crown, straight up in the middle.
        way: -math.pi / 2 + (i / 8 - 0.5) * 2.3 + (r.nextDouble() - 0.5) * 0.24,
        push: 0.62 + r.nextDouble() * 0.38,
        size: 1.9 + r.nextDouble() * 1.7,
      ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final fade = 1 - Curves.easeIn.transform(t);
    for (final (i, g) in _grains.indexed) {
      final out = 74 * g.push * t;
      canvas.drawCircle(
        at + Offset(math.cos(g.way) * out, math.sin(g.way) * out * 1.25 + 92 * t * t - 12),
        g.size * (1 - 0.35 * t),
        Paint()..color = colors[i % colors.length].withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_SplashPainter old) => old.t != t || old.at != at;
}
