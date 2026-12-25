import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Picks one step out of many by sliding a capsule along. You feel every step.
class CapsuleSlider extends StatelessWidget {
  const CapsuleSlider({
    super.key,
    required this.label,
    required this.step,
    required this.steps,
    required this.wordsAt,
    required this.onChanged,
  });

  /// Read aloud.
  final String label;

  /// From 0 to one less than [steps].
  final int step, steps;

  /// What a step means, read aloud: "8 km".
  final String Function(int step) wordsAt;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: label,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 10,
          trackShape: const RoundedRectSliderTrackShape(),
          tickMarkShape: SliderTickMarkShape.noTickMark,
          thumbShape: _CapsuleThumb(context.pal),
          overlayShape: SliderComponentShape.noOverlay,
        ),
        child: Slider(
          max: steps - 1,
          divisions: steps - 1,
          value: step.toDouble().clamp(0, steps - 1),
          semanticFormatterCallback: (step) => wordsAt(step.round()),
          onChanged: (value) {
            if (value.round() == step) return;
            Haptics.tick();
            onChanged(value.round());
          },
        ),
      ),
    ),
  );
}

/// The thumb is the capsule of the logo, as on the slider for the text size.
class _CapsuleThumb extends SliderComponentShape {
  const _CapsuleThumb(this.pal);

  final Pal pal;

  static const _size = Size(44, 28);

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => _size;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final grown = 1 + 0.12 * activationAnimation.value;
    final box = Rect.fromCenter(
      center: center,
      width: _size.width * grown,
      height: _size.height * grown,
    );
    final cap = Radius.circular(box.height / 2);
    context.canvas
      ..drawRRect(
        RRect.fromRectAndRadius(box.inflate(3), Radius.circular(box.height / 2 + 3)),
        Paint()..color = pal.surface,
      )
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(box.left, box.top, center.dx + 0.3, box.bottom),
          topLeft: cap,
          bottomLeft: cap,
        ),
        Paint()..color = pal.primary,
      )
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(center.dx, box.top, box.right, box.bottom),
          topRight: cap,
          bottomRight: cap,
        ),
        Paint()..color = pal.accent,
      );
  }
}
