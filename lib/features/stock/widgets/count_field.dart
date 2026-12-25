import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A number of packs that may well be in the hundreds. Step to it, jump there in tens, or tap
/// the number and type it.
class CountField extends StatefulWidget {
  const CountField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.jumps = const [10, 50],
    this.max = 100000,
  });

  final int value;
  final ValueChanged<int> onChanged;

  /// What is counted, for screen readers: "Packs that arrived".
  final String label;

  /// Quick steps up.
  final List<int> jumps;
  final int max;

  @override
  State<CountField> createState() => _CountFieldState();
}

class _CountFieldState extends State<CountField> {
  late final _text = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(CountField old) {
    super.didUpdateWidget(old);
    if (widget.value != (int.tryParse(_text.text) ?? 0)) _text.text = '${widget.value}';
  }

  @override
  void dispose() {
    _again?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    // Whoever taps the number wants to replace it.
    if (_focus.hasFocus) {
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    } else {
      _text.text = '${widget.value}';
    }
    setState(() {});
  }

  /// False when it cannot go any further.
  bool _step(int by) {
    final to = (widget.value + by).clamp(0, widget.max).toInt();
    if (to == widget.value) {
      Haptics.snap();
      return false;
    }
    Haptics.tick();
    widget.onChanged(to);
    return true;
  }

  /// Goes on counting, a little faster each time, until the finger lifts.
  void _hold(int by, [int wait = 210]) {
    if (!_step(by)) return;
    _again = Timer(Duration(milliseconds: wait), () {
      if (mounted) _hold(by, math.max(45, (wait * 0.88).round()));
    });
  }

  void _release() => _again?.cancel();

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final style = numberStyle(44, color: pal.ink).copyWith(height: 1.2);
    final typing = _focus.hasFocus;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: Column(
        children: [
          Row(
            children: [
              _round(Icons.remove_rounded, 'One less', -1),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TextField(
                      controller: _text,
                      focusNode: _focus,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      textAlign: TextAlign.center,
                      style: style.copyWith(color: typing ? pal.ink : Colors.transparent),
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter('${widget.max}'.length),
                      ],
                      decoration: InputDecoration(
                        hint: Semantics(label: widget.label, child: const SizedBox.shrink()),
                        isCollapsed: true,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onChanged: (typed) =>
                          widget.onChanged(math.min(int.tryParse(typed) ?? 0, widget.max)),
                    ),
                    // The same number, but it rolls when it is stepped.
                    if (!typing)
                      IgnorePointer(
                        child: ExcludeSemantics(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: RollingNumber(value: widget.value, style: style),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              _round(Icons.add_rounded, 'One more', 1),
            ],
          ),
          const SizedBox(height: Gap.xs),
          Wrap(
            spacing: Gap.s,
            alignment: WrapAlignment.center,
            children: [
              for (final jump in widget.jumps)
                Pressable(
                  onTap: () => _step(jump),
                  haptic: false,
                  label: '$jump more',
                  depth: 0.92,
                  shape: const StadiumBorder(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.soft),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 84, minHeight: 40),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text('+$jump', style: numberStyle(17, color: pal.onSoft)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _round(IconData icon, String label, int by) {
    final pal = context.pal;
    final on = by > 0 ? widget.value < widget.max : widget.value > 0;
    return Listener(
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: Pressable(
        onTap: on ? () => _step(by) : null,
        onLongPress: on ? () => _hold(by) : null,
        haptic: false,
        label: label,
        depth: 0.9,
        shape: const CircleBorder(),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: const CircleBorder(),
            color: !on
                ? pal.sunken
                : by > 0
                ? pal.accent
                : pal.primary,
          ),
          child: SizedBox.square(
            dimension: 56,
            child: Icon(
              icon,
              size: 26,
              color: !on
                  ? pal.muted
                  : by > 0
                  ? pal.onAccent
                  : pal.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
