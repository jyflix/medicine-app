import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Travels from where it was to where it is now whenever the list, grid or [Wrap] around it
/// puts it somewhere else, so sorting, filtering and removing never make things jump.
///
/// Put it straight around the items, with a key that stays with the item. A sliver needs
/// `addRepaintBoundaries: false`, because this brings its own.
class Glide extends StatefulWidget {
  const Glide({super.key, required this.child});

  final Widget child;

  @override
  State<Glide> createState() => _GlideState();
}

class _GlideState extends State<Glide> with SingleTickerProviderStateMixin {
  /// How much of the way is left, 1 to 0.
  late final _left = AnimationController.unbounded(vsync: this, value: 0);

  @override
  void dispose() {
    _left.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _GlideBox(
    left: _left,
    still: Motion.reduced(context),
    child: RepaintBoundary(child: widget.child),
  );
}

class _GlideBox extends SingleChildRenderObjectWidget {
  const _GlideBox({required this.left, required this.still, required super.child});

  final AnimationController left;
  final bool still;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlide(left, still: still);

  @override
  void updateRenderObject(BuildContext context, _RenderGlide box) => box.still = still;
}

class _RenderGlide extends RenderProxyBox {
  _RenderGlide(this._left, {required this.still});

  final AnimationController _left;
  bool still;

  /// Where the sliver put it the last time it was painted.
  Offset? _at;

  /// The whole way it has to go, seen from its new place.
  Offset _way = Offset.zero;
  bool _starting = false;

  Offset get _shift => _starting ? _way : _way * _left.value;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _left.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _left.removeListener(markNeedsPaint);
    super.detach();
  }

  /// The place in the scrolled content. Scrolling does not change it.
  Offset? get _place {
    for (RenderObject? node = this; node != null; node = node.parent) {
      switch (node.parentData) {
        case final SliverGridParentData data:
          return Offset(data.crossAxisOffset ?? 0, data.layoutOffset ?? 0);
        case final SliverMultiBoxAdaptorParentData data:
          return Offset(0, data.layoutOffset ?? 0);
        case final WrapParentData data:
          return data.offset;
      }
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // The sliver has decided by now, and this is still before anybody sees it.
    final place = _place;
    if (_at case final before? when place != null && place != before && !still) {
      _way = _shift + before - place;
      if (!_starting) {
        _starting = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _starting = false;
          if (attached) {
            _left.animateWith(SpringSimulation(Motion.snappy, 1, 0, 0, snapToEnd: true));
          }
        });
      }
    }
    _at = place;
    super.paint(context, offset + _shift);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);
}
