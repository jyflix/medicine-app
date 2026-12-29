import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Text in which no word is torn in two. Where the longest one has too little room, all of them
/// get smaller together, though never less than 65% of their size: then a word is better in two
/// pieces than too small to read. Words that are only a little too long for one line get smaller
/// as well, so that the last of them does not stand alone below.
///
/// For names and other words that nobody can choose, on small phones and with large letters.
class WholeWords extends SingleChildRenderObjectWidget {
  const WholeWords({super.key, required Widget super.child});

  @override
  RenderWholeWords createRenderObject(BuildContext context) => RenderWholeWords();
}

/// See [WholeWords].
class RenderWholeWords extends RenderProxyBox {
  /// Words never get smaller than this share of the size they were given.
  static const _least = 0.65;

  /// How much smaller they get to stay on one line.
  static const _almost = 0.88;

  /// How large the words are, as a share of the size they were given.
  double _scale = 1;

  /// Lines only break between words, so the longest one decides, unless all of them almost fit.
  double _scaleIn(double width) {
    final line = child!.getMaxIntrinsicWidth(double.infinity);
    if (line <= width) return 1;
    if (line * _almost <= width) return width / line * 0.995;
    final word = child!.getMinIntrinsicWidth(double.infinity);
    return word <= width ? 1 : math.max(_least, width / word * 0.995);
  }

  BoxConstraints _inside(BoxConstraints box, double scale) => scale == 1 ? box : box / scale;

  @override
  void performLayout() {
    _scale = _scaleIn(constraints.maxWidth);
    child!.layout(_inside(constraints, _scale), parentUsesSize: true);
    size = constraints.constrain(child!.size * _scale);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final scale = _scaleIn(constraints.maxWidth);
    return constraints.constrain(child!.getDryLayout(_inside(constraints, scale)) * scale);
  }

  double _heightIn(double width, double Function(double width) heightOf) {
    final scale = _scaleIn(width);
    return heightOf(width / scale) * scale;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _heightIn(width, super.computeMinIntrinsicHeight);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _heightIn(width, super.computeMaxIntrinsicHeight);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      switch (super.computeDistanceToActualBaseline(baseline)) {
        final below? => below * _scale,
        null => null,
      };

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) {
    final scale = _scaleIn(constraints.maxWidth);
    return switch (child!.getDryBaseline(_inside(constraints, scale), baseline)) {
      final below? => below * scale,
      null => null,
    };
  }

  Matrix4 get _smaller => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    if (_scale != 1) transform.multiply(_smaller);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => _scale == 1
      ? super.hitTestChildren(result, position: position)
      : result.addWithPaintTransform(
          transform: _smaller,
          position: position,
          hitTest: (result, at) => super.hitTestChildren(result, position: at),
        );

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scale == 1) {
      layer = null;
      return super.paint(context, offset);
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _smaller,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }
}
