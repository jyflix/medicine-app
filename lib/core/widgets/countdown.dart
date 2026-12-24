import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'motion.dart';

/// Time left as text: "2:41", or "1:02:41" when it is more than an hour. The digits keep
/// their places, and each rolls over as it changes.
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
    // Rounds up, so it shows 0:00 only when there is nothing left.
    final all = math.max(0, (left.inMilliseconds / 1000).ceil());
    String two(int n) => n.toString().padLeft(2, '0');
    final (h, m, s) = (all ~/ 3600, all ~/ 60 % 60, all % 60);
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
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
      // Wakes up just as the next second starts.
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
    final words = Countdown.format(_left);
    return Semantics(
      label: '${_spoken(_left)} left',
      excludeSemantics: true,
      child: _Digits(words, style: style),
    );
  }

  static String _spoken(Duration left) {
    final all = math.max(0, (left.inMilliseconds / 1000).ceil());
    String some(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';
    final (h, m, s) = (all ~/ 3600, all ~/ 60 % 60, all % 60);
    return [
      if (h > 0) some(h, 'hour'),
      if (m > 0) some(m, 'minute'),
      if (s > 0 || all == 0) some(s, 'second'),
    ].join(' ');
  }
}

/// Digits in columns of equal width. The number font has a narrow 1 and a wide 0, and
/// without this the whole text would twitch every second.
class _Digits extends StatelessWidget {
  const _Digits(this.words, {required this.style});

  final String words;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final zero = TextPainter(
      text: TextSpan(text: '0', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final column = zero.width;
    zero.dispose();
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      children: [
        for (final (i, mark) in words.split('').indexed)
          if (mark == ':')
            Text(mark, style: style)
          else
            SizedBox(
              // Counted from the right, so the seconds stay the seconds when a digit goes.
              key: ValueKey(words.length - i),
              width: column,
              child: Swap(
                child: Text(mark, key: ValueKey(mark), style: style),
              ),
            ),
      ],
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
  Timer? _slow;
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
    _slow = null;
  }

  void _start() {
    _stop();
    _look();
    if (_seconds.value <= 0) return;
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
    _ticker.dispose();
    _seconds.dispose();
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
              valueListenable: _seconds,
              builder: (context, seconds, child) =>
                  Transform.scale(scale: 1 + 0.07 * _beat(seconds), child: child),
              child: ring,
            ),
    );
  }
}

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
    final share = total <= 0 ? 0.0 : (seconds.value / total).clamp(0.0, 1.0);
    if (share <= 0) return;
    // The gap opens at the top and follows the clock round.
    canvas.drawArc(
      box,
      -math.pi / 2 + 2 * math.pi * (1 - share),
      2 * math.pi * share,
      false,
      paint
        ..color = color
        ..strokeWidth = line * (beats ? 1 + 0.35 * _CountdownRingState._beat(seconds.value) : 1),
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
