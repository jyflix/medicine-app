import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// The street at the top of the rider's home, which shows how their day is going.
///
/// Off duty the scooter stands there in a street without colour. Going online the rider hops
/// on, the headlight catches, and its light runs down the street and brings it to life. Going
/// offline the scooter rolls to a stop on its stand and the light shrinks back into the lamp.
class RiderStreet extends StatefulWidget {
  const RiderStreet({
    super.key,
    required this.online,
    required this.busy,
    required this.height,
    required this.label,
  });

  final bool online;

  /// On a job, so in a hurry.
  final bool busy;
  final double height;

  /// What a screen reader says.
  final String label;

  @override
  State<RiderStreet> createState() => _RiderStreetState();
}

class _RiderStreetState extends State<RiderStreet> with SingleTickerProviderStateMixin {
  late final _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
    reverseDuration: Motion.scene,
    value: widget.online ? 1 : 0,
  );
  late bool _seated = widget.online;
  Timer? _getOff;

  @override
  void didUpdateWidget(RiderStreet old) {
    super.didUpdateWidget(old);
    if (old.online == widget.online) return;
    _getOff?.cancel();
    if (Motion.reduced(context)) {
      _seated = widget.online;
      _light.value = widget.online ? 1 : 0;
    } else if (widget.online) {
      _seated = true;
      _light.forward();
    } else {
      _light.reverse();
      // Nobody gets off before it has come to a stop.
      _getOff = Timer(const Duration(milliseconds: 1900), () => setState(() => _seated = false));
    }
  }

  @override
  void dispose() {
    _getOff?.cancel();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RideScene(
    height: widget.height,
    speed: !widget.online
        ? 0
        : widget.busy
        ? 2
        : 1,
    rider: _seated,
    light: widget.online,
    label: widget.label,
    foreground: CustomPaint(
      painter: _Dawn(light: _light, pal: context.pal),
      child: const SizedBox.expand(),
    ),
  );
}

/// Takes the colour out of the street, except where the headlight has been.
class _Dawn extends CustomPainter {
  _Dawn({required this.light, required this.pal}) : super(repaint: light);

  final Animation<double> light;
  final Pal pal;

  /// The lamp in scooter units, from the ground below the scooter.
  static const _lamp = Offset(42.6, -94.5);

  static final _reach = CurveTween(curve: const Interval(0.14, 1, curve: Curves.easeInOutSine));

  /// A bulb that catches at the second try.
  static double _bulb(double t) => switch (t) {
    < 0.04 => t / 0.04,
    < 0.09 => 1 - 0.85 * (t - 0.04) / 0.05,
    < 0.15 => 0.15 + 0.85 * (t - 0.09) / 0.06,
    _ => 1,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final t = light.value;
    final s = math.min(size.height / 240, size.width / 300);
    final lamp = Offset(size.width * 0.42, size.height - Street.depth * s) + _lamp * s;
    if (t < 1) _veil(canvas, size, lamp, _reach.transform(t));
    if (t > 0) _glow(canvas, lamp, s, t);
  }

  void _veil(Canvas canvas, Size size, Offset lamp, double reach) {
    final all = Offset.zero & size;
    final far = Offset(math.max(lamp.dx, size.width - lamp.dx), lamp.dy).distance;
    final edge = reach * (far + 90);
    // Light has a soft edge, but not before there is any.
    final inner = math.max(0.0, 1 - 90 / math.max(edge, 1));
    Paint through(Color color) => Paint()
      ..shader = ui.Gradient.radial(
        lamp,
        math.max(edge, 0.1),
        [color.withValues(alpha: 0), color.withValues(alpha: 0), color],
        [0, inner, 1],
      );
    canvas
      ..drawRect(all, through(const Color(0xFF808080))..blendMode = BlendMode.saturation)
      ..drawRect(all, through(pal.bg.withValues(alpha: pal.isDark ? 0.45 : 0.4)));
  }

  void _glow(Canvas canvas, Offset lamp, double s, double t) {
    // Dazzling at first, then the eye gets used to it.
    final flash = 1 - Curves.easeOut.transform(((t - 0.15) / 0.6).clamp(0, 1));
    final color = Color.lerp(pal.accent, Colors.white, 0.75)!;
    final strength = _bulb(t) * (0.5 + 0.5 * flash);
    final radius = (17 + 62 * flash) * s;
    canvas.drawCircle(
      lamp,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          lamp,
          radius,
          [
            color.withValues(alpha: strength),
            color.withValues(alpha: 0.45 * strength),
            color.withValues(alpha: 0),
          ],
          const [0, 0.3, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_Dawn old) => pal != old.pal || light != old.light;
}
