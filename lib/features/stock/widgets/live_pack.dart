import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// The product as customers will see it, drawn while it is typed in. It stays at the top of
/// the page and shrinks to a strip there, so the pack is in sight while its colours change.
class LivePack extends StatelessWidget {
  const LivePack(this.product, {super.key, this.stays = true});

  final Product product;

  /// False when the keyboard leaves too little room to keep a strip in sight.
  final bool stays;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);
    final scale = scaler.scale(16) / 16;
    final double tall = 24 + 132 * math.max(1, scale);
    final double low = stays ? 16 + 60 * math.max(1, scale * 0.8) : 0;
    return SliverLayoutBuilder(
      builder: (context, box) {
        // A pinned sliver starts to shrink when it gets to the top of the screen. The bar with
        // the title is there already, so this one has to give way as soon as it meets that, or
        // it would lie on the fields under it.
        final gone = box.scrollOffset + math.max(0.0, box.overlap);
        return SliverPersistentHeader(
          pinned: true,
          delegate: _LivePackBar(
            product: product,
            tall: tall,
            low: low,
            height: math.max(low, tall - gone),
            scaler: scaler,
          ),
        );
      },
    );
  }
}

class _LivePackBar extends SliverPersistentHeaderDelegate {
  const _LivePackBar({
    required this.product,
    required this.tall,
    required this.low,
    required this.height,
    required this.scaler,
  });

  final Product product;

  /// At rest, as a strip, and right now.
  final double tall, low, height;
  final TextScaler scaler;

  static const _large = 116.0, _small = 46.0;

  @override
  double get maxExtent => tall;
  @override
  double get minExtent => low;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final pal = context.pal;
    final t = (tall - height) / (tall - low);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: LayoutBuilder(
        builder: (context, box) {
          final side = pageInset(box.maxWidth);
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: height,
              child: ColoredBox(
                color: pal.bg,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: 0,
                    maxHeight: math.max(height, 16),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(lerpDouble(Corner.l, Corner.m, t)!),
                        child: ColoredBox(color: pal.surface, child: _face(t)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _face(double t) {
    // The words change over in one go, wherever the page comes to rest.
    final short = t > 0.4;
    final rest = math.max(low, 76.0) - 16;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: lerpDouble(14, 8, t),
          top: lerpDouble((tall - 16 - _large) / 2, (rest - _small) / 2, t),
          child: _Well(product, size: lerpDouble(_large, _small, t)!),
        ),
        Positioned(
          left: 14 + _large + 16,
          right: 16,
          top: 0,
          bottom: 0,
          // Stays in the middle while the room around it shrinks.
          child: OverflowBox(
            maxHeight: tall - 16,
            child: _Seen(!short, child: _Words(product)),
          ),
        ),
        Positioned(
          // As far from the pack as at rest, also while that is still shrinking.
          left: lerpDouble(14 + _large, 8 + _small, t)! + 12,
          right: 16,
          top: 0,
          bottom: 0,
          child: ExcludeSemantics(child: _Seen(short, child: _InShort(product))),
        ),
      ],
    );
  }

  @override
  bool shouldRebuild(_LivePackBar old) => true;
}

class _Seen extends StatelessWidget {
  const _Seen(this.seen, {required this.child});

  final bool seen;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: seen ? 1 : 0,
    duration: Motion.quick,
    curve: seen ? const Interval(0.4, 1) : const Interval(0, 0.6),
    child: child,
  );
}

/// The pack on a soft well of its own hue. New colours run into the old ones.
class _Well extends StatelessWidget {
  const _Well(this.product, {required this.size});

  final Product product;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final time = Motion.reduced(context) ? Duration.zero : Motion.slow;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        // Drawn at its full size and scaled, so scrolling costs nothing.
        child: FittedBox(
          child: AnimatedContainer(
            duration: time,
            width: _LivePackBar._large,
            height: _LivePackBar._large,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: MedicineTile.wellOf(p, context.pal.brightness),
              borderRadius: BorderRadius.circular(26),
            ),
            child: TweenAnimationBuilder(
              tween: ColorTween(end: Color(p.colorA)),
              duration: time,
              builder: (context, a, _) => TweenAnimationBuilder(
                tween: ColorTween(end: Color(p.colorB)),
                duration: time,
                builder: (context, b, _) => Swap(
                  child: MedicineArt(
                    key: ValueKey(p.form),
                    form: p.form,
                    a: a!,
                    b: b!,
                    seed: MedicineArt.seedOf(p.id),
                    hint: '${p.name} ${p.pack}',
                    size: _LivePackBar._large * 0.86,
                    alive: true,
                    onWell: true,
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

class _Words extends StatelessWidget {
  const _Words(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, p = product;
    final quiet = context.text.bodySmall!;
    final about = [p.pack, p.strength].map((w) => w.trim()).where((w) => w.isNotEmpty);
    final name = p.name.trim().isEmpty ? 'Product name' : p.name.trim();
    final style = context.text.titleLarge!.copyWith(
      height: 1.2,
      color: p.name.trim().isEmpty ? pal.muted : pal.ink,
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: LayoutBuilder(
            builder: (context, box) => Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textScaler: wholeWords(context, name, style: style, room: box.maxWidth - 1),
              style: style,
            ),
          ),
        ),
        const SizedBox(height: 3),
        WholeWords(
          child: Text(
            about.firstOrNull ?? p.form.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: quiet,
          ),
        ),
        const SizedBox(height: 7),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            spacing: 8,
            children: [
              if (p.price.isPositive)
                RollingMoney(
                  value: p.price,
                  style: numberStyle(22, color: pal.ink),
                )
              else
                Text('No price yet', style: quiet),
              if (p.offPercent > 0) Tag('${p.offPercent}% off', tone: Tone.good),
              if (p.needsRx) const RxBadge(height: 22),
            ],
          ),
        ),
      ],
    );
  }
}

class _InShort extends StatelessWidget {
  const _InShort(this.product);

  final Product product;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, p = product;
    final name = p.name.trim();
    return Row(
      spacing: 10,
      children: [
        Expanded(
          child: WholeWords(
            child: Text(
              name.isEmpty ? 'Product name' : name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleMedium!.copyWith(
                height: 1.2,
                color: name.isEmpty ? pal.muted : pal.ink,
              ),
            ),
          ),
        ),
        if (p.price.isPositive) Text('${p.price}', style: numberStyle(17, color: pal.ink)),
      ],
    );
  }
}
