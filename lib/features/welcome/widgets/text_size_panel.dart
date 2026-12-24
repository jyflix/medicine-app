import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../../../core/state/settings.dart';

/// How large the words are. A sample follows the finger, and the app follows once it lets go,
/// so the slider does not slip away while it is being dragged.
class TextSizePanel extends ConsumerStatefulWidget {
  const TextSizePanel({super.key});

  @override
  ConsumerState<TextSizePanel> createState() => _TextSizePanelState();
}

class _TextSizePanelState extends ConsumerState<TextSizePanel> {
  static const _sizes = [
    (0.85, 'Small'),
    (1.0, 'Normal'),
    (1.15, 'Large'),
    (1.3, 'Larger'),
    (1.5, 'Largest'),
  ];

  /// The step under the finger, while there is one.
  int? _held;

  static int _stepOf(double scale) {
    var best = 0;
    for (final (i, (size, _)) in _sizes.indexed) {
      if ((size - scale).abs() < (_sizes[best].$1 - scale).abs()) best = i;
    }
    return best;
  }

  void _letGo(double step) {
    final size = _sizes[step.round()].$1;
    ref.read(settingsProvider.notifier).change((s) => s.copyWith(textScale: size));
    setState(() => _held = null);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final chosen = ref.watch(settingsProvider.select((s) => s.textScale));
    final step = _held ?? _stepOf(chosen);
    final phone = MediaQuery.textScalerOf(context).scale(16) / 16 / chosen;
    // The same limits as the app itself has.
    double scaleAt(int step) => (phone * _sizes[step].$1).clamp(0.8, 2.4);
    Text letter(double size) => Text(
      'A',
      textScaler: TextScaler.noScaling,
      style: context.text.titleMedium!.copyWith(fontSize: size, color: pal.muted),
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Text size', style: context.text.titleMedium)),
              Swap(
                alignment: Alignment.centerRight,
                child: Text(
                  key: ValueKey(step),
                  _sizes[step].$2,
                  style: context.text.labelLarge!.copyWith(color: pal.primaryText),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.m),
          Stack(
            alignment: Alignment.centerLeft,
            children: [
              // Keeps room for the largest, so nothing below moves.
              Visibility.maintain(
                visible: false,
                child: ExcludeSemantics(child: _Sample(scaleAt(_sizes.length - 1))),
              ),
              TweenAnimationBuilder(
                tween: Tween<double>(end: scaleAt(step)),
                duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
                curve: Motion.out,
                builder: (context, scale, _) => _Sample(scale),
              ),
            ],
          ),
          const SizedBox(height: Gap.s),
          Row(
            children: [
              ExcludeSemantics(child: letter(14)),
              Expanded(
                child: Semantics(
                  label: 'Text size',
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 10,
                      trackShape: const RoundedRectSliderTrackShape(),
                      thumbShape: _CapsuleThumb(pal),
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTickMarkColor: pal.onPrimary.withValues(alpha: 0.5),
                      inactiveTickMarkColor: pal.muted.withValues(alpha: 0.5),
                    ),
                    child: Slider(
                      max: _sizes.length - 1,
                      divisions: _sizes.length - 1,
                      value: step.toDouble(),
                      semanticFormatterCallback: (step) => _sizes[step.round()].$2,
                      onChanged: (value) {
                        if (value.round() == step) return;
                        Haptics.tick();
                        setState(() => _held = value.round());
                      },
                      onChangeEnd: _letGo,
                    ),
                  ),
                ),
              ),
              ExcludeSemantics(child: letter(24)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Sample extends StatelessWidget {
  const _Sample(this.scale);

  final double scale;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    minScaleFactor: scale,
    maxScaleFactor: scale,
    child: Builder(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your order is on the way', style: context.text.titleMedium),
          Text(
            'It should be with you at about 4\u00A0pm.',
            style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
          ),
        ],
      ),
    ),
  );
}

/// The thumb is the capsule of the logo.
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
