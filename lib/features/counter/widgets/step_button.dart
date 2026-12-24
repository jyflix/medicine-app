import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The one next thing to do with an order, always the same button in the same place. When
/// its work is done it shows the check for a moment, and then turns into what comes next.
class StepButton extends StatefulWidget {
  const StepButton({
    super.key,
    required this.step,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = ButtonTone.primary,
    this.celebrate = true,
  });

  /// Which step this is. The button changes places with a new one when this changes, and
  /// only gets new words when it does not.
  final Object step;
  final String label;
  final IconData? icon;
  final ButtonTone tone;
  final FutureOr<void> Function()? onPressed;
  final bool celebrate;

  @override
  State<StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<StepButton> {
  /// The order has often moved on before the check has been seen.
  StepButton? _held;
  Timer? _letGo;

  @override
  void dispose() {
    _letGo?.cancel();
    super.dispose();
  }

  Future<void> _press() async {
    final pressed = _held ?? widget;
    _letGo?.cancel();
    _held = pressed;
    var worked = false;
    try {
      await pressed.onPressed!();
      worked = true;
    } finally {
      if (mounted) {
        worked && pressed.celebrate
            ? _letGo = Timer(const Duration(milliseconds: 700), _release)
            : _release();
      }
    }
  }

  void _release() => setState(() => _held = null);

  @override
  Widget build(BuildContext context) {
    final show = _held ?? widget;
    return Swap(
      child: CapsuleButton(
        key: ValueKey(show.step),
        label: show.label,
        icon: show.icon,
        tone: show.tone,
        celebrate: show.celebrate,
        onPressed: show.onPressed == null ? null : _press,
      ),
    );
  }
}
