import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import '../common/one_line.dart';
import 'new_prescription_screen.dart';
import 'widgets/letters.dart';
import 'widgets/rx_look.dart';

/// Every prescription as the sheet of paper it is, because that is what people recognise.
class PrescriptionsScreen extends ConsumerWidget {
  const PrescriptionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final papers = ref.watch(papersProvider);
    return AppPage(
      title: 'Prescriptions',
      bottom: papers.isEmpty
          ? null
          : CapsuleButton(
              label: 'Upload prescription',
              icon: Icons.add_a_photo_outlined,
              onPressed: () => addPrescription(context),
            ),
      slivers: papers.isEmpty
          ? [
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  art: const Spot(SpotKind.prescription, size: 190),
                  title: 'No prescriptions yet',
                  body: 'Upload a photo to order medicines',
                  action: 'Upload prescription',
                  onAction: () => addPrescription(context),
                ),
              ),
            ]
          : [
              PageSliver(
                child: EveryMinute<DateTime>(
                  read: minuteOf,
                  builder: (context, now) => SliverWidthBuilder(
                    builder: (context, wide) {
                      final across = context.largeLetters ? 1 : math.max(2, (wide / 230).ceil());
                      return SliverList.builder(
                        itemCount: (papers.length / across).ceil(),
                        itemBuilder: (context, row) => Padding(
                          padding: const EdgeInsets.only(bottom: Gap.xl),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: Gap.l,
                            children: [
                              for (var i = row * across; i < (row + 1) * across; i++)
                                Expanded(
                                  child: i < papers.length
                                      ? Arrive(
                                          index: i,
                                          child: _Paper(
                                            papers[i],
                                            now,
                                            key: ValueKey(papers[i].id),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
    );
  }
}

/// A prescription as a sheet of paper with its state on it, and below it whose it is.
class _Paper extends StatelessWidget {
  const _Paper(this.rx, this.now, {super.key});

  final Prescription rx;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, doctor = rx.doctorName;
    return Pressable(
      onTap: () => context.push<void>(Paths.customerPrescription(rx.id)).ignore(),
      label: [
        'Prescription for ${rx.patientName}',
        if (doctor.isNotEmpty) doctor,
        rx.label(now),
      ].join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 230),
            decoration: BoxDecoration(
              borderRadius: Corner.medium,
              boxShadow: [
                BoxShadow(
                  color: pal.shadow.withValues(alpha: 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Stack(
              children: [
                Opacity(
                  opacity: rx.isOver(now) ? 0.55 : 1,
                  child: rx.photos.isEmpty
                      ? AspectRatio(
                          aspectRatio: 3 / 4,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: pal.soft, borderRadius: Corner.medium),
                            child: Icon(Icons.description_outlined, size: 44, color: pal.onSoft),
                          ),
                        )
                      : StoredPhoto(rx.photos.first, radius: Corner.m),
                ),
                Positioned(
                  left: Gap.s,
                  right: Gap.s,
                  bottom: Gap.s,
                  child: Align(alignment: Alignment.centerLeft, child: RxTag(rx, now)),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.m),
          OneLine(rx.patientName, style: context.text.titleMedium!),
          OneLine(
            doctor.isEmpty ? dayLabel(rx.createdAt, now) : doctor,
            style: context.text.bodySmall!,
          ),
        ],
      ),
    );
  }
}
