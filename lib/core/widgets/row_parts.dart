import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Makes all rows below it share their width in the same way: when one of them has to put its
/// amount below the title, the others do it too.
class RowsAlike extends SingleChildRenderObjectWidget {
  const RowsAlike({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAlike();
}

class _RenderAlike extends RenderProxyBox {
  List<RenderRow> get _rows {
    final found = <RenderRow>[];
    void look(RenderObject it) {
      if (it is RenderRow) return found.add(it);
      if (it is! _RenderAlike) it.visitChildren(look);
    }

    visitChildren(look);
    return found;
  }

  /// What the row that has the least room needs when all of them are this wide.
  _Fit fitIn(double width) => _rows.fold(_Fit.beside, (most, row) => most.or(row._fitIn(width)));

  @override
  void performLayout() {
    // Before they are laid out, so that each of them is laid out only once.
    final fit = fitIn(constraints.maxWidth);
    invokeLayoutCallback((_) {
      for (final row in _rows) {
        row._want = fit;
      }
    });
    super.performLayout();
  }
}

/// How the parts of a row share its width, from the one that needs the most room to the one that
/// needs the least.
enum _Fit {
  /// Everything is in one line.
  beside,

  /// The amount is below the title.
  under,

  /// The picture is gone, too.
  bare,

  /// A wide button has a line of its own, together with the picture.
  below;

  _Fit or(_Fit other) => index >= other.index ? this : other;
}

/// What a row is made of, from left to right.
enum RowPart {
  /// The picture or the icon.
  lead,
  title,
  subtitle,

  /// An amount, beside the title or below it.
  value,

  /// What ends the row, such as an arrow or a button.
  end,
}

/// The inside of a `PanelRow`: a picture, words, an amount and something at the end, in as many
/// lines as it takes to leave the words of the title whole.
class RowParts extends SlottedMultiChildRenderObjectWidget<RowPart, RenderBox> {
  const RowParts({
    super.key,
    required this.careful,
    required this.endGap,
    required this.lead,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.end,
  });

  /// Letters are so large that every word counts, also those of the subtitle.
  final bool careful;

  /// The room in front of [end], in pixels.
  final double endGap;
  final Widget? lead, subtitle, value, end;
  final Widget title;

  @override
  Iterable<RowPart> get slots => RowPart.values;

  @override
  Widget? childForSlot(RowPart slot) => switch (slot) {
    RowPart.lead => lead,
    RowPart.title => title,
    RowPart.subtitle => subtitle,
    RowPart.value => value,
    RowPart.end => end,
  };

  @override
  RenderRow createRenderObject(BuildContext context) => RenderRow(careful, endGap);

  @override
  void updateRenderObject(BuildContext context, RenderRow renderObject) => renderObject
    ..careful = careful
    ..endGap = endGap;
}

/// See [RowParts].
class RenderRow extends RenderBox with SlottedContainerRenderObjectMixin<RowPart, RenderBox> {
  RenderRow(this._careful, this._endGap);

  static const _side = 18.0, _rim = 12.0, _leadGap = 14.0, _valueGap = 12.0, _least = 44.0;

  /// Anything wider than this on the right gets a line of its own when words need the room.
  static const _wide = 48.0;

  bool _careful;
  set careful(bool careful) {
    if (careful == _careful) return;
    _careful = careful;
    markNeedsLayout();
  }

  double _endGap;
  set endGap(double gap) {
    if (gap == _endGap) return;
    _endGap = gap;
    markNeedsLayout();
  }

  /// What the rows around this one need.
  _Fit _atLeast = _Fit.beside;
  set _want(_Fit fit) {
    if (fit == _atLeast) return;
    _atLeast = fit;
    markNeedsLayout();
  }

  /// How it was laid out.
  _Fit _fit = _Fit.beside;

  RenderBox get _title => childForSlot(RowPart.title)!;

  double _widthOf(RowPart slot) => childForSlot(slot)?.getMaxIntrinsicWidth(double.infinity) ?? 0;

  double _endOf(double width) => width == 0 ? 0 : width + _endGap;

  double _leadOf(double width) => width == 0 ? 0 : width + _leadGap;

  /// What this row needs by itself when it is this [width] wide.
  _Fit _fitIn(double width, {double? lead, double? end}) {
    final endWidth = end ?? _widthOf(RowPart.end);
    final room = width - 2 * _side - _endOf(endWidth);
    final beside = room - _leadOf(lead ?? _widthOf(RowPart.lead));
    // Lines only break between words, so that is how wide the longest one is.
    var word = _title.getMinIntrinsicWidth(double.infinity);
    if (_careful) {
      word = math.max(
        word,
        childForSlot(RowPart.subtitle)?.getMinIntrinsicWidth(double.infinity) ?? 0,
      );
    }
    if (childForSlot(RowPart.value) case final value?) {
      final words = _careful ? _title.getMaxIntrinsicWidth(double.infinity) : word;
      if (words <= beside - _valueGap - value.getMaxIntrinsicWidth(double.infinity)) {
        return _Fit.beside;
      }
      if (word <= beside) return _Fit.under;
    } else if (word <= beside) {
      return _Fit.beside;
    }
    return word <= room || endWidth <= _wide ? _Fit.bare : _Fit.below;
  }

  /// Puts every part in its place and returns how large the row is. Without [places] it only
  /// works out the size.
  Size _arrange(
    BoxConstraints box,
    Size Function(RenderBox part, BoxConstraints box) sizeOf,
    _Fit Function(double lead, double end) choose, {
    bool places = false,
  }) {
    final lead = childForSlot(RowPart.lead), end = childForSlot(RowPart.end);
    final value = childForSlot(RowPart.value), subtitle = childForSlot(RowPart.subtitle);
    final width = box.maxWidth, inner = math.max(0.0, width - 2 * _side);
    void put(RenderBox? part, double x, double y) {
      if (places && part != null) (part.parentData! as BoxParentData).offset = Offset(x, y);
    }

    final leadSize = lead == null ? Size.zero : sizeOf(lead, const BoxConstraints());
    var endSize = end == null ? Size.zero : sizeOf(end, const BoxConstraints());
    final fit = choose(leadSize.width, endSize.width);
    if (places) _fit = fit;
    final withLead = lead != null && fit != _Fit.bare;
    final mostEnd = fit == _Fit.below ? inner - (withLead ? _leadOf(leadSize.width) : 0) : inner;
    if (endSize.width > mostEnd) {
      endSize = sizeOf(end!, BoxConstraints(maxWidth: math.max(0, mostEnd)));
    }

    final pictured = withLead && fit != _Fit.below;
    final left = pictured ? _leadOf(leadSize.width) : 0.0;
    var room = inner - left - (fit == _Fit.below ? 0 : _endOf(endSize.width));
    var valueSize = Size.zero;
    if (value != null && fit == _Fit.beside) {
      valueSize = sizeOf(value, const BoxConstraints());
      room -= valueSize.width + _valueGap;
    }
    final line = BoxConstraints(maxWidth: math.max(0, room));
    final titleSize = sizeOf(_title, line);
    if (value != null && fit != _Fit.beside) valueSize = sizeOf(value, line);
    final smallSize = subtitle == null ? Size.zero : sizeOf(subtitle, line);
    final under = fit == _Fit.beside ? 0.0 : valueSize.height;
    final words = titleSize.height + under + (subtitle == null ? 0 : smallSize.height + 1);

    // The first line, or all there is.
    final tall = [
      _least,
      words,
      if (pictured) leadSize.height,
      if (fit != _Fit.below) endSize.height,
      if (fit == _Fit.beside) valueSize.height,
    ].reduce(math.max);
    double middle(double height) => _rim + (tall - height) / 2;
    final x = _side + left, y = middle(words);
    put(_title, x, y);
    if (fit == _Fit.beside) {
      final edge = width - _side - _endOf(endSize.width);
      put(value, edge - valueSize.width, middle(valueSize.height));
    } else {
      put(value, x, y + titleSize.height);
    }
    put(subtitle, x, y + titleSize.height + under + 1);
    var height = tall;
    if (fit == _Fit.below) {
      final low = math.max(leadSize.height, endSize.height);
      put(lead, _side, _rim + tall + 10 + (low - leadSize.height) / 2);
      put(end, width - _side - endSize.width, _rim + tall + 10 + (low - endSize.height) / 2);
      height += 10 + low;
    } else {
      put(lead, _side, middle(leadSize.height));
      put(end, width - _side - endSize.width, middle(endSize.height));
    }
    return box.constrain(Size(width, height + 2 * _rim));
  }

  @override
  void performLayout() => size = _arrange(
    constraints,
    ChildLayoutHelper.layoutChild,
    (lead, end) => _fitIn(constraints.maxWidth, lead: lead, end: end).or(_atLeast),
    places: true,
  );

  /// What the rows around this one agree on when somebody only asks how tall they would be.
  _Fit _asked(double width) {
    for (var up = parent; up != null; up = up.parent) {
      if (up is _RenderAlike) return up.fitIn(width);
    }
    return _fitIn(width);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _arrange(
    constraints,
    ChildLayoutHelper.dryLayoutChild,
    (_, _) => _asked(constraints.maxWidth),
  );

  double _heightIn(double width) {
    final whole = width.isFinite ? width : getMaxIntrinsicWidth(double.infinity);
    return _arrange(BoxConstraints(maxWidth: whole), (part, box) {
      final wide = math.min(part.getMaxIntrinsicWidth(double.infinity), box.maxWidth);
      return Size(wide, part.getMaxIntrinsicHeight(wide));
    }, (_, _) => _asked(whole)).height;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _heightIn(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _heightIn(width);

  @override
  double computeMinIntrinsicWidth(double height) =>
      2 * _side +
      [
        for (final part in [RowPart.title, RowPart.subtitle])
          childForSlot(part)?.getMinIntrinsicWidth(double.infinity) ?? 0.0,
      ].reduce(math.max);

  @override
  double computeMaxIntrinsicWidth(double height) {
    final value = _widthOf(RowPart.value);
    return 2 * _side +
        _leadOf(_widthOf(RowPart.lead)) +
        math.max(
          _widthOf(RowPart.title) + (value == 0 ? 0 : value + _valueGap),
          _widthOf(RowPart.subtitle),
        ) +
        _endOf(_widthOf(RowPart.end));
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final below = _title.getDistanceToActualBaseline(baseline);
    return below == null ? null : below + (_title.parentData! as BoxParentData).offset.dy;
  }

  /// What can be seen, in the order it is read.
  Iterable<RenderBox> get _shown => [
    if (_fit != _Fit.bare) RowPart.lead,
    RowPart.title,
    if (_fit != _Fit.beside) RowPart.value,
    RowPart.subtitle,
    if (_fit == _Fit.beside) RowPart.value,
    RowPart.end,
  ].map(childForSlot).nonNulls;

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
