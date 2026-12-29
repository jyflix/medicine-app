import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../chats.dart' show DayLine, Say;
import 'typing.dart';

// How a new message gets to its place. `Arrivals` notices it and gives it an `Arrival`, which
// knows the spot it starts from. `Landing` opens up room for it in the list, and `BubbleShape`
// paints the bubble on its way there.

/// How a message gets into the conversation: out of the field it was typed in, or out of the
/// capsule in which the other side's grains were bouncing.
final class Arrival {
  Arrival({this.from, this.color, this.room = 0});

  /// The shape it grows out of, on the screen. Without one it starts as a small capsule in
  /// its own place.
  final Rect? from;

  /// The colour of that shape.
  final Color? color;

  /// The height the conversation already had for it.
  final double room;

  /// The same way, into the place that the grains leave.
  Arrival _insteadOfGrains() => Arrival(from: from, color: color, room: TypingCapsule.room);

  /// Scrolling back to a message must not make it arrive once more.
  bool _over = false;
}

/// Notices messages that were not there a moment ago and finds a way in for each.
final class Arrivals {
  final _known = <String>{};
  final _ways = <String, Arrival>{};
  bool _begun = false, _wrote = false;

  /// For the next message of mine, which is just leaving the field.
  Arrival? leaving;

  /// How the line with this key got here. Null when it has always been there.
  Arrival? operator [](String key) => _ways[key];

  /// Returns how many came in below what somebody is reading further up. The first message after
  /// the other side was [writing] takes the place of the grains, whoever wrote it.
  int meet(
    List<Say> says, {
    required String me,
    required bool atEnd,
    required bool writing,
    required Arrival Function() fromGrains,
  }) {
    // Those that are there when the conversation opens have been there before.
    final before = !_begun;
    var grainsGo = _wrote && !writing;
    _begun = true;
    _wrote = writing;
    var below = 0;
    String? day;
    for (final (:key, :message) in says) {
      final today = DayLine(message.at).key, begins = today != day;
      day = today;
      if (!_known.add(key) || before) continue;
      final Arrival way;
      if (message.senderId == me) {
        way = leaving ?? Arrival();
        leaving = null;
      } else if (atEnd) {
        way = grainsGo ? fromGrains() : Arrival();
      } else {
        below++;
        continue;
      }
      _ways[key] = grainsGo ? way._insteadOfGrains() : way;
      grainsGo = false;
      // The first message of a day brings the day along.
      if (begins) _ways[today] = Arrival();
    }
    return below;
  }
}

/// Makes room for a new message while its bubble travels there.
class Landing extends StatefulWidget {
  const Landing({super.key, required this.arrival, required this.builder});

  /// Null for messages that have been there before.
  final Arrival? arrival;

  /// Gets the bubble's `way` from 0 to 1, which swings a little past the end. What belongs to a
  /// bubble but does not travel with it, such as the name above it, fades in with `after`. That
  /// goes from 0 to 1 as well, but it starts late.
  final Widget Function(BuildContext context, Animation<double> way, Animation<double> after)
  builder;

  @override
  State<Landing> createState() => _LandingState();
}

class _LandingState extends State<Landing> with TickerProviderStateMixin {
  AnimationController? _room, _way;
  Animation<double> _after = kAlwaysCompleteAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arrival = widget.arrival;
    if (arrival == null || arrival._over || _way != null) return;
    arrival._over = true;
    if (Motion.reduced(context)) return;
    final room = _room = AnimationController(vsync: this, duration: Motion.base)..forward();
    _after = room.drive(CurveTween(curve: const Interval(0.62, 1)));
    _way = AnimationController.unbounded(vsync: this, value: 0)
      ..animateWith(SpringSimulation(_spring, 0, 1, 0, snapToEnd: true));
  }

  /// Quick to leave, with just enough swing to feel its weight when it settles.
  static final _spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 460),
    bounce: 0.24,
  );

  @override
  void dispose() {
    _room?.dispose();
    _way?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.builder(context, _way ?? kAlwaysCompleteAnimation, _after);
    return _Room(
      way: _room ?? kAlwaysCompleteAnimation,
      start: widget.arrival?.room ?? 0,
      child: content,
    );
  }
}

class _Room extends SingleChildRenderObjectWidget {
  const _Room({required this.way, required this.start, required super.child});

  final Animation<double> way;
  final double start;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRoom(way, start);

  @override
  void updateRenderObject(BuildContext context, _RenderRoom renderObject) => renderObject
    ..way = way
    ..start = start;
}

/// As high as its child at the end of the [way]. Until then the child sticks out at the
/// bottom, on top of the field it comes from.
class _RenderRoom extends RenderProxyBox {
  _RenderRoom(this._way, this._start);

  Animation<double> _way;
  set way(Animation<double> value) {
    if (value == _way) return;
    if (attached) _way.removeListener(markNeedsLayout);
    _way = value;
    if (attached) _way.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  double _start;
  set start(double value) {
    if (value == _start) return;
    _start = value;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _way.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _way.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    final Size(:width, :height) = child!.size;
    final t = Motion.out.transform(_way.value.clamp(0, 1));
    // Something without any height would not be drawn at all.
    size = constraints.constrain(Size(width, math.max(1, lerpDouble(_start, height, t)!)));
  }
}

/// The coloured shape around the words of a message. On its [way] it stretches from where it
/// came from to where it belongs, and the words ride along inside.
class BubbleShape extends SingleChildRenderObjectWidget {
  const BubbleShape({
    super.key,
    required this.way,
    required this.arrival,
    required this.color,
    required this.corners,
    required this.fromRight,
    required super.child,
  });

  final Animation<double> way;
  final Arrival? arrival;
  final Color color;
  final BorderRadius corners;

  /// On which side a bubble without a place to come from begins to grow.
  final bool fromRight;

  @override
  RenderBubbleShape createRenderObject(BuildContext context) =>
      RenderBubbleShape(way, arrival, color, corners, fromRight);

  @override
  void updateRenderObject(BuildContext context, RenderBubbleShape renderObject) => renderObject
    ..way = way
    ..arrival = arrival
    ..color = color
    ..corners = corners
    ..fromRight = fromRight;
}

/// Paints the shape and, on the way, cuts the words off at its edge.
class RenderBubbleShape extends RenderProxyBox {
  RenderBubbleShape(this._way, this.arrival, this._color, this._corners, this.fromRight);

  Arrival? arrival;
  bool fromRight;

  Animation<double> _way;
  set way(Animation<double> value) {
    if (value == _way) return;
    if (attached) _way.removeListener(markNeedsPaint);
    _way = value;
    if (attached) _way.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  BorderRadius _corners;
  set corners(BorderRadius value) {
    if (value == _corners) return;
    _corners = value;
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipRRectLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _way.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _way.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  /// Where it starts when it comes from nowhere in particular.
  static const _seed = Size(52, 30);

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = _way.value, place = offset & size;
    if (arrival == null || t == 1) {
      _clip.layer = null;
      context.canvas.drawRRect(_corners.toRRect(place), Paint()..color = _color);
      return super.paint(context, offset);
    }
    final arrived = t.clamp(0.0, 1.0);
    final from = switch (arrival!.from) {
      final from? => from.shift(offset - localToGlobal(Offset.zero)),
      _ => Alignment(fromRight ? 1 : -1, 1).inscribe(_seed, place),
    };
    final rect = Rect.lerp(from, place, t)!;
    final round = BorderRadius.circular(math.min(from.height / 2, 26));
    final shape = BorderRadius.lerp(round, _corners, arrived)!.toRRect(rect);
    context.canvas.drawRRect(
      shape,
      Paint()..color = Color.lerp(arrival!.color ?? _color, _color, part(arrived, 0, 0.45))!,
    );
    _clip.layer = context.pushClipRRect(
      needsCompositing,
      Offset.zero,
      rect,
      shape,
      (context, _) => super.paint(context, rect.topLeft),
      oldLayer: _clip.layer,
    );
  }
}
