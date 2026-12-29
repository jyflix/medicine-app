import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../glance.dart';
import 'basket_capsule.dart';
import 'pack_flight.dart';

/// The basket as one large capsule: the last packs and the way to free delivery in one half,
/// the total in the other. It fills up like a capsule does, and once it is full the halves
/// meet and delivery is free.
///
/// It springs up with the first item and leaves with the last. Packs that are added fly into
/// it, see [PackFlight]: only when one lands does it swallow and roll on to the new total. The
/// first one finds its price there already.
class BasketBar extends ConsumerStatefulWidget {
  const BasketBar({super.key, this.drop = 160, this.flat = false});

  /// How far below its place it waits while the basket is empty.
  final double drop;

  /// Whether it lies on a panel instead of floating over the page.
  final bool flat;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);

  /// The room it takes, whether or not it is up.
  static double heightOf(BuildContext context) => math.max(
    66,
    31 +
        _scaler(context).scale(BasketCapsule.count) * 1.3 +
        _scaler(context).scale(BasketCapsule.line) * 1.42,
  );

  @override
  ConsumerState<BasketBar> createState() => _BasketBarState();
}

class _BasketBarState extends ConsumerState<BasketBar>
    with TickerProviderStateMixin
    implements PackCatcher {
  /// 0 out of sight, 1 in its place.
  late final _up = AnimationController.unbounded(vsync: this);

  /// How swollen it is from the last pack. Swings back to 0.
  late final _gulp = AnimationController.unbounded(vsync: this);

  /// How full it is, 0 to 1.
  late final _level = AnimationController.unbounded(vsync: this);

  /// Runs once after every change. The surface of the liquid calms down with it.
  late final _slosh = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    value: 1,
  );

  /// The light that runs over it when delivery has just become free.
  late final _shine = AnimationController(vsync: this, duration: Motion.scene, value: 1);

  /// The basket as it is, and as it was before the packs that are still in the air.
  Glance _now = emptyGlance;
  Glance _shown = emptyGlance;

  /// What was missing for free delivery before that.
  Money _missing = Money.zero;
  int _inAir = 0;
  bool _onShow = true;

  static final _swallow = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 420),
    bounce: 0.52,
  );

  @override
  void initState() {
    super.initState();
    PackFlight.join(this);
    ref.listenManual(glanceProvider, (_, next) => _receive(next));
    _now = _shown = ref.read(glanceProvider);
    _missing = _now.toFree;
    _up.value = _now.units > 0 ? 1 : 0;
    _level.value = _now.level;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off for pages covered by another one and for tabs in the background.
    _onShow = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    PackFlight.leave(this);
    for (final run in [_up, _gulp, _level, _slosh, _shine]) {
      run.dispose();
    }
    super.dispose();
  }

  // ── Catching ──────────────────────────────────────────────────────────────

  @override
  Offset? get mouth {
    final box = mounted && _onShow ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    // Where the bar will rest, also while it is still on its way up.
    return box.localToGlobal(Offset(BasketCapsule.mouth, box.size.height / 2));
  }

  @override
  void expectPack() => _inAir++;

  @override
  void catchPack() {
    _inAir--;
    if (!mounted) return;
    if (!Motion.reduced(context)) {
      _gulp.animateWith(
        SpringSimulation(_swallow, _gulp.value, 0, _gulp.velocity + 17, snapToEnd: true),
      );
    }
    _show(_now);
  }

  // ── Showing ───────────────────────────────────────────────────────────────

  void _receive(Glance next) {
    final wasUp = _now.units > 0, isUp = next.units > 0;
    // Taking something out shows at once. News about a pack in the air waits for it.
    final less = next.units < _now.units;
    setState(() {
      if (!wasUp) {
        // Nobody needs to read that nothing costs nothing. So it comes with the right words, and
        // only the picture of the pack and the level wait for the landing.
        _shown = (
          units: next.units,
          goods: next.goods,
          toFree: next.toFree,
          level: _now.level,
          front: null,
          back: null,
        );
        _missing = _now.toFree;
        _level.value = _now.level;
      }
      _now = next;
    });
    if (wasUp != isUp) _spring(_up, isUp ? 1 : 0, isUp ? Motion.bouncy : Motion.snappy);
    // It also leaves as it was.
    if (!isUp) return;
    // The pack takes off after the basket has changed, so look again once it had the chance.
    if (less) {
      _show(next);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inAir == 0) _show(_now);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _show(Glance next) {
    if (next == _shown) return;
    final freed = !next.toFree.isPositive && _missing.isPositive && next.units > 0;
    _missing = next.toFree;
    setState(() => _shown = next);
    _spring(_level, next.level, Motion.bouncy);
    if (Motion.reduced(context)) return;
    _slosh.forward(from: 0);
    if (freed) {
      Haptics.snap();
      _shine.forward(from: 0);
    }
  }

  void _spring(AnimationController run, double to, SpringDescription spring) {
    if (Motion.reduced(context)) {
      run.value = to;
    } else {
      run.animateWith(SpringSimulation(spring, run.value, to, run.velocity, snapToEnd: true));
    }
  }

  // ── Building ──────────────────────────────────────────────────────────────

  String get _label => [
    'View basket',
    count(_now.units, 'item'),
    '${_now.goods}',
    _now.toFree.isPositive ? '${_now.toFree} more for free delivery' : 'Free delivery',
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final isUp = _now.units > 0;
    return SizedBox(
      height: BasketBar.heightOf(context),
      child: CartTarget(
        child: AnimatedBuilder(
          animation: Listenable.merge([_up, _gulp]),
          builder: (context, bar) {
            final t = _up.value, swell = _gulp.value;
            if (!isUp && t < 0.01) return const SizedBox.expand();
            return Transform.translate(
              offset: Offset(0, (1 - t) * widget.drop + swell * 5),
              child: Transform.scale(
                scaleX: 1 + swell * 0.02,
                scaleY: 1 - swell * 0.13,
                child: IgnorePointer(ignoring: !isUp, child: bar),
              ),
            );
          },
          child: ExcludeSemantics(
            excluding: !isUp,
            child: Hero(
              tag: 'basket-bar',
              child: Material(
                type: MaterialType.transparency,
                child: Pressable(
                  onTap: () => context.push<void>(Paths.cart).ignore(),
                  label: _label,
                  depth: 0.975,
                  shape: const StadiumBorder(),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.6,
                    child: BasketCapsule(
                      glance: _shown,
                      level: _level,
                      slosh: _slosh,
                      shine: _shine,
                      flat: widget.flat,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
