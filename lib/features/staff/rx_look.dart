import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';

/// How a prescription looks and reads to the people who check it.
extension RxWords on Prescription {
  /// Approved, but no new order can go on it.
  bool isOver(DateTime now) => status == RxStatus.approved && !usableOn(now);

  /// "Dr. S. Mehta", however it was typed.
  String get doctor => doctorName.trim().isEmpty ? 'No doctor named' : doctorName.trim();

  /// "Sent by Ananya Rao", when somebody else sent it than the patient.
  String? get sender {
    final from = customerName.trim();
    return from.isEmpty || from.toLowerCase() == patientName.trim().toLowerCase()
        ? null
        : 'Sent by $from';
  }

  String stateLabel(DateTime now) => switch (status) {
    RxStatus.pending => 'To check',
    RxStatus.approved when usedOn != null => 'Used on $usedOn',
    RxStatus.approved => isOver(now) ? 'Expired' : 'Approved',
    RxStatus.rejected => 'Not accepted',
  };

  /// Who decided, and until when it can be used.
  String story(DateTime now) => switch (status) {
    RxStatus.pending => 'Sent ${midSentence(agoLabel(createdAt, now))}',
    RxStatus.approved => [
      if (reviewedBy case final by? when by.isNotEmpty) 'Checked by ${by.split(' ').first}',
      if (onceOnly) 'good for one order',
      if (validUntil case final until? when usedOn == null)
        '${expiredOn(now) ? 'was valid' : 'valid'} until ${dateLabel(until, now)}',
    ].join(', '),
    RxStatus.rejected => reviewNote.isEmpty ? 'Not accepted' : reviewNote,
  };
}

/// The state of a prescription as a small label.
class RxTag extends StatelessWidget {
  const RxTag(this.rx, this.now, {super.key});

  final Prescription rx;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = switch (rx.status) {
      RxStatus.pending => (Tone.warn, Icons.hourglass_top_rounded),
      RxStatus.approved when rx.usedOn != null => (Tone.plain, Icons.done_all_rounded),
      RxStatus.approved when rx.isOver(now) => (Tone.plain, Icons.event_busy_rounded),
      RxStatus.approved => (Tone.good, Icons.verified_rounded),
      RxStatus.rejected => (Tone.bad, Icons.block_rounded),
    };
    return Tag(rx.stateLabel(now), tone: tone, icon: icon);
  }
}

/// The first page of a prescription, small. A second sheet peeks out behind it when there
/// are more.
class RxThumb extends StatelessWidget {
  const RxThumb(this.rx, {super.key, this.width = 44});

  final Prescription rx;
  final double width;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final size = Size(width, width * 4 / 3), radius = width * 0.18;
    Widget sheet(Color color, [Widget? child]) => DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: pal.line),
      ),
      child: SizedBox.fromSize(size: size, child: child),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: size.width + 5,
        height: size.height + 2,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (rx.photos.length > 1)
              Positioned(
                left: 5,
                top: 1,
                child: Transform.rotate(angle: 0.09, child: sheet(pal.sunken)),
              ),
            Positioned(
              left: rx.photos.length > 1 ? 0 : 2,
              top: 1,
              child: rx.photos.isEmpty
                  ? sheet(pal.soft, Icon(Icons.description_outlined, color: pal.onSoft))
                  : StoredPhoto(
                      rx.photos.first,
                      width: size.width,
                      height: size.height,
                      radius: radius,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
