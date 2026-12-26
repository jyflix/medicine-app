import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../glance.dart';

/// What the basket bar looks like: the liquid, the packs and the words.
class BasketCapsule extends StatelessWidget {
  const BasketCapsule({
    super.key,
    required this.glance,
    required this.level,
    required this.slosh,
    required this.shine,
    this.flat = false,
  });

  final Glance glance;

  /// How full it is, how long ago it last changed, and the light when delivery became free.
  final Animation<double> level, slosh, shine;

  /// Leaves out the rim and the shadow that lift it off the page.
  final bool flat;

  /// Sizes of the words, for whoever makes room for them.
  static const double count = 15, line = 12.5;

  /// The middle of the packs, measured from the left.
  static const double mouth = _Stack.inset + _Stack.width / 2;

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
        color: flat
            ? null
            : pal.isDark
            ? pal.bg
            : pal.surface,
        shadows: flat ? null : pal.lift,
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
                        padding: EdgeInsets.only(left: packs ? _Stack.inset : 26, right: 10),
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
    final big = numberStyle(BasketCapsule.count, weight: FontWeight.w600, color: Colors.white);
    final small = context.text.bodySmall!.copyWith(
      fontSize: BasketCapsule.line,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );
    final free = !glance.toFree.isPositive;
    final units = RollingNumber(
      value: glance.units,
      suffix: glance.units == 1 ? ' pack' : ' packs',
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
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      RollingMoney(
                        value: glance.toFree,
                        style: small.copyWith(fontFamily: kDisplayFont),
                      ),
                      Text(' to free delivery', style: small),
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
              style: context.text.labelMedium!.copyWith(fontSize: BasketCapsule.line, color: ink),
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
