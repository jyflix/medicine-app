import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'spot_art.dart';

/// A till receipt: paper with a torn bottom edge. Fill it with [ReceiptLine]s and
/// [ReceiptRule]s. Use it wherever a bill is shown; [ReceiptPrinter] prints one. Lay it
/// straight on the page, not on a card, so the paper stands out.
class ReceiptPaper extends StatelessWidget {
  const ReceiptPaper({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 28),
  }) : _corner = Corner.m;

  const ReceiptPaper._fed({required this.child})
    : padding = const EdgeInsets.fromLTRB(20, 24, 20, 28),
      _corner = 0;

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Paper that comes out of a printer has a straight top.
  final double _corner;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PaperPainter(context.pal, _corner),
    child: Padding(
      padding: padding,
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.pal, this.corner);

  final Pal pal;
  final double corner;

  static const _tooth = 12.0, _bite = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, low = size.height - _bite;
    final count = math.max(1, (w / _tooth).round()), step = w / count;
    final paper = Path()
      ..moveTo(0, low)
      ..lineTo(0, corner)
      ..arcToPoint(Offset(corner, 0), radius: Radius.circular(corner))
      ..lineTo(w - corner, 0)
      ..arcToPoint(Offset(w, corner), radius: Radius.circular(corner))
      ..lineTo(w, low);
    for (var i = 0; i < count; i++) {
      final right = w - i * step, tip = right - step / 2;
      paper
        ..lineTo(tip + step * 0.12, size.height - _bite * 0.24)
        ..quadraticBezierTo(tip, size.height, tip - step * 0.12, size.height - _bite * 0.24)
        ..lineTo(right - step, low);
    }
    // The teeth would not show in so soft a shadow, and a plain shape is much cheaper.
    final block = Rect.fromLTRB(0, 0, w, low);
    for (final shadow in pal.lift) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          block.shift(shadow.offset).inflate(shadow.spreadRadius),
          Radius.circular(corner),
        ),
        shadow.toPaint(),
      );
    }
    // At night the lighter of the two, or the paper would sink into the page.
    canvas.drawPath(paper..close(), Paint()..color = pal.isDark ? pal.sunken : pal.surface);
  }

  @override
  bool shouldRepaint(_PaperPainter old) => pal != old.pal || corner != old.corner;
}

/// One line of a receipt: what it is on the left, how much on the right. The value moves to
/// a line of its own when it is long or the text is large.
class ReceiptLine extends StatelessWidget {
  const ReceiptLine(this.label, this.value, {super.key, this.strong = false, this.color});

  final String label;
  final String value;

  /// For the total.
  final bool strong;

  /// Colour of [value], such as `pal.good` for money saved.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.35 || value.length > 16;
    final name = Text(
      label,
      style: strong
          ? context.text.titleMedium
          : context.text.bodyMedium!.copyWith(color: pal.muted),
    );
    final amount = Text(
      value,
      textAlign: TextAlign.end,
      style: numberStyle(
        strong ? 21 : 15.5,
        weight: strong ? FontWeight.w700 : FontWeight.w600,
        color: color ?? pal.ink,
      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: strong || stacked ? 7 : 4),
        child: stacked
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [name, amount])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: name),
                  const SizedBox(width: Gap.l),
                  amount,
                ],
              ),
      ),
    );
  }
}

/// A dotted line between the parts of a receipt.
class ReceiptRule extends StatelessWidget {
  const ReceiptRule({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: CustomPaint(
      size: const Size(double.infinity, 3),
      painter: _DotsPainter(
        Color.lerp(context.pal.line, context.pal.muted, context.pal.isDark ? 0.3 : 0.2)!,
      ),
    ),
  );
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(2, (size.width / 8).round()), step = (size.width - 3) / (count - 1);
    canvas.drawPoints(
      PointMode.points,
      [for (var i = 0; i < count; i++) Offset(1.5 + i * step, size.height / 2)],
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DotsPainter old) => color != old.color;
}

/// Prints a receipt: it chatters out of the slot line by line and swings a little once it
/// hangs. For the moment after paying.
///
/// The full height is kept free from the start, so nothing below it moves, and a screen
/// reader can read it straight away. Prints once; give it a new key to print again.
class ReceiptPrinter extends StatefulWidget {
  const ReceiptPrinter({super.key, required this.child, this.delay = Duration.zero, this.onDone});

  /// What is printed, usually a column of [ReceiptLine]s. The paper comes with it.
  final Widget child;

  /// How long to wait before it starts.
  final Duration delay;

  /// Called once, when the paper is all the way out.
  final VoidCallback? onDone;

  @override
  State<ReceiptPrinter> createState() => _ReceiptPrinterState();
}

class _ReceiptPrinterState extends State<ReceiptPrinter> with TickerProviderStateMixin {
  late final _feed = AnimationController(vsync: this)..addListener(_chatter);
  late final _swing = AnimationController.unbounded(vsync: this, value: 0);
  late final _out = _feed.drive(_Lines(() => _lines));
  final _paper = GlobalKey();
  Timer? _wait;
  int _lines = 10;
  int _printed = 0;
  bool _started = false;

  static final _hanging = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 560),
    bounce: 0.66,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _feed.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onDone?.call();
      });
    } else {
      _wait = Timer(widget.delay, _print);
    }
  }

  Future<void> _print() async {
    // Longer receipts print bigger steps, not for longer.
    final height = _paper.currentContext?.size?.height ?? 0;
    _lines = (height / 26).round().clamp(5, 13);
    _feed.duration = const Duration(milliseconds: 84) * _lines;
    await _feed.forward();
    if (!mounted) return;
    Haptics.snap();
    unawaited(_swing.animateWith(SpringSimulation(_hanging, 0, 0, 0.3, snapToEnd: true)));
    widget.onDone?.call();
  }

  void _chatter() {
    final line = (_feed.value * _lines).floor();
    if (line == _printed || !_feed.isAnimating) return;
    _printed = line;
    Haptics.tick();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _feed.dispose();
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: _HeadPainter.height,
        child: RepaintBoundary(
          child: CustomPaint(painter: _HeadPainter(context.pal, _feed, () => _lines)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(26, _HeadPainter.slit, 26, 0),
        child: _Feed(
          out: _out,
          swing: _swing,
          child: RepaintBoundary(
            key: _paper,
            child: ReceiptPaper._fed(child: widget.child),
          ),
        ),
      ),
    ],
  );
}

/// Turns even time into the stop and go of a printer: every line jumps out and waits, and
/// every fourth one waits longer.
class _Lines extends Animatable<double> {
  const _Lines(this.count);

  final int Function() count;

  @override
  double transform(double t) {
    final lines = count(), at = t * lines, line = at.floor();
    if (line >= lines) return 1;
    final pause = line % 4 == 3 ? 0.4 : 0.72;
    return (line + part(at - line, 0, pause, Curves.easeOutCubic)) / lines;
  }
}

/// The printer: a capsule with a slot in it, and a light that blinks with every line.
class _HeadPainter extends CustomPainter {
  _HeadPainter(this.pal, this.feed, this.lines) : super(repaint: feed);

  final Pal pal;
  final AnimationController feed;
  final int Function() lines;

  static const height = 46.0;

  /// Where the paper comes out.
  static const slit = 29.0;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = pal.inks, w = size.width;
    final beat = feed.isAnimating ? feed.value * lines() % 1 : 1.0;
    final seam = w - 92;
    const cap = Radius.circular(height / 2);
    // It nods with every line.
    canvas
      ..save()
      ..translate(0, toss(beat, 0, 0.7) * 1.4)
      ..drawRRect(
        RRect.fromLTRBAndCorners(0, 0, seam + 0.3, height, topLeft: cap, bottomLeft: cap),
        Paint()..color = ink.a,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(seam, 0, w, height, topRight: cap, bottomRight: cap),
        Paint()..color = ink.b,
      )
      ..gloss(20, 11, seam - 14, 11)
      ..pill(14, slit - 5, w - 14, slit + 5, ink.deep)
      ..dot(w - 26, 12.5, 4, beat < 0.5 ? ink.paper : ink.deep)
      ..restore();
  }

  @override
  bool shouldRepaint(_HeadPainter old) => pal != old.pal || feed != old.feed;
}

/// Shows its child only as far as it is [out], sliding from behind its top edge. It moves
/// the picture and not the box, so layout and screen readers see the finished receipt.
class _Feed extends SingleChildRenderObjectWidget {
  const _Feed({required this.out, required this.swing, super.child});

  final Animation<double> out;
  final Animation<double> swing;

  // Nothing to update later: the printer keeps the same two animations for life.
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFeed(out, swing);
}

class _RenderFeed extends RenderProxyBox {
  _RenderFeed(this.out, this.swing);

  final Animation<double> out, swing;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    out.addListener(markNeedsPaint);
    swing.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    out.removeListener(markNeedsPaint);
    swing.removeListener(markNeedsPaint);
    super.detach();
  }

  /// What is still inside cannot be tapped.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      out.value == 1 && super.hitTest(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (out.value <= 0) return;
    final tilt = Matrix4.translationValues(size.width / 2, 0, 0)
      ..rotateZ(swing.value)
      ..translateByDouble(-size.width / 2, (out.value - 1) * size.height, 0, 1);
    // Only the top edge hides anything. The shadow may spread to the other sides.
    context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTRB(-40, 0, size.width + 40, size.height + 40),
      (context, offset) {
        context.pushTransform(needsCompositing, offset, tilt, super.paint);
        context.canvas.drawRect(
          offset & Size(size.width, 5),
          Paint()..color = const Color(0x1F000000),
        );
      },
    );
  }
}
