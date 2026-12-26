import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../staff/pulse.dart';

/// Shows what a rider on the map is doing: what they carry, for whom, and the cash they hold.
Future<void> showRiderSheet(BuildContext context, String riderId) =>
    showAppSheet<void>(context, builder: (_) => _RiderSheet(riderId));

class _RiderSheet extends ConsumerWidget {
  const _RiderSheet(this.riderId);

  final String riderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rider = ref.row(Col.users, riderId);
    if (rider == null) {
      return const EmptyState(
        title: 'This rider is no longer here',
        body: 'Their account was closed.',
        art: Spot(SpotKind.team),
      );
    }
    final jobs = ref
        .watch(ridersOnDutyProvider)
        .where((duty) => duty.rider.id == riderId)
        .expand((duty) => duty.jobs)
        .toList();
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
                  const SizedBox(height: 2),
                  Text(_doing(info, jobs), style: context.text.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.l),
        if (jobs.isEmpty)
          Text(
            info?.online ?? false
                ? 'Nothing to deliver at the moment.'
                : 'They get no new orders until they go on duty again.',
            style: context.text.bodyMedium,
          )
        else
          PanelGroup(
            children: [
              for (final o in jobs)
                PanelRow(
                  icon: o.status.icon,
                  title: '${o.number}, ${o.customer.name}',
                  subtitle: _step(o),
                  value: o.cashToCollect.isPositive ? '${o.cashToCollect}' : null,
                  onTap: () => open(Paths.adminOrder(o.id)),
                ),
            ],
          ),
        if (cash.isPositive) ...[
          const SizedBox(height: Gap.m),
          Text('Holds $cash of the pharmacy in cash.', style: context.text.bodyMedium),
        ],
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: 'Call ${rider.firstName}',
          icon: Icons.call_rounded,
          celebrate: false,
          onPressed: () => Launch.call(context, rider.phone),
        ),
        const SizedBox(height: 10),
        CapsuleButton(
          label: 'Open their page',
          tone: ButtonTone.soft,
          onPressed: () => open(Paths.adminPerson(riderId)),
        ),
      ],
    );
  }

  static String _doing(RiderInfo? info, List<Order> jobs) => [
    if (jobs.isNotEmpty)
      'Has ${count(jobs.length, 'order')}'
    else
      info?.online ?? false ? 'Free' : 'Off duty',
    if (info != null) [info.vehicle.label, info.plate].where((w) => w.isNotEmpty).join(' '),
  ].join(', ');

  static String _step(Order o) => switch (o.status) {
    OrderStatus.accepted => 'Being packed',
    OrderStatus.packed => 'Ready to collect',
    OrderStatus.pickedUp => 'On the way',
    _ => 'At the door',
  };
}
