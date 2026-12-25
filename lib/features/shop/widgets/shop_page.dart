import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'shop_frame.dart';

/// The frame of a shop page whose header is more than a title: a search box that rises into
/// the bar, or a picture that shrinks as you scroll. Same margins, same bar and same room at
/// the end as [AppPage], with the basket floating over it.
class ShopPage extends StatelessWidget {
  const ShopPage({super.key, required this.header, required this.slivers, this.controller});

  /// Builds a pinned sliver. It gets the page's own context, so it can ask for the insets.
  final WidgetBuilder header;
  final List<Widget> slivers;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => ShopFrame(
    child: Builder(
      builder: (context) => Scaffold(
        backgroundColor: context.pal.bg,
        body: CustomScrollView(
          controller: controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            header(context),
            ...slivers,
            SliverToBoxAdapter(
              child: SizedBox(height: MediaQuery.paddingOf(context).bottom + Gap.xl),
            ),
          ],
        ),
      ),
    ),
  );
}

/// How long an [AnimatedSize] may take. With less movement it is over at the next frame, but
/// never in no time at all: it would then end within the layout that starts it, which
/// Flutter does not allow.
Duration sizeTime(BuildContext context, Duration time) =>
    Motion.reduced(context) ? const Duration(milliseconds: 1) : time;

/// Where things go in the bar at the top, so they never move between two pages.
abstract final class ShopBar {
  static const double height = 60;

  /// One [RoundButton] and the space beside it.
  static const double button = 52;

  /// From the edge of the screen to the first and the last button.
  static double side(double width) => math.max(12, pageInset(width) - 8);

  /// How high a [SearchPill] is.
  static double pill(BuildContext context) =>
      30 + MediaQuery.textScalerOf(context).scale(context.text.bodyLarge!.fontSize!) * 1.42;

  /// What stands beside the words in it: the magnifying glass and the space at both ends.
  static double pillEnds(BuildContext context) =>
      52 + MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.45).scale(24);

  /// What the bar looks like behind its contents. A fine line appears once something is
  /// scrolled under it, at [t] 1.
  static BoxDecoration fill(Pal pal, double t, {Color? color}) => BoxDecoration(
    color: color ?? pal.bg,
    border: Border(
      bottom: BorderSide(color: pal.line.withValues(alpha: t > 0.97 ? 0.9 : 0)),
    ),
  );
}

/// A pinned header that is drawn by a function: from 0, wide open, to 1, only the bar.
class ShrinkingHeader extends SliverPersistentHeaderDelegate {
  const ShrinkingHeader({required this.open, required this.shut, required this.builder});

  /// Height at rest and when the page is scrolled.
  final double open, shut;
  final Widget Function(BuildContext context, double t, double height) builder;

  @override
  double get maxExtent => math.max(open, shut);
  @override
  double get minExtent => shut;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final way = maxExtent - minExtent;
    return SizedBox.expand(
      child: builder(
        context,
        way <= 0 ? (shrinkOffset > 0 ? 1 : 0) : (shrinkOffset / way).clamp(0.0, 1.0),
        math.max(minExtent, maxExtent - shrinkOffset),
      ),
    );
  }

  @override
  bool shouldRebuild(ShrinkingHeader old) => true;
}
