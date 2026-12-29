import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../common/open_hours.dart';

/// How the state of a prescription looks and reads on every care screen.
extension RxLook on Prescription {
  /// Approved, but too old to order on, or used up.
  bool isOver(DateTime now) => status == RxStatus.approved && !usableOn(now);

  Tone tone(DateTime now) => switch (status) {
    RxStatus.pending => Tone.warn,
    RxStatus.approved => isOver(now) ? Tone.plain : Tone.good,
    RxStatus.rejected => Tone.bad,
  };

  IconData icon(DateTime now) => switch (status) {
    RxStatus.pending => Icons.hourglass_top_rounded,
    RxStatus.approved when usedOn != null => Icons.done_all_rounded,
    RxStatus.approved => isOver(now) ? Icons.event_busy_rounded : Icons.verified_rounded,
    RxStatus.rejected => Icons.block_rounded,
  };

  String label(DateTime now) => usedOn != null
      ? 'Used'
      : isOver(now)
      ? 'Expired'
      : status.label;
}

/// How long the review of a prescription takes that was uploaded just now, or when it starts:
/// "Takes a few minutes", "Starts tomorrow at 8 am".
String reviewWhen(ShopSettings shop, DateTime now) => shop.openOn(now)
    ? 'Takes a few minutes'
    : switch (opensWhen(shop, now)) {
        null => 'Starts when we are open again',
        final moment => 'Starts $moment',
      };

/// The state of a prescription as a small label.
class RxTag extends StatelessWidget {
  const RxTag(this.rx, this.now, {super.key});

  final Prescription rx;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Tag(rx.label(now), tone: rx.tone(now), icon: rx.icon(now));
}

/// The first page of a prescription, small, with a second sheet behind it when there are more.
class RxThumb extends StatelessWidget {
  const RxThumb(this.rx, {super.key, this.width = 42});

  final Prescription rx;
  final double width;

  @override
  Widget build(BuildContext context) {
    final height = width * 4 / 3, more = rx.photos.length > 1;
    return ExcludeSemantics(
      child: SizedBox(
        width: width + 4,
        height: height + 2,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (more)
              Positioned(
                left: 6,
                top: 1,
                child: Transform.rotate(
                  angle: 0.1,
                  child: Container(
                    width: width,
                    height: height,
                    decoration: BoxDecoration(
                      color: context.pal.sunken,
                      border: Border.all(color: context.pal.line),
                      borderRadius: BorderRadius.circular(width * 0.2),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: more ? 0 : 2,
              top: 1,
              child: rx.photos.isEmpty
                  ? Container(
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        color: context.pal.soft,
                        borderRadius: BorderRadius.circular(width * 0.2),
                      ),
                      child: Icon(Icons.description_outlined, color: context.pal.onSoft),
                    )
                  : StoredPhoto(rx.photos.first, width: width, height: height, radius: width * 0.2),
            ),
          ],
        ),
      ),
    );
  }
}
