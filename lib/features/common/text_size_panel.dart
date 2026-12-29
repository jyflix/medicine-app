import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';
import '../../core/state/settings.dart';

/// How large the words are. A sample follows the finger, and the app follows once it lets go,
/// so the slider does not slip away while it is being dragged.
class TextSizePanel extends ConsumerStatefulWidget {
  const TextSizePanel({super.key});

  @override
  ConsumerState<TextSizePanel> createState() => _TextSizePanelState();
}

class _TextSizePanelState extends ConsumerState<TextSizePanel> {
  static const _sizes = Letters.choices;

  /// The step under the finger, while there is one.
  int? _held;

  static int _stepOf(double scale) {
    var best = 0;
    for (final (i, (size, _)) in _sizes.indexed) {
      if ((size - scale).abs() < (_sizes[best].$1 - scale).abs()) best = i;
    }
    return best;
  }

  void _choose(int step) {
    ref.read(settingsProvider.notifier).change((s) => s.copyWith(textScale: _sizes[step].$1));
    setState(() => _held = null);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final chosen = ref.watch(settingsProvider.select((s) => s.textScale));
    final step = _held ?? _stepOf(chosen);
    final phone = MediaQueryData.fromView(View.of(context)).textScaler;
    double factorAt(int step) => Letters.of(phone, _sizes[step].$1).factor;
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
          DecoratedBox(
            decoration: BoxDecoration(color: pal.sunken, borderRadius: Corner.medium),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // Keeps room for the largest, so nothing below moves.
                  Visibility.maintain(
                    visible: false,
                    child: ExcludeSemantics(child: _Sample(factorAt(_sizes.length - 1))),
                  ),
                  TweenAnimationBuilder(
                    tween: Tween<double>(end: factorAt(step)),
                    duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
                    curve: Motion.out,
                    builder: (context, factor, _) => _Sample(factor),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.m),
          _Stops(step, onTap: _choose),
          Semantics(
            label: 'Text size',
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: _Stops.track,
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
                onChangeEnd: (value) => _choose(value.round()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Words as they come from the app, in one size.
class _Sample extends StatelessWidget {
  const _Sample(this.factor);

  final double factor;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: Letters(factor)),
    child: Builder(
      builder: (context) => Row(
        spacing: Gap.m,
        children: [
          const CapsuleMark(size: 40),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Order on the way', style: context.text.titleMedium),
                Text('Arriving by 4:15\u00A0pm', style: context.text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// The five sizes as letters, each above its stop on the slider. A tap on one chooses it. Screen
/// readers have the slider for that.
class _Stops extends StatelessWidget {
  const _Stops(this.step, {required this.onTap});

  final int step;
  final ValueChanged<int> onTap;

  /// How thick the line of the slider is.
  static const track = 10.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: 40,
      child: Stack(
        children: [
          for (final (i, size) in const [13.0, 16.0, 19.0, 23.0, 27.0].indexed)
            Align(
              alignment: Alignment(i / 2 - 1, 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  Haptics.tick();
                  onTap(i);
                },
                child: SizedBox(
                  // The first and the last stop are half of this away from the edges.
                  width: _CapsuleThumb._size.width + track,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Baseline(
                      baseline: 30,
                      baselineType: TextBaseline.alphabetic,
                      child: Text(
                        'A',
                        textScaler: TextScaler.noScaling,
                        style: context.text.titleMedium!.copyWith(
                          fontSize: size,
                          color: i == step ? context.pal.primaryText : context.pal.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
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
