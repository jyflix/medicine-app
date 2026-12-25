import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Scrolls a conversation without ever moving what somebody is reading.
///
/// Zero is the place between the messages that were there when it was opened and those that
/// came in later. Old ones grow up from it and new ones down, so a message that comes in
/// only makes the way down longer. Whoever is at the end stays at the end, also while
/// photos load, bubbles grow and the keyboard opens.
class ChatScroll extends ScrollController {
  ChatScroll({required this.opensAtNews}) : super(keepScrollOffset: false);

  /// Starts at the first new message, as long as the rest does not fit below it.
  final bool opensAtNews;

  /// The height of the old part, as [ChatStart] measures it.
  double _older = 0;

  /// This close counts as being at the end.
  static const _slack = 40.0;

  bool get atEnd =>
      !hasClients ||
      !position.haveDimensions ||
      position.pixels <= position.minScrollExtent + _slack;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _ChatPosition(this, physics: physics, context: context, oldPosition: oldPosition);

  /// Goes to the latest message, at once when [still].
  Future<void> toEnd({bool still = false}) async {
    if (!hasClients) return;
    final p = position, page = p.viewportDimension;
    if (still) return p.jumpTo(p.minScrollExtent);
    // Nobody wants to watch a hundred messages fly by.
    if (p.extentBefore > page * 1.5) p.jumpTo(p.minScrollExtent + page * 1.5);
    await p.animateTo(p.minScrollExtent, duration: Motion.slow, curve: Motion.out);
    // More may have come in on the way.
    if (hasClients && !atEnd) p.jumpTo(p.minScrollExtent);
  }
}

class _ChatPosition extends ScrollPositionWithSingleContext {
  _ChatPosition(this._scroll, {required super.physics, required super.context, super.oldPosition})
    : super(keepScrollOffset: false);

  final ChatScroll _scroll;
  bool _placed = false;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final end = minScrollExtent;
    // A viewport always lets people scroll back to zero. In a conversation that is shorter
    // than the screen this would push the latest messages out of sight.
    final start = math.max(end, _scroll._older - viewportDimension);
    if (!_placed) {
      final to = _scroll.opensAtNews ? clampDouble(viewportDimension * -0.72, end, start) : end;
      if ((to - pixels).abs() > 0.5) {
        correctPixels(to);
        return false;
      }
      _placed = true;
    }
    return super.applyContentDimensions(end, start);
  }

  @override
  bool correctForNewDimensions(ScrollMetrics oldPosition, ScrollMetrics newPosition) {
    // A finger may have moved it since the last time, so where it is now counts.
    final above = newPosition.pixels - oldPosition.minScrollExtent;
    if (above > ChatScroll._slack) return super.correctForNewDimensions(oldPosition, newPosition);
    final to = newPosition.minScrollExtent + above;
    if ((to - pixels).abs() < 0.1) return true;
    correctPixels(to);
    return false;
  }
}

/// The far end of the old messages. It tells the scroll position how much room they take.
class ChatStart extends LeafRenderObjectWidget {
  const ChatStart(this.scroll, {super.key});

  final ChatScroll scroll;

  @override
  RenderChatStart createRenderObject(BuildContext context) => RenderChatStart(scroll);

  @override
  void updateRenderObject(BuildContext context, RenderChatStart renderObject) =>
      renderObject.scroll = scroll;
}

/// Draws nothing and takes no room.
class RenderChatStart extends RenderSliver {
  RenderChatStart(this.scroll);

  ChatScroll scroll;

  @override
  void performLayout() {
    scroll._older = constraints.precedingScrollExtent;
    geometry = SliverGeometry.zero;
  }
}
