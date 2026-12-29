import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/large_text.dart';
import '../bill.dart';
import '../till.dart';
import 'product_name.dart';

// The products beside the bill: tiles for the best sellers, and what the search has found.

/// Puts one of a product on the bill. The context is that of the widget it leaves from.
typedef Ring = void Function(BuildContext from, Product product);

/// The best sellers, two rows under the search box. Each keeps its place, so after a day the
/// hand knows the way.
class QuickTiles extends ConsumerWidget {
  const QuickTiles({super.key, required this.onAdd});

  final Ring onAdd;

  /// Between two tiles.
  static const gap = 10.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picks = ref.watch(quickPicksProvider);
    if (picks.isEmpty) return const SizedBox.shrink();
    final size = QuickTile.sizeOf(context);
    // With the letters of a phone for weak eyes a second row would push the bill off the screen.
    final rows = picks.length > 4 && !isLargeText(context) ? 2 : 1;
    return LayoutBuilder(
      builder: (context, box) {
        final inset = pageInset(box.maxWidth);
        return SizedBox(
          height: size.height * rows + gap * (rows - 1),
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: rows,
              mainAxisExtent: _widthFor(size.width, box.maxWidth - inset),
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
            ),
            itemCount: picks.length,
            itemBuilder: (_, i) => QuickTile(picks[i], onAdd: onAdd),
          ),
        );
      },
    );
  }

  /// At least [smallest], and so much more that half a tile shows at the edge: there is more to
  /// see. That holds for any phone and any size of the letters.
  static double _widthFor(double smallest, double room) {
    final whole = math.max(1, (room - smallest / 2) ~/ (smallest + gap));
    return math.max(smallest, (room - whole * gap) / (whole + 0.5));
  }
}

/// A product as a button that puts it on the bill.
class QuickTile extends ConsumerWidget {
  const QuickTile(this.id, {super.key, required this.onAdd});

  final String id;
  final Ring onAdd;

  static const _letters = 13.0, _leading = 1.18;

  /// The least room for the picture and two lines of its name.
  static Size sizeOf(BuildContext context) {
    final letters = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6).scale(_letters);
    return Size(88 * math.min(letters / _letters, 1.42), 68 + 2 * _leading * letters);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final p = ref.row(Col.products, id);
    if (p == null || !p.active) return const SizedBox.shrink();
    final out = p.stockOn(ref.watch(clockProvider)()) == 0;
    final units = ref.watch(counterBillProvider.select((b) => b.items[id] ?? 0));
    // Two makers of the same thing can only be told apart by the maker.
    final twin = ref.watch(quickTwinsProvider.select((names) => names.contains(p.name)));
    return Pressable(
      onTap: () => onAdd(context, p),
      label: [
        'Add ${p.name}',
        if (twin) p.maker,
        if (out) 'out of stock',
        if (units > 0) '$units on the bill',
      ].join(', '),
      depth: 0.92,
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.medium),
        child: Stack(
          children: [
            Positioned.fill(
              child: Opacity(
                opacity: out ? 0.4 : 1,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                  child: Column(
                    children: [
                      // A little to the left, so that the sign in the corner does not cover it.
                      Align(
                        alignment: const Alignment(-0.35, 0),
                        child: MedicineArt.product(p, size: 48),
                      ),
                      const SizedBox(height: 4),
                      Expanded(child: _TileName(p, twin: twin)),
                    ],
                  ),
                ),
              ),
            ),
            if (!out) Positioned(top: 6, right: 6, child: AddMark(units)),
          ],
        ),
      ),
    );
  }
}

/// The name in two lines, with the maker where it takes one to tell two products apart. The names
/// of all tiles have the same letters, unless one is too long for that.
class _TileName extends StatelessWidget {
  const _TileName(this.product, {required this.twin});

  final Product product;
  final bool twin;

  @override
  Widget build(BuildContext context) {
    final words = TextSpan(
      text: product.name,
      style: context.text.labelMedium!.copyWith(
        fontSize: QuickTile._letters,
        height: QuickTile._leading,
        color: context.pal.ink,
      ),
      children: [
        if (twin)
          TextSpan(
            text: ' ${shortMaker(product.maker)}',
            style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w400),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => Text.rich(
        words,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textScaler: _lettersFor(context, words, box.maxWidth),
      ),
    );
  }

  /// The largest letters in which no word is torn and all of them have room in two lines.
  static TextScaler _lettersFor(BuildContext context, TextSpan words, double room) {
    final full = MediaQuery.textScalerOf(context).scale(QuickTile._letters) / QuickTile._letters;
    final painter = TextPainter(
      text: words,
      maxLines: 2,
      textDirection: Directionality.of(context),
    );
    var part = 1.05;
    do {
      part -= 0.05;
      painter
        ..textScaler = TextScaler.linear(math.min(full, 1.6) * part)
        ..layout(maxWidth: room);
    } while (part > 0.7 && (painter.didExceedMaxLines || painter.minIntrinsicWidth > room));
    final letters = painter.textScaler;
    painter.dispose();
    return letters;
  }
}

/// What a tap does, as a sign: a plus for the first one, and then how many are on the bill.
class AddMark extends StatelessWidget {
  const AddMark(this.units, {super.key, this.size = 26});

  final int units;

  /// Across the circle. It gets longer for a number with several figures.
  final double size;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ExcludeSemantics(
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          DecoratedBox(
            decoration: ShapeDecoration(shape: const CircleBorder(), color: pal.soft),
            child: SizedBox.square(
              dimension: size,
              child: Icon(Icons.add_rounded, size: size * 0.66, color: pal.onSoft),
            ),
          ),
          Springy(
            target: units > 0 ? 1 : 0,
            spring: Motion.bouncy,
            builder: (context, t, child) => Transform.scale(scale: math.max(0, t), child: child),
            child: DecoratedBox(
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.primary),
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: size, minHeight: size),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: size * 0.25),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: MediaQuery.withNoTextScaling(
                      child: RollingNumber(
                        value: math.max(1, units),
                        style: numberStyle(6 + size * 0.3, color: pal.onPrimary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the search found, best first. A tap puts it on the bill.
class TillResults extends ConsumerWidget {
  const TillResults({super.key, required this.found, required this.onAdd});

  final List<Product> found;
  final Ring onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    return SliverList.separated(
      itemCount: found.length,
      separatorBuilder: (_, _) => const SizedBox(height: Gap.m),
      itemBuilder: (_, i) => _Result(found[i], now, onAdd: onAdd),
    );
  }
}

class _Result extends ConsumerWidget {
  const _Result(this.product, this.now, {required this.onAdd});

  final Product product;
  final DateTime now;
  final Ring onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, p = product;
    final left = p.stockOn(now);
    final units = ref.watch(counterBillProvider.select((b) => b.items[p.id] ?? 0));
    final twin = ref.watch(sharedNamesProvider.select((names) => names.contains(p.name)));
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.medium),
      child: Pressable(
        onTap: () => onAdd(context, p),
        hint: left == 0
            ? null
            : ['Puts one on the bill', if (units > 0) '$units on it now'].join(', '),
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (context.roomy) ...[
                Opacity(opacity: left == 0 ? 0.4 : 1, child: MedicineArt.product(p, size: 52)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium,
                    ),
                    Text(
                      twin ? p.maker : p.pack,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('${p.price}', style: numberStyle(18, color: pal.ink)),
                        if (p.needsRx) const RxBadge(),
                        Text(
                          left == 0 ? 'Out of stock' : '$left left',
                          style: context.text.bodySmall!.copyWith(
                            color: left == 0 ? pal.bad : null,
                            fontWeight: left == 0 ? FontWeight.w600 : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (left > 0) ...[const SizedBox(width: 10), AddMark(units, size: 40)],
            ],
          ),
        ),
      ),
    );
  }
}
