import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Prints a bill, and lets it be torn off.
///
/// A [ReceiptPrinter] feeds the paper. Once that hangs, a pull on it takes it away: it gives a
/// little, rips along the slot and falls out of the picture. [BillPrinterState.tearOff] does
/// the same for whoever uses the button.
class BillPrinter extends StatefulWidget {
  const BillPrinter({
    super.key,
    required this.child,
    required this.mayPull,
    required this.onRip,
    required this.onTorn,
  });

  /// What is printed, usually a column of [ReceiptLine]s.
  final Widget child;

  /// Whether a finger that moves down now means the paper, and not the page around it.
  final bool Function() mayPull;

  /// The paper has come off and is still in the hand.
  final VoidCallback onRip;

  /// The paper is on its way out. Time for the next customer.
  final VoidCallback onTorn;

  @override
  State<BillPrinter> createState() => BillPrinterState();
}

/// Public, so that a button outside of the printer can call [tearOff].
class BillPrinterState extends State<BillPrinter> with TickerProviderStateMixin {
  /// Where a [ReceiptPrinter] lets the paper out, and how much narrower than itself it is.
  static const _slot = EdgeInsets.fromLTRB(26, 29, 26, 0);

  /// How far a finger pulls before the paper rips.
  static const _enough = 78.0;

  /// The finger's way down since it touched the paper, while it pulls.
  late final _pull = AnimationController.unbounded(vsync: this, value: 0);

  /// Paper that has just come off is still behind the finger, and catches up.
  late final _lag = AnimationController(vsync: this, duration: Motion.quick);
  late final _fall = AnimationController.unbounded(vsync: this, value: 0)..addListener(_onFall);

  /// How far to the side the finger is.
  double _aside = 0;

  /// How far behind the finger the paper hangs at the moment it rips.
  double _behind = 0;

  /// The life of the paper: it is printed, somebody has got hold of it, it is off the printer, and
  /// it is out of the picture.
  bool _printed = false, _loose = false, _torn = false, _gone = false;

  /// Where the ragged edge is, above the first line of the bill.
  double _edge = 0;

  @override
  void dispose() {
    _pull.dispose();
    _lag.dispose();
    _fall.dispose();
    super.dispose();
  }

  /// Paper that is held at one end gives a little and then no more.
  static double _give(double pull) => 26 * (1 - math.exp(-math.max(0, pull) / 60));

  double get _down => _torn
      ? _pull.value - _behind * (1 - Motion.out.transform(_lag.value)) + _fall.value
      : _give(_pull.value);

  double get _turn {
    final lean = (-_aside / 700).clamp(-0.16, 0.16);
    return _torn
        ? lean + (lean < 0 ? -1 : 1) * (_fall.value / 2600).clamp(0, 0.4)
        : lean * (_pull.value / _enough).clamp(0, 1) * 0.35;
  }

  /// Pulls the paper off without a finger.
  Future<void> tearOff() async {
    if (_torn) return;
    if (!_printed || Motion.reduced(context)) return _finish();
    setState(() => _loose = true);
    await _pull.animateTo(
      _enough,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeIn,
    );
    if (!mounted || _torn) return;
    _rip();
    _drop(700);
  }

  void _onStart(DragStartDetails _) {
    _aside = 0;
    _pull.stop();
    setState(() => _loose = true);
  }

  void _onMove(DragUpdateDetails d) {
    _aside += d.delta.dx;
    _pull.value += d.delta.dy;
    if (!_torn && _pull.value > _enough) _rip();
  }

  void _onEnd(DragEndDetails d) {
    if (_torn) return _drop(d.velocity.pixelsPerSecond.dy);
    // Not far enough. The printer takes it back.
    _pull.animateWith(
      SpringSimulation(
        Motion.bouncy,
        _pull.value,
        0,
        d.velocity.pixelsPerSecond.dy,
        snapToEnd: true,
      ),
    );
  }

  void _rip() {
    Haptics.snap();
    _edge = _down;
    _behind = _pull.value - _down;
    setState(() => _torn = true);
    _lag.forward();
    widget.onRip();
  }

  void _drop(double speed) =>
      _fall.animateWith(GravitySimulation(3600, 0, 1500, speed.clamp(200, 2400)));

  void _onFall() {
    if (_fall.value > 220) _finish();
  }

  void _finish() {
    if (_gone) return;
    _gone = true;
    widget.onTorn();
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    excludeFromSemantics: true,
    gestures: {
      _PullDown: GestureRecognizerFactoryWithHandlers<_PullDown>(
        () => _PullDown(() => _printed && !Motion.reduced(context) && widget.mayPull()),
        (pull) => pull
          ..onStart = _onStart
          ..onUpdate = _onMove
          ..onEnd = _onEnd,
      ),
    },
    child: _loose
        ? _hanging(context)
        : ReceiptPrinter(onDone: () => _printed = true, child: widget.child),
  );

  /// The same picture as a [ReceiptPrinter] that is done, but with paper that can move.
  Widget _hanging(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      // The printer without its paper. The long delay keeps it from printing again.
      const Positioned.fill(
        child: ReceiptPrinter(delay: Duration(days: 1), child: SizedBox.shrink()),
      ),
      Padding(
        padding: _slot,
        child: AnimatedBuilder(
          animation: Listenable.merge([_pull, _lag, _fall]),
          builder: (context, words) => ClipRect(
            clipper: _torn ? const _NoClip() : const _UnderTheSlot(),
            child: CustomPaint(
              foregroundPainter: _torn ? null : const _SlotShade(),
              child: Transform(
                alignment: Alignment.topCenter,
                transform: Matrix4.translationValues(_torn ? _aside * 0.5 : 0, _down, 0)
                  ..rotateZ(_turn),
                child: CustomPaint(
                  painter: _SlipPainter(context.pal, top: _torn ? -_edge : -60, ragged: _torn),
                  child: words,
                ),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
            child: SizedBox(width: double.infinity, child: widget.child),
          ),
        ),
      ),
    ],
  );
}

/// Only takes a finger that moves down, and only when the paper can be pulled. Every other
/// one scrolls the page.
class _PullDown extends PanGestureRecognizer {
  _PullDown(this.mayPull);

  final bool Function() mayPull;
  Offset _from = Offset.zero;
  Offset _way = Offset.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!mayPull()) return;
    _from = event.position;
    _way = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _way = event.position - _from;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? slop) =>
      _way.dy > _way.dx.abs() && _way.dy > computeHitSlop(kind, gestureSettings);
}

/// Hides what is still inside the printer.
class _UnderTheSlot extends CustomClipper<Rect> {
  const _UnderTheSlot();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-40, 0, size.width + 40, size.height + 80);

  @override
  bool shouldReclip(_UnderTheSlot old) => false;
}

class _NoClip extends CustomClipper<Rect> {
  const _NoClip();

  @override
  Rect getClip(Size size) => Rect.largest;

  @override
  bool shouldReclip(_NoClip old) => false;
}

/// The shadow of the printer on paper that still hangs in it.
class _SlotShade extends CustomPainter {
  const _SlotShade();

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & Size(size.width, 5), Paint()..color = const Color(0x1F000000));

  @override
  bool shouldRepaint(_SlotShade old) => false;
}

/// The same paper as that of a [ReceiptPrinter], with a top edge that can be torn.
class _SlipPainter extends CustomPainter {
  const _SlipPainter(this.pal, {required this.top, required this.ragged});

  final Pal pal;
  final double top;
  final bool ragged;

  static const _tooth = 12.0, _bite = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, low = size.height - _bite;
    final count = math.max(1, (w / _tooth).round()), step = w / count;
    final paper = Path()
      ..moveTo(0, low)
      ..lineTo(0, top);
    if (ragged) {
      // Always the same tear, or it would crawl along the edge while the paper falls.
      final chance = math.Random(5);
      for (var x = 0.0; x < w; x += 4 + chance.nextDouble() * 7) {
        paper.lineTo(x, top + chance.nextDouble() * 6);
      }
    }
    paper
      ..lineTo(w, top)
      ..lineTo(w, low);
    for (var i = 0; i < count; i++) {
      final right = w - i * step, tip = right - step / 2;
      paper
        ..lineTo(tip + step * 0.12, size.height - _bite * 0.24)
        ..quadraticBezierTo(tip, size.height, tip - step * 0.12, size.height - _bite * 0.24)
        ..lineTo(right - step, low);
    }
    for (final shadow in pal.lift) {
      canvas.drawRect(
        Rect.fromLTRB(0, top, w, low).shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }
    canvas.drawPath(paper..close(), Paint()..color = pal.isDark ? pal.sunken : pal.surface);
  }

  @override
  bool shouldRepaint(_SlipPainter old) => pal != old.pal || top != old.top || ragged != old.ragged;
}
