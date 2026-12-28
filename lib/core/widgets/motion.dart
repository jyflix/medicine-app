// The moving parts that the rest of the app is built from. Each of them looks after people who
// want less movement: it only fades, holds still, or is there at once.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Follows [target] with a spring. When the target changes mid-flight it keeps its speed,
/// so quick taps feel connected instead of restarting.
class Springy extends StatefulWidget {
  const Springy({
    super.key,
    required this.target,
    required this.builder,
    this.from,
    this.spring,
    this.child,
  });

  final double target;

  /// Where to start the first time. Leave out to start at rest on [target].
  final double? from;

  /// Defaults to [Motion.snappy].
  final SpringDescription? spring;
  final Widget Function(BuildContext context, double value, Widget? child) builder;
  final Widget? child;

  @override
  State<Springy> createState() => _SpringyState();
}

class _SpringyState extends State<Springy> with SingleTickerProviderStateMixin {
  late final _value = AnimationController.unbounded(
    vsync: this,
    value: widget.from ?? widget.target,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.from != null) _go();
  }

  @override
  void didUpdateWidget(Springy old) {
    super.didUpdateWidget(old);
    if (old.target != widget.target) _go();
  }

  void _go() {
    if (Motion.reduced(context)) {
      _value.value = widget.target;
      return;
    }
    _value.animateWith(
      SpringSimulation(
        widget.spring ?? Motion.snappy,
        _value.value,
        widget.target,
        _value.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _value,
    builder: (context, child) => widget.builder(context, _value.value, child),
    child: widget.child,
  );
}

/// Fades and rises into place the first time it is built. Give neighbours rising [index]
/// values and they arrive one after another.
class Arrive extends StatefulWidget {
  const Arrive({super.key, this.index = 0, this.from = const Offset(0, 22), required this.child});

  final int index;

  /// How far from its place it sets out, in pixels.
  final Offset from;
  final Widget child;

  @override
  State<Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<Arrive> with SingleTickerProviderStateMixin {
  // From the sixth on nobody waits longer than that, so that a long page does not hold back its
  // end.
  late final _delay = Motion.stagger * math.min(widget.index, 5);
  late final _run = AnimationController(vsync: this, duration: _delay + Motion.slow);
  late final _t = CurvedAnimation(
    parent: _run,
    curve: Interval(_delay.inMilliseconds / _run.duration!.inMilliseconds, 1, curve: Motion.out),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run.isAnimating || _run.isCompleted) return;
    Motion.reduced(context) ? _run.value = 1 : _run.forward();
  }

  @override
  void dispose() {
    _t.dispose();
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    builder: (context, child) => Opacity(
      opacity: _t.value.clamp(0, 1),
      child: Transform.translate(offset: widget.from * (1 - _t.value), child: child),
    ),
    child: widget.child,
  );
}

/// Swaps one child for another: the old one lifts away as the new one rises in.
/// Give each child a different key.
class Swap extends StatelessWidget {
  const Swap({
    super.key,
    required this.child,
    this.duration = Motion.base,
    this.alignment = Alignment.center,
    this.waits = false,
  });

  final Widget child;
  final Duration duration;
  final AlignmentGeometry alignment;

  /// Whether the new one waits until the old one is as good as gone. For words, which nobody can
  /// read while they lie over each other.
  final bool waits;

  @override
  Widget build(BuildContext context) {
    final still = Motion.reduced(context);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: waits ? const Interval(0.38, 1, curve: Motion.out) : Motion.out,
      switchOutCurve: waits ? const Interval(0.55, 1, curve: Motion.exit) : Motion.exit,
      layoutBuilder: (current, previous) =>
          Stack(alignment: alignment, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: still
            ? child
            : AnimatedBuilder(
                animation: animation,
                builder: (context, child) {
                  final leaving = animation.status == AnimationStatus.reverse;
                  final away = (1 - animation.value) * (leaving ? -0.35 : 0.35);
                  return FractionalTranslation(translation: Offset(0, away), child: child);
                },
                child: child,
              ),
      ),
      child: child,
    );
  }
}

/// Makes room smoothly when its [child] changes size. With less movement the new size is there
/// at once.
///
/// Use this instead of an [AnimatedSize]: given no time to take, that would change its layout
/// while laying itself out, which is an error.
class Stretch extends StatelessWidget {
  const Stretch({
    super.key,
    this.duration = Motion.base,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
    required this.child,
  });

  final Duration duration;
  final AlignmentGeometry alignment;
  final Clip clipBehavior;
  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? child
      : AnimatedSize(
          duration: duration,
          curve: Motion.out,
          alignment: alignment,
          clipBehavior: clipBehavior,
          child: child,
        );
}

/// Grows and shrinks to make room for [child], fading it in and out. Null means closed.
class Unfold extends StatefulWidget {
  const Unfold({super.key, required this.child, this.alignment = Alignment.topCenter});

  final Widget? child;
  final AlignmentGeometry alignment;

  @override
  State<Unfold> createState() => _UnfoldState();
}

class _UnfoldState extends State<Unfold> {
  /// Whether something is on its way out. It is taller than the space that closes over it,
  /// so it is cut off there. At rest nothing is, or shadows would be.
  var _leaving = false;

  void _settle(bool leaving) {
    if (leaving == _leaving) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _leaving = leaving);
    });
  }

  @override
  void didUpdateWidget(Unfold old) {
    super.didUpdateWidget(old);
    final before = old.child, after = widget.child;
    if (before != null && (after == null || !Widget.canUpdate(before, after))) _leaving = true;
  }

  @override
  Widget build(BuildContext context) {
    final still = Motion.reduced(context);
    final fading = AnimatedSwitcher(
      duration: Motion.quick,
      // Changing its mind halfway leaves the same child in here twice, so the newest wins.
      layoutBuilder: (current, previous) {
        _settle(previous.isNotEmpty);
        return Stack(
          clipBehavior: still ? Clip.hardEdge : Clip.none,
          children: [
            ...{
              for (final p in previous) p.key: _part(p, leaving: true),
              if (current != null) current.key: _part(current),
            }.values,
          ],
        );
      },
      child: widget.child ?? const SizedBox(width: double.infinity, key: ValueKey('closed')),
    );
    if (still) return fading;
    return ClipRect(
      clipBehavior: _leaving ? Clip.hardEdge : Clip.none,
      child: Stretch(alignment: widget.alignment, child: fading),
    );
  }

  /// What leaves fades where it was, without holding the space open. Both have the same
  /// widgets around them, so nothing starts again when it turns from one into the other.
  static Widget _part(Widget child, {bool leaving = false}) => Positioned(
    key: child.key,
    top: leaving ? 0 : null,
    left: leaving ? 0 : null,
    right: leaving ? 0 : null,
    child: IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(excluding: leaving, child: child),
    ),
  );
}

/// Shakes its child sideways each time [ShakerState.play] is called, like someone shaking their
/// head.
class Shaker extends StatefulWidget {
  const Shaker({super.key, required this.child});

  final Widget child;

  @override
  State<Shaker> createState() => ShakerState();
}

/// Reach it through a [GlobalKey] to [play] the shake.
class ShakerState extends State<Shaker> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  void play() {
    if (!Motion.reduced(context)) _run.forward(from: 0);
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _run,
    builder: (context, child) {
      final t = _run.value;
      final dx = math.sin(t * math.pi * 5) * 9 * (1 - t);
      return Transform.translate(offset: Offset(_run.isAnimating ? dx : 0, 0), child: child);
    },
    child: widget.child,
  );
}

/// Counts the seconds for scenes that never stop, such as the road under the scooter. Starts at
/// [rest], stands still while [playing] is off, and never leaves [rest] when less movement is
/// asked for.
class Ambient extends StatefulWidget {
  const Ambient({super.key, required this.builder, this.playing = true, this.rest = 0, this.child});

  final Widget Function(BuildContext context, double seconds, Widget? child) builder;
  final bool playing;

  /// The moment to show when standing still.
  final double rest;
  final Widget? child;

  @override
  State<Ambient> createState() => _AmbientState();
}

class _AmbientState extends State<Ambient> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final _seconds = ValueNotifier<double>(widget.rest);
  double _before = 0;

  void _onTick(Duration elapsed) =>
      _seconds.value = _before + elapsed.inMicroseconds / Duration.microsecondsPerSecond;

  void _sync() {
    final play = widget.playing && !Motion.reduced(context);
    if (play == _ticker.isActive) return;
    if (play) {
      _before = _seconds.value;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Ambient old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Apart(
    child: ValueListenableBuilder(
      valueListenable: _seconds,
      builder: widget.builder,
      child: widget.child,
    ),
  );
}

/// Builds what is in it apart from the page around it.
///
/// Whatever is built again below a [LayoutBuilder] makes that lay itself out again, and every page
/// is one. A loop does so on every frame, and a page with a loop on it would never come to rest.
class _Apart extends StatelessWidget {
  const _Apart({required this.child});

  final Widget child;

  @override
  StatelessElement createElement() => _ApartElement(this);

  @override
  Widget build(BuildContext context) => child;
}

class _ApartElement extends StatelessElement {
  _ApartElement(super.widget);

  late final _scope = BuildScope(scheduleRebuild: _soon);

  @override
  BuildScope get buildScope => _scope;

  /// After the clocks have moved, and before the frame is laid out and painted.
  void _soon() => scheduleMicrotask(() {
    if (mounted) owner!.buildScope(this);
  });
}
