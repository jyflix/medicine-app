import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import 'layout.dart';

/// A tip for the rider. The little scooter hops onto the amount that is chosen.
class TipPicker extends StatefulWidget {
  const TipPicker({super.key, required this.value, required this.onChanged});

  final Money value;
  final ValueChanged<Money> onChanged;

  static final amounts = [
    Money.zero,
    for (final rupees in const [10, 20, 30, 50]) Money.of(rupees),
  ];

  @override
  State<TipPicker> createState() => _TipPickerState();
}

class _TipPickerState extends State<TipPicker> with SingleTickerProviderStateMixin {
  late final _hop = AnimationController(vsync: this, duration: Motion.slow, value: 1);
  late int _to = _place(widget.value);
  late double _from = _to.toDouble();

  static int _place(Money value) => math.max(0, TipPicker.amounts.indexOf(value));

  double get _at => lerpDouble(_from, _to, Motion.travel.transform(_hop.value))!;

  @override
  void didUpdateWidget(TipPicker old) {
    super.didUpdateWidget(old);
    final to = _place(widget.value);
    if (to == _to) return;
    _from = _at;
    _to = to;
    _hop.forward(from: Motion.reduced(context) ? 1 : 0).ignore();
  }

  @override
  void dispose() {
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    const scooter = 30.0, gap = 6.0;
    return LayoutBuilder(
      builder: (context, box) {
        final slot = (box.maxWidth + gap) / TipPicker.amounts.length;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: scooter - 2),
              child: Row(
                spacing: gap,
                children: [
                  for (final (i, amount) in TipPicker.amounts.indexed)
                    Expanded(child: _pill(context, amount, chosen: i == _to)),
                ],
              ),
            ),
            AnimatedBuilder(
              animation: _hop,
              builder: (context, child) {
                final t = Motion.travel.transform(_hop.value);
                final far = (_to - _from).abs();
                return Positioned(
                  left: _at * slot + (slot - gap - scooter) / 2,
                  top: -math.sin(math.pi * t) * (8 + 3 * far),
                  child: Transform.flip(
                    flipX: _to < _from && _hop.value < 1,
                    child: Transform.rotate(angle: -math.sin(2 * math.pi * t) * 0.2, child: child),
                  ),
                );
              },
              child: ScooterMark(size: scooter, a: pal.primaryText),
            ),
          ],
        );
      },
    );
  }

  Widget _pill(BuildContext context, Money amount, {required bool chosen}) {
    final pal = context.pal;
    // No tip is a fine answer too, but it is not the one to light up.
    final (color, ink) = !chosen
        ? (pal.sunken, pal.ink)
        : amount.isZero
        ? (pal.soft, pal.onSoft)
        : (pal.primary, pal.onPrimary);
    return Pressable(
      onTap: () {
        if (chosen) return;
        Haptics.tick();
        widget.onChanged(amount);
      },
      haptic: false,
      selected: chosen,
      label: amount.isZero ? 'No tip' : 'Tip $amount',
      shape: const StadiumBorder(),
      child: AnimatedContainer(
        duration: Motion.quick,
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AnimatedDefaultTextStyle(
            duration: Motion.quick,
            style: numberStyle(14, color: ink),
            child: Text(
              amount.isZero && isRoomy(context) ? 'None' : '$amount',
              // As large as the longest of them can be, so that all are the same.
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
            ),
          ),
        ),
      ),
    );
  }
}
