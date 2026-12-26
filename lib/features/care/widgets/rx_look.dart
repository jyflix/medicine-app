import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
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

  String label(DateTime now) => switch (usedOn) {
    final order? => 'Used on $order',
    null => isOver(now) ? 'Expired' : status.label,
  };

  /// "Valid until 8 Aug", "Sent yesterday".
  String about(DateTime now) => switch (status) {
    RxStatus.pending => 'Sent ${midSentence(agoLabel(createdAt, now))}',
    RxStatus.approved => switch (validUntil) {
      _ when usedOn != null => 'It was good for one order',
      null => 'Ready to order from',
      final until when isOver(now) => 'Was valid until ${dateLabel(until, now)}',
      final until => 'Valid until ${dateLabel(until, now)}',
    },
    RxStatus.rejected => 'Open it to see why',
  };
}

/// When somebody looks at a prescription that was sent just now.
String checkedWhen(ShopSettings shop, DateTime now) => shop.openOn(now)
    ? 'This takes a few minutes. We tell you when it is done.'
    : lookedAtWhen(shop, now);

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
