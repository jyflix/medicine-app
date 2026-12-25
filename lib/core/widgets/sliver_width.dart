import 'package:flutter/rendering.dart'
    show RenderObjectWithLayoutCallbackMixin, RenderProxySliver, RenderSliver;
import 'package:material_ui/material_ui.dart';

/// Builds a sliver that depends on how wide it may be, such as a grid that gains columns.
///
/// Use it instead of a [SliverLayoutBuilder], which builds again whenever the page has scrolled.
/// A list made in there would be another one every time, with all its cards built in every frame.
class SliverWidthBuilder extends AbstractLayoutBuilder<double> {
  const SliverWidthBuilder({super.key, required this.builder});

  @override
  final Widget Function(BuildContext context, double width) builder;

  @override
  RenderAbstractLayoutBuilderMixin<double, RenderSliver> createRenderObject(BuildContext context) =>
      _RenderSliverWidth();
}

class _RenderSliverWidth extends RenderProxySliver
    with
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<double, RenderSliver> {
  @override
  double get layoutInfo => constraints.crossAxisExtent;

  @override
  void performLayout() {
    runLayoutCallback();
    super.performLayout();
  }
}
