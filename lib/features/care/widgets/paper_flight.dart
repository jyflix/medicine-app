import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Folds a sheet of paper twice, rolls it into a capsule and sends that off the screen.
abstract final class PaperFlight {
  /// The [photo] starts where the widget at [context] shows it. Completes when the capsule is
  /// on its way, so that the page under it can close while it leaves. With less movement asked
  /// for, that is at once.
  static Future<void> send(BuildContext context, {required String photo}) {
    final box = context.findRenderObject();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || box is! RenderBox || !box.hasSize || Motion.reduced(context)) {
      return Future.value();
    }
    final from = box.localToGlobal(Offset.zero) & box.size;
    final run = AnimationController(vsync: overlay, duration: const Duration(milliseconds: 1250));
    final away = Completer<void>();
    void watch() {
      if (!away.isCompleted && run.value > _Flight.leaves) {
        Haptics.success();
        away.complete();
      }
    }

    run.addListener(watch);
    final entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: ExcludeSemantics(
          child: _Flight(run, from: from, photo: photo),
        ),
      ),
    );
    overlay.insert(entry);
    Future<void> fly() async {
      await run.forward().orCancel.catchError((_) {});
      if (!away.isCompleted) away.complete();
      entry
        ..remove()
        ..dispose();
      run.dispose();
    }

    unawaited(fly());
    return away.future;
  }
}

class _Flight extends AnimatedWidget {
  const _Flight(Animation<double> run, {required this.from, required this.photo})
    : super(listenable: run);

  final Rect from;
  final String photo;

  /// By now the capsule has taken off.
  static const leaves = 0.74;

  static const _thick = 50.0, _long = _thick * 2.3;
  static const _paper = Color(0xFFFBFAF5);

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    double part(double a, double b, [Curve curve = Curves.linear]) =>
        curve.transform(((t - a) / (b - a)).clamp(0, 1));
    final first = part(0, 0.22, Curves.easeInOut), second = part(0.2, 0.4, Curves.easeInOut);
    final rolled = part(0.38, 0.54, Motion.travel);
    final dip = part(0.54, 0.64, Curves.easeOut), gone = part(0.63, 1, Curves.easeIn);

    final screen = MediaQuery.sizeOf(context);
    // The folds climb to the upper edge, so the whole of it sinks back to the middle.
    final folded = from.height * (1 - first * 0.5) * (1 - second * 0.5);
    final height = lerpDouble(folded, _thick, rolled)!;
    final width = lerpDouble(from.width, _long, rolled)!;
    final middle = Offset(from.center.dx, from.top + folded / 2 + from.height * 0.3 * second);
    final end = Offset(screen.width * 0.86, -90);
    final bend = Offset(screen.width * 0.16, screen.height * 0.18), u = 1 - gone;
    final low = middle.translate(0, 16);
    final at = gone > 0
        ? low * (u * u) + bend * (2 * u * gone) + end * (gone * gone)
        : Offset.lerp(middle, low, dip)!;

    final Widget sheet;
    if (second > 0) {
      final plain = _plain(from.width, from.height / 2, first);
      sheet = second < 1 && rolled == 0
          ? _fold(
              plain,
              _plain(from.width, from.height / 4, 0),
              from.width,
              from.height / 2,
              second,
            )
          : _capsule(context, width, height, rolled);
    } else {
      sheet = _fold(
        StoredPhoto(photo, width: from.width, height: from.height, radius: 6),
        _plain(from.width, from.height / 2, 0),
        from.width,
        from.height,
        first,
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: at.dx - width / 2,
          // While it folds, the upper edge of the paper stays where it was.
          top: rolled > 0 || second > 0 ? at.dy - height / 2 : from.top,
          child: Transform.rotate(
            angle: -0.5 * dip - 0.5 * gone,
            child: Transform.scale(scale: 1 - 0.35 * gone, child: sheet),
          ),
        ),
      ],
    );
  }

  /// The lower half of [face] turns up around the middle and shows its [back].
  static Widget _fold(Widget face, Widget back, double width, double height, double t) {
    final half = height / 2;
    Widget part(Alignment side) => ClipRect(
      child: OverflowBox(
        alignment: side,
        minWidth: width,
        maxWidth: width,
        minHeight: height,
        maxHeight: height,
        child: face,
      ),
    );
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: 0, width: width, height: half, child: part(Alignment.topCenter)),
          Positioned(
            left: 0,
            top: half,
            width: width,
            height: half,
            child: Transform(
              alignment: Alignment.topCenter,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0011)
                ..rotateX(math.pi * t),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.16 * math.sin(math.pi * t)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: t < 0.5 ? part(Alignment.bottomCenter) : back,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _plain(double width, double height, double shade) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: _paper,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: const Color(0x14000000)),
      boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 14, offset: Offset(0, 6))],
    ),
  );

  static Widget _capsule(BuildContext context, double width, double height, double t) => SizedBox(
    width: width,
    height: height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: (1 - t * 1.3).clamp(0, 1),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _paper,
              borderRadius: BorderRadius.circular(lerpDouble(6, height / 2, t)!),
              boxShadow: const [
                BoxShadow(color: Color(0x26000000), blurRadius: 14, offset: Offset(0, 6)),
              ],
            ),
          ),
        ),
        if (t > 0)
          CustomPaint(
            painter: CapsulePainter(
              a: context.pal.primary,
              b: context.pal.accent,
              opacity: ((t - 0.15) / 0.6).clamp(0, 1),
            ),
          ),
      ],
    ),
  );
}
