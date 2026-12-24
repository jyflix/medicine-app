import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'shop_page.dart';

/// A header in the colour of what the page is about. As the page scrolls, its picture
/// shrinks and travels into the bar, where it stands beside the title.
class PictureHeader extends StatelessWidget {
  const PictureHeader({
    super.key,
    required this.color,
    required this.title,
    required this.room,
    required this.rest,
    required this.picture,
    this.badge,
    this.words,
    this.actions = const [],
  });

  final Color color;

  /// Comes into the bar once the page is scrolled.
  final String title;

  /// How much there is under the bar before anything is scrolled.
  final double room;

  /// Where [picture] stands then: from the left edge of the page and the bottom of the bar.
  final Rect rest;
  final Widget picture;

  /// On the top left corner of [picture], until that gets too small to read it.
  final Widget? badge;

  /// Stands at the bottom left and makes way first.
  final Widget? words;

  /// Up to two [RoundButton]s on the right.
  final List<Widget> actions;

  static const double _small = 40;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final top = MediaQuery.paddingOf(context).top;
    final width = MediaQuery.sizeOf(context).width;
    final inset = pageInset(width), side = ShopBar.side(width);
    final from = rest.center.translate(0, top + ShopBar.height);
    final to = Offset(side + ShopBar.button + 2 + _small / 2, top + ShopBar.height / 2);
    return SliverPersistentHeader(
      pinned: true,
      delegate: ShrinkingHeader(
        open: top + ShopBar.height + room,
        shut: top + ShopBar.height,
        builder: (context, t, height) {
          final at = Offset(
            lerpDouble(from.dx, to.dx, Curves.easeInOut.transform(t))!,
            lerpDouble(from.dy, to.dy, t)!,
          );
          final gone = (1 - t * 2.2).clamp(0.0, 1.0);
          final named = const Interval(0.72, 1, curve: Motion.out).transform(t);
          return DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(Corner.sheet * (1 - t))),
            ),
            child: Stack(
              children: [
                if (words != null && gone > 0)
                  Positioned(
                    left: inset,
                    right: inset,
                    bottom: 0,
                    height: room,
                    child: Opacity(opacity: gone, child: words),
                  ),
                Positioned.fromRect(
                  rect: Rect.fromCenter(center: at, width: rest.width, height: rest.height),
                  child: Transform.scale(
                    scale: lerpDouble(1, _small / rest.width, t),
                    child: Stack(
                      children: [
                        picture,
                        if (badge != null && gone > 0)
                          Positioned(
                            left: 14,
                            top: 14,
                            child: Opacity(opacity: gone, child: badge),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: to.dx + _small / 2 + 10,
                  right: side + actions.length * ShopBar.button + 6,
                  top: top,
                  height: ShopBar.height,
                  child: Opacity(
                    opacity: named,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - named)),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.4,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleLarge,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: side,
                  top: top + 6,
                  child: RoundButton(
                    icon: Icons.arrow_back_rounded,
                    label: 'Back',
                    onTap: () => Navigator.maybePop(context),
                  ),
                ),
                Positioned(
                  right: side,
                  top: top + 6,
                  child: Row(spacing: 4, children: actions),
                ),
                if (t > 0.97)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 1,
                    child: ColoredBox(color: pal.line),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
