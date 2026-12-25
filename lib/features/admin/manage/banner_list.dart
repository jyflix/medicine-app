import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'leads.dart';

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
class BannerCard extends ConsumerWidget {
  const BannerCard(
    this.promo, {
    super.key,
    required this.index,
    required this.last,
    required this.now,
    required this.onOpen,
    required this.onMove,
  });

  final Promo promo;
  final int index;

  /// The index of the last banner.
  final int last;
  final DateTime now;
  final VoidCallback onOpen;
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, p = promo;
    final (:place, :problem) = leadOf(ref, p.target, now);
    final roomy = MediaQuery.textScalerOf(context).scale(16) < 25;
    final (icon, words, ink) = !p.active
        ? (Icons.visibility_off_rounded, 'Switched off', pal.muted)
        : problem != null
        ? (Icons.warning_amber_rounded, 'Not shown. $problem', pal.warn)
        : (null, place, pal.muted);
    return Semantics(
      container: true,
      customSemanticsActions: {
        if (index > 0)
          const CustomSemanticsAction(label: 'Move up'): () => onMove(index, index - 1),
        if (index < last)
          const CustomSemanticsAction(label: 'Move down'): () => onMove(index, index + 1),
      },
      child: Pressable(
        onTap: onOpen,
        depth: 0.985,
        child: DecoratedBox(
          decoration: BoxDecoration(color: pal.surface, borderRadius: Corner.large),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(
              children: [
                if (roomy) ...[
                  Opacity(
                    opacity: p.active ? 1 : 0.45,
                    child: PromoArt(p.art, size: 58, a: Color(p.colorA), b: Color(p.colorB)),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.title,
                        style: context.text.titleMedium!.copyWith(color: p.active ? null : ink),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (icon != null) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(icon, size: 16, color: ink),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Expanded(
                            child: Text(words, style: context.text.bodySmall!.copyWith(color: ink)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 52,
                      child: Icon(Icons.drag_indicator_rounded, color: pal.muted),
                    ),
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
