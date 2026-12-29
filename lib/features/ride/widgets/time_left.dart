import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../rides.dart';

/// How long an offer stays: a ring that empties, and the seconds beside it.
class TimeLeft extends StatelessWidget {
  const TimeLeft({
    super.key,
    required this.until,
    required this.clock,
    required this.onDone,
    this.onMap = false,
  });

  final DateTime until;
  final DateTime Function() clock;
  final VoidCallback onDone;

  /// Whether it floats over a map. On a card it only has a quiet ground.
  final bool onMap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: onMap ? MapTones.of(pal).tag : pal.sunken,
        shape: const StadiumBorder(),
        shadows: onMap ? pal.lift : null,
      ),
      child: SizedBox(
        height: LiveMap.cornerSize.height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 13, 0),
          // Any larger and it would not fit into the corner of a map.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.4,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CountdownRing(
                  endsAt: until,
                  total: OfferBoard.stay,
                  clock: clock,
                  size: 20,
                  onDone: onDone,
                  child: const SizedBox(),
                ),
                const SizedBox(width: 7),
                Countdown(
                  endsAt: until,
                  clock: clock,
                  style: numberStyle(16, color: pal.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
