import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/layout.dart';

/// How a prescription looks and reads to the people who check it.
extension RxWords on Prescription {
  /// Approved, but no new order can go on it.
  bool isOver(DateTime now) => status == RxStatus.approved && !usableOn(now);

  /// "Dr. S. Mehta", however it was typed.
  String get doctor => doctorName.trim().isEmpty ? 'No doctor name' : doctorName.trim();

  /// "From Ananya", when somebody else sent it than the patient.
  String? get sender {
    final from = customerName.trim();
    return from.isEmpty || from.toLowerCase() == patientName.trim().toLowerCase()
        ? null
        : 'From ${givenNameOf(from)}';
  }

  String stateLabel(DateTime now) => switch (status) {
    RxStatus.pending => 'Under review',
    RxStatus.approved when usedOn != null => 'Used for $usedOn',
    RxStatus.approved => isOver(now) ? 'Expired' : 'Approved',
    RxStatus.rejected => 'Rejected',
  };

  /// The colour and the icon that say the same as [stateLabel].
  (Tone, IconData) look(DateTime now) => switch (status) {
    RxStatus.pending => (Tone.warn, Icons.hourglass_top_rounded),
    RxStatus.approved when usedOn != null => (Tone.plain, Icons.done_all_rounded),
    RxStatus.approved when isOver(now) => (Tone.plain, Icons.event_busy_rounded),
    RxStatus.approved => (Tone.good, Icons.verified_rounded),
    RxStatus.rejected => (Tone.bad, Icons.close_rounded),
  };

  /// How long an approved one is good for: "Valid till 1 Aug", or the order it was used for. Null
  /// for any other.
  String? validity(DateTime now) => switch ((usedOn, validUntil)) {
    _ when status != RxStatus.approved => null,
    (final number?, _) => 'Used for $number',
    (_, final until?) when expiredOn(now) => 'Expired on ${dateLabel(until, now)}',
    (_, final until?) when !onceOnly => 'Valid till ${dateLabel(until, now)}',
    _ => 'Valid for one order',
  };
}

/// The state of a prescription as a small label.
class RxTag extends StatelessWidget {
  const RxTag(this.rx, this.now, {super.key});

  final Prescription rx;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = rx.look(now);
    return Tag(rx.stateLabel(now), tone: tone, icon: icon);
  }
}

/// One fact about a prescription or a sale, with a small icon in front of it.
class RxFact extends StatelessWidget {
  const RxFact(this.icon, this.words, {super.key, this.missing = false});

  final IconData icon;
  final String words;

  /// Nobody wrote it down. That should be noticed, but it is no alarm.
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Row(
      children: [
        Icon(icon, size: 20, color: missing ? pal.warn : pal.muted),
        const SizedBox(width: Gap.m),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final style = context.text.bodyMedium!.copyWith(color: missing ? pal.warn : pal.ink);
              return Text(tied(context, words, style, box.maxWidth), style: style);
            },
          ),
        ),
      ],
    );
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
