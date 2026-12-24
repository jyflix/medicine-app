import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'panel.dart';

/// A quiet box where something is about to be.
///
/// Copy the shape of what is loading: a line of text, a picture, a button. Put boxes that
/// load together in one [SkeletonGroup], so a single light sweeps across all of them.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 8});

  /// Null fills the space there is.
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final group = context.dependOnInheritedWidgetOfExactType<_Sweep>();
    if (group == null) return SkeletonGroup(child: this);
    final pal = context.pal;
    return _Box(
      width: width,
      height: height,
      radius: radius,
      group: group.state,
      base: pal.sunken,
      shine: pal.isDark ? pal.line : Color.lerp(pal.sunken, pal.surface, 0.6)!,
    );
  }
}

/// Shares one sweep of light, and one ticker, between every [Skeleton] inside it. Read out
/// once as "Loading" instead of box by box.
class SkeletonGroup extends StatefulWidget {
  const SkeletonGroup({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonGroup> createState() => _SkeletonGroupState();
}

class _SkeletonGroupState extends State<SkeletonGroup> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(
    (elapsed) => seconds.value = elapsed.inMicroseconds / Duration.microsecondsPerSecond,
  );
  final seconds = ValueNotifier<double>(0);
  bool still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still = Motion.reduced(context);
    if (still) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    seconds.dispose();
    super.dispose();
  }

  /// Waits a blink and then fades in, so a quick load never flashes a grey page.
  double _presence(double seconds) =>
      still ? 1 : Curves.easeOut.transform(((seconds - 0.12) / 0.34).clamp(0, 1));

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    container: true,
    excludeSemantics: true,
    child: RepaintBoundary(
      child: FadeTransition(
        opacity: Animation.fromValueListenable(seconds, transformer: _presence),
        child: _Sweep(state: this, still: still, child: widget.child),
      ),
    ),
  );
}

class _Sweep extends InheritedWidget {
  const _Sweep({required this.state, required this.still, required super.child});

  final _SkeletonGroupState state;
  final bool still;

  @override
  bool updateShouldNotify(_Sweep old) => state != old.state || still != old.still;
}

class _Box extends LeafRenderObjectWidget {
  const _Box({
    required this.width,
    required this.height,
    required this.radius,
    required this.group,
    required this.base,
    required this.shine,
  });

  final double? width;
  final double height;
  final double radius;
  final _SkeletonGroupState group;
  final Color base, shine;

  @override
  _RenderBox createRenderObject(BuildContext context) => _RenderBox(this);

  @override
  void updateRenderObject(BuildContext context, _RenderBox renderObject) =>
      renderObject.look = this;
}

/// Paints one box and the part of the shared light that is over it right now.
class _RenderBox extends RenderBox {
  _RenderBox(this._look);

  /// Width of the band of light, and how far it leans over for each pixel down.
  static const _band = 190.0, _lean = 0.36;

  /// Seconds for the light to cross, and to rest before it comes again.
  static const _cross = 1.5, _rest = 0.4;

  _Box _look;
  Shader? _light;

  _Box get look => _look;
  set look(_Box to) {
    if (to.width != _look.width || to.height != _look.height) markNeedsLayout();
    if (to.base != _look.base || to.shine != _look.shine) _light = null;
    if (attached && to.group != _look.group) {
      _look.group.seconds.removeListener(markNeedsPaint);
      to.group.seconds.addListener(markNeedsPaint);
    }
    _look = to;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _look.group.seconds.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _look.group.seconds.removeListener(markNeedsPaint);
    super.detach();
  }

  Size _sizeIn(BoxConstraints box) =>
      box.constrain(Size(_look.width ?? (box.hasBoundedWidth ? box.maxWidth : 160), _look.height));

  @override
  void performLayout() => size = _sizeIn(constraints);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeIn(constraints);

  @override
  double computeMinIntrinsicWidth(double height) => _look.width ?? 0;
  @override
  double computeMaxIntrinsicWidth(double height) => _look.width ?? 0;
  @override
  double computeMinIntrinsicHeight(double width) => _look.height;
  @override
  double computeMaxIntrinsicHeight(double width) => _look.height;

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final radius = Radius.circular(_look.radius);
    canvas.drawRRect(RRect.fromRectAndRadius(offset & size, radius), Paint()..color = _look.base);
    final group = _look.group.context.findRenderObject();
    if (_look.group.still || group is! RenderBox) return;
    final t = (_look.group.seconds.value % (_cross + _rest)) / _cross;
    if (t > 1) return;
    // The light belongs to the group: every box looks at the same band from its own place.
    final at = localToGlobal(Offset.zero, ancestor: group);
    final lead = Curves.easeInOutSine.transform(t) * (group.size.width + _band * 2) - _band;
    final slide = lead - at.dx - at.dy * _lean;
    if (slide < -_band * 2 || slide - _band > size.width + size.height) return;
    canvas
      ..save()
      ..translate(offset.dx + slide, offset.dy)
      ..drawRRect(
        RRect.fromRectAndRadius(Offset(-slide, 0) & size, radius),
        Paint()..shader = _light ??= _makeLight(),
      )
      ..restore();
  }

  Shader _makeLight() => LinearGradient(
    colors: [_look.shine.withValues(alpha: 0), _look.shine, _look.shine.withValues(alpha: 0)],
    transform: GradientRotation(math.atan(_lean)),
  ).createShader(const Rect.fromLTWH(-_band / 2, -_band / 2, _band, _band));
}

/// Rows shaped like most lists in the app: a picture, two lines and a price. Shows while a
/// list is on its way.
class SkeletonList extends StatelessWidget {
  const SkeletonList(this.count, {super.key});

  final int count;

  // Real rows never line up, so neither do these.
  static const _widths = [(0.72, 0.46), (0.54, 0.38), (0.84, 0.5), (0.62, 0.32)];

  @override
  Widget build(BuildContext context) {
    // As tall as the text that takes their place, so the page does not jump.
    final line = MediaQuery.textScalerOf(context).scale(16);
    return SkeletonGroup(
      child: Column(
        spacing: Gap.m,
        children: [
          for (var i = 0; i < count; i++)
            Panel(
              child: Row(
                children: [
                  const Skeleton(width: 52, height: 52, radius: Corner.s),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: line * 0.6,
                      children: [
                        FractionallySizedBox(
                          widthFactor: _widths[i % _widths.length].$1,
                          child: Skeleton(height: line, radius: line / 2),
                        ),
                        FractionallySizedBox(
                          widthFactor: _widths[i % _widths.length].$2,
                          child: Skeleton(height: line * 0.75, radius: line / 2),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Skeleton(width: 56, height: 28, radius: 14),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
