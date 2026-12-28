import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../theme/app_theme.dart';
import 'numbers.dart';

/// Time left as text: "2:41", or "1:02:41" when it is more than an hour. The digits keep
/// their places and roll over like a clock.
///
/// Pass the app's own clock as [clock] when there is one, so tests can move time along.
class Countdown extends StatefulWidget {
  const Countdown({
    super.key,
    required this.endsAt,
    this.style,
    this.onDone,
    this.clock = DateTime.now,
  });

  final DateTime endsAt;

  /// Defaults to a 20 point number.
  final TextStyle? style;

  /// Called once when the time is up.
  final VoidCallback? onDone;
  final DateTime Function() clock;

  /// The same text for use inside a sentence or a button.
  static String format(Duration left) {
    final (h, m, s) = _split(left);
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

  static (int h, int m, int s) _split(Duration left) {
    // Rounds up, so it shows 0:00 only when there is nothing left.
    final all = math.max(0, (left.inMilliseconds / 1000).ceil());
    return (all ~/ 3600, all ~/ 60 % 60, all % 60);
  }

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _next;
  late Duration _left;
  bool _told = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(Countdown old) {
    super.didUpdateWidget(old);
    if (old.endsAt == widget.endsAt) return;
    _told = false;
    _look();
  }

  void _look() {
    _left = widget.endsAt.difference(widget.clock());
    _next?.cancel();
    if (_left > Duration.zero) {
      // Wakes up when the next second starts.
      final part = _left.inMicroseconds % Duration.microsecondsPerSecond;
      _next = Timer(
        Duration(microseconds: part == 0 ? Duration.microsecondsPerSecond : part),
        () => setState(_look),
      );
    } else if (!_told) {
      _told = true;
      if (widget.onDone case final done?) {
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? done() : null);
      }
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? numberStyle(20, color: context.pal.ink);
    final (h, m, s) = Countdown._split(_left);
    final colon = Text(':', style: style);
    return Semantics(
      label: [
        if (h > 0) count(h, 'hour'),
        if (m > 0) count(m, 'minute'),
        if (s > 0 || h + m == 0) count(s, 'second'),
        'left',
      ].join(' '),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          if (h > 0) ...[RollingNumber(value: h, style: style), colon],
          RollingNumber(value: m, minDigits: h > 0 ? 2 : 1, style: style),
          colon,
          RollingNumber(value: s, minDigits: 2, style: style),
        ],
      ),
    );
  }
}

/// A ring that empties as the time runs out, around whatever is waiting: the number, an
/// icon, a face. It turns from the role's colour to amber and then red near the end, and
/// beats with the last five seconds.
///
/// ```dart
/// CountdownRing(
///   endsAt: offer.endsAt,
///   total: const Duration(seconds: 45),
///   onDone: () => api.passJob(id),
///   child: Countdown(endsAt: offer.endsAt),
/// )
/// ```
class CountdownRing extends StatefulWidget {
  const CountdownRing({
    super.key,
    required this.endsAt,
    required this.total,
    required this.child,
    this.onDone,
    this.size = 96,
    this.clock = DateTime.now,
  });

  final DateTime endsAt;

  /// How long the ring was full for: the whole wait, not what is left of it.
  final Duration total;
  final Widget child;

  /// Called once when the time is up.
  final VoidCallback? onDone;
  final double size;
  final DateTime Function() clock;

  @override
  State<CountdownRing> createState() => _CountdownRingState();
}

enum _Mood { calm, soon, now }

class _CountdownRingState extends State<CountdownRing> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => _look());
  late final _seconds = ValueNotifier(_measure());

  /// Rests at 0 until the last five seconds, so that nothing is built for it before.
  late final _swell = ValueNotifier(_beat(_seconds.value));
  Timer? _slow, _end;
  late _Mood _mood = _moodNow;
  bool _told = false;

  double _measure() => math.max(
    0,
    widget.endsAt.difference(widget.clock()).inMicroseconds / Duration.microsecondsPerSecond,
  );

  double get _share => widget.total == Duration.zero
      ? 0
      : (_seconds.value * Duration.microsecondsPerSecond / widget.total.inMicroseconds).clamp(0, 1);

  _Mood get _moodNow => switch (_share) {
    > 0.4 => _Mood.calm,
    > 0.18 => _Mood.soon,
    _ => _Mood.now,
  };

  void _look() {
    _seconds.value = _measure();
    _swell.value = _beat(_seconds.value);
    final mood = _moodNow;
    if (mood != _mood) setState(() => _mood = mood);
    if (_seconds.value > 0) return;
    _stop();
    if (_told) return;
    _told = true;
    if (widget.onDone case final done?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? done() : null);
    }
  }

  void _stop() {
    _ticker.stop();
    _slow?.cancel();
    _end?.cancel();
  }

  void _start() {
    _stop();
    _look();
    if (_seconds.value <= 0) return;
    // The ring sleeps while another page covers it, but the time is up all the same.
    final left = widget.endsAt.difference(widget.clock());
    _end = Timer(left + const Duration(milliseconds: 1), _look);
    if (Motion.reduced(context)) {
      _slow = Timer.periodic(const Duration(seconds: 1), (_) => _look());
    } else {
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(CountdownRing old) {
    super.didUpdateWidget(old);
    if (old.endsAt == widget.endsAt && old.total == widget.total) return;
    _told = false;
    _start();
  }

  @override
  void dispose() {
    _slow?.cancel();
    _end?.cancel();
    _ticker.dispose();
    _seconds.dispose();
    _swell.dispose();
    super.dispose();
  }

  /// 1 at the start of each of the last five seconds, gone well before the next.
  static double _beat(double seconds) {
    if (seconds <= 0 || seconds > 5) return 0;
    final since = 1 - (seconds - seconds.floorToDouble());
    return math.sin(math.min(1, since / 0.16) * math.pi / 2) * math.exp(-since * 5);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final still = Motion.reduced(context);
    final color = switch (_mood) {
      _Mood.calm => pal.primary,
      _Mood.soon => pal.warn,
      _Mood.now => pal.bad,
    };
    final ring = TweenAnimationBuilder(
      tween: ColorTween(end: color),
      duration: Motion.slow,
      builder: (context, color, child) => RepaintBoundary(
        child: CustomPaint(
          painter: _RingPainter(
            seconds: _seconds,
            total: widget.total.inMicroseconds / Duration.microsecondsPerSecond,
            beats: !still,
            track: pal.sunken,
            color: color!,
          ),
          child: child,
        ),
      ),
      // Large text shrinks to fit inside the ring instead of running over it.
      child: Padding(
        padding: EdgeInsets.all(widget.size * 0.17),
        child: FittedBox(fit: BoxFit.scaleDown, child: widget.child),
      ),
    );
    return SizedBox.square(
      dimension: widget.size,
      child: still
          ? ring
          : ValueListenableBuilder(
              valueListenable: _swell,
              builder: (context, swell, child) =>
                  Transform.scale(scale: 1 + 0.07 * swell, child: child),
              child: ring,
            ),
    );
  }
}

/// The faint track, and the part of the ring that is left on it. With [beats] the ring swells
/// once in each of the last seconds.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.seconds,
    required this.total,
    required this.beats,
    required this.track,
    required this.color,
  }) : super(repaint: seconds);

  final ValueNotifier<double> seconds;
  final double total;
  final bool beats;
  final Color track, color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = (size.shortestSide * 0.09).clamp(4.0, 12.0);
    final box = (Offset.zero & size).deflate(line / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = line
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(box, paint..color = track);
    final left = seconds.value;
    final share = total <= 0 ? 0.0 : (left / total).clamp(0.0, 1.0);
    if (share <= 0) return;
    // Round ends leave a dot when the arc has no length any more, so that shrinks away.
    final width = line * math.min(1, left / 0.3);
    // The gap opens at the top and follows the clock round.
    canvas.drawArc(
      box,
      -math.pi / 2 + 2 * math.pi * (1 - share),
      2 * math.pi * share,
      false,
      paint
        ..color = color
        ..strokeWidth = width * (beats ? 1 + 0.35 * _CountdownRingState._beat(left) : 1),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      seconds != old.seconds ||
      total != old.total ||
      beats != old.beats ||
      track != old.track ||
      color != old.color;
}
