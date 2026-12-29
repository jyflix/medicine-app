import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/pulse.dart';

/// Lists everybody on duty, and goes on to the one who was tapped.
Future<void> showRidersSheet(BuildContext context) async {
  final id = await showAppSheet<String>(context, title: 'Riders', builder: (_) => const _Riders());
  if (id != null && context.mounted) await showRiderSheet(context, id);
}

/// Shows what a rider is doing: what they carry, for whom, and the cash they hold.
Future<void> showRiderSheet(BuildContext context, String riderId) =>
    showAppSheet<void>(context, builder: (_) => _RiderSheet(riderId));

/// "2 orders", "Free" or "Off duty".
String _doing(RiderOnDuty duty) => duty.jobs.isNotEmpty
    ? count(duty.jobs.length, 'order')
    : duty.rider.rider?.online ?? false
    ? 'Free'
    : 'Off duty';

class _Riders extends ConsumerWidget {
  const _Riders();

  @override
  Widget build(BuildContext context, WidgetRef ref) => PanelGroup(
    children: [
      for (final duty in ref.watch(ridersOnDutyProvider))
        PanelRow(
          key: ValueKey(duty.rider.id),
          leading: Avatar(
            name: duty.rider.name,
            tint: duty.rider.tint,
            online: duty.rider.rider?.online,
          ),
          title: duty.rider.name,
          value: _doing(duty),
          onTap: () => Navigator.pop(context, duty.rider.id),
        ),
    ],
  );
}

class _RiderSheet extends ConsumerWidget {
  const _RiderSheet(this.riderId);

  final String riderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rider = ref.row(Col.users, riderId);
    if (rider == null) {
      return const EmptyState(title: 'Account closed', art: Spot(SpotKind.team));
    }
    final duty =
        ref.watch(ridersOnDutyProvider).where((duty) => duty.rider.id == riderId).firstOrNull ??
        (rider: rider, jobs: const <Order>[]);
    final cash = Money(ref.watch(balanceOfProvider((riderId, LedgerKind.cash))));
    final info = rider.rider;
    void open(String path) {
      Navigator.pop(context);
      context.push<void>(path).ignore();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: Avatar(name: rider.name, tint: rider.tint, size: 60, online: info?.online),
            ),
            const SizedBox(width: Gap.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rider.name, style: context.text.headlineSmall),
                  const SizedBox(height: Gap.xs),
                  Tag(
                    _doing(duty),
                    tone: duty.jobs.isNotEmpty
                        ? null
                        : info?.online ?? false
                        ? Tone.good
                        : Tone.plain,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.xl),
        if (duty.jobs.isNotEmpty || cash.isPositive) ...[
          PanelGroup(
            children: [
              for (final o in duty.jobs)
                PanelRow(
                  icon: o.status.icon,
                  title: o.customer.name,
                  value: _step(o),
                  onTap: () => open(Paths.adminOrder(o.id)),
                ),
              if (cash.isPositive)
                PanelRow(icon: Icons.payments_rounded, title: 'To collect', value: '$cash'),
            ],
          ),
          const SizedBox(height: Gap.xl),
        ],
        CapsuleButton(
          label: 'Call ${rider.firstName}',
          icon: Icons.call_rounded,
          celebrate: false,
          onPressed: () => Launch.call(context, rider.phone),
        ),
        const SizedBox(height: Gap.m),
        CapsuleButton(
          label: 'View profile',
          tone: ButtonTone.soft,
          onPressed: () => open(Paths.adminPerson(riderId)),
        ),
      ],
    );
  }

  static String _step(Order o) => switch (o.status) {
    OrderStatus.accepted => 'Packing',
    OrderStatus.packed => 'Ready',
    OrderStatus.pickedUp => 'On the way',
    _ => 'At the door',
  };
}
