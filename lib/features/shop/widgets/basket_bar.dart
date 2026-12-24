import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../shelf.dart';
import 'pack_flight.dart';

/// A shop page with the basket floating over it. The page gets enough room at its end for
/// nothing to hide behind the bar.
class ShopFrame extends ConsumerWidget {
  const ShopFrame({super.key, required this.child, this.dock, this.dockHeight = 0});

  final Widget child;

  /// The main action of the page. It stands on a panel at the bottom edge, and moves up to
  /// let the basket in under it.
  final Widget? dock;
  final double dockHeight;

  static const double _inset = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Whatever page is open, note which saved items have run out, to say when they are back.
    ref.listen(waitingProvider, (_, _) {});
    final media = MediaQuery.of(context);
    // The keyboard of a sheet on top of this page is none of its business.
    final keyboard = (ModalRoute.isCurrentOf(context) ?? true) ? media.viewInsets.bottom : 0.0;
    // On a tab the shell's floating bar already takes up the bottom.
    final onTab = media.padding.bottom > media.viewPadding.bottom;
    final rest = keyboard > 0
        ? 10.0
        : onTab
        ? media.padding.bottom + 8
        : math.max(media.viewPadding.bottom, 12.0) + 4;
    final height = BasketBar.heightOf(context);
    final room = rest + height + (dock == null ? 0 : dockHeight + 3 * _inset);
    final side = pageInset(media.size.width);
    final pal = context.pal;
    return Stack(
      children: [
        MediaQuery(
          data: media.copyWith(padding: media.padding.copyWith(bottom: room)),
          child: child,
        ),
        if (dock case final dock?)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.l)),
                boxShadow: [
                  for (final s in pal.lift)
                    BoxShadow(color: s.color, blurRadius: s.blurRadius, offset: -s.offset / 2),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, _inset, side, _inset),
                    child: SizedBox(
                      height: dockHeight,
                      child: Material(type: MaterialType.transparency, child: dock),
                    ),
                  ),
                  Springy(
                    target: ref.watch(glanceProvider.select((g) => g.units > 0)) ? 1 : 0,
                    builder: (_, t, _) => SizedBox(height: math.max(0, t) * (height + _inset)),
                  ),
                  SizedBox(height: math.max(0, rest - _inset / 2)),
                ],
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: keyboard + rest,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.min(460, media.size.width - 2 * Gap.page)),
              // On a tab it comes out from behind the bar below, elsewhere from under the edge.
              child: BasketBar(drop: onTab ? height + 12 : height + keyboard + rest + 24),
            ),
          ),
        ),
      ],
    );
  }
}

/// The basket as one large capsule: the last packs and the way to free delivery in one half,
/// the total in the other. It fills up like a capsule does, and once it is full the halves
/// meet and delivery is free.
///
/// It springs up with the first item and leaves with the last. Packs that are added fly into
/// it, see [PackFlight]: only when one lands does it swallow and roll on to the new total.
class BasketBar extends ConsumerStatefulWidget {
  const BasketBar({super.key, this.drop = 160});

  /// How far below its place it waits while the basket is empty.
  final double drop;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);

  /// The room it takes, whether or not it is up.
  static double heightOf(BuildContext context) => math.max(
    66,
    31 + _scaler(context).scale(_Words.count) * 1.3 + _scaler(context).scale(_Words.line) * 1.42,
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
    return box.localToGlobal(Offset(_Stack.inset + _Stack.width / 2, box.size.height / 2));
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
    setState(() => _now = next);
    if (wasUp != isUp) _spring(_up, isUp ? 1 : 0, isUp ? Motion.bouncy : Motion.snappy);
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
    final freed = !next.toFree.isPositive && _shown.toFree.isPositive && next.units > 0;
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
                    child: _Capsule(glance: _shown, level: _level, slosh: _slosh, shine: _shine),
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

/// Text sizes on the bar.
abstract final class _Words {
  static const double count = 15;
  static const double line = 12.5;
}

/// The bar itself: the liquid, the packs and the words.
class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.glance,
    required this.level,
    required this.slosh,
    required this.shine,
  });

  final Glance glance;
  final Animation<double> level, slosh, shine;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    // White has to be easy to read on both, so in the dark the green steps back.
    final full = pal.isDark ? Color.lerp(pal.surface, pal.primary, 0.42)! : pal.primary;
    final empty = Color.lerp(full, pal.isDark ? pal.bg : pal.ink, 0.42)!;
    return Container(
      // The rim keeps it apart from whatever scrolls by underneath, a green poster included.
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: pal.isDark ? pal.bg : pal.surface,
        shadows: pal.lift,
      ),
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: StadiumBorder()),
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
            // With little room the total moves in with the words and an arrow is enough.
            final tight = box.maxWidth < 330 || scale > 1.15;
            final packs = box.maxWidth > 260 && scale < 1.4;
            return CustomPaint(
              foregroundPainter: _ShinePainter(shine),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CustomPaint(
                      painter: _LiquidPainter(level, slosh, full: full, empty: empty),
                      child: Padding(
                        padding: EdgeInsets.only(left: packs ? _Stack.inset : 22, right: 10),
                        child: Row(
                          children: [
                            if (packs) ...[
                              _Stack(front: glance.front, back: glance.back, ring: full),
                              const SizedBox(width: 11),
                            ],
                            Expanded(child: _Middle(glance, withTotal: tight)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  ColoredBox(
                    color: pal.accent,
                    child: _End(glance, tight: tight),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// How many things there are and how far it is to free delivery.
class _Middle extends StatelessWidget {
  const _Middle(this.glance, {required this.withTotal});

  final Glance glance;
  final bool withTotal;

  @override
  Widget build(BuildContext context) {
    final big = numberStyle(_Words.count, weight: FontWeight.w600, color: Colors.white);
    final small = context.text.bodySmall!.copyWith(
      fontSize: _Words.line,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );
    final free = !glance.toFree.isPositive;
    final units = RollingNumber(
      value: glance.units,
      suffix: glance.units == 1 ? ' item' : ' items',
      style: big,
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 1,
      children: [
        if (withTotal)
          Row(
            children: [
              Flexible(child: units),
              const SizedBox(width: 12),
              Flexible(
                child: RollingMoney(
                  value: glance.goods,
                  style: big.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          )
        else
          units,
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Swap(
            alignment: Alignment.centerLeft,
            child: free
                ? Row(
                    key: const ValueKey('free'),
                    spacing: 4,
                    children: [
                      Icon(Icons.check_circle_rounded, size: 15, color: context.pal.accent),
                      Text('Free delivery', style: small),
                    ],
                  )
                : Row(
                    key: const ValueKey('more'),
                    children: [
                      RollingMoney(
                        value: glance.toFree,
                        style: small.copyWith(fontFamily: kDisplayFont),
                      ),
                      Text(' more for free delivery', style: small),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// The half you go to the basket with.
class _End extends StatelessWidget {
  const _End(this.glance, {required this.tight});

  final Glance glance;
  final bool tight;

  @override
  Widget build(BuildContext context) {
    final ink = context.pal.onAccent;
    if (tight) {
      return Padding(
        padding: const EdgeInsets.only(left: 12, right: 16),
        child: Icon(Icons.arrow_forward_rounded, size: 24, color: ink),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: Padding(
        padding: const EdgeInsets.only(left: 15, right: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'View basket',
              maxLines: 1,
              style: context.text.labelMedium!.copyWith(fontSize: _Words.line, color: ink),
            ),
            RollingMoney(
              value: glance.goods,
              style: numberStyle(18, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// The two packs on top of the basket. A new one drops onto the pile and the one before it
/// slides behind.
class _Stack extends StatelessWidget {
  const _Stack({required this.front, required this.back, required this.ring});

  final Product? front;
  final Product? back;

  /// The colour around each pack that keeps the two apart.
  final Color ring;

  static const double inset = 13;
  static const double width = 52;
  static const double _tile = 40;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: _tile,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        // Keyed by product, so a pack that moves to the back is the same one.
        for (final (place, product) in [(1.0, back), (0.0, front)])
          if (product != null)
            Springy(
              key: ValueKey(product.id),
              from: place == 0 ? -1 : place,
              target: place,
              spring: Motion.bouncy,
              // -1 is still above the pile, 0 on top of it and 1 behind.
              builder: (context, at, child) => Transform.translate(
                offset: Offset(lerpDouble(width - _tile, 0, at.clamp(0, 1.2))!, 0),
                child: Transform.rotate(
                  angle: lerpDouble(0.07, -0.12, at.clamp(0, 1.2))!,
                  child: Transform.scale(
                    scale: at < 0 ? 1 - 0.55 * -at : lerpDouble(1, 0.86, at)!,
                    child: child,
                  ),
                ),
              ),
              child: _Mini(product, ring: ring),
            ),
      ],
    ),
  );
}

class _Mini extends StatelessWidget {
  const _Mini(this.product, {required this.ring});

  final Product product;
  final Color ring;

  @override
  Widget build(BuildContext context) => Container(
    width: _Stack._tile,
    height: _Stack._tile,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: MedicineTile.wellOf(product, context.pal.brightness),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: ring, width: 2),
    ),
    child: MedicineArt.product(product, size: 30, onWell: true),
  );
}

/// What is in the capsule. Its front edge rocks after every change and then comes to rest.
class _LiquidPainter extends CustomPainter {
  _LiquidPainter(this.level, this.slosh, {required this.full, required this.empty})
    : super(repaint: Listenable.merge([level, slosh]));

  final Animation<double> level, slosh;
  final Color full, empty;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = empty);
    final edge = size.width * level.value.clamp(0.0, 1.02);
    if (edge <= 0) return;
    final t = slosh.value;
    // No waves once it is full: the halves have closed on it.
    final wave = level.value >= 0.995 ? 0.0 : 6 * math.pow(1 - t, 2).toDouble();
    final liquid = Path()..moveTo(-1, 0);
    for (var y = 0.0; y <= size.height; y += 4) {
      liquid.lineTo(edge + wave * math.sin(y / size.height * math.pi * 1.7 + t * math.pi * 5), y);
    }
    liquid
      ..lineTo(edge, size.height)
      ..lineTo(-1, size.height)
      ..close();
    canvas.drawPath(liquid, Paint()..color = full);
  }

  @override
  bool shouldRepaint(_LiquidPainter old) => old.full != full || old.empty != empty;
}

/// A band of light that crosses the bar once.
class _ShinePainter extends CustomPainter {
  _ShinePainter(this.run) : super(repaint: run);

  final Animation<double> run;

  @override
  void paint(Canvas canvas, Size size) {
    if (run.value >= 1) return;
    final t = Motion.travel.transform(run.value);
    final at = lerpDouble(-80, size.width + 80, t)!;
    final band = Rect.fromLTWH(at - 60, 0, 120, size.height);
    canvas
      ..save()
      ..transform(Matrix4.skewX(-0.35).storage)
      ..drawRect(
        band.translate(size.height * 0.18, 0),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.42),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(band.translate(size.height * 0.18, 0)),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ShinePainter old) => old.run != run;
}
