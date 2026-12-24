import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'capsule.dart';

/// Marks where the basket is. Capsules sent with [FlyToCart.send] land on it, and it takes
/// a small gulp each time.
///
/// Put it around the basket button on every screen that has one. The nearest one on show
/// is the one that gets fed.
class CartTarget extends StatefulWidget {
  const CartTarget({super.key, required this.child});

  final Widget child;

  @override
  State<CartTarget> createState() => _CartTargetState();
}

class _CartTargetState extends State<CartTarget> with SingleTickerProviderStateMixin {
  static final _all = <_CartTargetState>{};

  /// How swollen it is. Swings back to 0 after every gulp.
  late final _swell = AnimationController.unbounded(vsync: this, value: 0);

  /// How much wider and flatter it gets when fully swollen.
  double _wider = 0, _flatter = 0;
  bool _onShow = true;

  /// The nearest one to [from], at most [beyond] pixels outside the screen.
  static _CartTargetState? nearest(Offset from, {double beyond = 0}) {
    _CartTargetState? best;
    var least = double.infinity;
    for (final target in _all) {
      final at = target.centre;
      if (at == null) continue;
      final screen = Offset.zero & MediaQuery.sizeOf(target.context);
      final away = (at - from).distance;
      if (away < least && screen.inflate(beyond).contains(at)) (best, least) = (target, away);
    }
    return best;
  }

  RenderBox? get _box => switch (context.findRenderObject()) {
    final RenderBox box when box.hasSize && box.attached => box,
    _ => null,
  };

  /// Middle of the basket. Null while its screen is not the one on show.
  Offset? get centre {
    final box = mounted && _onShow ? _box : null;
    return box?.localToGlobal(box.size.center(Offset.zero));
  }

  void gulp() {
    final size = _box?.size;
    if (size == null || Motion.reduced(context)) return;
    // A wide bar swells by as many pixels as a round button, or it would leave the screen.
    _wider = math.min(0.22, 11 / size.width);
    _flatter = math.min(0.16, 9 / size.height);
    _swell.animateWith(
      SpringSimulation(_spring, _swell.value, 0, _swell.velocity + 18, snapToEnd: true),
    );
  }

  static final _spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 380),
    bounce: 0.5,
  );

  @override
  void initState() {
    super.initState();
    _all.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off for screens covered by another one and for tabs in the background.
    _onShow = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _all.remove(this);
    _swell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _swell,
    builder: (context, child) => Transform.scale(
      scaleX: 1 + _swell.value * _wider,
      scaleY: 1 - _swell.value * _flatter,
      child: child,
    ),
    child: widget.child,
  );
}

/// Sends a capsule from a product to the basket, so the person sees where it went.
///
/// ```dart
/// onTap: () {
///   cart.add(product);
///   FlyToCart.send(context, a: Color(product.colorA), b: Color(product.colorB));
/// }
/// ```
abstract final class FlyToCart {
  /// Launches from the middle of the widget at [from], in the product's own colours.
  ///
  /// Completes as the capsule lands, for a sound or a badge that should wait for that. Never
  /// put the actual work behind it: without a basket on show, or when less movement is asked
  /// for, nothing flies.
  static Future<void> send(BuildContext from, {required Color a, required Color b}) async {
    final overlay = Overlay.maybeOf(from, rootOverlay: true);
    final box = from.findRenderObject();
    if (overlay == null || Motion.reduced(from) || box is! RenderBox || !box.hasSize) return;
    final start = box.localToGlobal(box.size.center(Offset.zero));
    var target = _CartTargetState.nearest(start);
    if (target == null) {
      // Often it is this very item that brings the basket up, so give it a moment to appear.
      await WidgetsBinding.instance.endOfFrame;
      target = _CartTargetState.nearest(start, beyond: 240);
      if (target == null || !overlay.mounted) return;
    }
    final run = AnimationController(vsync: overlay);
    final basket = target;
    final entry = OverlayEntry(
      builder: (_) => _Flight(run: run, start: start, target: basket, a: a, b: b),
    );
    overlay.insert(entry);
    run.duration = _timeFor((basket.centre! - start).distance);
    await run.forward().orCancel.catchError((_) {});
    entry
      ..remove()
      ..dispose();
    run.dispose();
    if (!basket.mounted) return;
    Haptics.tick();
    basket.gulp();
  }

  /// Further takes longer, but never long enough to be in the way.
  static Duration _timeFor(double distance) =>
      Duration(milliseconds: (430 + distance * 0.32).clamp(480, 720).round());
}

class _Flight extends StatefulWidget {
  const _Flight({
    required this.run,
    required this.start,
    required this.target,
    required this.a,
    required this.b,
  });

  final AnimationController run;
  final Offset start;
  final _CartTargetState target;
  final Color a, b;

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> {
  static const _size = 46.0;

  /// Followed as it goes, because the page may scroll or move under the capsule.
  late Offset _end = widget.target.centre ?? widget.start;

  /// Picks up speed for the first quarter and then flies on evenly.
  static double _launch(double t) {
    const push = 0.25, speed = 1 / (1 - push / 2);
    return t < push ? speed * t * t / (2 * push) : speed * (t - push / 2);
  }

  /// A throw: even speed sideways, up over the top and down into the basket.
  Offset _place(double t) {
    final start = widget.start, end = _end;
    final higher = math.min(start.dy, end.dy);
    final lift = (56 + (end - start).distance * 0.08).clamp(56.0, 100.0);
    // Stays on the screen when the basket is at the very top.
    final top = math.max(higher - lift, math.min(_size * 0.6, higher - 12));
    // Where the middle handle has to be for the curve to turn exactly at the top.
    final handle = Offset(
      (start.dx + end.dx) / 2,
      top - math.sqrt((start.dy - top) * (end.dy - top)),
    );
    final u = 1 - t;
    return start * (u * u) + handle * (2 * u * t) + end * (t * t);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.run,
    builder: (context, _) {
      final t = widget.run.value;
      _end = widget.target.centre ?? _end;
      final at = _place(_launch(t));
      final side = _end.dx >= widget.start.dx ? 1 : -1;
      // Pops out of the button, then shrinks as it drops in.
      final grow = Motion.pop.transform((t / 0.22).clamp(0, 1));
      final shrink = Motion.exit.transform(((t - 0.6) / 0.4).clamp(0, 1));
      return Positioned(
        left: at.dx - _size / 2,
        top: at.dy - _size / 2,
        child: IgnorePointer(
          child: Transform.scale(
            scale: (0.3 + 0.7 * grow) * (1 - 0.55 * shrink),
            child: CustomPaint(
              size: const Size.square(_size),
              painter: CapsulePainter(
                a: widget.a,
                b: widget.b,
                // The halves click together as it leaves.
                split: 1 - Motion.out.transform((t / 0.4).clamp(0, 1)),
                angle: -math.pi / 4 + side * t * math.pi * 1.5,
              ),
            ),
          ),
        ),
      );
    },
  );
}
