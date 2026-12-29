import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/ledger.dart';

/// The cash a rider collected and the pay they earned lately, with every payment.
Future<void> showRiderMoney(BuildContext context, AppUser rider) => showAppSheet<void>(
  context,
  title: 'Payments',
  // The rows bring their own margin, and stand below the title with it.
  padding: const EdgeInsets.symmetric(horizontal: _RiderMoney.edge),
  builder: (_) => _RiderMoney(rider),
);

/// Who a sheet about money is about.
class RiderHead extends StatelessWidget {
  const RiderHead(this.rider, {super.key});

  final AppUser rider;

  @override
  Widget build(BuildContext context) {
    final about = rider.rider;
    final wheels = [?about?.vehicle.label, ?about?.plate].where((w) => w.isNotEmpty).join(', ');
    return Row(
      spacing: 14,
      children: [
        ExcludeSemantics(
          child: Avatar(name: rider.name, tint: rider.tint, size: 48),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rider.name, style: context.text.titleLarge),
              if (wheels.isNotEmpty) Text(wheels, style: context.text.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _RiderMoney extends ConsumerStatefulWidget {
  const _RiderMoney(this.rider);

  final AppUser rider;

  static const edge = 2.0;

  @override
  ConsumerState<_RiderMoney> createState() => _RiderMoneyState();
}

class _RiderMoneyState extends ConsumerState<_RiderMoney> {
  LedgerKind _kind = LedgerKind.cash;

  /// Older ones are rarely asked for, and a sheet has to open at once.
  static const _most = 40;

  /// The [entry] in the words of the shop. The rider reads others for the same payment.
  static LedgerEntry _forShop(LedgerEntry entry) => entry.amount >= 0
      ? entry
      : LedgerEntry.fromJson({
          ...entry.toJson(),
          'title': entry.kind == LedgerKind.cash
              ? 'Cash received'
              : entry.paidBy == PayMethod.upi
              ? 'Paid by UPI'
              : 'Paid in cash',
        });

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final e in ref.rows(Col.ledger))
        if (e.userId == widget.rider.id && e.kind == _kind) e,
    ]..sort((a, b) => b.at.compareTo(a.at));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.page - _RiderMoney.edge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Gap.l,
            children: [
              RiderHead(widget.rider),
              CapsuleTabs(
                options: const [Choice(LedgerKind.cash, 'Cash'), Choice(LedgerKind.earning, 'Pay')],
                value: _kind,
                onChanged: (kind) => setState(() => _kind = kind),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.s),
        Swap(
          child: entries.isEmpty
              ? EmptyState(
                  key: ValueKey(_kind),
                  art: const Spot(SpotKind.wallet, size: 140),
                  title: 'No payments yet',
                )
              : LedgerPanel(
                  key: ValueKey(_kind),
                  entries: [...entries.take(_most).map(_forShop)],
                  now: ref.watch(clockProvider)(),
                  orderPath: Paths.shopOrder,
                ),
        ),
        if (entries.length > _most) ...[
          const SizedBox(height: Gap.m),
          Text(
            'Latest $_most of ${entries.length}',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
        ],
      ],
    );
  }
}
