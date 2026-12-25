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
/// over a parcel. A capsule slides along its track; when it reaches the end the halves
/// click shut and the work runs.
///
/// With a screen reader or keyboard it behaves as a normal button.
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

  /// Thumb position, 0 at the start and 1 at the end of the track.
  late final _at = AnimationController.unbounded(vsync: this, value: 0);

  /// 0 while it is a thumb, 1 once it fills the track.
  late final _fill = AnimationController(vsync: this, duration: Motion.base);
  late final _check = AnimationController(vsync: this, duration: Motion.base);
  final _shaker = GlobalKey<ShakerState>();
  _Stage _stage = _Stage.ready;
  bool _held = false;
  bool _pastPoint = false;

  @override
  void dispose() {
    _at.dispose();
    _fill.dispose();
    _check.dispose();
    super.dispose();
  }

  void _springTo(double target, double velocity) {
    if (Motion.reduced(context)) {
      _at.value = target;
      return;
    }
    _at.animateWith(SpringSimulation(Motion.bouncy, _at.value, target, velocity, snapToEnd: true));
  }

  void _drag(DragUpdateDetails d, double travel) {
    _at.value = (_at.value + d.delta.dx / travel).clamp(0, 1);
    final past = _at.value > 0.8;
    if (past != _pastPoint) {
      _pastPoint = past;
      past ? Haptics.snap() : Haptics.tick();
    }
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
    setState(() => _stage = _Stage.working);
    _pastPoint = false;
    _springTo(1, 1);
    _fill.forward().ignore();
    try {
      // Long enough to see it close, even when the answer is instant.
      await Future.wait([
        widget.onConfirmed!(),
        Future<void>.delayed(const Duration(milliseconds: 620)),
      ], eagerError: true);
      if (!mounted) return;
      Haptics.success();
      setState(() => _stage = _Stage.done);
      _check.forward(from: 0).ignore();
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
    _check.value = 0;
    _fill.reverse().ignore();
    _springTo(0, 0);
    setState(() => _stage = _Stage.ready);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final on = widget.onConfirmed != null;
    return Shaker(
      key: _shaker,
      child: Semantics(
        container: true,
        button: true,
        enabled: on && _stage == _Stage.ready,
        label: _stage == _Stage.done ? widget.done : widget.label,
        liveRegion: _stage != _Stage.ready,
        excludeSemantics: true,
        onTap: on && _stage == _Stage.ready ? _confirm : null,
        child: LayoutBuilder(
          builder: (context, box) {
            final travel = math.max(1.0, box.maxWidth - _thumb.width - _inset * 2);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: on && _stage == _Stage.ready
                  ? (_) => setState(() => _held = true)
                  : null,
              onHorizontalDragUpdate: on && _stage == _Stage.ready ? (d) => _drag(d, travel) : null,
              onHorizontalDragEnd: on && _stage == _Stage.ready ? (d) => _release(d, travel) : null,
              child: SizedBox(
                height: _height,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_at, _fill, _check]),
                  builder: (context, _) => _track(context, pal, on, travel, box.maxWidth),
                ),
              ),
            );
          },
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
          left: _thumb.width + 14 + at * 26,
          right: 22,
          top: 0,
          bottom: 0,
          child: Opacity(
            opacity: (1 - at * 1.9).clamp(0, 1),
            child: Center(
              // A long label gets smaller instead of losing its end.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.label,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
                  style: context.text.labelLarge!.copyWith(color: on ? pal.onSoft : pal.muted),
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
            icon: widget.icon,
            hinting: on && _stage == _Stage.ready && !_held && at == 0,
          ),
        ),
        if (_stage == _Stage.working)
          Center(
            child: Opacity(
              opacity: fill,
              child: CapsuleLoader(size: 38, a: pal.onPrimary, b: pal.accent),
            ),
          ),
        if (_stage == _Stage.done)
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  size: const Size.square(30),
                  painter: CheckPainter(
                    t: Motion.out.transform(_check.value),
                    color: pal.onPrimary,
                  ),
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
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.on,
    required this.held,
    required this.fill,
    required this.icon,
    required this.hinting,
  });

  final bool on;
  final bool held;
  final double fill;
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
                b: Color.lerp(on ? pal.accent : pal.line, pal.primary, fill)!,
                gap: math.max(0, (hint * 2 + press * 3) * (1 - fill)),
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

class _ThumbPainter extends CustomPainter {
  const _ThumbPainter({required this.a, required this.b, required this.gap});

  final Color a, b;
  final double gap;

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
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => a != old.a || b != old.b || gap != old.gap;
}
