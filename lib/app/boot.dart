import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../core/services/haptics.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/capsule.dart';
import '../core/widgets/empty.dart';
import 'reveal.dart';

/// The first thing on screen: the brand capsule on green, exactly where the system
/// splash left it. Once everything is loaded the second colour slides in, the capsule
/// levels out across the seam, and the two halves part onto the app.
class Boot extends StatefulWidget {
  const Boot({super.key, required this.start});

  /// Opens storage and data, and returns the app.
  final Future<Widget> Function() start;

  static const green = Color(0xFF087F5B);
  static const butter = Color(0xFFFFD45E);

  /// The capsule on the system splash, in logical pixels.
  static const markSize = 116.0;

  @override
  State<Boot> createState() => _BootState();
}

class _BootState extends State<Boot> with TickerProviderStateMixin {
  /// Tumbles only if loading takes long enough to notice.
  late final _wait = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (CapsuleLoader.period * 1000).round()),
  );
  late final _shut = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  Widget? _app;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  Future<void> _begin() async {
    final still =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    final patience = Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted && _app == null && !still) _wait.repeat();
    });
    Widget app;
    try {
      app = await widget.start();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'start-up'),
      );
      app = _NotStarted(error: error, onRetry: _again);
    }
    if (!mounted) return;
    if (still) {
      setState(() {
        _app = app;
        _done = true;
      });
      return;
    }
    patience.ignore();
    if (_wait.isAnimating) await _wait.forward();
    if (!mounted) return;
    await _shut.forward();
    Haptics.snap();
    // The app builds behind closed doors, so they never open onto a half-drawn screen.
    setState(() => _app = app);
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    await _open.forward();
    if (mounted) setState(() => _done = true);
  }

  void _again() {
    setState(() {
      _app = null;
      _done = false;
    });
    for (final c in [_wait, _shut, _open]) {
      c.value = 0;
    }
    _begin();
  }

  @override
  void dispose() {
    _wait.dispose();
    _shut.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.expand,
    children: [
      ?_app,
      if (!_done)
        AbsorbPointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _BootPainter(wait: _wait, shut: _shut, open: _open),
            ),
          ),
        ),
    ],
  );
}

/// Shown when the data could not be opened at all, so nobody is left with a splash screen
/// that never ends.
class _NotStarted extends StatelessWidget {
  const _NotStarted({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Role.customer, Brightness.light),
    darkTheme: buildTheme(Role.customer, Brightness.dark),
    home: Scaffold(
      body: ErrorState(error: error, onRetry: onRetry),
    ),
  );
}

class _BootPainter extends CustomPainter {
  _BootPainter({required this.wait, required this.shut, required this.open})
    : super(repaint: Listenable.merge([wait, shut, open]));

  final Animation<double> wait, shut, open;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    if (open.value > 0) {
      paintDoors(
        canvas,
        screen,
        Boot.green,
        Boot.butter,
        away: Motion.travel.transform(open.value) * (size.width / 2 + 40),
        lip: 36 * math.sin(math.pi * open.value),
      );
      return;
    }
    final t = Motion.travel.transform(shut.value);
    canvas
      ..drawRect(screen, Paint()..color = Boot.green)
      ..drawRect(
        Rect.fromLTRB(lerpDouble(size.width + 1, size.width / 2, t)!, 0, size.width, size.height),
        Paint()..color = Boot.butter,
      );
    // From the tilted mark on the splash to the level capsule across the seam.
    final (:split, :turn) = CapsuleLoader.pose(wait.value);
    final h = lerpDouble(_restThickness, doorCapsuleHeight(size.height), t)!;
    final long = h * lerpDouble(_aspect / 2, kDoorCapsule, t)!;
    final cap = Radius.circular(h / 2);
    final gap = h * 0.4 * split * (1 - t);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(-math.pi / 4 * (1 - t) + math.pi * turn)
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          -long - gap,
          -h / 2,
          -gap + (split == 0 ? 0.4 : 0),
          h / 2,
          topLeft: cap,
          bottomLeft: cap,
        ),
        Paint()..color = Boot.butter,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(gap, -h / 2, long + gap, h / 2, topRight: cap, bottomRight: cap),
        Paint()..color = Color.lerp(Colors.white, Boot.green, t)!,
      )
      ..restore();
  }

  static const _aspect = 2.3;

  /// The thickness CapsulePainter gives a tilted capsule in a box of [Boot.markSize].
  static final _restThickness = Boot.markSize / ((_aspect - 1) * math.sqrt1_2 + 1);

  @override
  bool shouldRepaint(_BootPainter old) => false;
}
