import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/kit.dart';
import '../common/doses.dart';
import '../common/every_minute.dart';
import 'new_prescription_screen.dart';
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
              label: 'Add a prescription',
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
                  body:
                      'Send a photo of one. The pharmacist checks it and puts the medicines in a '
                      'basket for you.',
                  action: 'Add a prescription',
                  onAction: () => addPrescription(context),
                ),
              ),
            ]
          : [
              PageSliver(
                child: EveryMinute<DateTime>(
                  read: minuteOf,
                  builder: (context, now) => SliverLayoutBuilder(
                    builder: (context, box) {
                      final wide = box.crossAxisExtent;
                      final least = MediaQuery.textScalerOf(context).scale(136);
                      final across = math.max(1, math.min((wide / 230).ceil(), wide ~/ least));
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

class _Paper extends StatelessWidget {
  const _Paper(this.rx, this.now, {super.key});

  final Prescription rx;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, over = rx.isOver(now);
    return Pressable(
      onTap: () => context.push<void>(Paths.customerPrescription(rx.id)).ignore(),
      label:
          'Prescription for ${rx.patientName}'
          '${rx.doctorName.isEmpty ? '' : ' from ${rx.doctorName}'}, '
          '${rx.label(now)}, ${rx.about(now)}',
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
            child: Opacity(
              opacity: over ? 0.55 : 1,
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
          ),
          const SizedBox(height: 12),
          RxTag(rx, now),
          const SizedBox(height: 7),
          Text(
            rx.patientName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleMedium,
          ),
          Text(
            [
              if (rx.doctorName.isNotEmpty) rx.doctorName,
              if (rx.status != RxStatus.rejected) rx.about(now),
            ].join('\n'),
            style: context.text.bodySmall,
          ),
        ],
      ),
    );
  }
}
