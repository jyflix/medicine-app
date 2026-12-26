import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/button_row.dart';
import '../../common/living_list.dart';
import '../../staff/people_views.dart';
import '../../staff/row_face.dart';
import '../../staff/section.dart';
import 'remembered.dart';

/// Lets somebody in who asked to join.
Future<void> approve(WidgetRef ref, AppUser person) async {
  await ref.read(apiProvider).setUserStatus(person.id, UserStatus.active);
  // They may have been put aside before.
  if (ref.context.mounted) ref.read(setAsideProvider.notifier).remove(person.id);
}

/// What somebody told about themselves, for the decision: "Scooter KA 01 HJ 4521".
String vehicleOf(RiderInfo rider) =>
    [rider.vehicle.label, if (rider.plate.isNotEmpty) rider.plate].join(' ');

/// People who asked to join, each with the decision right there. Those who were put aside
/// are one line at the end.
class AskingPanel extends ConsumerWidget {
  const AskingPanel({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asking = ref.watch(askingProvider), aside = ref.watch(setAsideProvider);
    final open = [...asking.where((u) => !aside.contains(u.id))];
    final later = asking.length - open.length;
    return Unfold(
      child: asking.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: Gap.l),
              child: Section(
                later == asking.length
                    ? 'Nobody else is waiting'
                    : '${count(open.length, 'person waits', 'people wait')} for your yes',
                child: Column(
                  children: [
                    LivingList(
                      items: open,
                      idOf: (u) => u.id,
                      builder: (context, u) => _Ask(u, now: now),
                    ),
                    if (later > 0)
                      PanelGroup(
                        children: [
                          PanelRow(
                            icon: Icons.inventory_2_outlined,
                            title: later == 1
                                ? '1 person is put aside'
                                : '$later people are put aside',
                            subtitle: 'They still cannot start.',
                            trailing: const Icon(Icons.expand_more_rounded),
                            onTap: ref.read(setAsideProvider.notifier).clear,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Ask extends ConsumerWidget {
  const _Ask(this.person, {required this.now});

  final AppUser person;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Panel(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 14),
      child: Column(
        children: [
          PanelRow(
            leading: rowFace(context, name: person.name, tint: person.tint),
            title: person.name,
            subtitle: [
              '${person.role.label}, asked ${midSentence(dayLabel(person.createdAt, now))}',
              if (person.rider case final rider?) vehicleOf(rider),
            ].join('\n'),
            onTap: () => context.push<void>(Paths.adminPerson(person.id)).ignore(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: ButtonRow(
              least: 236,
              buttons: [
                (
                  1,
                  CapsuleButton(
                    label: 'Not now',
                    tone: ButtonTone.soft,
                    onPressed: () => ref.read(setAsideProvider.notifier).add(person.id),
                  ),
                ),
                (
                  1,
                  CapsuleButton(
                    label: 'Approve',
                    onPressed: () async {
                      final overlay = Overlay.of(context, rootOverlay: true);
                      await approve(ref, person);
                      // The card is on its way out by now.
                      if (!overlay.mounted) return;
                      Toast.show(
                        overlay.context,
                        '${person.firstName} can start now',
                        tone: Tone.good,
                        on: overlay,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
