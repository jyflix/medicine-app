// What stands in for the content of a page or a list: nothing there yet, a failure, or still
// loading.

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault;

import '../theme/app_theme.dart';
import 'capsule.dart';
import 'capsule_button.dart';
import 'motion.dart';

/// What a screen or a list shows when there is nothing in it yet.
///
/// Say what will appear here in [title], how to make that happen in [body], and offer the
/// way there with [action]. Sizes itself, so it works in a page, a sheet or a
/// `SliverFillRemaining(hasScrollBody: false)`.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.body,
    this.art,
    this.action,
    this.onAction,
  });

  final String title;
  final String? body;

  /// Replaces the floating capsule. About 200 wide and 160 high looks right.
  final Widget? art;

  /// Label of the button. Shows only together with [onAction].
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => _Scene(
    art: art ?? const _FloatingCapsule(),
    title: title,
    body: body,
    button: action == null || onAction == null
        ? null
        : CapsuleButton(label: action!, expand: false, onPressed: onAction),
  );
}

/// What a screen shows when it could not load. Says why in plain words and offers another
/// try. Return the future from [onRetry] so the button can show that it is working.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.error, this.onRetry});

  /// An [AppFault] says what the matter is. Anything else gets general words.
  final Object error;

  /// Null leaves the button out.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final (title, body) = switch (error) {
      AppFault(code: 'offline') => ('No connection', 'Check your internet and try again.'),
      AppFault(code: 'not-found', :final message) => ('Not here any more', message),
      AppFault(:final message) => ('That did not work', message),
      _ => ('Something went wrong', 'Please try again in a moment.'),
    };
    return _Scene(
      art: const _FloatingCapsule(broken: true),
      title: title,
      body: body,
      button: onRetry == null
          ? null
          : CapsuleButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              tone: ButtonTone.soft,
              expand: false,
              celebrate: false,
              onPressed: onRetry,
            ),
    );
  }
}

/// The brand capsule tumbling in the middle of the page. Waits a moment before it shows,
/// so quick loads never flash.
class LoadingState extends StatefulWidget {
  const LoadingState({super.key, this.label = 'Loading'});

  /// Read aloud, and shown when less movement is asked for.
  final String label;

  @override
  State<LoadingState> createState() => _LoadingStateState();
}

class _LoadingStateState extends State<LoadingState> {
  bool _shown = false;
  late final Timer _patience;

  @override
  void initState() {
    super.initState();
    _patience = Timer(const Duration(milliseconds: 250), () => setState(() => _shown = true));
  }

  @override
  void dispose() {
    _patience.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Gap.xxl),
      child: _shown
          ? Arrive(
              from: Offset.zero,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RepaintBoundary(child: CapsuleLoader(size: 60, label: widget.label)),
                  // Standing still, the capsule alone does not say that anything is happening.
                  if (Motion.reduced(context)) ...[
                    const SizedBox(height: Gap.m),
                    ExcludeSemantics(child: Text(widget.label, style: context.text.bodySmall)),
                  ],
                ],
              ),
            )
          : const SizedBox.square(dimension: 60),
    ),
  );
}

class _Scene extends StatelessWidget {
  const _Scene({required this.art, required this.title, this.body, this.button});

  final Widget art;
  final String title;
  final String? body;
  final Widget? button;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: Gap.xxl, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: RepaintBoundary(child: art)),
            const SizedBox(height: Gap.l),
            Arrive(
              index: 1,
              child: Semantics(
                header: true,
                child: _Centred(title, style: context.text.headlineMedium!, most: 1.6),
              ),
            ),
            if (body case final body?) ...[
              const SizedBox(height: Gap.s),
              Arrive(
                index: 2,
                child: _Centred(
                  body,
                  style: context.text.bodyLarge!.copyWith(color: context.pal.muted),
                ),
              ),
            ],
            if (button != null) ...[
              const SizedBox(height: Gap.xl),
              Arrive(index: 3, child: button!),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Centred text whose lines come out about equally long, instead of leaving one word alone
/// on the last one.
class _Centred extends StatelessWidget {
  const _Centred(this.words, {required this.style, this.most = double.infinity});

  final String words;
  final TextStyle style;

  /// See [wholeWords].
  final double most;

  @override
  Widget build(BuildContext context) {
    final room = math.min(340.0, MediaQuery.sizeOf(context).width - 2 * Gap.xxl);
    final scaler = wholeWords(context, words, style: style, room: room, most: most);
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: room);
    // The narrowest width that needs no extra line.
    final lines = painter.computeLineMetrics().length;
    var (low, high) = (math.max(room / 2, painter.minIntrinsicWidth), room);
    while (lines > 1 && high - low > 2) {
      final middle = (low + high) / 2;
      painter.layout(maxWidth: middle);
      painter.computeLineMetrics().length > lines ? low = middle : high = middle;
    }
    painter.dispose();
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: high.ceilToDouble()),
      child: Text(words, textAlign: TextAlign.center, style: style, textScaler: scaler),
    );
  }
}

/// The reader's text size for a heading, held back to [most] and to what keeps its longest
/// word in one piece on a line of [room] pixels.
///
/// On a small phone set to large text, "Prescriptions" is wider than the screen, and a word
/// broken in two is harder to read than slightly smaller letters.
TextScaler wholeWords(
  BuildContext context,
  String words, {
  required TextStyle style,
  required double room,
  double most = 1.6,
}) {
  final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: most);
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: Directionality.of(context),
    textScaler: scaler,
  )..layout();
  final longest = painter.minIntrinsicWidth;
  painter.dispose();
  if (longest <= room) return scaler;
  final size = style.fontSize!;
  return TextScaler.linear(scaler.scale(size) / size * room / longest);
}

/// The capsule opens as it appears and then floats, its grains wandering from one half to
/// the other. When [broken] it has lost its colour, and the halves keep failing to close.
class _FloatingCapsule extends StatelessWidget {
  const _FloatingCapsule({this.broken = false});

  final bool broken;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      from: 0,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, open, _) => Ambient(
        rest: 1.3,
        builder: (context, seconds, _) => CustomPaint(
          size: const Size(200, 168),
          painter: _FloatPainter(
            seconds: seconds,
            open: open,
            broken: broken,
            a: broken ? Color.lerp(pal.muted, pal.surface, 0.25)! : pal.primary,
            b: broken ? Color.lerp(pal.line, pal.muted, 0.18)! : pal.accent,
            ground: pal.isDark ? pal.sunken : pal.line,
          ),
        ),
      ),
    );
  }
}

class _FloatPainter extends CustomPainter {
  const _FloatPainter({
    required this.seconds,
    required this.open,
    required this.broken,
    required this.a,
    required this.b,
    required this.ground,
  });

  final double seconds;

  /// 0 shut, 1 as open as it gets.
  final double open;
  final bool broken;
  final Color a, b, ground;

  static const _thick = 58.0, _aspect = 2.3, _split = 0.8;

  /// Where each grain starts, how fast it goes, which lane it keeps and how big it is.
  static const _grains = [
    (at: 0.02, speed: 0.11, lane: -0.62, size: 4.8),
    (at: 0.40, speed: 0.09, lane: 0.28, size: 6.4),
    (at: 0.74, speed: 0.12, lane: -0.16, size: 3.8),
    (at: 0.20, speed: 0.08, lane: 0.74, size: 4.0),
    (at: 0.56, speed: 0.10, lane: -0.86, size: 3.4),
    (at: 0.88, speed: 0.09, lane: 0.08, size: 5.6),
    (at: 0.62, speed: 0.11, lane: 0.56, size: 3.0),
  ];

  /// The halves reach for each other, knock and spring back.
  double get _knock {
    final t = seconds % 3.6 - 2.2;
    if (t < 0) return 0;
    if (t < 0.22) return -0.86 * (t / 0.22) * (t / 0.22);
    final after = t - 0.22;
    return -0.86 * math.exp(-after * 5.5) * math.cos(after * 13);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const turn = 2 * math.pi;
    final bob = math.sin(seconds * turn / 4.4) * 6;
    final angle = -0.66 + math.sin(seconds * turn / 7.1) * 0.06;
    final split = math.max(0.0, _split * (open + (broken ? _knock : 0)));
    final centre = Offset(size.width / 2, size.height * 0.45 + bob);

    // The spot under it tightens as it comes down.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height - 9),
        width: (96 + bob * 1.6) * open.clamp(0, 1.1),
        height: 10,
      ),
      Paint()..color = ground,
    );

    final gap = _thick * _aspect * 0.42 * split / 2;
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..rotate(angle);
    if (gap > 1 && !broken) {
      for (final (i, g) in _grains.indexed) {
        final along = (g.at + seconds * g.speed) % 1;
        final wander = math.sin((along + g.at) * turn) * 0.16;
        // Grows as it leaves one half and shrinks as it reaches the other.
        final grown = Curves.easeOut.transform(math.min(1, math.min(along, 1 - along) * 4.5));
        canvas.drawCircle(
          Offset(gap * (2 * along - 1), (g.lane + wander) * _thick * 0.42),
          g.size * grown,
          Paint()..color = i.isEven ? a : b,
        );
      }
    }
    canvas.restore();

    // The painter fits its capsule to the box, so hand it the box that keeps this one the
    // same thickness however far it is open.
    final long = _aspect * (1 + split * 0.42) - 1;
    final box = Size(
      _thick * (long * math.cos(angle).abs() + 1),
      _thick * (long * math.sin(angle).abs() + 1),
    );
    canvas
      ..save()
      ..translate(centre.dx - box.width / 2, centre.dy - box.height / 2);
    CapsulePainter(a: a, b: b, split: split, angle: angle).paint(canvas, box);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FloatPainter old) =>
      seconds != old.seconds ||
      open != old.open ||
      broken != old.broken ||
      a != old.a ||
      b != old.b ||
      ground != old.ground;
}
