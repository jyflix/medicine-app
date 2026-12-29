import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A place on a trip, and the one thing to know about it.
typedef Stop = ({String place, String more});

/// Where a trip starts and where it ends, one below the other with a dotted road between them.
/// Both have the colours of their pins on the map.
class TripStops extends StatelessWidget {
  const TripStops({super.key, this.from, required this.to, this.end});

  /// The pharmacy. Null where there is only room for the end of the trip.
  final Stop? from;
  final Stop to;

  /// Stands beside [to].
  final Widget? end;

  /// How large the circles in front are.
  static const _well = 40.0;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (from case final from?) ...[
          _Line(from, icon: Icons.local_pharmacy_rounded, color: pal.primary, ink: pal.onPrimary),
          Padding(
            padding: const EdgeInsets.only(left: _well / 2),
            child: CustomPaint(size: const Size(0, 18), painter: _Dots(pal.muted)),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: _Line(to, icon: Icons.home_rounded, color: pal.accent, ink: pal.onAccent),
            ),
            if (end case final end?) ...[const SizedBox(width: Gap.m), end],
          ],
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.stop, {required this.icon, required this.color, required this.ink});

  final Stop stop;
  final IconData icon;
  final Color color, ink;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        IconWell(icon, size: TripStops._well, color: color, ink: ink),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WholeWords(child: Text(stop.place, style: context.text.titleMedium)),
              Text(stop.more, style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Three dots, one below the other.
class _Dots extends CustomPainter {
  const _Dots(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (final y in const [0.22, 0.5, 0.78]) {
      canvas.drawCircle(
        Offset(0, size.height * y),
        1.5,
        Paint()..color = color.withValues(alpha: 0.6),
      );
    }
  }

  @override
  bool shouldRepaint(_Dots old) => color != old.color;
}
