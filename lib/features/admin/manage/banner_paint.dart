import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// The banner while it is being made. Words change with every letter. A new picture or colour
/// is painted over the old one with a few strokes of a broad brush.
class PaintedBanner extends StatefulWidget {
  const PaintedBanner(this.promo, {super.key});

  final Promo promo;

  @override
  State<PaintedBanner> createState() => _PaintedBannerState();
}

class _PaintedBannerState extends State<PaintedBanner> with SingleTickerProviderStateMixin {
  late final _brush = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: 1,
  );

  /// What the banner looked like before the brush came.
  late Promo _under = widget.promo;

  static (String, int, int) _look(Promo p) => (p.art, p.colorA, p.colorB);

  @override
  void didUpdateWidget(PaintedBanner old) {
    super.didUpdateWidget(old);
    if (_look(old.promo) == _look(widget.promo)) return;
    if (Motion.reduced(context)) {
      _brush.value = 1;
      return;
    }
    _under = old.promo;
    _brush.forward(from: 0);
  }

  @override
  void dispose() {
    _brush.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final promo = widget.promo;
    final top = PromoCard(promo: promo, onTap: () {});
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _brush,
        builder: (context, _) {
          final t = _brush.value;
          if (t == 1) return top;
          final under = _under.copyWith(title: promo.title, body: promo.body, cta: promo.cta);
          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              ExcludeSemantics(
                child: PromoCard(promo: under, onTap: () {}),
              ),
              ClipPath(clipper: _Strokes(t), child: top),
            ],
          );
        },
      ),
    );
  }
}

/// Everything the brush has touched by [t]. Each stroke is a capsule that starts a little
/// after the one above it.
class _Strokes extends CustomClipper<Path> {
  const _Strokes(this.t);

  final double t;

  static const _count = 5, _lag = 0.12;

  @override
  Path getClip(Size size) {
    final path = Path(), wide = size.height / _count, round = Radius.circular(wide * 0.75);
    for (var i = 0; i < _count; i++) {
      final start = i * _lag, own = (t - start) / (1 - _lag * (_count - 1));
      final way = Curves.easeInOutCubic.transform(own.clamp(0.0, 1.0));
      if (way == 0) continue;
      // Every other stroke goes back the way the first one came.
      final reach = (size.width + wide * 2) * way;
      final left = i.isEven ? -wide : size.width + wide - reach;
      // Strokes overlap. The first one is broad enough for pictures that stick out at the top.
      final above = wide * (i == 0 ? 1.25 : 0.25);
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, i * wide - above, left + math.max(reach, wide), (i + 1.25) * wide),
          round,
        ),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(_Strokes old) => old.t != t;
}

/// Colours for banners, with names for people who cannot see them.
abstract final class BannerColors {
  static const main = <(int, String)>[
    (0xFF087F5B, 'Green'),
    (0xFF0B6E80, 'Teal'),
    (0xFF2358D6, 'Blue'),
    (0xFF4B3FCB, 'Violet'),
    (0xFF8A2C73, 'Plum'),
    (0xFFC2255C, 'Pink'),
    (0xFFC22A2A, 'Red'),
    (0xFFD4570F, 'Orange'),
    (0xFFFFD45E, 'Yellow'),
    (0xFF2B3A42, 'Charcoal'),
  ];

  static const second = <(int, String)>[
    (0xFFFFD45E, 'Yellow'),
    (0xFFFFA552, 'Orange'),
    (0xFFFF9F8F, 'Coral'),
    (0xFFFFB3D3, 'Pink'),
    (0xFFD9C6FF, 'Lilac'),
    (0xFFA3DCFF, 'Sky'),
    (0xFFB8F2D8, 'Mint'),
    (0xFFD9EE6B, 'Lime'),
    (0xFFFFFFFF, 'White'),
    (0xFF087F5B, 'Green'),
  ];
}

/// Colours to choose from, in two rows.
class ColorGrid extends StatelessWidget {
  const ColorGrid({
    super.key,
    required this.label,
    required this.colors,
    required this.value,
    required this.onChanged,
  });

  /// What gets the colour, for a screen reader.
  final String label;
  final List<(int, String)> colors;
  final int value;
  final ValueChanged<int> onChanged;

  /// How different two colours look, roughly.
  static double _apart(int a, int b) {
    final x = Color(a), y = Color(b);
    return (x.r - y.r).abs() + (x.g - y.g).abs() + (x.b - y.b).abs();
  }

  /// The [colors]. A [value] that is not among them takes the place of the one it is most like.
  List<(int, String)> get _shown {
    if (colors.any((c) => c.$1 == value)) return colors;
    final like = colors.reduce((a, b) => _apart(a.$1, value) <= _apart(b.$1, value) ? a : b);
    return [for (final c in colors) c == like ? (value, c.$2) : c];
  }

  @override
  Widget build(BuildContext context) {
    final all = _shown, across = (all.length / 2).ceil();
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          children: [
            for (final row in [all.take(across), all.skip(across)])
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (color, name) in row)
                    Pressable(
                      onTap: () => onChanged(color),
                      label: '$label: $name',
                      selected: color == value,
                      shape: const CircleBorder(),
                      depth: 0.88,
                      child: _Dab(Color(color), chosen: color == value),
                    ),
                  // A shorter second row still stands right under the first one.
                  for (var i = row.length; i < across; i++) const SizedBox(width: _Dab.size),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A dab of paint. The chosen one has a ring around it and a tick on it.
class _Dab extends StatelessWidget {
  const _Dab(this.color, {required this.chosen});

  final Color color;
  final bool chosen;

  static const double size = 54;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final light = color.computeLuminance() > 0.4;
    return SizedBox.square(
      dimension: size,
      child: Springy(
        target: chosen ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, t, _) => Stack(
          alignment: Alignment.center,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                shape: CircleBorder(
                  side: BorderSide(
                    color: pal.primaryText.withValues(alpha: t.clamp(0, 1)),
                    width: 2.5,
                  ),
                ),
              ),
              child: SizedBox.square(dimension: 42 + 8 * t),
            ),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: color,
                shape: CircleBorder(side: BorderSide(color: pal.line)),
              ),
              child: SizedBox.square(
                dimension: 42 - 2 * t,
                child: Transform.scale(
                  scale: t.clamp(0, 1.2),
                  child: Icon(
                    Icons.check_rounded,
                    size: 21,
                    color: light ? const Color(0xFF0E1F19) : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
