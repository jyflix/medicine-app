import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The capsule a reminder is recognised by. When a colour changes it opens, takes on the new
/// half and snaps shut again.
class LiveCapsule extends StatefulWidget {
  const LiveCapsule({super.key, required this.a, required this.b, this.width = 168});

  final Color a, b;
  final double width;

  @override
  State<LiveCapsule> createState() => _LiveCapsuleState();
}

class _LiveCapsuleState extends State<LiveCapsule> with SingleTickerProviderStateMixin {
  late final _swap = AnimationController(vsync: this, value: 1, duration: Motion.slow);
  late (Color, Color) _before = (widget.a, widget.b);

  @override
  void didUpdateWidget(LiveCapsule old) {
    super.didUpdateWidget(old);
    if (old.a == widget.a && old.b == widget.b) return;
    _before = (old.a, old.b);
    Motion.reduced(context) ? _swap.value = 1 : _swap.forward(from: 0);
  }

  @override
  void dispose() {
    _swap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // It never comes to rest, and the form around it must not be painted again for that.
    child: RepaintBoundary(
      child: Ambient(
        builder: (context, seconds, _) => AnimatedBuilder(
          animation: _swap,
          builder: (context, _) => CustomPaint(
            size: Size(widget.width, widget.width * 0.62),
            painter: _LivePainter(
              from: _before,
              to: (widget.a, widget.b),
              t: _swap.value,
              sway: math.sin(seconds * 1.3),
              shadow: context.pal.shadow,
            ),
          ),
        ),
      ),
    ),
  );
}

class _LivePainter extends CustomPainter {
  const _LivePainter({
    required this.from,
    required this.to,
    required this.t,
    required this.sway,
    required this.shadow,
  });

  final (Color, Color) from, to;
  final double t, sway;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final split = math.sin(math.pi * Motion.out.transform(t)).clamp(0.0, 1.0) * 0.55;
    final turn = ((t - 0.3) / 0.3).clamp(0.0, 1.0);
    final lift = sway * 2.5;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height * 0.95),
        width: size.width * lerpDouble(0.52, 0.47, (1 - sway) / 2)!,
        height: size.height * 0.09,
      ),
      Paint()
        ..color = shadow.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    // Room for the halves to part without the capsule shrinking.
    final box = Size(size.width * 1.24, size.height * 0.88);
    canvas
      ..save()
      ..translate((size.width - box.width) / 2, lift - 2);
    final closed = size.width * 0.82, thick = closed / 2.3;
    canvas
      ..translate(box.width / 2, box.height / 2)
      ..rotate(-math.pi / 11 + sway * 0.02)
      ..translate(-closed * (1 + split * 0.42) / 2, -thick / 2);
    CapsulePainter(
      a: Color.lerp(from.$1, to.$1, turn)!,
      b: Color.lerp(from.$2, to.$2, turn)!,
      split: split,
      grains: split,
    ).paint(canvas, Size(closed * (1 + split * 0.42), thick));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivePainter old) =>
      from != old.from || to != old.to || t != old.t || sway != old.sway || shadow != old.shadow;
}

/// The colours a half of the capsule can have: the name of each and its ARGB value.
const capsuleColours = <(String, int)>[
  ('White', 0xFFF6F3EA),
  ('Yellow', 0xFFFFD45E),
  ('Orange', 0xFFFF9E5E),
  ('Pink', 0xFFFF8FA8),
  ('Purple', 0xFF8A3A86),
  ('Blue', 0xFF2F62DB),
  ('Green', 0xFF087F5B),
];

/// Picks the colour of one half.
class ColourRow extends StatelessWidget {
  const ColourRow({
    super.key,
    required this.half,
    required this.value,
    required this.own,
    required this.onChanged,
  });

  /// "Left half", read aloud with each colour.
  final String half;

  /// The colour now, and the one the medicine came with.
  final int value, own;
  final ValueChanged<int> onChanged;

  /// The colours to choose from. The medicine's own takes the place of the one closest to it,
  /// so that it can always be found again.
  List<(String, int)> get _colours {
    int apart(int colour) => [16, 8, 0].fold(0, (sum, shift) {
      final d = (colour >> shift & 0xFF) - (own >> shift & 0xFF);
      return sum + d * d;
    });
    final near = capsuleColours.reduce((a, b) => apart(a.$2) <= apart(b.$2) ? a : b);
    return [for (final c in capsuleColours) c == near ? (c.$1, own) : c];
  }

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      for (final (name, colour) in _colours)
        Pressable(
          onTap: () {
            Haptics.tick();
            onChanged(colour);
          },
          label: '$half, ${name.toLowerCase()}',
          selected: colour == value,
          haptic: false,
          shape: const CircleBorder(),
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: AnimatedContainer(
                duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
                curve: Motion.out,
                width: 38,
                height: 38,
                padding: const EdgeInsets.all(3.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 2.5,
                    color: colour == value
                        ? context.pal.primaryText
                        : context.pal.primaryText.withValues(alpha: 0),
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(colour),
                    border: Border.all(color: context.pal.line),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
