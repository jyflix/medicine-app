import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// What is left of an [AppPage] below everything that comes before it. For a page that fills every
/// phone to the end, and scrolls only where its words need more room than that.
class RestOfPage extends StatelessWidget {
  const RestOfPage({super.key, required this.builder});

  /// Gets the room that is left. What it builds may be taller.
  final Widget Function(BuildContext context, Size room) builder;

  @override
  Widget build(BuildContext context) => PageSliver(
    child: SliverLayoutBuilder(
      builder: (context, box) {
        // As much as every page keeps free at its end.
        final end = MediaQuery.paddingOf(context).bottom + Gap.xl;
        final rest = box.viewportMainAxisExtent - box.precedingScrollExtent - end;
        return SliverToBoxAdapter(
          // Whole pixels, or a page that just fits could be scrolled by a hair.
          child: builder(context, Size(box.crossAxisExtent, math.max(0, rest.floorToDouble()))),
        );
      },
    ),
  );
}
