import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';

/// The moment between the swipe and the order being on its way.
///
/// The closed track lifts off and opens, everything that was ordered drops in, it snaps
/// shut and bursts, and then the capsule flies onto the scooter of the next page and is its
/// delivery box. It lives above the pages, so it carries on while they change.
final class Celebration {
  Celebration(this.orderId);

  final String orderId;

  /// The next page puts this on its [RideScene], so the capsule knows where to land.
  final GlobalKey scene = GlobalKey(debugLabel: 'where the order lands');

  /// Turns true when the pages below are out of sight. Until then the scooter would shine
  /// through and give the end away.
  final covered = ValueNotifier(false);

  /// Turns true when the capsule sits on the scooter, and it can ride off.
  final landed = ValueNotifier(false);
}

/// The celebration that was started last. It stays here after it has ended, and is null before the
/// first one.
final celebrationProvider = NotifierProvider<CelebrationHost, Celebration?>(CelebrationHost.new);

/// Starts a [Celebration] and keeps it, so that the next page can take part in it.
final class CelebrationHost extends Notifier<Celebration?> {
  @override
  Celebration? build() => null;

  /// Plays it for [order], starting from the swipe track at [from]. With less movement asked
  /// for there is nothing to play and the next page shows how it ends.
  void play(BuildContext context, Order order, Rect from) {
    if (Motion.reduced(context)) return;
    final party = state = Celebration(order.id);
    final pal = context.pal;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: ExcludeSemantics(
          child: _Flight(
            party: party,
            lines: order.lines.take(5).toList(),
            from: from,
            pal: pal,
            onGone: () => entry
              ..remove()
              ..dispose(),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
  }
}

class _Flight extends StatefulWidget {
  const _Flight({
    required this.party,
    required this.lines,
    required this.from,
    required this.pal,
    required this.onGone,
  });

  final Celebration party;
  final List<OrderLine> lines;
  final Rect from;
  final Pal pal;
  final VoidCallback onGone;

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  static const _length = 2060;

  /// When things happen, in milliseconds.
  static const _shut = 960, _burst = 1160, _landed = 1960;

  /// Thickness of the capsule while it is being filled.
  static const _thick = 92.0;

  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _length),
  );
  double _last = 0;

  @override
  void initState() {
    super.initState();
    _clock
      ..addListener(_onTick)
      ..forward().whenComplete(widget.onGone).ignore();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = _clock.value * _length;
    bool passed(int moment) => _last < moment && now >= moment;
    if (passed(_shut)) {
      Haptics.snap();
      widget.party.covered.value = true;
    }
    if (passed(_burst)) {
      Haptics.success();
      PillBurst.play(context, from: _middle);
    }
    if (passed(_landed)) widget.party.landed.value = true;
    _last = now;
  }

  Offset get _middle {
    final size = MediaQuery.sizeOf(context);
    return Offset(size.width / 2, size.height * 0.43);
  }

  /// Where the delivery box sits in a parked [RideScene] that fills [scene], and how far it
  /// is tilted there.
  static (Offset, double thick, double turn) _boxIn(Rect scene, Pal pal) {
    final s = math.min(scene.height / 240, scene.width / 300);
    final scooter = ScooterPainter(
      look: ScooterLook.of(pal),
      pose: const ScooterPose(stand: 1, foot: 1),
    );
    final road = Offset(scene.left + scene.width * 0.42, scene.bottom - Street.depth * s);
    return (road + scooter.place(const Offset(-73, -100)) * s, 40 * s, scooter.turned);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    builder: (context, _) {
      final now = _clock.value * _length;
      double part(num from, num to, [Curve curve = Curves.linear]) =>
          curve.transform(((now - from) / (to - from)).clamp(0.0, 1.0));

      final scene = widget.party.scene.currentContext?.findRenderObject();
      final (box, boxThick, boxTurn) = scene is RenderBox && scene.hasSize
          ? _boxIn(scene.localToGlobal(Offset.zero) & scene.size, widget.pal)
          : (_middle, _thick, 0.0);

      // How far each step has come: lifting off, flying, standing open, and the squeeze and the
      // jump around the burst.
      final lift = part(0, 420, const Cubic(0.3, 1.25, 0.45, 1));
      final fly = part(_burst + 120, 1720, Motion.travel);
      final open = part(140, 420, Motion.pop) - part(_shut - 90, _shut, Curves.easeIn);
      final squeeze = math.sin(math.pi * part(_shut, _burst));
      final jump = 1 + 0.16 * math.sin(math.pi * part(_burst, _burst + 220));

      final track = widget.from;
      final thick =
          lerpDouble(lerpDouble(track.height, _thick, lift), boxThick, fly)! *
          (1 - 0.07 * squeeze) *
          jump;
      final aspect = lerpDouble(lerpDouble(track.width / track.height, 2.3, lift), 1.5, fly)!;
      final at =
          Offset.lerp(Offset.lerp(track.center, _middle, lift), box, fly)! +
          Offset(0, -46 * math.sin(math.pi * fly));
      final wobble = 0.07 * math.sin(part(_shut + 20, _burst) * math.pi * 5);
      // It turns over once in the air, because on the scooter its other half is in front.
      final turn = wobble + (math.pi + boxTurn) * fly;
      final over = turn > math.pi / 2;

      return Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: widget.pal.bg.withValues(
                alpha: part(0, 200) * (1 - part(1640, _landed, Curves.easeInOut)),
              ),
            ),
          ),
          for (final (i, line) in widget.lines.indexed) _falling(i, line, part),
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: at,
              width: thick * aspect * 2,
              height: thick * aspect * 2,
            ),
            child: CustomPaint(
              painter: _CapsuleAt(
                // Upside down it is the same capsule the other way round, with the light
                // still coming from above.
                a: over ? widget.pal.accent : widget.pal.primary,
                b: over ? widget.pal.primary : widget.pal.accent,
                angle: over ? turn - math.pi : turn,
                aspect: aspect,
                thick: thick,
                split: math.max(0, open),
              ),
            ),
          ),
        ],
      );
    },
  );

  /// One thing that was ordered: it pops up above the capsule, waits a beat and drops in.
  Widget _falling(int i, OrderLine line, double Function(num, num, [Curve]) part) {
    final n = widget.lines.length;
    final spread = i - (n - 1) / 2;
    final up = part(170 + i * 45, 390 + i * 45, Motion.pop);
    final down = part(470 + i * 55, 690 + i * 55, Curves.easeIn);
    final from = _middle + Offset(spread * 62, -128 + 9 * spread * spread);
    final at = Offset.lerp(from, _middle + Offset(spread * 6, 6), down)!;
    const size = 62.0;
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: Opacity(
        opacity: up.clamp(0.0, 1.0) * (1 - part(660 + i * 55, 700 + i * 55)),
        child: Transform.rotate(
          angle: spread * 0.16 * (1 - down) + spread * 1.1 * down,
          child: Transform.scale(
            scale: math.max(0, up) * (1 - 0.45 * down),
            child: MedicineArt.line(line, size: size),
          ),
        ),
      ),
    );
  }
}

/// A capsule of a given thickness in the middle of its box, however far it is open.
class _CapsuleAt extends CustomPainter {
  const _CapsuleAt({
    required this.a,
    required this.b,
    required this.angle,
    required this.aspect,
    required this.thick,
    required this.split,
  });

  final Color a, b;
  final double angle, aspect, thick, split;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Size(thick * aspect * (1 + split * 0.42), thick);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(angle)
      ..translate(-box.width / 2, -box.height / 2);
    CapsulePainter(a: a, b: b, aspect: aspect, split: split, grains: split).paint(canvas, box);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CapsuleAt old) =>
      a != old.a ||
      b != old.b ||
      angle != old.angle ||
      aspect != old.aspect ||
      thick != old.thick ||
      split != old.split;
}
