import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Keeps a preview in sight while somebody fills in the form under it, as a sliver. It folds
/// up on the way, and what scrolls beneath it fades away.
class FoldingHeader extends StatelessWidget {
  const FoldingHeader({
    super.key,
    required this.full,
    required this.least,
    this.ground,
    required this.builder,
  });

  /// The height at the top of the page.
  final double full;

  /// The height once the page has scrolled.
  final double least;

  /// The colour behind it. Null is the one of a page.
  final Color? ground;

  /// Draws the preview at a height between the two. `fold` goes from 0, open, to 1.
  final Widget Function(BuildContext context, double height, double fold) builder;

  static const double _above = 8, _below = 14, _around = _above + _below;

  /// Whether there is room for a preview that stays. Without it the preview scrolls away.
  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= 700 && context.roomy;

  @override
  Widget build(BuildContext context) => Springy(
    target: full,
    builder: (context, full, _) {
      if (!fits(context)) return SliverToBoxAdapter(child: _framed(context, full, 0));
      final least = math.min(this.least, full), way = full - least;
      return SliverLayoutBuilder(
        builder: (context, box) {
          final gone = _RenderFolding.gone(box);
          final fold = way <= 0 ? 0.0 : (gone / way).clamp(0.0, 1.0);
          return _FoldingSliver(
            full: full + _around,
            least: least + _around,
            child: _framed(context, full - way * fold, fold),
          );
        },
      );
    },
  );

  Widget _framed(BuildContext context, double height, double fold) {
    final background = ground ?? context.pal.bg;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 1 - _below / (height + _around), 1],
          colors: [background, background, background.withValues(alpha: 0)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: _above, bottom: _below),
        child: builder(context, height, fold),
      ),
    );
  }
}

/// Stays under the title of the page. A pinned header of the framework only gets smaller once
/// the title has scrolled by with all its height, and until then the page slides behind it.
/// This one makes way from the first moment, so that no field is ever hidden by it.
class _FoldingSliver extends SingleChildRenderObjectWidget {
  const _FoldingSliver({required this.full, required this.least, required super.child});

  final double full, least;

  @override
  _RenderFolding createRenderObject(BuildContext context) => _RenderFolding(full, least);

  @override
  void updateRenderObject(BuildContext context, _RenderFolding folding) => folding
    ..full = full
    ..least = least;
}

class _RenderFolding extends RenderSliverSingleBoxAdapter {
  _RenderFolding(this._full, this._least);

  double _full, _least;
  set full(double value) {
    if (value == _full) return;
    _full = value;
    markNeedsLayout();
  }

  set least(double value) {
    if (value == _least) return;
    _least = value;
    markNeedsLayout();
  }

  /// How far the page has moved up since the title above was all folded.
  static double gone(SliverConstraints box) => box.scrollOffset + _covered(box);

  /// How much of this lies behind the title.
  static double _covered(SliverConstraints box) => math.max(0, box.overlap);

  @override
  void performLayout() {
    final box = constraints, covered = _covered(box);
    final height = math.max(_least, _full - gone(box)), end = covered + height;
    child!.layout(BoxConstraints.tightFor(width: box.crossAxisExtent, height: height));
    (child!.parentData! as SliverPhysicalParentData).paintOffset = Offset(0, covered);
    // What lies behind the title counts as well, so that the page goes on right below.
    final seen = math.min(end, box.remainingPaintExtent);
    geometry = SliverGeometry(
      scrollExtent: _full,
      paintExtent: seen,
      layoutExtent: (_full - box.scrollOffset).clamp(0, seen),
      maxPaintExtent: math.max(_full, end),
      maxScrollObstructionExtent: _least,
      hasVisualOverflow: true,
    );
  }

  @override
  double childMainAxisPosition(RenderBox child) => _covered(constraints);
}
