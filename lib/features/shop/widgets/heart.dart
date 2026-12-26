import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/shelf.dart';

/// Saves a product. The heart is made of two halves like a capsule: they slide together and
/// click when it is saved, and come apart when it is let go.
class HeartButton extends ConsumerStatefulWidget {
  const HeartButton({super.key, required this.product, this.small = false, this.onTap});

  final Product product;

  /// For the corner of a picture.
  final bool small;

  /// Replaces saving and letting go, for a page that has more to do then.
  final VoidCallback? onTap;

  @override
  ConsumerState<HeartButton> createState() => _HeartButtonState();
}

class _HeartButtonState extends ConsumerState<HeartButton> with SingleTickerProviderStateMixin {
  late final _joined = AnimationController.unbounded(vsync: this, value: _saved ? 1 : 0)
    ..addListener(_click);

  /// Shown right away, before the command has come back.
  bool? _wanted;
  bool _closing = false;

  bool get _saved => _wanted ?? ref.read(isSavedProvider(widget.product.id));

  /// You feel the halves meet, not the tap that sent them.
  void _click() {
    if (!_closing || _joined.value < 1) return;
    _closing = false;
    Haptics.snap();
  }

  void _move(bool saved) {
    final to = saved ? 1.0 : 0.0;
    _closing = saved;
    if (Motion.reduced(context)) {
      _joined.value = to;
      return;
    }
    _joined.animateWith(
      SpringSimulation(
        saved ? _snap : Motion.snappy,
        _joined.value,
        to,
        _joined.velocity,
        snapToEnd: true,
      ),
    );
  }

  static final _snap = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 420),
    bounce: 0.46,
  );

  Future<void> _toggle() async {
    if (widget.onTap case final onTap?) return onTap();
    final api = ref.read(apiProvider);
    setState(() => _wanted = !_saved);
    _move(_wanted!);
    await attempt(context, () => api.toggleFavourite(widget.product.id));
    if (!mounted) return;
    setState(() => _wanted = null);
    _move(_saved);
  }

  @override
  void dispose() {
    _joined.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(isSavedProvider(widget.product.id), (_, saved) {
      if (_wanted == null) _move(saved);
    });
    ref.watch(isSavedProvider(widget.product.id));
    final pal = context.pal;
    final name = widget.product.name;
    return Pressable(
      onTap: _toggle,
      haptic: false,
      depth: 0.88,
      shape: const CircleBorder(),
      selected: _saved,
      label: _saved ? '$name is saved. Tap to remove it' : 'Save $name',
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: CircleBorder(side: BorderSide(color: pal.line)),
              color: pal.surface,
            ),
            child: CustomPaint(
              size: Size.square(widget.small ? 38 : 44),
              painter: _HeartPainter(
                _joined,
                left: pal.primary,
                right: pal.accent,
                line: pal.ink,
                width: widget.small ? 18 : 21,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the heart from 0, an empty outline, to 1, both halves together. A little more than
/// 1 squeezes them, which is what makes it beat.
class _HeartPainter extends CustomPainter {
  _HeartPainter(
    this.joined, {
    required this.left,
    required this.right,
    required this.line,
    required this.width,
  }) : super(repaint: joined);

  final Animation<double> joined;
  final Color left, right, line;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final t = joined.value;
    // A square on its corner with half a circle on both upper sides.
    final side = width / 1.707;
    final half = side / math.sqrt2;
    final heart = Path()
      ..lineTo(-half, -half)
      ..arcToPoint(Offset(0, -2 * half), radius: Radius.circular(side / 2))
      ..arcToPoint(Offset(half, -half), radius: Radius.circular(side / 2))
      ..close();
    canvas
      ..translate(size.width / 2, size.height / 2 + side * 0.76)
      ..scale(1 + math.max(0, t - 1) * 0.9);

    final empty = (1 - t).clamp(0.0, 1.0);
    if (empty > 0) {
      canvas.drawPath(
        heart,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9
          ..strokeJoin = StrokeJoin.round
          ..color = line.withValues(alpha: Curves.easeIn.transform(empty)),
      );
    }
    if (t <= 0.01) return;
    final apart = math.max(0, 1 - t);
    for (final (way, color) in [(-1.0, left), (1.0, right)]) {
      canvas
        ..save()
        ..translate(way * apart * 9, 0)
        ..rotate(way * apart * 0.5)
        ..clipRect(
          way < 0
              ? Rect.fromLTRB(-width, -width * 1.2, 0.2, 4)
              : Rect.fromLTRB(-0.2, -width * 1.2, width, 4),
        )
        ..drawPath(heart, Paint()..color = color.withValues(alpha: math.min(1, t * 2.4)))
        ..drawPath(
          heart,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.9
            ..strokeJoin = StrokeJoin.round
            ..color = color.withValues(alpha: math.min(1, t * 2.4)),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_HeartPainter old) =>
      old.left != left || old.right != right || old.line != line || old.width != width;
}
