import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../core/services/haptics.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/phone_bars.dart';

/// Covers the whole app for the two moments that change everything at once: switching
/// the theme, and stepping into or out of a role.
class RevealHost extends StatefulWidget {
  const RevealHost({super.key, required this.child});

  final Widget child;

  static RevealHostState of(BuildContext context) =>
      context.findAncestorStateOfType<RevealHostState>()!;

  @override
  State<RevealHost> createState() => RevealHostState();
}

/// Runs the two covers, [peel] and [doors]. Find it with [RevealHost.of].
class RevealHostState extends State<RevealHost> with TickerProviderStateMixin {
  final _screen = GlobalKey();

  /// Drives whichever cover is on: the circle, or the doors on their way to and then apart.
  late final _run = AnimationController(vsync: this);

  /// The capsule breathes while [doors] waits for something slow.
  late final _wait = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
  Widget? _cover;

  /// Whether the doors are shut. The phone's own clock lies on them then and has to be readable.
  var _shut = false;

  /// Something is already covering the screen.
  bool get busy => _cover != null;

  @override
  void dispose() {
    _run.dispose();
    _wait.dispose();
    super.dispose();
  }

  /// Applies [change], then lets the new look grow in a circle from [from], as if the
  /// old one were peeled away. [from] is in global coordinates.
  Future<void> peel({required Offset from, required VoidCallback change}) async {
    if (busy || Motion.reduced(context)) return change();
    final screen = _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final old = Theme.of(context).brightness;
    final before = await screen.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    if (!mounted) return change();
    _run
      ..value = 0
      ..duration = const Duration(milliseconds: 640);
    setState(
      () => _cover = ClipPath(
        clipper: _Peel(from, _run),
        // The phone's clock keeps the colour of the old look until the circle has reached it.
        child: PhoneBars(
          on: old,
          child: RepaintBoundary(
            child: RawImage(image: before, fit: BoxFit.fill, filterQuality: FilterQuality.none),
          ),
        ),
      ),
    );
    change();
    await _run.forward();
    if (mounted) setState(() => _cover = null);
    before.dispose();
  }

  /// Steps into a role. The capsule at [from] grows until its halves fill the screen,
  /// [work] runs behind them, and they part like doors onto the new screen. Without
  /// [from] the doors close in from the sides, which is how you step out again.
  ///
  /// If [work] throws, the doors go back the way they came and the error is passed on.
  Future<void> doors({
    Rect? from,
    required Color a,
    required Color b,
    required Future<void> Function() work,
  }) async {
    if (busy || Motion.reduced(context)) return work();
    final opening = ValueNotifier(false);
    // The curve has the screen covered long before the run is over. That is when it clicks.
    final (closing, covered) = from == null ? (Motion.travel, 0.998) : (Motion.out, 0.985);
    final shut = Completer<void>();
    void click() {
      if (shut.isCompleted || closing.transform(_run.value) < covered) return;
      shut.complete();
      setState(() => _shut = true);
      Haptics.snap();
    }

    _run
      ..value = 0
      ..duration = Duration(milliseconds: from == null ? 300 : 360)
      ..addListener(click);
    setState(
      () => _cover = CustomPaint(
        painter: _DoorsPainter(run: _run, wait: _wait, opening: opening, from: from, a: a, b: b),
      ),
    );
    final slow = Timer(const Duration(milliseconds: 1000), _wait.repeat);
    try {
      final closed = _run.forward();
      await shut.future;
      await work();
      await closed;
      slow.cancel();
      if (_wait.isAnimating) await _wait.forward();
      // One beat with the doors shut, so the new screen is ready behind them.
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (!mounted) return;
      opening.value = true;
      _run
        ..value = 0
        ..duration = const Duration(milliseconds: 480);
      await _run.forward();
    } on Object {
      if (mounted) {
        _wait.value = 0;
        await _run.reverse();
      }
      rethrow;
    } finally {
      slow.cancel();
      _run.removeListener(click);
      if (mounted) {
        _wait.value = 0;
        setState(() {
          _cover = null;
          _shut = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    children: [
      RepaintBoundary(key: _screen, child: widget.child),
      if (_cover case final cover?)
        Positioned.fill(
          child: AbsorbPointer(child: RepaintBoundary(child: cover)),
        ),
      if (_shut)
        const Positioned.fill(
          // At least one of the two colours is light, whatever the role.
          child: PhoneBars(on: Brightness.light, child: SizedBox.expand()),
        ),
    ],
  );
}

/// All of the screen but a circle that grows from [from].
class _Peel extends CustomClipper<Path> {
  _Peel(this.from, this.run) : super(reclip: run);

  final Offset from;
  final Animation<double> run;

  @override
  Path getClip(Size size) {
    final reach = [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ].map((corner) => (corner - from).distance).reduce(math.max);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: from, radius: reach * Motion.travel.transform(run.value)));
  }

  @override
  bool shouldReclip(_Peel old) => from != old.from;
}

/// Draws the doors at every moment of [RevealHostState.doors]: growing out of the button at [from]
/// or closing in from the sides, breathing while they wait, and parting once [opening] is true.
class _DoorsPainter extends CustomPainter {
  _DoorsPainter({
    required this.run,
    required this.wait,
    required this.opening,
    required this.from,
    required this.a,
    required this.b,
  }) : super(repaint: Listenable.merge([run, wait]));

  final Animation<double> run, wait;
  final ValueNotifier<bool> opening;
  final Rect? from;
  final Color a, b;

  double get _breath => 14 * math.pow(math.sin(math.pi * wait.value), 2).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    final t = run.value;
    final screen = Offset.zero & size;
    if (opening.value) {
      final away = Motion.travel.transform(t) * (size.width / 2 + 40);
      paintDoors(canvas, screen, a, b, away: away, lip: 36 * math.sin(math.pi * t.clamp(0, 1)));
    } else if (from case final from?) {
      final grow = Motion.out.transform(t);
      // Grown past the edges, so the round ends have left the screen when it lands.
      final full = screen.inflate(size.longestSide * 0.04);
      final box = Rect.lerp(from, full, grow)!;
      paintDoors(canvas, box, a, b, round: box.height / 2 * (1 - grow * grow), gap: _breath);
    } else {
      final away = (1 - Motion.travel.transform(t)) * (size.width / 2 + 40);
      paintDoors(canvas, screen, a, b, away: away, lip: 36 * (1 - t), gap: _breath);
    }
  }

  @override
  bool shouldRepaint(_DoorsPainter old) => true;
}

/// Half the length of the capsule that sits across the doors, as a multiple of its height.
const kDoorCapsule = 1.15;

/// Height of that capsule on a screen of [height].
double doorCapsuleHeight(double height) => math.min(height * 0.16, 64);

/// Paints two halves of [box] that meet in the middle, [a] on the left and [b] on the right, with
/// the brand capsule across the seam in swapped colours.
///
/// When the halves move [away] from each other, the capsule parts with them. [round] is the radius
/// of the outer corners and [lip] that of the corners at the seam. [gap] opens the capsule alone,
/// and [long] is the length of each half of it.
void paintDoors(
  Canvas canvas,
  Rect box,
  Color a,
  Color b, {
  double round = 0,
  double away = 0,
  double lip = 0,
  double gap = 0,
  double? long,
}) {
  final mid = box.center.dx, y = box.center.dy;

  // One half: [reach] is how far it goes from the seam, [apart] how far it has moved.
  void half(
    double side, {
    required double reach,
    required double top,
    required double bottom,
    required double end,
    required double seam,
    required double apart,
    required Color color,
  }) {
    // A hair past the seam, so no gap shows while the halves are shut.
    final inner = mid + side * (apart == 0 ? -0.4 : apart);
    final outer = mid + side * (reach + apart);
    final left = side < 0;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        math.min(inner, outer),
        top,
        math.max(inner, outer),
        bottom,
        topLeft: Radius.circular(left ? end : seam),
        bottomLeft: Radius.circular(left ? end : seam),
        topRight: Radius.circular(left ? seam : end),
        bottomRight: Radius.circular(left ? seam : end),
      ),
      Paint()..color = color,
    );
  }

  final h = doorCapsuleHeight(box.height);
  for (final (side, door, mark) in [(-1.0, a, b), (1.0, b, a)]) {
    half(
      side,
      reach: box.width / 2,
      top: box.top,
      bottom: box.bottom,
      end: round,
      seam: lip,
      apart: away,
      color: door,
    );
    half(
      side,
      reach: long ?? h * kDoorCapsule,
      top: y - h / 2,
      bottom: y + h / 2,
      end: h / 2,
      seam: 0,
      apart: away + gap,
      color: mark,
    );
  }
}

/// Where a widget is on screen, for [RevealHostState.doors].
Rect globalRect(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}
