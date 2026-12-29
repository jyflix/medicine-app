import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'job_stage.dart';

// What sits on the upper edge of the sheet, for a glance down from the road.

/// How far and how long: one half of a capsule each, in letters that can be read in the sun.
class Glance extends StatelessWidget {
  const Glance({super.key, required this.km, required this.minutes});

  final double km;
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final [far, unit] = distanceLabel(km).split(' ');
    return Semantics(
      label: '${distanceLabel(km)} and $minutes min left',
      excludeSemantics: true,
      child: _Ring(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Half(
              color: pal.primary,
              figure: Text(far, style: numberStyle(24, color: pal.onPrimary)),
              unit: Text(unit, style: numberStyle(16, color: pal.onPrimary)),
            ),
            _Half(
              color: pal.accent,
              figure: RollingNumber(
                value: minutes,
                style: numberStyle(24, color: pal.onAccent),
              ),
              unit: Text('min', style: numberStyle(16, color: pal.onAccent)),
            ),
          ],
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
  Widget build(BuildContext context) => ColoredBox(
    color: color,
    child: SizedBox(
      width: 104 * context.letters.clamp(1, 1.3),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 5,
            children: [figure, unit],
          ),
        ),
      ),
    ),
  );
}

/// How something stands, in a few words: whether the bag is ready to be picked up.
class GlanceWords extends StatelessWidget {
  const GlanceWords(this.words, {super.key, required this.icon, this.good = false});

  final String words;
  final IconData icon;

  /// Whether the rider can go on because of it.
  final bool good;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, ink = good ? pal.onAccent : pal.onPrimary;
    return _Ring(
      child: ColoredBox(
        color: good ? pal.accent : pal.primary,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 20, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 24, color: ink),
              const SizedBox(width: Gap.s),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(words, style: context.text.titleMedium!.copyWith(color: ink)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// White between a capsule and the map, so that it stands out from any street.
class _Ring extends StatelessWidget {
  const _Ring({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.pal.surface,
      shape: const StadiumBorder(),
      shadows: context.pal.lift,
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: StadiumBorder()),
        child: SizedBox(height: JobStage.edgeHeight - 8, child: child),
      ),
    ),
  );
}
