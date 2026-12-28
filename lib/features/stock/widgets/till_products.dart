import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../bill.dart';
import '../till.dart';

// The products beside the bill: tiles for the best sellers, and what the search has found.

/// Puts one of a product on the bill. The context is that of the widget it leaves from.
typedef Ring = void Function(BuildContext from, Product product);

/// The best sellers, two rows under the search box. Each keeps its place, so after a day the
/// hand knows the way.
class QuickTiles extends ConsumerWidget {
  const QuickTiles({super.key, required this.onAdd});

  final Ring onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picks = ref.watch(quickPicksProvider);
    if (picks.isEmpty) return const SizedBox.shrink();
    final size = QuickTile.sizeOf(context);
    // With large letters a second row would push the bill off the screen.
    final rows = picks.length > 4 && MediaQuery.textScalerOf(context).scale(10) < 14 ? 2 : 1;
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: size.height * rows + Gap.s * (rows - 1),
        child: GridView.builder(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pageInset(box.maxWidth)),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: rows,
            mainAxisExtent: size.width,
            mainAxisSpacing: Gap.s,
            crossAxisSpacing: Gap.s,
          ),
          itemCount: picks.length,
          itemBuilder: (_, i) => QuickTile(picks[i], onAdd: onAdd),
        ),
      ),
    );
  }
}

/// A product as a button that puts it on the bill.
class QuickTile extends ConsumerWidget {
  const QuickTile(this.id, {super.key, required this.onAdd});

  final String id;
  final Ring onAdd;

  /// Room for the picture and two lines of its name.
  static Size sizeOf(BuildContext context) {
    final scale = _scaler(context).scale(12.5) / 12.5;
    return Size(104 * math.min(scale, 1.35), 62 + 2 * 12.5 * 1.2 * scale);
  }

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);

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
        if (out) 'sold out',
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
                  padding: const EdgeInsets.fromLTRB(4, 7, 4, 5),
                  child: Column(
                    children: [
                      MedicineArt.product(p, size: 44),
                      const SizedBox(height: 3),
                      Expanded(
                        child: Center(child: _TileName(p, twin: twin)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(top: 5, right: 5, child: UnitsBadge(units)),
          ],
        ),
      ),
    );
  }
}

/// The name in two lines, or in one with the maker under it.
class _TileName extends StatelessWidget {
  const _TileName(this.product, {required this.twin});

  final Product product;
  final bool twin;

  @override
  Widget build(BuildContext context) {
    final style = context.text.labelMedium!.copyWith(
      fontSize: 12.5,
      height: 1.15,
      color: context.pal.ink,
    );
    if (twin) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(product.name, textScaler: QuickTile._scaler(context), style: style),
          ),
          Text(
            product.maker.split(' ').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: QuickTile._scaler(context),
            style: style.copyWith(color: context.pal.muted, fontWeight: FontWeight.w400),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) => Text(
        product.name,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textScaler: wholeWords(context, product.name, style: style, room: box.maxWidth - 1),
        style: style,
      ),
    );
  }
}

/// How many are on the bill already. Pops in with the first one.
class UnitsBadge extends StatelessWidget {
  const UnitsBadge(this.units, {super.key});

  final int units;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ExcludeSemantics(
      child: Springy(
        target: units > 0 ? 1 : 0,
        spring: Motion.bouncy,
        builder: (context, t, child) => Transform.scale(scale: math.max(0, t), child: child),
        child: DecoratedBox(
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.primary),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: MediaQuery.withNoTextScaling(
                  child: RollingNumber(
                    value: math.max(1, units),
                    style: numberStyle(13, color: pal.onPrimary),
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
      separatorBuilder: (_, _) => const SizedBox(height: Gap.s),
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
    final roomy = context.roomy;
    final price = [
      Text('${p.price}', style: numberStyle(18, color: pal.ink)),
      if (p.needsRx) const RxBadge(),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.medium),
      child: Pressable(
        onTap: () => onAdd(context, p),
        hint: left == 0 ? null : 'Puts one on the bill',
        depth: 0.985,
        shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
          child: Row(
            children: [
              if (roomy) ...[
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
                      '${p.pack}, ${p.maker}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        left == 0 ? 'Sold out' : '$left left',
                        if (units > 0) '$units on the bill',
                      ].join(', '),
                      style: context.text.bodySmall!.copyWith(
                        fontWeight: FontWeight.w600,
                        color: left == 0 ? pal.bad : pal.ink,
                      ),
                    ),
                    if (!roomy)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: price,
                        ),
                      ),
                  ],
                ),
              ),
              if (roomy) ...[
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 4, children: price),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
