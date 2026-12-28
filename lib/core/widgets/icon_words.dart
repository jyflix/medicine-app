import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The two parts of [IconWords].
enum IconWordsPart { icon, words }

/// An icon with words beside it, as wide as they are. Where a word would be torn in two for want
/// of room, the icon goes: the words say what it says.
class IconWords extends SlottedMultiChildRenderObjectWidget<IconWordsPart, RenderBox> {
  const IconWords({super.key, this.icon, this.gap = 8, required this.words});

  final Widget? icon;
  final double gap;
  final Widget words;

  @override
  Iterable<IconWordsPart> get slots => IconWordsPart.values;

  @override
  Widget? childForSlot(IconWordsPart slot) => slot == IconWordsPart.icon ? icon : words;

  @override
  RenderIconWords createRenderObject(BuildContext context) => RenderIconWords(gap);

  @override
  void updateRenderObject(BuildContext context, RenderIconWords renderObject) =>
      renderObject.gap = gap;
}

/// See [IconWords].
class RenderIconWords extends RenderBox
    with SlottedContainerRenderObjectMixin<IconWordsPart, RenderBox> {
  RenderIconWords(this._gap);

  double _gap;
  set gap(double gap) {
    if (gap == _gap) return;
    _gap = gap;
    markNeedsLayout();
  }

  /// Whether there is room for the icon.
  bool _pictured = false;

  RenderBox? get _icon => childForSlot(IconWordsPart.icon);
  RenderBox get _words => childForSlot(IconWordsPart.words)!;

  /// What the icon takes from the words when it is [width] wide.
  double _taken(double width) => _icon == null ? 0 : width + _gap;

  /// Lines only break between words, so that is how wide the longest one is.
  bool _fits(double width) => _words.getMinIntrinsicWidth(double.infinity) <= width;

  /// How large it is. With [places] everything is also put in its place.
  Size _arrange(BoxConstraints box, ChildLayouter sizeOf, {bool places = false}) {
    final icon = _icon;
    final iconSize = icon == null ? Size.zero : sizeOf(icon, const BoxConstraints());
    final pictured = icon != null && _fits(box.maxWidth - _taken(iconSize.width));
    final left = pictured ? _taken(iconSize.width) : 0.0;
    final line = BoxConstraints(maxWidth: math.max(0, box.maxWidth - left));
    final wordsSize = sizeOf(_words, line);
    final height = math.max(pictured ? iconSize.height : 0.0, wordsSize.height);
    if (places) {
      _pictured = pictured;
      void put(RenderBox? part, double x, double tall) =>
          (part?.parentData as BoxParentData?)?.offset = Offset(x, (height - tall) / 2);
      put(icon, 0, iconSize.height);
      put(_words, left, wordsSize.height);
    }
    return box.constrain(Size(left + wordsSize.width, height));
  }

  @override
  void performLayout() => size = _arrange(constraints, ChildLayoutHelper.layoutChild, places: true);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _arrange(constraints, ChildLayoutHelper.dryLayoutChild);

  @override
  double computeMinIntrinsicWidth(double height) => _words.getMinIntrinsicWidth(double.infinity);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _taken(_icon?.getMaxIntrinsicWidth(double.infinity) ?? 0) +
      _words.getMaxIntrinsicWidth(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) => computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _arrange(
    BoxConstraints(maxWidth: width),
    (part, box) => Size(
      math.min(part.getMaxIntrinsicWidth(double.infinity), box.maxWidth),
      part.getMaxIntrinsicHeight(box.maxWidth),
    ),
  ).height;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final below = _words.getDistanceToActualBaseline(baseline);
    return below == null ? null : below + (_words.parentData! as BoxParentData).offset.dy;
  }

  Iterable<RenderBox> get _shown => [if (_pictured) ?_icon, _words];

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final part in _shown) {
      context.paintChild(part, offset + (part.parentData! as BoxParentData).offset);
    }
  }

  @override
  bool paintsChild(RenderBox child) => _shown.contains(child);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => _shown.forEach(visitor);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => _shown.any(
    (part) => result.addWithPaintOffset(
      offset: (part.parentData! as BoxParentData).offset,
      position: position,
      hitTest: (result, at) => part.hitTest(result, position: at),
    ),
  );
}
