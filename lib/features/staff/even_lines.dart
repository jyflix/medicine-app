import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Text whose lines are about equally long, so that no word is left alone in the last one. It is
/// as high as it would be anyway.
class EvenLines extends SingleChildRenderObjectWidget {
  const EvenLines({super.key, required Widget super.child});

  @override
  RenderEvenLines createRenderObject(BuildContext context) => RenderEvenLines();
}

/// See [EvenLines].
class RenderEvenLines extends RenderProxyBox {
  /// The least width in which the child is no higher than in all of the room.
  BoxConstraints _narrow(BoxConstraints box) {
    if (!box.hasBoundedWidth) return box;
    final high = child!.getDryLayout(box).height;
    var least = child!.getMinIntrinsicWidth(double.infinity), most = box.maxWidth;
    while (most - least > 2) {
      final width = (least + most) / 2;
      final fits = child!.getDryLayout(box.copyWith(minWidth: 0, maxWidth: width)).height <= high;
      fits ? most = width : least = width;
    }
    return box.copyWith(minWidth: 0, maxWidth: most);
  }

  @override
  void performLayout() {
    child!.layout(_narrow(constraints), parentUsesSize: true);
    size = constraints.constrain(child!.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(child!.getDryLayout(_narrow(constraints)));
}
