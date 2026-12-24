import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';

/// How far and how long, for a glance down from the road: one half of the capsule each, in
/// letters that can be read in the sun.
class Glance extends StatelessWidget {
  const Glance({super.key, required this.km, required this.minutes});

  final double km;
  final int minutes;

  static const height = 84.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final [far, unit] = distanceLabel(km).split(' ');
    return Semantics(
      label: '${distanceLabel(km)} and $minutes min left',
      excludeSemantics: true,
      child: DecoratedBox(
        // White between the halves and the map, so it stands out from any street.
        decoration: ShapeDecoration(
          color: pal.surface,
          shape: const StadiumBorder(),
          shadows: pal.lift,
        ),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: ClipPath(
            clipper: const ShapeBorderClipper(shape: StadiumBorder()),
            child: SizedBox(
              height: height - 10,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: Row(
                  children: [
                    _Half(
                      color: pal.primary,
                      figure: Text(far, style: numberStyle(42, color: pal.onPrimary)),
                      unit: Text(unit, style: numberStyle(20, color: pal.onPrimary)),
                    ),
                    _Half(
                      color: pal.accent,
                      figure: RollingNumber(
                        value: minutes,
                        style: numberStyle(42, color: pal.onAccent),
                      ),
                      unit: Text('min', style: numberStyle(20, color: pal.onAccent)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Half extends StatelessWidget {
  const _Half({required this.color, required this.figure, required this.unit});

  final Color color;
  final Widget figure, unit;

  @override
  Widget build(BuildContext context) => Expanded(
    child: ColoredBox(
      color: color,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 6,
            children: [figure, unit],
          ),
        ),
      ),
    ),
  );
}
