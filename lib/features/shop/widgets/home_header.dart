import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/cart.dart';
import '../../../core/state/reads.dart';
import '../../common/every_minute.dart';
import '../../common/open_hours.dart';
import '../../common/pickers.dart';
import 'search_ideas.dart';
import 'shop_page.dart';

/// The top of the home page, on the strong colour of the shop: how soon an order would be at the
/// door, where that is, and the search box. As the page scrolls, only the search box stays.
///
/// It ends in a straight line. [HomeHeaderEnd] rounds it off.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});

  static const double _top = 8, _gap = 4, _capsule = 48;

  /// Behind everything on it, and what is written on that. In the dark it steps back.
  static ({Color back, Color ink}) look(Pal pal) =>
      pal.isDark ? (back: pal.soft, ink: pal.ink) : (back: pal.primary, ink: pal.onPrimary);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final pill = ShopBar.pill(context);
    final promise = math.max(48.0, _Promise.heightOf(context));
    final words = searchWords(context);
    final (:back, :ink) = look(context.pal);
    final veil = ink.withValues(alpha: 0.14);
    final actions = Row(
      spacing: 4,
      children: [
        RoundButton(
          icon: Icons.favorite_border_rounded,
          label: 'Saved items',
          color: veil,
          ink: ink,
          onTap: () => context.push<void>(Paths.favourites).ignore(),
        ),
        RoundButton(
          icon: Icons.notifications_none_rounded,
          label: 'Notifications',
          color: veil,
          ink: ink,
          badge: ref.watch(unreadNoticesProvider),
          onTap: () => context.push<void>(Paths.notices).ignore(),
        ),
      ],
    );
    return SliverPersistentHeader(
      pinned: true,
      delegate: ShrinkingHeader(
        open: top + _top + promise + _gap + _capsule + _gap + pill + 4,
        shut: top + _top + pill + 10,
        builder: (context, t, height) {
          final width = MediaQuery.sizeOf(context).width;
          final inset = pageInset(width), side = ShopBar.side(width);
          final foot = lerpDouble(4, 10, t)!;
          // What is higher up gets under the clock first, so it goes first.
          Widget fading(double from, double to, Widget child) {
            final left = 1 - Interval(from, to).transform(t);
            return IgnorePointer(
              ignoring: left < 0.5,
              child: Opacity(opacity: left, child: child),
            );
          }

          return PhoneBars(
            on: Brightness.dark,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Goes on above the page, for phones that let it be pulled down further.
                Positioned(
                  top: -height,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ColoredBox(color: back),
                ),
                if (t < 0.5)
                  Positioned(
                    left: inset,
                    right: side,
                    bottom: foot + pill + _gap + _capsule + _gap,
                    height: promise,
                    child: fading(
                      0,
                      0.45,
                      Row(
                        children: [
                          Expanded(child: _Promise(ink: ink)),
                          const SizedBox(width: Gap.s),
                          actions,
                        ],
                      ),
                    ),
                  ),
                if (t < 0.9)
                  Positioned(
                    left: inset,
                    right: inset,
                    bottom: foot + pill + _gap,
                    height: _capsule,
                    child: fading(
                      0.4,
                      0.85,
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _AddressCapsule(back: veil, ink: ink),
                      ),
                    ),
                  ),
                Positioned(
                  left: inset,
                  right: inset,
                  bottom: foot,
                  child: SearchPill(
                    hint: words.hint,
                    examples: words.examples,
                    onTap: () => context.push<void>(Paths.search).ignore(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The rounded end of the [HomeHeader], which scrolls away with the page. With [reaches] it goes on
/// further down, and the card that comes first on the page lies half on it.
class HomeHeaderEnd extends StatelessWidget {
  const HomeHeaderEnd({super.key, required this.reaches, required this.child});

  final bool reaches;
  final Widget child;

  static const double _edge = 28, _under = 2;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        // Under the edge of the header, so that no line shows between the two.
        top: -_under,
        left: 0,
        right: 0,
        child: Springy(
          target: reaches ? 1 : 0,
          builder: (context, t, _) => Container(
            height: _under + _edge + 46 * math.max(0, t),
            decoration: BoxDecoration(
              color: HomeHeader.look(context.pal).back,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(_edge)),
            ),
          ),
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _edge),
        child: child,
      ),
    ],
  );
}

/// The two lines at the very top: the `small` one above the `large` one, which ends with the
/// `minutes` where somebody can say how long it takes.
typedef HomeWords = ({String small, String large, int? minutes});

/// What the home page of [shop] opens with for somebody who lives at [to] and is called [name].
HomeWords homeWords(
  ShopSettings shop, {
  required Address? to,
  required String name,
  required DateTime now,
}) {
  final hello = [greeting(now), if (name.isNotEmpty) name].join(', ');
  if (!shop.onTheMap) {
    return (small: 'You can order in a few days', large: 'Opening soon', minutes: null);
  }
  if (!shop.openOn(now)) {
    final when = opensWhen(shop, now);
    return (
      small: 'Order now, we deliver later',
      large: when == null ? 'Closed for now' : 'Opens $when',
      minutes: null,
    );
  }
  if (to == null) return (small: hello, large: openWords(shop), minutes: null);
  if (!shop.delivers(to.at)) return (small: hello, large: 'Not in your area yet', minutes: null);
  return (
    small: closedTomorrow(shop, now) ? 'Closed tomorrow, order today' : hello,
    large: 'Delivery in ',
    minutes: aboutMinutesTo(shop, to),
  );
}

/// Says [homeWords]. The number rolls when the order would go somewhere else.
class _Promise extends ConsumerWidget {
  const _Promise({required this.ink});

  final Color ink;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);

  static double heightOf(BuildContext context) {
    double line(TextStyle style) => _scaler(context).scale(style.fontSize!) * style.height!;
    return line(context.text.bodyMedium!) + line(context.text.headlineMedium!);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProvider);
    final to = ref.watch(cartViewProvider.select((v) => v.address));
    final name = ref.watch(meProvider.select((me) => me?.firstName ?? ''));
    final style = context.text.headlineMedium!.copyWith(color: ink);
    return EveryMinute(
      read: (now) => homeWords(shop, to: to, name: name, now: now),
      builder: (context, words) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: _scaler(context)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                words.small,
                maxLines: 1,
                style: context.text.bodyMedium!.copyWith(color: ink.withValues(alpha: 0.86)),
              ),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Semantics(
                  header: true,
                  child: Swap(
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        text: words.large,
                        children: [
                          if (words.minutes case final minutes?) ...[
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              // The line it stands in already grows with the text size.
                              child: MediaQuery.withNoTextScaling(
                                child: RollingNumber(
                                  value: minutes,
                                  style: style.copyWith(color: context.pal.accent),
                                ),
                              ),
                            ),
                            const TextSpan(text: ' min'),
                          ],
                        ],
                      ),
                      key: ValueKey(words.large),
                      maxLines: 1,
                      style: style,
                    ),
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

/// Where the basket goes. Opens the list of addresses.
class _AddressCapsule extends ConsumerWidget {
  const _AddressCapsule({required this.back, required this.ink});

  final Color back, ink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal;
    final to = ref.watch(cartViewProvider.select((v) => v.address));
    final shop = ref.watch(shopProvider);
    final far = to != null && shop.onTheMap && !shop.delivers(to.at);
    final area = to == null
        ? ''
        : [to.line2, to.city].firstWhere((part) => part.trim().isNotEmpty, orElse: () => to.line1);
    final label = to == null
        ? 'Add your address'
        : to.label.isEmpty
        ? to.line1
        : to.label;
    final ink = far ? pal.warn : this.ink;
    return Pressable(
      shape: const StadiumBorder(),
      label: to == null
          ? label
          : 'Deliver to $label, $area${far ? ', outside our delivery area' : ''}. Change',
      onTap: () => to == null
          ? context.push<void>(Paths.newAddress).ignore()
          : pickAddress(context).ignore(),
      child: SizedBox(
        height: 48,
        child: Center(
          widthFactor: 1,
          child: Container(
            height: 38,
            padding: const EdgeInsets.fromLTRB(10, 0, 8, 0),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: far ? pal.warnSoft : back,
            ),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.5,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    far ? Icons.wrong_location_rounded : Icons.place_rounded,
                    size: 20,
                    color: far ? pal.warn : pal.accent,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        text: label,
                        children: [
                          if (area.isNotEmpty)
                            TextSpan(
                              text: ', $area',
                              style: context.text.bodySmall!.copyWith(color: ink),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall!.copyWith(color: ink),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
