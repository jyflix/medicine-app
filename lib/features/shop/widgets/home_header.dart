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
import '../../common/layout.dart';
import '../../common/open_hours.dart';
import '../../common/pickers.dart';
import 'search_ideas.dart';
import 'shop_page.dart';

/// Where to deliver, a greeting and the search box. As the page scrolls, the search box
/// rises into the bar and stays there.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final text = MediaQuery.textScalerOf(context);
    final calm = text.clamp(maxScaleFactor: 1.6);
    final pill = ShopBar.pill(context);
    final hello = calm.scale(context.text.headlineLarge!.fontSize!) * 1.2;
    final bar = math.max(ShopBar.height, pill + 12);
    final words = searchWords(context);
    final name = ref.watch(meProvider.select((me) => me?.firstName ?? ''));
    final actions = Row(
      spacing: 4,
      children: [
        RoundButton(
          icon: Icons.favorite_border_rounded,
          label: 'Saved items',
          onTap: () => context.push<void>(Paths.favourites).ignore(),
        ),
        RoundButton(
          icon: Icons.notifications_none_rounded,
          label: 'Notifications',
          badge: ref.watch(unreadNoticesProvider),
          onTap: () => context.push<void>(Paths.notices).ignore(),
        ),
      ],
    );
    return SliverPersistentHeader(
      pinned: true,
      delegate: ShrinkingHeader(
        open: top + ShopBar.height + hello + 14 + pill + 8,
        shut: top + bar,
        builder: (context, t, height) {
          final width = MediaQuery.sizeOf(context).width;
          final inset = pageInset(width), side = ShopBar.side(width);
          // Out of the way of the buttons before it gets as high as they are.
          final aside = Curves.easeInOut.transform(const Interval(0.12, 0.5).transform(t));
          final gone = (1 - t * 2.6).clamp(0.0, 1.0);
          return DecoratedBox(
            decoration: ShopBar.fill(context.pal, t),
            child: Stack(
              children: [
                if (gone > 0) ...[
                  Positioned(
                    left: inset - 6,
                    right: side + 2 * ShopBar.button + 6,
                    top: top + 6 - t * 60,
                    child: Opacity(
                      opacity: gone,
                      child: const Align(alignment: Alignment.centerLeft, child: _AddressCapsule()),
                    ),
                  ),
                  Positioned(
                    left: inset,
                    right: inset,
                    top: height - 8 - pill - 14 - hello,
                    height: hello,
                    child: Opacity(
                      opacity: gone,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Semantics(
                          header: true,
                          child: EveryMinute(
                            read: greeting,
                            builder: (context, greeting) => Text(
                              name.isEmpty ? greeting : '$greeting, $name',
                              textScaler: calm,
                              style: context.text.headlineLarge,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                Positioned(
                  left: inset,
                  right: lerpDouble(inset, side + 2 * ShopBar.button + 4, aside),
                  bottom: 8,
                  child: SearchPill(
                    hint: words.hint,
                    examples: words.examples,
                    onTap: () => context.push<void>(Paths.search).ignore(),
                  ),
                ),
                Positioned(right: side, top: top + 6, child: actions),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Where the basket goes and how soon that would be. Opens the list of addresses.
class _AddressCapsule extends ConsumerWidget {
  const _AddressCapsule();

  /// Both lines have to fit into the capsule, whatever letters an address is written in.
  static StrutStyle _line(TextStyle style) =>
      StrutStyle(fontSize: style.fontSize, height: 1.2, forceStrutHeight: true);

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
    return EveryMinute(
      read: (now) => (
        // Null while nobody can say how soon.
        shop.onTheMap && !far && shop.openOn(now) ? openWords(shop, now) : null,
        closedTomorrow(shop, now),
      ),
      builder: (context, hours) {
        final (open, isLastDay) = hours;
        final minutes = open != null && to != null ? aboutMinutesTo(shop, to) : null;
        // The longest first. On a small phone less has to do.
        final around = isLastDay
            ? const [
                ('About ', ' min, closed tomorrow'),
                ('', ' min, closed tomorrow'),
                ('About ', ' min'),
              ]
            : const [('Open now, about ', ' min'), ('About ', ' min')];
        final (before, after) = around.first;
        final soon = minutes == null ? open ?? '' : '$before$minutes$after';
        return Pressable(
          shape: const StadiumBorder(),
          label: [
            to == null
                ? label
                : 'Deliver to $label, $area${far ? ', outside our delivery area' : ''}',
            if (soon.isNotEmpty) soon,
            if (to != null) 'Change',
          ].join('. '),
          onTap: () => to == null
              ? context.push<void>(Paths.newAddress).ignore()
              : pickAddress(context).ignore(),
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconWell(
                  far ? Icons.wrong_location_rounded : Icons.place_rounded,
                  size: 34,
                  color: far ? pal.warnSoft : null,
                  ink: far ? pal.warn : null,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: label,
                            children: [
                              if (area.isNotEmpty)
                                TextSpan(
                                  text: far ? ', outside our area' : ', $area',
                                  style: context.text.bodyMedium!.copyWith(
                                    color: far ? pal.warn : pal.muted,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleSmall,
                          strutStyle: _line(context.text.bodyMedium!),
                        ),
                        Unfold(
                          child: soon.isEmpty
                              ? null
                              : _Soon(
                                  words: soon,
                                  minutes: minutes,
                                  around: around,
                                  key: const ValueKey('soon'),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: pal.muted),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "Open now, about 30 min". The number rolls when the bag would go somewhere else.
class _Soon extends StatelessWidget {
  const _Soon({super.key, required this.words, required this.minutes, required this.around});

  final String words;

  /// The number in [words], if there is one, and what may stand around it. The first that
  /// fits is shown.
  final int? minutes;
  final List<(String, String)> around;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodySmall!.copyWith(
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: context.pal.good,
    );
    final line = _AddressCapsule._line(style);
    final minutes = this.minutes;
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final (before, after) = around.firstWhere(
          (w) => lineWidth('${w.$1}$minutes${w.$2}', style, scaler) + 2 <= box.maxWidth,
          orElse: () => around.last,
        );
        return Swap(
          alignment: Alignment.centerLeft,
          child: minutes == null
              ? Text(
                  words,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                  strutStyle: line,
                )
              : Text.rich(
                  TextSpan(
                    text: before,
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        // The line it stands in already grows with the text size.
                        child: MediaQuery.withNoTextScaling(
                          child: RollingNumber(value: minutes, style: style),
                        ),
                      ),
                      TextSpan(text: after),
                    ],
                  ),
                  key: ValueKey('$before$after'),
                  maxLines: 1,
                  style: style,
                  strutStyle: line,
                ),
        );
      },
    );
  }
}
