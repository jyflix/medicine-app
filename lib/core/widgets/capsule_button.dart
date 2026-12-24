import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'capsule.dart';
import 'motion.dart';
import 'pressable.dart';
import 'toast.dart';

enum ButtonTone {
  /// The one main action on a screen.
  primary,

  /// A quieter second action.
  soft,

  /// For use on top of a coloured panel.
  light,

  /// Something that cannot be undone.
  danger,
}

/// The main button. When its work takes a moment the whole button shrinks into a
/// tumbling capsule, then springs back with a check. If the work is refused it shakes
/// its head and says why in a toast, so callers only write the happy path:
///
/// ```dart
/// CapsuleButton(label: 'Accept order', onPressed: () => api.acceptOrder(id))
/// ```
class CapsuleButton extends StatefulWidget {
  const CapsuleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailing,
    this.tone = ButtonTone.primary,
    this.expand = true,
    this.small = false,
    this.celebrate = true,
  });

  final String label;

  /// Null disables the button. Return the future so the button can show progress.
  final FutureOr<void> Function()? onPressed;
  final IconData? icon;

  /// Fills the second half of the capsule, usually a price. Goes below the label when text is
  /// very large.
  final String? trailing;
  final ButtonTone tone;

  /// Take the full width. Otherwise it hugs its label.
  final bool expand;

  /// For places with little room. Looks 44 high and is as easy to hit as anything else.
  final bool small;

  /// Show the check when async work finishes.
  final bool celebrate;

  @override
  State<CapsuleButton> createState() => _CapsuleButtonState();
}

class _CapsuleButtonState extends State<CapsuleButton> with TickerProviderStateMixin {
  /// 0 is the full button, 1 the tumbling capsule.
  late final _morph = AnimationController.unbounded(vsync: this, value: 0);
  late final _tumble = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (CapsuleLoader.period * 1000).round()),
  );
  late final _check = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    reverseDuration: Motion.quick,
  );
  final _shaker = GlobalKey<ShakerState>();
  bool _busy = false;

  @override
  void dispose() {
    _morph.dispose();
    _tumble.dispose();
    _check.dispose();
    super.dispose();
  }

  void _morphTo(double target, SpringDescription spring) {
    if (Motion.reduced(context)) {
      _morph.value = target;
    } else {
      _morph.animateWith(
        SpringSimulation(spring, _morph.value, target, _morph.velocity, snapToEnd: true),
      );
    }
  }

  Future<void> _press() async {
    if (_busy) return;
    final FutureOr<void> work;
    try {
      work = widget.onPressed!();
    } on Object catch (error) {
      _refused(error);
      return;
    }
    if (work is! Future<void>) return;
    setState(() => _busy = true);
    var finished = false;
    // Quick work goes straight to the check. Only a real wait shows the capsule.
    final patience = Timer(const Duration(milliseconds: 110), () {
      if (finished || !mounted) return;
      _tumble.repeat();
      _morphTo(1, Motion.snappy);
    });
    try {
      await work;
      finished = true;
      if (!mounted) return;
      if (widget.celebrate) {
        Haptics.success();
        _check.forward(from: 0).ignore();
        _morphTo(0, Motion.bouncy);
        await Future<void>.delayed(const Duration(milliseconds: 820));
        if (mounted) _check.reverse().ignore();
      }
    } on Object catch (error) {
      finished = true;
      _refused(error);
    } finally {
      patience.cancel();
      if (mounted) {
        _tumble.stop();
        _morphTo(0, Motion.bouncy);
        setState(() => _busy = false);
      }
    }
  }

  void _refused(Object error) {
    if (!mounted) return;
    _shaker.currentState?.play();
    showFault(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = widget.onPressed != null;
    final (body, ink) = !on
        ? (pal.sunken, pal.muted)
        : switch (widget.tone) {
            ButtonTone.primary => (pal.primary, pal.onPrimary),
            ButtonTone.soft => (pal.soft, pal.onSoft),
            ButtonTone.light => (Colors.white, const Color(0xFF0E1F19)),
            ButtonTone.danger => (pal.badSoft, pal.bad),
          };
    final style = widget.small ? context.text.labelMedium! : context.text.labelLarge!;
    final height = widget.small ? 44.0 : 56.0;
    final beside = widget.trailing != null && context.roomy;
    final amount = widget.trailing == null
        ? null
        : Text(
            widget.trailing!,
            textAlign: TextAlign.center,
            style: style.copyWith(
              color: !beside
                  ? ink
                  : on
                  ? pal.onAccent
                  : pal.muted,
              fontWeight: FontWeight.w700,
            ),
          );
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: widget.small ? 18 : 21, color: ink),
          SizedBox(width: widget.small ? 6 : 9),
        ],
        Flexible(
          child: Text(
            widget.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: ink),
          ),
        ),
      ],
    );
    final side = EdgeInsets.symmetric(horizontal: widget.small ? 16 : 24, vertical: 8);
    final secondHalf = beside
        ? CustomPaint(
            painter: _SecondHalf(on ? pal.accent : pal.line),
            child: Padding(
              padding: EdgeInsets.fromLTRB(widget.small ? 12 : 16, 8, widget.small ? 16 : 22, 8),
              child: Center(widthFactor: 1, child: amount),
            ),
          )
        : null;

    return Shaker(
      key: _shaker,
      child: Pressable(
        shape: const StadiumBorder(),
        depth: 0.97,
        label: [widget.label, ?widget.trailing].join(', '),
        onTap: on && !_busy ? _press : null,
        child: Padding(
          // Fingers can miss a small one by this much.
          padding: EdgeInsets.symmetric(vertical: widget.small ? 2 : 0),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: height,
              minWidth: widget.expand ? double.infinity : height * 1.4,
            ),
            child: AnimatedBuilder(
              animation: Listenable.merge([_morph, _tumble, _check]),
              builder: (context, child) {
                final m = _morph.value;
                final show = (1 - m * 2.2 - _check.value * 2).clamp(0.0, 1.0);
                return CustomPaint(
                  painter: _BodyPainter(
                    morph: m,
                    pose: CapsuleLoader.pose(_tumble.value),
                    turns: _tumble.isAnimating ? _tumble.value : 0,
                    body: body,
                    a: widget.tone == ButtonTone.primary ? pal.primary : ink,
                    b: pal.accent,
                  ),
                  foregroundPainter: _CenterCheck(t: _check.value, color: ink),
                  child: Opacity(opacity: show, child: child),
                );
              },
              child: IntrinsicHeight(
                child: Row(
                  mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      fit: widget.expand ? FlexFit.tight : FlexFit.loose,
                      child: Padding(
                        padding: side,
                        child: Center(
                          widthFactor: 1,
                          child: beside || amount == null
                              ? label
                              : Column(mainAxisSize: MainAxisSize.min, children: [label, amount]),
                        ),
                      ),
                    ),
                    ?secondHalf,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The button's own shape, anywhere between a full-width button and a small capsule.
class _BodyPainter extends CustomPainter {
  const _BodyPainter({
    required this.morph,
    required this.pose,
    required this.turns,
    required this.body,
    required this.a,
    required this.b,
  });

  final double morph;
  final ({double split, double turn}) pose;
  final double turns;
  final Color body, a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final m = morph.clamp(0.0, 1.0);
    // A little overshoot in the spring makes the button puff out as it returns.
    final puff = morph < 0 ? -morph * 10 : 0.0;
    final width = lerpDouble(size.width + puff, size.height * 0.98, m)!;
    final height = lerpDouble(size.height + puff * 0.3, size.height * 0.43, m)!;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      // Shrinks first and only then starts to tumble, so a wide bar never swings about.
      ..rotate(math.pow(m, 8) * (-math.pi / 4 + math.pi * pose.turn));
    final gap = m * pose.split * size.height * 0.16;
    final r = Radius.circular(height / 2);
    final left = Color.lerp(body, a, m)!, right = Color.lerp(body, b, m)!;
    if (m == 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          r,
        ),
        Paint()..color = body,
      );
    } else {
      final half = width / 2, h = height / 2;
      canvas
        ..drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(-half - gap, -h, -gap + 0.3 * (1 - m), h),
            topLeft: r,
            bottomLeft: r,
          ),
          Paint()..color = left,
        )
        ..drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(gap, -h, half + gap, h),
            topRight: r,
            bottomRight: r,
          ),
          Paint()..color = right,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      morph != old.morph || turns != old.turns || body != old.body || a != old.a || b != old.b;
}

class _SecondHalf extends CustomPainter {
  const _SecondHalf(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // A hair larger than the button, so no rim of the first colour shows around it.
    final r = Radius.circular(size.height / 2 + 0.7);
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        0,
        -0.7,
        size.width + 0.7,
        size.height + 0.7,
        topRight: r,
        bottomRight: r,
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_SecondHalf old) => color != old.color;
}

class _CenterCheck extends CustomPainter {
  const _CenterCheck({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final side = size.height * 0.56;
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2);
    CheckPainter(t: Motion.out.transform(t), color: color).paint(canvas, Size.square(side));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CenterCheck old) => t != old.t || color != old.color;
}
