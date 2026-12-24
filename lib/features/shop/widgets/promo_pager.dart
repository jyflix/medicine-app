import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// The shop's posters by sort order, without those that lead to something that is gone.
final promosProvider = Provider<List<Promo>>((ref) {
  final now = ref.watch(clockProvider)();
  bool leads(Promo promo) => switch (promo.target.split(':')) {
    ['product', final id] => ref.row(Col.products, id)?.active ?? false,
    ['category', final id] => ref.row(Col.categories, id) != null,
    ['coupon', final code] => ref.rows(Col.coupons).any((c) => c.code == code && c.liveOn(now)),
    _ => true,
  };
  return [...ref.rows(Col.promos).where((p) => p.active && leads(p))]
    ..sort((a, b) => a.sort - b.sort);
});

/// The shop's posters side by side. Pictures and words move at their own speed as you swipe.
class PromoPager extends ConsumerStatefulWidget {
  const PromoPager({super.key});

  @override
  ConsumerState<PromoPager> createState() => _PromoPagerState();
}

class _PromoPagerState extends ConsumerState<PromoPager> {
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
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final promos = ref.watch(promosProvider);
    if (promos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LayoutBuilder(
        builder: (context, box) {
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
                        onTap: () => _open(promos[i]),
                      ),
                    ),
                  ),
                ),
              ),
              if (promos.length > 1) ...[
                const SizedBox(height: Gap.m),
                _Marks(pages: pages, count: promos.length),
              ],
            ],
          );
        },
      ),
    );
  }

  void _open(Promo promo) {
    final path = promoPath(promo.target);
    // Tabs are gone to, so the bar below shows where you are. Pages open on top.
    if (_tabs.contains(path)) return context.go(path);
    context.push<void>(path).ignore();
  }

  static const _tabs = {
    Paths.customerHome,
    Paths.customerOrders,
    Paths.customerCare,
    Paths.customerAccount,
  };
}

/// Where a poster leads. An admin can type anything there, so whatever is not a place in
/// the shop leads to the offers.
String promoPath(String target) {
  final at = target.indexOf(':');
  if (at < 0) return Paths.offers;
  final to = target.substring(at + 1).trim();
  return switch (target.substring(0, at)) {
    'category' when to.isNotEmpty => Paths.category(to),
    'product' when to.isNotEmpty => Paths.product(to),
    'route' when Paths.allowed(Role.customer, to) => to,
    _ => Paths.offers,
  };
}

/// One small capsule for each poster. The one on show is longer and hands its length over
/// as you swipe.
class _Marks extends StatelessWidget {
  const _Marks({required this.pages, required this.count});

  final PageController pages;
  final int count;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ListenableBuilder(
      listenable: pages,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 6,
        children: [
          for (var i = 0; i < count; i++)
            _mark(context, 1 - PromoCard.shiftOf(pages, i).abs().clamp(0.0, 1.0)),
        ],
      ),
    ),
  );

  Widget _mark(BuildContext context, double on) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: Color.lerp(context.pal.line, context.pal.primary, on),
    ),
    child: SizedBox(width: 7 + 15 * on, height: 7),
  );
}
