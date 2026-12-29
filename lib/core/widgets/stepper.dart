import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';
import 'numbers.dart';

/// Chooses how many. At 0 it is one capsule that says "Add". A tap pulls the capsule
/// apart into minus and plus with the number between them, and back at 0 the halves click
/// shut again. Holding either half keeps counting, a little faster each time.
///
/// It takes the same room open and closed, so nothing around it ever moves. Only a [round] one,
/// which is a plus in a circle while there is nothing to count, makes room for itself.
///
/// ```dart
/// QuantityStepper(
///   value: qty,
///   max: cart.mostOf(product),
///   name: product.name,
///   onChanged: (qty) => cart.setQty(product, qty),
///   onFull: () => Toast.show(context, cart.whyNoMore(product)),
/// )
/// ```
class QuantityStepper extends StatefulWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.max = 99,
    this.addLabel = 'Add',
    this.small = false,
    this.round = false,
    this.prominent = false,
    this.enabled = true,
    this.name,
    this.onFull,
  });

  final int value;
  final ValueChanged<int> onChanged;

  /// At this number the plus goes quiet, and tapping it shakes the control.
  final int max;

  /// Somebody wants more than [max]. The place to say why, such as "Only 3 left".
  final VoidCallback? onFull;
  final String addLabel;

  /// For product tiles. Smaller to look at but as easy to hit.
  final bool small;

  /// For rows, where words need the room: at 0 it is only the plus, without the word.
  final bool round;

  /// For the one thing to do on a page: "Add" stands on the strong colour.
  final bool prominent;
  final bool enabled;

  /// What is being counted, for screen readers: "Add Paracetamol 650".
  final String? name;

  /// The room it takes, the same in every state unless it is [round]. That one stands beside a price
  /// on a narrow card, so a small one opens no wider than two fingers and a number need.
  static Size sizeOf({bool small = false, bool round = false}) =>
      Size(!small ? 132 : (round ? 96 : 104), 48);

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> with TickerProviderStateMixin {
  /// How long a finger rests before the counting starts.
  static const _patience = Duration(milliseconds: 340);

  late final _open = AnimationController.unbounded(vsync: this, value: _isOpen ? 1 : 0)
    ..addListener(_click);
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  TextPainter? _word;

  /// Which half is under a finger: -1 minus, 1 plus, 0 neither.
  int _held = 0;
  Timer? _again;

  /// Runs for a moment after the capsule has opened or shut.
  Timer? _settling;

  /// On the way shut, until the halves meet.
  bool _shutting = false;

  bool get _isOpen => widget.value > 0;
  bool get _isFull => widget.value >= widget.max;

  @override
  void didUpdateWidget(QuantityStepper old) {
    super.didUpdateWidget(old);
    if (_isOpen == old.value > 0) return;
    _shutting = !_isOpen;
    _settling?.cancel();
    _settling = Timer(const Duration(milliseconds: 280), () => _settling = null);
    final to = _isOpen ? 1.0 : 0.0;
    if (Motion.reduced(context)) {
      _open.value = to;
    } else {
      _open.animateWith(
        SpringSimulation(Motion.bouncy, _open.value, to, _open.velocity, snapToEnd: true),
      );
    }
  }

  @override
  void dispose() {
    _again?.cancel();
    _settling?.cancel();
    _open.dispose();
    _shake.dispose();
    _word?.dispose();
    super.dispose();
  }

  /// You feel the halves meet, not the tap that sent them.
  void _click() {
    if (!_shutting || _open.value > _HalvesPainter.meet) return;
    _shutting = false;
    Haptics.snap();
  }

  void _press(int side) {
    if (_held != side && mounted) setState(() => _held = side);
  }

  void _tap(int way) {
    // The second tap of a quick double lands on a button that was not there a moment ago.
    if (_settling != null && (way < 0 || !_isOpen)) return;
    _step(way);
  }

  /// Returns false when there is nowhere to go.
  bool _step(int way) {
    if (way > 0 && _isFull) {
      Haptics.snap();
      if (!Motion.reduced(context)) _shake.forward(from: 0);
      widget.onFull?.call();
      return false;
    }
    _isOpen ? Haptics.tick() : Haptics.tap();
    widget.onChanged((widget.value + way).clamp(0, widget.max));
    return true;
  }

  void _hold(int way) {
    _press(way);
    _count(way, 230);
  }

  void _count(int way, int wait) {
    // Holding minus stops at 1, so nothing leaves the basket by accident.
    if (way < 0 && widget.value <= 1 || !_step(way)) return;
    _again = Timer(Duration(milliseconds: wait), () {
      if (mounted) _count(way, math.max(70, (wait * 0.88).round()));
    });
  }

  void _release() {
    _again?.cancel();
    _press(0);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final small = widget.small;
    final on = widget.enabled && (widget.max > 0 || widget.onFull != null);
    final box = QuantityStepper.sizeOf(small: small, round: widget.round);
    final height = small ? 40.0 : 48.0;
    // The number between the halves can have two digits.
    final half = math.min(height * 0.9, (box.width - 32) / 2);
    // A small one looks smaller than the room that a finger can hit.
    final rim = (box.height - height) / 2;
    final name = widget.name;
    final (closed, ink) = widget.prominent ? (pal.primary, pal.onPrimary) : (pal.soft, pal.onSoft);

    _word?.dispose();
    _word = TextPainter(
      text: TextSpan(
        text: widget.round ? '' : widget.addLabel,
        style: (small ? context.text.titleSmall! : context.text.labelLarge!).copyWith(
          color: on ? ink : pal.muted,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: box.width - 48);

    Widget zone(int way, String label, {bool enabled = true}) => _Zone(
      label: name == null ? label : '$label $name',
      enabled: on && enabled,
      ring: EdgeInsets.symmetric(vertical: rim, horizontal: widget.round && !_isOpen ? rim : 0),
      patience: _patience,
      onPress: (down) => _press(down ? way : 0),
      onTap: on ? () => _tap(way) : null,
      onHold: () => _hold(way),
      onRelease: _release,
    );

    return RepaintBoundary(
      child: _Room(
        size: box,
        closed: widget.round ? box.height : box.width,
        open: _open,
        child: Stack(
          children: [
            Center(
              child: SizedBox(
                width: double.infinity,
                height: height,
                child: Springy(
                  target: _held.toDouble(),
                  builder: (context, press, child) => Springy(
                    target: _isFull ? 1 : 0,
                    builder: (context, full, child) => AnimatedBuilder(
                      animation: Listenable.merge([_open, _shake]),
                      builder: (context, child) => Transform.translate(
                        offset: Offset(_sway(_shake.value), 0),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.round ? rim * (1 - _open.value).clamp(0, 1) : 0,
                          ),
                          child: CustomPaint(
                            foregroundPainter: _HalvesPainter(
                              open: _open.value,
                              press: press,
                              full: full.clamp(0, 1),
                              on: on,
                              closed: closed,
                              end: half,
                              pal: pal,
                              word: _word!,
                            ),
                            child: child,
                          ),
                        ),
                      ),
                      child: child,
                    ),
                    child: child,
                  ),
                  child: Center(
                    child: OverflowBox(
                      maxWidth: box.width - half * 2 - 4,
                      child: Center(
                        child: Semantics(
                          liveRegion: true,
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.4,
                            child: RollingNumber(
                              value: widget.value,
                              minDigits: 0,
                              style: numberStyle(small ? 16 : 18, color: on ? pal.ink : pal.muted),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Row(
                children: [
                  if (_isOpen)
                    Expanded(
                      key: const ValueKey('less'),
                      child: zone(-1, widget.value == 1 ? 'Remove' : 'One less'),
                    ),
                  Expanded(
                    key: const ValueKey('more'),
                    child: _isOpen
                        ? zone(1, 'One more', enabled: !_isFull)
                        : zone(1, widget.addLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static double _sway(double t) => math.sin(t * math.pi * 4) * 4 * (1 - t);
}

/// As wide as the stepper is, on its way from [closed] to the whole of [size].
class _Room extends StatelessWidget {
  const _Room({required this.size, required this.closed, required this.open, required this.child});

  final Size size;
  final double closed;
  final Animation<double> open;
  final Widget child;

  @override
  Widget build(BuildContext context) => closed == size.width
      ? SizedBox.fromSize(size: size, child: child)
      : AnimatedBuilder(
          animation: open,
          builder: (context, child) => SizedBox(
            width: math.max(closed, lerpDouble(closed, size.width, open.value)!),
            height: size.height,
            child: child,
          ),
          child: child,
        );
}

/// The part you touch. Bigger than what you see on small steppers.
class _Zone extends StatefulWidget {
  const _Zone({
    required this.label,
    required this.enabled,
    required this.ring,
    required this.patience,
    required this.onPress,
    required this.onTap,
    required this.onHold,
    required this.onRelease,
  });

  final String label;
  final bool enabled;

  /// From the edge of what can be hit to the ring around what is seen.
  final EdgeInsets ring;
  final Duration patience;
  final ValueChanged<bool> onPress;
  final VoidCallback? onTap;
  final VoidCallback onHold;
  final VoidCallback onRelease;

  @override
  State<_Zone> createState() => _ZoneState();
}

class _ZoneState extends State<_Zone> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return Semantics(
      container: true,
      button: true,
      enabled: widget.enabled,
      label: widget.label,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (focused) => setState(() => _focused = focused),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap!();
              return null;
            },
          ),
        },
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          gestures: !on
              ? const {}
              : {
                  TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                    TapGestureRecognizer.new,
                    (tap) => tap
                      ..onTapDown = ((_) => widget.onPress(true))
                      ..onTapUp = ((_) => widget.onPress(false))
                      ..onTapCancel = (() => widget.onPress(false))
                      ..onTap = widget.onTap,
                  ),
                  LongPressGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                        () => LongPressGestureRecognizer(duration: widget.patience),
                        (hold) => hold
                          ..onLongPressStart = ((_) => widget.onHold())
                          ..onLongPressEnd = ((_) => widget.onRelease())
                          ..onLongPressCancel = widget.onRelease,
                      ),
                },
          child: _focused
              ? Padding(
                  padding: widget.ring,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(color: context.pal.primaryText, width: 2.5),
                      ),
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

/// Draws the capsule, whole or in halves, with everything on it except the number.
class _HalvesPainter extends CustomPainter {
  const _HalvesPainter({
    required this.open,
    required this.press,
    required this.full,
    required this.on,
    required this.closed,
    required this.end,
    required this.pal,
    required this.word,
  });

  /// 0 closed, 1 open. Below [meet] it is still one capsule, squeezed until it gives.
  final double open;

  /// -1 with a finger on minus, 1 on plus.
  final double press;

  /// 1 when there is no more to add.
  final double full;
  final bool on;

  /// The colour of the capsule while it is whole.
  final Color closed;

  /// Width of a half when open.
  final double end;
  final Pal pal;
  final TextPainter word;

  static const meet = 0.34;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    // Can dip below 0 as the spring lands, which puffs the closed capsule out a little.
    final squeeze = math.min(open / meet, 1.0);
    final apart = math.max((open - meet) / (1 - meet), 0.0);
    final shut = 1 - squeeze.clamp(0.0, 1.0);
    // The two colours show early, so you see a capsule before it comes apart.
    final tone = 1 - shut * shut * shut;

    final grip = w * 0.41;
    final half = open < meet
        ? lerpDouble(w / 2, grip, squeeze)!
        : lerpDouble(grip, end, apart)!;
    final edge = open < meet ? w / 2 - half : lerpDouble(w / 2 - grip, 0, apart)!;
    final more = math.max(press, 0.0), less = math.max(-press, 0.0);

    final (whole, a, b) = on
        ? (closed, pal.primary, Color.lerp(pal.accent, pal.sunken, full)!)
        : (pal.sunken, pal.line, pal.line);
    final (inkA, inkB) = on
        ? (pal.onPrimary, Color.lerp(pal.onAccent, pal.muted, full)!)
        : (pal.muted, pal.muted);

    if (tone == 0) {
      final dip = more * 1.6;
      canvas.drawRRect(
        RRect.fromLTRBR(edge + dip, dip, w - edge - dip, h - dip, Radius.circular(h / 2)),
        Paint()..color = whole,
      );
    } else {
      final gap = w / 2 - edge - half;
      _half(
        canvas,
        Rect.fromLTRB(edge, 0, edge + half, h),
        gap,
        less,
        Color.lerp(whole, a, tone)!,
        left: true,
      );
      _half(
        canvas,
        Rect.fromLTRB(w - edge - half, 0, w - edge, h),
        gap,
        more,
        Color.lerp(whole, b, tone)!,
        left: false,
      );
    }

    // Alone in its circle the plus is larger than beside the word.
    final arm = h * (word.width == 0 ? lerpDouble(0.125, 0.18, shut)! : 0.125);
    final space = word.width == 0 ? 0.0 : 7.0;
    final group = word.width + space + arm * 2;
    final start = (w - group) / 2;

    // The word is squeezed out as the capsule gives.
    if (shut > 0.45) {
      canvas
        ..save()
        ..translate(lerpDouble(w / 2 - half * 0.5, start + word.width / 2, shut)!, h / 2)
        ..scale(shut);
      word.paint(canvas, Offset(-word.width / 2, -word.height / 2));
      canvas.restore();
    }

    // The plus never leaves. It glides from the end of the word into its half.
    final plus = Offset(lerpDouble(w - edge - half * 0.49, start + group - arm, shut)!, h / 2);
    final ink = Color.lerp(word.text!.style!.color, inkB, tone)!;
    _stroke(canvas, plus, arm * (1 - 0.16 * more), ink, h, upright: true);
    _stroke(canvas, plus, arm * (1 - 0.16 * more), ink, h);
    final minus = (apart * 1.8 - 0.2).clamp(0.0, 1.0);
    if (minus > 0) {
      _stroke(canvas, Offset(edge + half * 0.49, h / 2), arm * minus * (1 - 0.16 * less), inkA, h);
    }
  }

  void _half(Canvas canvas, Rect box, double gap, double press, Color color, {required bool left}) {
    final dip = press * 1.6;
    final shape = box.deflate(dip);
    final cap = Radius.circular(shape.height / 2);
    // While they touch, rounding can leave a gap of a hair less than nothing.
    final lip = Radius.circular((gap * 0.5).clamp(0, 6));
    // Overlap by a hair while they touch, so no light shows through the seam.
    final seam = gap <= 0 ? 0.4 : 0.0;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        shape.left - (left ? 0 : seam),
        shape.top,
        shape.right + (left ? seam : 0),
        shape.bottom,
        topLeft: left ? cap : lip,
        bottomLeft: left ? cap : lip,
        topRight: left ? lip : cap,
        bottomRight: left ? lip : cap,
      ),
      Paint()..color = color,
    );
  }

  void _stroke(
    Canvas canvas,
    Offset at,
    double arm,
    Color color,
    double h, {
    bool upright = false,
  }) {
    final reach = upright ? Offset(0, arm) : Offset(arm, 0);
    canvas.drawLine(
      at - reach,
      at + reach,
      Paint()
        ..color = color
        ..strokeWidth = math.max(h * 0.052, arm * 0.34)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_HalvesPainter old) =>
      open != old.open ||
      press != old.press ||
      full != old.full ||
      on != old.on ||
      closed != old.closed ||
      pal != old.pal ||
      word != old.word;
}
