import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Lets a row be pushed off to the left to remove it. The bin behind it grows with the
/// finger and fills when letting go would remove the row.
///
/// The row itself stays in the tree: [onAway] takes it out of the data, and whatever holds
/// the row closes the gap.
class SwipeAway extends StatefulWidget {
  const SwipeAway({super.key, required this.label, required this.onAway, required this.child});

  /// What a screen reader offers instead of the swipe, such as "Remove Paracetamol 650".
  final String label;
  final VoidCallback onAway;
  final Widget child;

  @override
  State<SwipeAway> createState() => _SwipeAwayState();
}

class _SwipeAwayState extends State<SwipeAway> with SingleTickerProviderStateMixin {
  /// How far the row has moved, as a share of its width. 1 is gone.
  late final _slide = AnimationController.unbounded(vsync: this, value: 0);

  /// Letting go beyond this removes the row.
  static const _enough = 0.34;

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _drag(double dx) {
    final before = _slide.value;
    _slide.value = (before - dx / context.size!.width).clamp(0.0, 1.0);
    if (before < _enough != _slide.value < _enough) Haptics.tick();
  }

  Future<void> _release(double velocity) async {
    final speed = -velocity / context.size!.width;
    if (_slide.value < _enough && !(speed > 1.6 && _slide.value > 0.08)) {
      _slide
          .animateWith(
            SpringSimulation(Motion.snappy, _slide.value, 0, speed.clamp(-3, 0), snapToEnd: true),
          )
          .ignore();
      return;
    }
    Haptics.snap();
    if (!Motion.reduced(context)) {
      await _slide.animateTo(1, duration: Motion.quick, curve: Curves.easeOut);
    }
    if (mounted) widget.onAway();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Semantics(
      customSemanticsActions: {CustomSemanticsAction(label: widget.label): widget.onAway},
      child: GestureDetector(
        onHorizontalDragUpdate: (d) => _drag(d.delta.dx),
        onHorizontalDragEnd: (d) => _release(d.velocity.pixelsPerSecond.dx),
        onHorizontalDragCancel: () => _release(0),
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: _slide,
          child: widget.child,
          builder: (context, child) {
            final t = _slide.value;
            final grown = (t / _enough).clamp(0.0, 1.0);
            return Stack(
              children: [
                if (t > 0)
                  Positioned.fill(
                    child: Align(
                      alignment: const Alignment(0.88, 0),
                      child: Transform.scale(
                        scale: 0.5 + 0.5 * grown,
                        child: IconWell(
                          Icons.delete_outline_rounded,
                          size: 48,
                          color: grown < 1 ? pal.badSoft : pal.bad,
                          ink: grown < 1 ? pal.bad : pal.surface,
                        ),
                      ),
                    ),
                  ),
                FractionalTranslation(
                  translation: Offset(-t, 0),
                  child: ColoredBox(color: t > 0 ? pal.surface : Colors.transparent, child: child),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
