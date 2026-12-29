import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../staff/even_lines.dart';
import '../../staff/leads.dart';

/// The banners side by side, just as customers swipe through them.
class BannerCarousel extends StatefulWidget {
  const BannerCarousel(this.promos, {super.key, required this.onOpen, this.show});

  final List<Promo> promos;
  final ValueChanged<Promo> onOpen;

  /// The banner to swipe to when this changes.
  final String? show;

  @override
  State<BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<BannerCarousel> {
  static const double _gap = 12;
  PageController? _pages;

  /// The controller for a share of the width. Turning the phone keeps the place.
  PageController _pagesFor(double fraction) {
    final old = _pages;
    if (old != null && old.viewportFraction == fraction) return old;
    final at = old != null && old.hasClients ? (old.page ?? 0).round() : old?.initialPage ?? 0;
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    return _pages = PageController(viewportFraction: fraction, initialPage: at);
  }

  @override
  void didUpdateWidget(BannerCarousel old) {
    super.didUpdateWidget(old);
    final to = widget.promos.indexWhere((p) => p.id == widget.show);
    final moved = to != old.promos.indexWhere((p) => p.id == widget.show);
    if (to < 0 || (widget.show == old.show && !moved)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(_pages?.hasClients ?? false)) return;
      Motion.reduced(context)
          ? _pages!.jumpToPage(to)
          : _pages!.animateToPage(to, duration: Motion.slow, curve: Motion.travel).ignore();
    });
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final promos = widget.promos;
      final card = box.maxWidth - 2 * pageInset(box.maxWidth);
      final pages = _pagesFor(math.min(1, (card + _gap) / box.maxWidth));
      return Column(
        children: [
          SizedBox(
            // Its picture stops growing at this width, so a wider card needs no more height.
            height: PromoCard.heightFor(context, math.min(card, 450), promos),
            child: PageView.builder(
              controller: pages,
              itemCount: promos.length,
              clipBehavior: Clip.none,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: _gap / 2),
                child: ListenableBuilder(
                  listenable: pages,
                  builder: (context, _) => PromoCard(
                    promo: promos[i],
                    shift: PromoCard.shiftOf(pages, i),
                    onTap: () => widget.onOpen(promos[i]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.m),
          ExcludeSemantics(
            child: ListenableBuilder(
              listenable: pages,
              builder: (context, _) => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  for (var i = 0; i < promos.length; i++)
                    _mark(context, 1 - PromoCard.shiftOf(pages, i).abs().clamp(0.0, 1.0)),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _mark(BuildContext context, double on) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: Color.lerp(context.pal.line, context.pal.primary, on),
    ),
    child: SizedBox(width: 7 + 15 * on, height: 7),
  );
}

/// One banner in the list: a tap opens it, and the handle drags it to another place.
///
/// The list it is in offers "Move up" and "Move down" to screen readers, on a node around this
/// card. The card's own words and its tap belong on that node, or it would have no name.
class BannerCard extends ConsumerWidget {
  const BannerCard(
    this.promo, {
    super.key,
    required this.index,
    required this.now,
    required this.onOpen,
  });

  final Promo promo;
  final int index;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, p = promo;
    final (:place, :problem) = leadOf(ref, p.target, now);
    // Only what keeps customers from seeing it is worth a line.
    final (icon, why, ink) = !p.active
        ? (Icons.visibility_off_rounded, 'Switched off', pal.muted)
        : problem != null
        ? (Icons.warning_amber_rounded, problem, pal.warn)
        : (null, null, pal.ink);
    return Semantics(
      button: true,
      label: '${p.title}\n${why == null ? 'Opens $place' : 'Not shown, $why'}',
      onTap: onOpen,
      excludeSemantics: true,
      child: Pressable(
        onTap: onOpen,
        depth: 0.985,
        child: DecoratedBox(
          decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.large),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                if (context.roomy) ...[
                  Opacity(
                    opacity: why == null ? 1 : 0.45,
                    child: PromoArt(p.art, size: 64, a: Color(p.colorA), b: Color(p.colorB)),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      EvenLines(
                        child: Text(
                          p.title,
                          style: context.text.titleMedium!.copyWith(
                            color: p.active ? null : pal.muted,
                          ),
                        ),
                      ),
                      if (why != null)
                        Row(
                          spacing: 5,
                          children: [
                            Icon(icon, size: 16, color: ink),
                            Expanded(
                              child: Text(
                                why,
                                style: context.text.labelMedium!.copyWith(color: ink),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: SizedBox.square(
                    dimension: 52,
                    child: Icon(Icons.drag_indicator_rounded, color: pal.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
