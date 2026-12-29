import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The three parts of [BubbleParts].
enum BubblePart { top, words, end }

/// What is inside the bubble of a message: a name or a picture on [top], the [words], and in the
/// corner what stands at the [end], which is the time.
///
/// The time shares the last line of the words when there is room behind them, and goes below them
/// when there is not. The bubble is never wider or higher than that takes.
class BubbleParts extends SlottedMultiChildRenderObjectWidget<BubblePart, RenderBox> {
  const BubbleParts({
    super.key,
    this.top,
    this.words,
    required this.end,
    required this.around,
    required this.corner,
    this.over = false,
  });

  final Widget? top, words;
  final Widget end;

  /// The space around the words.
  final EdgeInsets around;

  /// How far the [end] is from the corner at the bottom on the right.
  final Offset corner;

  /// Whether the [end] lies on a picture instead of below it. Only without words.
  final bool over;

  @override
  Iterable<BubblePart> get slots => BubblePart.values;

  @override
  Widget? childForSlot(BubblePart slot) => switch (slot) {
    BubblePart.top => top,
    BubblePart.words => words,
    BubblePart.end => end,
  };

  @override
  RenderBubbleParts createRenderObject(BuildContext context) =>
      RenderBubbleParts(around, corner, over: over);

  @override
  void updateRenderObject(BuildContext context, RenderBubbleParts renderObject) => renderObject
    ..around = around
    ..corner = corner
    ..over = over;
}

/// See [BubbleParts].
class RenderBubbleParts extends RenderBox
    with SlottedContainerRenderObjectMixin<BubblePart, RenderBox> {
  RenderBubbleParts(this._around, this._corner, {required this._over});

  EdgeInsets _around;
  set around(EdgeInsets value) {
    if (value == _around) return;
    _around = value;
    markNeedsLayout();
  }

  Offset _corner;
  set corner(Offset value) {
    if (value == _corner) return;
    _corner = value;
    markNeedsLayout();
  }

  bool _over;
  set over(bool value) {
    if (value == _over) return;
    _over = value;
    markNeedsLayout();
  }

  /// The least space between the last word and the time beside it.
  static const _beside = 10.0;

  /// The least space between the time and what is above it.
  static const _below = 3.0;

  Iterable<RenderBox> get _shown => [for (final part in BubblePart.values) ?childForSlot(part)];

  static Offset _placeOf(RenderBox part) => (part.parentData! as BoxParentData).offset;

  static void _put(RenderBox part, Offset place) =>
      (part.parentData! as BoxParentData).offset = place;

  @override
  void performLayout() {
    final box = constraints.loosen(), end = childForSlot(BubblePart.end)!;
    end.layout(box, parentUsesSize: true);
    var width = 0.0, height = 0.0;
    if (childForSlot(BubblePart.top) case final top?) {
      top.layout(box, parentUsesSize: true);
      _put(top, Offset.zero);
      Size(:width, :height) = top.size;
    }
    // What the time takes from the corner, and how much of that is still free.
    final wide = _corner.dx + end.size.width, high = _corner.dy + end.size.height;
    var free = _over ? high : 0.0;
    if (childForSlot(BubblePart.words) case final words?) {
      words.layout(box.deflate(_around), parentUsesSize: true);
      _put(words, Offset(_around.left, height + _around.top));
      final last = _around.left + _endOf(words) + _beside + wide;
      width = math.max(width, words.size.width + _around.horizontal);
      height += words.size.height + _around.vertical;
      if (last <= box.maxWidth) {
        width = math.max(width, last);
        free = high;
      } else {
        free = _around.bottom - _below;
      }
    }
    size = constraints.constrain(
      Size(math.max(width, wide + _corner.dx), height + math.max(0, high - free)),
    );
    _put(end, Offset(size.width - wide, size.height - high));
  }

  /// Where the last line of the [words] ends.
  static double _endOf(RenderBox words) {
    RenderObject? text = words;
    while (text != null && text is! RenderParagraph) {
      RenderObject? inside;
      text.visitChildren((child) => inside ??= child);
      text = inside;
    }
    if (text is! RenderParagraph) return words.size.width;
    final lines = text.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.text.toPlainText().length),
    );
    if (lines.isEmpty) return 0;
    // A line has several boxes when a part of it can be tapped.
    final floor = lines.map((line) => line.bottom).reduce(math.max);
    return lines
        .where((line) => line.bottom > floor - 4)
        .map((line) => line.right)
        .reduce(math.max);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final part in _shown) {
      context.paintChild(part, offset + _placeOf(part));
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown.toList().reversed.any(
        (part) => result.addWithPaintOffset(
          offset: _placeOf(part),
          position: position,
          hitTest: (result, at) => part.hitTest(result, position: at),
        ),
      );
}
