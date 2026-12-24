import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Lets a picture lean after the finger, as if it stood on a spring, and swing back when it
/// is let go. It only watches, so the page still scrolls.
class Tilt extends StatefulWidget {
  const Tilt({super.key, required this.child});

  final Widget child;

  @override
  State<Tilt> createState() => _TiltState();
}

class _TiltState extends State<Tilt> with TickerProviderStateMixin {
  /// Turned around the upright and the level axis, in radians.
  late final _turn = AnimationController.unbounded(vsync: this, value: 0);
  late final _tip = AnimationController.unbounded(vsync: this, value: 0);
  Offset _from = Offset.zero;

  static const _most = 0.42;

  void _lean(Offset at) {
    // Gives less and less the further it is pulled.
    double give(double pull) => _most * pull / (pull.abs() + 90);
    final way = at - _from;
    _turn.value = give(way.dx);
    _tip.value = -give(way.dy);
  }

  void _letGo([Object? _]) {
    for (final axis in [_turn, _tip]) {
      if (axis.value == 0) continue;
      axis.animateWith(SpringSimulation(Motion.bouncy, axis.value, 0, 0, snapToEnd: true));
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    _tip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _from = e.position,
      onPointerMove: (e) => _lean(e.position),
      onPointerUp: _letGo,
      onPointerCancel: _letGo,
      child: AnimatedBuilder(
        animation: Listenable.merge([_turn, _tip]),
        builder: (context, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0016)
            ..rotateX(_tip.value)
            ..rotateY(_turn.value),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
