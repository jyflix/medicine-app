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
    this.step,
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

  /// Which of several things the button does right now, for one that stays where it is while
  /// its work changes. When this changes, the new words push the old ones out and the check goes
  /// with them. Other words for the same step are simply there.
  final Object? step;

  bool get _on => onPressed != null;

  @override
  State<CapsuleButton> createState() => _CapsuleButtonState();
}

/// The colours of a button: its body, the words on it, and the same for its second half.
typedef _Look = ({Color body, Color ink, Color half, Color amount});

class _CapsuleButtonState extends State<CapsuleButton> with TickerProviderStateMixin {
  /// 0 is the full button, 1 the tumbling capsule.
  late final _morph = AnimationController.unbounded(vsync: this, value: 0);

  /// Two tumbles, from 0 to 2, because only after the second one does each half lie where it was.
  late final _tumble = AnimationController(
    vsync: this,
    upperBound: 2,
    duration: Duration(milliseconds: (CapsuleLoader.period * 2000).round()),
  );
  late final _check = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    reverseDuration: Motion.quick,
  );

  /// From what the button was to what it is now, in colour and in words.
  late final _turn = AnimationController(vsync: this, duration: Motion.base, value: 1);
  final _shaker = GlobalKey<ShakerState>();
  bool _busy = false;

  /// Counts the presses. One that was overtaken by the next step has nothing more to say.
  int _press = 0;

  /// The words that are on their way out.
  CapsuleButton? _before;

  /// The colours it had when it began to change, and those of the last frame.
  _Look? _from, _seen;

  @override
  void didUpdateWidget(CapsuleButton old) {
    super.didUpdateWidget(old);
    final next = old.step != widget.step;
    if (next && _check.value > 0) {
      _press++;
      _check.reverse().ignore();
      _rest();
    }
    if (Motion.reduced(context)) return;
    if (!next) {
      if (old.tone == widget.tone && old._on == widget._on) return;
      // Words on their way take the new colours along.
      if (_before != null && _turn.isAnimating) return;
    }
    _before = next ? old : null;
    _from = _seen;
    _turn
      ..duration = next ? Motion.base : Motion.quick
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _morph.dispose();
    _tumble.dispose();
    _check.dispose();
    _turn.dispose();
    super.dispose();
  }

  /// The colours at this moment, kept for the next time they change.
  _Look _lookNow() {
    final pal = context.pal, tone = widget.tone;
    final (body, ink) = !widget._on
        ? (pal.sunken, pal.muted)
        : switch (tone) {
            ButtonTone.primary => (pal.primary, pal.onPrimary),
            ButtonTone.soft => (pal.soft, pal.onSoft),
            ButtonTone.light => (Colors.white, const Color(0xFF0E1F19)),
            ButtonTone.danger => (pal.badSoft, pal.bad),
          };
    final (half, amount) = widget._on ? (pal.accent, pal.onAccent) : (pal.line, pal.muted);
    final from = _from, t = _turn.value;
    return _seen = from == null || t == 1
        ? (body: body, ink: ink, half: half, amount: amount)
        : (
            body: Color.lerp(from.body, body, t)!,
            ink: Color.lerp(from.ink, ink, t)!,
            half: Color.lerp(from.half, half, t)!,
            amount: Color.lerp(from.amount, amount, t)!,
          );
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

  Future<void> _pressed() async {
    if (_busy) return;
    final press = ++_press;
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
        if (mounted && press == _press) _check.reverse().ignore();
      }
    } on Object catch (error) {
      finished = true;
      _refused(error);
    } finally {
      patience.cancel();
      if (mounted && press == _press) setState(_rest);
    }
  }

  /// Back to a button that can be pressed.
  void _rest() {
    _tumble.stop();
    _morphTo(0, Motion.bouncy);
    _busy = false;
  }

  void _refused(Object error) {
    if (!mounted) return;
    _shaker.currentState?.play();
    showFault(context, error);
  }

  TextStyle get _style => widget.small ? context.text.labelMedium! : context.text.labelLarge!;

  static const _gone = Interval(0, 0.34, curve: Motion.exit);
  static const _come = Interval(0.34, 1, curve: Motion.out);

  /// The icon and the label, and the ones before them as they leave upwards.
  Widget _words(Color ink, Widget? below) {
    final t = _turn.value, gone = _gone.transform(t), come = _come.transform(t);
    final side = EdgeInsets.symmetric(horizontal: widget.small ? 16 : 24, vertical: 8);
    final now = Padding(
      padding: side,
      child: Center(
        widthFactor: 1,
        child: below == null
            ? _label(widget, ink)
            : Column(mainAxisSize: MainAxisSize.min, children: [_label(widget, ink), below]),
      ),
    );
    final before = _before;
    if (before == null || t == 1) return now;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (gone < 1)
          Positioned.fill(
            // Longer words do not have to fit a button that hugs the new ones.
            child: OverflowBox(
              maxWidth: widget.expand ? null : double.infinity,
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: 1 - gone,
                  child: Transform.translate(
                    offset: Offset(0, -10 * gone),
                    child: Padding(padding: side, child: _label(before, ink)),
                  ),
                ),
              ),
            ),
          ),
        Opacity(
          opacity: come,
          child: Transform.translate(offset: Offset(0, 14 * (1 - come)), child: now),
        ),
      ],
    );
  }

  Widget _label(CapsuleButton of, Color ink) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (of.icon != null) ...[
        Icon(of.icon, size: of.small ? 18 : 21, color: ink),
        SizedBox(width: of.small ? 6 : 9),
      ],
      Flexible(
        child: Text(
          of.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _style.copyWith(color: ink),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Shaker(
    key: _shaker,
    child: Pressable(
      shape: const StadiumBorder(),
      depth: 0.97,
      label: [widget.label, ?widget.trailing].join(', '),
      onTap: widget._on && !_busy ? _pressed : null,
      child: Padding(
        // Fingers can miss a small one by this much.
        padding: EdgeInsets.symmetric(vertical: widget.small ? 2 : 0),
        child: AnimatedBuilder(animation: _turn, builder: (context, _) => _body(context)),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final pal = context.pal, look = _lookNow();
    final height = widget.small ? 44.0 : 56.0;
    final beside = widget.trailing != null && context.roomy;
    final amount = widget.trailing == null
        ? null
        : Text(
            widget.trailing!,
            textAlign: TextAlign.center,
            style: _style.copyWith(
              color: beside ? look.amount : look.ink,
              fontWeight: FontWeight.w700,
            ),
          );
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: height,
        minWidth: widget.expand ? double.infinity : height * 1.4,
      ),
      child: AnimatedBuilder(
        animation: Listenable.merge([_morph, _tumble, _check]),
        builder: (context, child) {
          final m = _morph.value;
          final (a, b) = (widget.tone == ButtonTone.primary ? pal.primary : look.ink, pal.accent);
          final turned = _tumble.value >= 1;
          // The words are gone before the check is drawn across them.
          final show = (1 - m * 2.2 - _check.value * 6).clamp(0.0, 1.0);
          return CustomPaint(
            painter: _BodyPainter(
              morph: m,
              pose: CapsuleLoader.pose(_tumble.value % 1),
              turns: _tumble.isAnimating ? _tumble.value : 0,
              body: look.body,
              a: turned ? b : a,
              b: turned ? a : b,
            ),
            foregroundPainter: _CenterCheck(t: _check.value, color: look.ink),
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
                child: _words(look.ink, beside ? null : amount),
              ),
              if (beside)
                CustomPaint(
                  painter: _SecondHalf(look.half),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      widget.small ? 12 : 16,
                      8,
                      widget.small ? 16 : 22,
                      8,
                    ),
                    child: Center(widthFactor: 1, child: amount),
                  ),
                ),
            ],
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

  static const _drawn = Interval(0.14, 1, curve: Motion.out);

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final side = size.height * 0.56;
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2);
    CheckPainter(t: _drawn.transform(t), color: color).paint(canvas, Size.square(side));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CenterCheck old) => t != old.t || color != old.color;
}
