import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../core/brand.dart';
import '../core/services/haptics.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/capsule.dart';
import '../core/widgets/empty.dart';
import '../core/widgets/phone_bars.dart';
import 'reveal.dart';

/// The first thing on screen: the brand capsule on green, exactly where the system
/// splash left it. Once everything is loaded the second colour slides in, the capsule
/// levels out across the seam and grows long enough for the name of the app, and the two
/// halves part onto the app, each with its half of the name.
class Boot extends StatefulWidget {
  const Boot({super.key, required this.start});

  /// Opens storage and data, and returns the app.
  final Future<Widget> Function() start;

  /// The setting for less motion in the app itself. [start] fills it in as soon as it knows.
  static bool calm = false;

  /// The two halves of the capsule, in the colours of the app's icon.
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

  /// The capsule levels out while the second colour slides in.
  late final _shut = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));

  /// The name comes out of the seam.
  late final _name = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  /// The doors part onto the app.
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  final _words = [_word(Boot.green), _word(Boot.butter)];
  Widget? _app;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  /// Whether to leave the opening out. Asked again each time, because an iPhone says what it
  /// wants only after the first frame.
  bool get _still {
    final phone = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return Boot.calm || phone.disableAnimations || phone.reduceMotion;
  }

  Future<void> _begin() async {
    final patience = Timer(const Duration(milliseconds: 700), () {
      if (mounted && !_still) _wait.repeat();
    });
    Widget app;
    try {
      app = await widget.start();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'start-up'),
      );
      app = _NotStarted(error: error, still: _still, onRetry: _again);
    }
    // Whatever is still running from here on would go on unseen behind the app.
    patience.cancel();
    if (!mounted) return;
    if (_still) {
      _wait.stop();
      setState(() {
        _app = app;
        _done = true;
      });
      return;
    }
    if (_wait.isAnimating) {
      // The capsule levels out while the tumble comes to its end.
      if (_wait.value < 0.6) await _wait.animateTo(0.6);
      _wait.forward().ignore();
    }
    await _shut.forward();
    Haptics.snap();
    await _name.forward();
    // The app builds behind closed doors, so they never open onto a half-drawn screen, and
    // while nothing moves, so nothing stutters. Meanwhile there is time to read the name.
    setState(() => _app = app);
    await Future<void>.delayed(const Duration(milliseconds: 320));
    if (!mounted) return;
    await _open.forward();
    if (mounted) setState(() => _done = true);
  }

  void _again() {
    setState(() {
      _app = null;
      _done = false;
    });
    for (final c in [_wait, _shut, _name, _open]) {
      c.value = 0;
    }
    _begin();
  }

  @override
  void dispose() {
    _wait.dispose();
    _shut.dispose();
    _name.dispose();
    _open.dispose();
    for (final word in _words) {
      word.dispose();
    }
    super.dispose();
  }

  static TextPainter _word(Color color) => TextPainter(
    text: TextSpan(
      text: appName,
      style: TextStyle(
        fontFamily: 'Lexend',
        fontWeight: FontWeight.w700,
        fontSize: _BootPainter.letters,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.expand,
    children: [
      ?_app,
      if (!_done)
        AnnotatedRegion<SystemUiOverlayStyle>(
          // Dark symbols can be read on both doors.
          value: overlayStyleFor(Brightness.light),
          child: AbsorbPointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _BootPainter(
                  wait: _wait,
                  shut: _shut,
                  name: _name,
                  open: _open,
                  words: _words,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Shown when the data could not be opened at all, so nobody is left with a splash screen
/// that never ends.
class _NotStarted extends StatelessWidget {
  const _NotStarted({required this.error, required this.still, required this.onRetry});

  final Object error;

  /// Whether somebody asked for less motion.
  final bool still;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Role.customer, Brightness.light),
    darkTheme: buildTheme(Role.customer, Brightness.dark),
    builder: (context, page) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: PhoneBars(child: page!),
    ),
    home: Scaffold(
      body: ErrorState(error: error, onRetry: onRetry),
    ),
  );
}

/// Draws the opening in two parts. First the tilted capsule of the splash levels out while the
/// second colour slides in, then the name comes out of the seam and the two halves part. They are
/// the same doors that people go through when they step into a role, see [paintDoors].
class _BootPainter extends CustomPainter {
  _BootPainter({
    required this.wait,
    required this.shut,
    required this.name,
    required this.open,
    required this.words,
  }) : super(repaint: Listenable.merge([wait, shut, name, open]));

  final Animation<double> wait, shut, name, open;

  /// The name as it looks on the left and on the right half of the capsule.
  final List<TextPainter> words;

  /// Size of the letters.
  static const letters = 34.0;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    if (name.value > 0) {
      _paintName(canvas, size);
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
      // A whole turn, not half of one: each half has to land on the door of the other colour.
      ..rotate(-math.pi / 4 * (1 - t) + 2 * math.pi * turn)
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

  /// The doors with the capsule across them. It springs to the length of the name while the
  /// name comes out of the seam, and both part with the doors.
  void _paintName(Canvas canvas, Size size) {
    final h = doorCapsuleHeight(size.height);
    final want = words.first.width * math.max(nameSeam, 1 - nameSeam) + h * 0.45;
    // A narrow or a low screen gets smaller letters.
    final fit = [1.0, (size.width / 2 - 20) / want, h / 64].reduce(math.min);
    final long = lerpDouble(h * kDoorCapsule, want * fit, Motion.pop.transform(name.value))!;
    final away = Motion.travel.transform(open.value) * (size.width / 2 + 40);
    paintDoors(
      canvas,
      Offset.zero & size,
      Boot.green,
      Boot.butter,
      away: away,
      lip: 36 * math.sin(math.pi * open.value),
      long: long,
    );
    final told = Motion.out.transform(name.value);
    for (final (i, side) in [(0, -1.0), (1, 1.0)]) {
      final word = words[i];
      final seam = size.width / 2 + side * away;
      // How much of the word is left of the seam. Each half begins with all of it out of sight.
      final left = lerpDouble(i, nameSeam, told)!;
      canvas
        ..save()
        ..clipRect(Rect.fromPoints(Offset(seam, 0), Offset(seam + side * (long + 40), size.height)))
        ..translate(seam - word.width * fit * left, size.height / 2 - word.height * fit / 2)
        ..scale(fit);
      word.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  /// Length of the capsule on the splash, as a multiple of its thickness.
  static const _aspect = 2.3;

  /// The thickness CapsulePainter gives a tilted capsule in a box of [Boot.markSize].
  static final _restThickness = Boot.markSize / ((_aspect - 1) * math.sqrt1_2 + 1);

  @override
  bool shouldRepaint(_BootPainter old) => false;
}
