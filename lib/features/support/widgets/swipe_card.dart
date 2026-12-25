import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Something that happens when a card is pushed far enough to one side.
@immutable
final class SwipeAction {
  const SwipeAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.ink,
    required this.onDone,
    this.leaves = false,
  });

  /// Shows behind the card, and is what a screen reader offers instead of the swipe.
  final String label;
  final IconData icon;

  /// Of the space behind the card, and of the words on it.
  final Color color, ink;
  final VoidCallback onDone;

  /// The card goes off to the side. Otherwise it comes back.
  final bool leaves;
}

/// A card that can be pushed to either side. What will happen shows behind it, and gets
/// bigger the moment letting go would do it.
class SwipeCard extends StatefulWidget {
  const SwipeCard({super.key, this.toRight, this.toLeft, required this.child});

  /// Null when there is nothing to do on that side: the card then hardly moves.
  final SwipeAction? toRight, toLeft;
  final Widget child;

  @override
  State<SwipeCard> createState() => _SwipeCardState();
}

class _SwipeCardState extends State<SwipeCard> with SingleTickerProviderStateMixin {
  /// How far the card has moved, as a share of its width. Minus is to the left.
  late final _slide = AnimationController.unbounded(vsync: this, value: 0);

  /// How far the finger has moved, in the same measure.
  double _pulled = 0;

  /// What to do once the card has left. A promise that is kept in any case.
  VoidCallback? _owed;
  Timer? _left;

  static const _enough = 0.3;

  /// The card and what was behind it go off like one long capsule.
  static const _going = Duration(milliseconds: 300);
  static const _faster = Cubic(0.4, 0.25, 0.9, 0.8);

  @override
  void dispose() {
    _left?.cancel();
    // Whoever is quick has opened something else by now. Nothing may change while this goes.
    if (_owed case final owed?) scheduleMicrotask(owed);
    _slide.dispose();
    super.dispose();
  }

  void _settleUp() {
    final owed = _owed;
    _owed = null;
    owed?.call();
  }

  SwipeAction? _actionAt(double x) => x > 0 ? widget.toRight : widget.toLeft;

  void _drag(double dx) {
    if (_owed != null) return;
    _pulled = (_pulled + dx / context.size!.width).clamp(-1.0, 1.0);
    final before = _slide.value;
    _slide.value = _actionAt(_pulled) == null ? _pulled * 0.12 : _pulled;
    if (before.abs() < _enough != _slide.value.abs() < _enough) Haptics.tick();
  }

  void _release(double velocity) {
    if (_owed != null) return;
    final speed = velocity / context.size!.width, at = _slide.value;
    _pulled = 0;
    final action = _actionAt(at);
    final flung = speed.abs() > 1.6 && speed.sign == at.sign && at.abs() > 0.08;
    if (action == null || at.abs() < _enough && !flung) return _settle(speed);
    Haptics.snap();
    if (action.leaves && !Motion.reduced(context)) {
      _owed = action.onDone;
      _left = Timer(_going, _settleUp);
      _slide.animateTo(at.sign * 2.1, duration: _going, curve: _faster).ignore();
      return;
    }
    _settle(speed);
    action.onDone();
  }

  void _settle(double speed) {
    if (Motion.reduced(context)) {
      _slide.value = 0;
      return;
    }
    _slide
        .animateWith(
          SpringSimulation(Motion.snappy, _slide.value, 0, speed.clamp(-3.0, 3.0), snapToEnd: true),
        )
        .ignore();
  }

  /// Screen readers offer the two actions with the card itself, which is a button.
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      customSemanticsActions: {
        for (final action in [?widget.toRight, ?widget.toLeft])
          CustomSemanticsAction(label: action.label): action.onDone,
      },
      child: GestureDetector(
        onHorizontalDragUpdate: (d) => _drag(d.delta.dx),
        onHorizontalDragEnd: (d) => _release(d.velocity.pixelsPerSecond.dx),
        onHorizontalDragCancel: () => _release(0),
        excludeFromSemantics: true,
        child: AnimatedBuilder(
          animation: _slide,
          child: widget.child,
          builder: (context, child) {
            final x = _slide.value, action = _actionAt(x);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (x.abs() > 0.001 && action != null)
                  Positioned.fill(child: _Behind(action, share: x)),
                FractionalTranslation(translation: Offset(x, 0), child: child),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// What a card uncovers on its way. It follows the card, a gap apart, so the two read as a
/// capsule pulled open.
class _Behind extends StatelessWidget {
  const _Behind(this.action, {required this.share});

  final SwipeAction action;
  final double share;

  @override
  Widget build(BuildContext context) {
    final right = share > 0, moved = share.abs();
    final icon = Springy(
      target: moved >= _SwipeCardState._enough ? 1.25 : 0.9,
      spring: Motion.bouncy,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Icon(action.icon, color: action.ink, size: 26),
    );
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth;
          // The end beside the card, and the far one, measured from the side it came from.
          final near = moved * wide - Gap.s, far = (moved - 1) * wide - Gap.s;
          final from = far < 0 ? 0.0 : far;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 0,
                bottom: 0,
                left: right ? from : null,
                right: right ? null : from,
                width: (near - from).clamp(0, wide),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: action.color, borderRadius: Corner.large),
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
                      minWidth: 0,
                      minHeight: 0,
                      maxWidth: wide,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            icon,
                            Text(
                              action.label,
                              style: context.text.labelMedium!.copyWith(color: action.ink),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
