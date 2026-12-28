import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../glance.dart';
import '../kept.dart';
import 'basket_bar.dart';

/// A shop page with the basket floating over it. The page gets enough room at its end for
/// nothing to hide behind the bar.
class ShopFrame extends ConsumerWidget {
  const ShopFrame({super.key, required this.child, this.dock, this.dockHeight = 0});

  final Widget child;

  /// The main action of the page. It stands on a panel at the bottom edge, and moves up to
  /// let the basket in under it.
  final Widget? dock;

  /// How high [dock] is, without the panel around it.
  final double dockHeight;

  static const double _inset = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Whatever page is open, note which saved items have run out, to say when they are back.
    ref.listen(waitingProvider, (_, _) {});
    final media = MediaQuery.of(context);
    // The keyboard of a sheet on top of this page is none of its business.
    final keyboard = (ModalRoute.isCurrentOf(context) ?? true) ? media.viewInsets.bottom : 0.0;
    // On a tab the shell's floating bar already takes up the bottom.
    final onTab = media.padding.bottom > media.viewPadding.bottom;
    final rest = keyboard > 0
        ? 10.0
        : onTab
        ? media.padding.bottom + 8
        : math.max(media.viewPadding.bottom, 12.0) + 4;
    final height = BasketBar.heightOf(context);
    final room = rest + height + (dock == null ? 0 : dockHeight + 3 * _inset);
    final side = pageInset(media.size.width);
    final pal = context.pal;
    return Stack(
      children: [
        MediaQuery(
          data: media.copyWith(padding: media.padding.copyWith(bottom: room)),
          child: child,
        ),
        const Positioned.fill(child: ButtonGround()),
        if (dock case final dock?)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(Corner.l)),
                boxShadow: [
                  for (final s in pal.lift)
                    BoxShadow(color: s.color, blurRadius: s.blurRadius, offset: -s.offset / 2),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, _inset, side, _inset),
                    child: SizedBox(
                      height: dockHeight,
                      child: Material(type: MaterialType.transparency, child: dock),
                    ),
                  ),
                  Springy(
                    target: ref.watch(glanceProvider.select((g) => g.units > 0)) ? 1 : 0,
                    builder: (_, t, _) => SizedBox(height: math.max(0, t) * (height + _inset)),
                  ),
                  SizedBox(height: math.max(0, rest - _inset / 2)),
                ],
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: keyboard + rest,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.min(460, media.size.width - 2 * Gap.page)),
              // On a tab it comes out from behind the bar below, elsewhere from under the edge.
              child: BasketBar(
                drop: onTab ? height + 12 : height + keyboard + rest + 24,
                flat: dock != null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
