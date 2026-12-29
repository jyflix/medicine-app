import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'capsule.dart';
import 'motion.dart';
import 'toast.dart';

/// For the few actions that should never happen by accident: placing an order, handing
/// over a parcel. A capsule slides along its track; when it reaches the end it fills the
/// track with both its colours and the work runs. Once that is done the first colour closes
/// over the second one.
///
/// Whoever taps it sees which way it goes and reads how it works. A finger that rests on the
/// capsule takes it to the end as well, for hands that cannot slide. With a screen reader or
/// keyboard it behaves as a normal button.
class SwipeToConfirm extends StatefulWidget {
  const SwipeToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.done = 'Done',
    this.icon = Icons.arrow_forward_rounded,
  });

  final String label;

  /// Null disables it. If it throws, the capsule slides back and the reason is shown.
  final Future<void> Function()? onConfirmed;

  /// Shown with a check once the work is through.
  final String done;
  final IconData icon;

  @override
  State<SwipeToConfirm> createState() => _SwipeToConfirmState();
}

enum _Stage { ready, working, done }

class _SwipeToConfirmState extends State<SwipeToConfirm> with TickerProviderStateMixin {
  static const _height = 68.0;
  static const _inset = 6.0;
  static const _thumb = Size(98, _height - _inset * 2);

  /// How long a resting finger takes to get the capsule to the end. Together with the moment
  /// that tells resting from tapping it is a little less than a second.
  static const _carry = Duration(milliseconds: 780);

  /// Instead of the label for a while after a tap.
  static const _how = 'Slide it across,\nor hold it';

  /// Seconds the capsule across the seam takes to open and shut, as on the doors into a role.
  static const _breath = 1.3;

  /// Thumb position, 0 at the start and 1 at the end of the track.
  late final _at = AnimationController.unbounded(vsync: this, value: 0)..addListener(_feel);

  /// 0 while it is a thumb, 1 once it fills the track.
  late final _fill = AnimationController(vsync: this, duration: Motion.base);

  /// 0 while the seam is in the middle, 1 when the first colour has closed over the second.
  late final _shut = AnimationController(vsync: this, duration: Motion.base);
  final _shaker = GlobalKey<ShakerState>();
  _Stage _stage = _Stage.ready;
  bool _held = false;
  bool _pastPoint = false;

  /// Reached with a keyboard.
  bool _focused = false;

  /// Runs while the track says how it works.
  Timer? _telling;

  @override
  void didUpdateWidget(SwipeToConfirm old) {
    super.didUpdateWidget(old);
    if (widget.onConfirmed == null && _held) {
      _held = false;
      _springTo(0, 0);
    }
  }

  @override
  void dispose() {
    _telling?.cancel();
    _at.dispose();
    _fill.dispose();
    _shut.dispose();
    super.dispose();
  }

  void _springTo(double target, double velocity) {
    if (Motion.reduced(context)) {
      _at.value = target;
      return;
    }
    _at.animateWith(SpringSimulation(Motion.bouncy, _at.value, target, velocity, snapToEnd: true));
  }

  /// A touch where letting go starts to count, whoever moves the capsule there.
  void _feel() {
    final past = _at.value > 0.8;
    if (!_held || past == _pastPoint) return;
    _pastPoint = past;
    past ? Haptics.snap() : Haptics.tick();
  }

  void _drag(DragUpdateDetails d, double travel) =>
      _at.value = (_at.value + d.delta.dx / travel).clamp(0, 1);

  /// The finger has been down for a moment without moving.
  void _rest(TapDownDetails d, double travel) {
    final from = _inset + travel * _at.value, x = d.localPosition.dx;
    if (x < from - _inset || x > from + _thumb.width + _inset) return;
    setState(() => _held = true);
    // This never ends when the finger is lifted or slides on by itself.
    _at.animateTo(1, duration: _carry, curve: Curves.easeInOut).then((_) {
      if (mounted && _held) unawaited(_confirm());
    }).ignore();
  }

  /// Not far enough to mean it. The capsule shows where it wants to go, and words say how.
  void _tap() {
    Haptics.tick();
    _telling?.cancel();
    _telling = Timer(const Duration(milliseconds: 2200), () => setState(() => _telling = null));
    setState(() => _held = false);
    if (Motion.reduced(context) || _at.value > 0.3) return _springTo(0, 0);
    _at
        .animateTo(1 / 3, duration: Motion.quick, curve: Motion.out)
        .then((_) => mounted && _stage == _Stage.ready && !_held ? _springTo(0, 0) : null)
        .ignore();
  }

  /// The finger starts to slide, and the capsule follows it from where it is.
  void _take() {
    _at.stop();
    setState(() => _held = true);
  }

  /// The finger went somewhere else, for example to scroll.
  void _let() {
    if (!_held) return;
    setState(() => _held = false);
    _springTo(0, 0);
  }

  void _release(DragEndDetails d, double travel) {
    setState(() => _held = false);
    final speed = (d.primaryVelocity ?? 0) / travel;
    if (_at.value > 0.8 || (_at.value > 0.45 && speed > 2.2)) {
      unawaited(_confirm());
    } else {
      _springTo(0, speed);
    }
  }

  Future<void> _confirm() async {
    if (_stage != _Stage.ready || widget.onConfirmed == null) return;
    _telling?.cancel();
    setState(() {
      _telling = null;
      _held = false;
      _stage = _Stage.working;
    });
    _pastPoint = false;
    _springTo(1, 1);
    _fill.forward().ignore();
    try {
      // Long enough to see it close, even when the answer is instant.
      await Future.wait([
        widget.onConfirmed!(),
        Future<void>.delayed(const Duration(milliseconds: 350)),
      ], eagerError: true);
      if (!mounted) return;
      Haptics.success();
      setState(() => _stage = _Stage.done);
      _shut.forward(from: 0).ignore();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (mounted) _reset();
    } on Object catch (error) {
      if (!mounted) return;
      _reset();
      _shaker.currentState?.play();
      showFault(context, error);
    }
  }

  void _reset() {
    _shut.reverse().ignore();
    _fill.reverse().ignore();
    _springTo(0, 0);
    setState(() => _stage = _Stage.ready);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = widget.onConfirmed != null, ready = on && _stage == _Stage.ready;
    return Shaker(
      key: _shaker,
      child: Semantics(
        container: true,
        button: true,
        enabled: ready,
        label: _stage == _Stage.done ? widget.done : widget.label,
        liveRegion: _stage != _Stage.ready,
        excludeSemantics: true,
        onTap: ready ? _confirm : null,
        child: FocusableActionDetector(
          enabled: on,
          onShowFocusHighlight: (focused) => setState(() => _focused = focused),
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _confirm())},
          child: LayoutBuilder(
            builder: (context, box) {
              final travel = math.max(1.0, box.maxWidth - _thumb.width - _inset * 2);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: ready ? (d) => _rest(d, travel) : null,
                onTapUp: ready ? (_) => _tap() : null,
                onTapCancel: ready ? _let : null,
                onHorizontalDragStart: ready ? (_) => _take() : null,
                onHorizontalDragUpdate: ready ? (d) => _drag(d, travel) : null,
                onHorizontalDragEnd: ready ? (d) => _release(d, travel) : null,
                child: Container(
                  height: _height,
                  foregroundDecoration: _focused
                      ? ShapeDecoration(
                          shape: StadiumBorder(
                            side: BorderSide(color: pal.primaryText, width: 2.5),
                          ),
                        )
                      : null,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_at, _fill, _shut]),
                    builder: (context, _) => _track(context, pal, on, travel, box.maxWidth),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _track(BuildContext context, Pal pal, bool on, double travel, double width) {
    final at = _at.value;
    final fill = Motion.out.transform(_fill.value);
    final x = _inset + travel * at.clamp(-0.02, 1.02);
    // The thumb grows leftwards from the end of the track until it is the whole track.
    final left = x * (1 - fill);
    final right = (width - x - _thumb.width) * (1 - fill);
    final top = _inset * (1 - fill);
    final shut = Motion.out.transform(_shut.value);
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: on ? pal.soft : pal.sunken,
            ),
          ),
        ),
        // The colour the capsule leaves behind it.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: math.min(width, x + _thumb.width + _inset),
          child: Opacity(
            opacity: (at * 1.4).clamp(0, 1),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: pal.primary.withValues(alpha: 0.28),
              ),
            ),
          ),
        ),
        Positioned(
          left: _thumb.width + 22 + at * 26,
          right: 22,
          top: 0,
          bottom: 0,
          child: Opacity(
            opacity: (1 - at * 1.9).clamp(0, 1),
            child: Center(
              // A long label gets smaller instead of losing its end.
              child: Swap(
                child: FittedBox(
                  key: ValueKey(_telling != null),
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _telling == null ? widget.label : _how,
                    textAlign: TextAlign.center,
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
                    style: context.text.labelLarge!.copyWith(color: on ? pal.onSoft : pal.muted),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: left,
          right: right,
          top: top,
          bottom: top,
          child: _Thumb(
            on: on,
            held: _held,
            fill: fill,
            shut: shut,
            icon: widget.icon,
            hinting: on && _stage == _Stage.ready && !_held && at == 0,
          ),
        ),
        if (_stage == _Stage.working)
          Center(
            child: Ambient(
              builder: (context, seconds, _) => CustomPaint(
                size: const Size(64, 26),
                painter: _MarkPainter(
                  a: pal.accent,
                  b: pal.primary,
                  grown: fill,
                  open: math.pow(math.sin(seconds / _breath * math.pi), 2).toDouble(),
                ),
              ),
            ),
          ),
        // The first colour uncovers the words as it closes.
        if (_shut.value > 0)
          Positioned.fill(
            child: ClipRect(
              clipper: _UpTo((1 + shut) / 2),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size.square(30),
                      painter: CheckPainter(t: shut, color: pal.onPrimary),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        widget.done,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.labelLarge!.copyWith(color: pal.onPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.on,
    required this.held,
    required this.fill,
    required this.shut,
    required this.icon,
    required this.hinting,
  });

  final bool on;
  final bool held;
  final double fill;
  final double shut;
  final IconData icon;
  final bool hinting;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Ambient(
      playing: hinting,
      builder: (context, seconds, _) {
        // Every few seconds the halves part a little, as if to say "pull me".
        final beat = seconds % 3.6;
        final hint = hinting && beat > 2.6 ? math.sin((beat - 2.6) * math.pi) : 0.0;
        return Transform.translate(
          offset: Offset(hint * 9, 0),
          child: Springy(
            target: held ? 1 : 0,
            builder: (context, press, _) => CustomPaint(
              painter: _ThumbPainter(
                a: on ? pal.primary : pal.muted.withValues(alpha: 0.5),
                b: on ? pal.accent : pal.line,
                gap: math.max(0, (hint * 2 + press * 3) * (1 - fill)),
                shut: shut,
              ),
              child: Opacity(
                opacity: 1 - fill,
                child: Align(
                  alignment: const Alignment(0.56, 0),
                  child: Icon(icon, color: on ? pal.onAccent : pal.muted, size: 24),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The thumb, a capsule in two halves. Each half moves outwards by [gap] pixels, and its inner
/// corners get as round as that.
class _ThumbPainter extends CustomPainter {
  const _ThumbPainter({required this.a, required this.b, required this.gap, required this.shut});

  final Color a, b;
  final double gap;

  /// How far the first colour has closed over the second, 0 to 1.
  final double shut;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final mid = size.width / 2;
    final joined = gap < 0.05 ? 0.3 : 0.0;
    canvas
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(-gap, 0, mid - gap + joined, size.height),
          topLeft: r,
          bottomLeft: r,
          topRight: Radius.circular(gap),
          bottomRight: Radius.circular(gap),
        ),
        Paint()..color = a,
      )
      ..drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(mid + gap, 0, size.width + gap, size.height),
          topRight: r,
          bottomRight: r,
          topLeft: Radius.circular(gap),
          bottomLeft: Radius.circular(gap),
        ),
        Paint()..color = b,
      );
    if (shut <= 0) return;
    // A hair over the edge, so that no rim of the second colour is left.
    final whole = RRect.fromLTRBR(-0.5, -0.5, size.width + 0.5, size.height + 0.5, r);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(mid - 1, -1, mid + (mid + 1) * shut, size.height + 1))
      ..drawRRect(whole, Paint()..color = a)
      ..restore();
  }

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      a != old.a || b != old.b || gap != old.gap || shut != old.shut;
}

/// The small capsule across the seam while the work runs. Each half lies on the other colour,
/// and they part and meet again.
class _MarkPainter extends CustomPainter {
  const _MarkPainter({required this.a, required this.b, required this.grown, required this.open});

  final Color a, b;

  /// 0 while there is nothing of it yet, 1 at full size.
  final double grown;
  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size * grown.clamp(0, 1);
    final gap = 6 * open;
    canvas.translate(size.width / 2, size.height / 2);
    for (final (side, color) in [(-1.0, a), (1.0, b)]) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromPoints(
            Offset(side * (gap == 0 ? -0.3 : gap), -height / 2),
            Offset(side * (width / 2 + gap), height / 2),
          ),
          topLeft: Radius.circular(side < 0 ? height / 2 : gap / 3),
          bottomLeft: Radius.circular(side < 0 ? height / 2 : gap / 3),
          topRight: Radius.circular(side < 0 ? gap / 3 : height / 2),
          bottomRight: Radius.circular(side < 0 ? gap / 3 : height / 2),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      a != old.a || b != old.b || grown != old.grown || open != old.open;
}

/// Everything from the left up to a [share] of the width.
class _UpTo extends CustomClipper<Rect> {
  const _UpTo(this.share);

  final double share;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, size.width * share, size.height);

  @override
  bool shouldReclip(_UpTo old) => share != old.share;
}
