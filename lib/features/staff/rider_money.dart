import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/ledger.dart';
import 'large_text.dart';

// The sheets for the money between a rider and the shop: cash from the doors, and pay for trips.

/// Writes down that a rider has handed in the cash from the doors.
Future<void> takeCash(BuildContext context, AppUser rider) =>
    _settle(context, rider, LedgerKind.cash, title: 'Cash from ${rider.firstName}');

/// Writes down that a rider was paid for the trips.
Future<void> payOut(BuildContext context, AppUser rider) =>
    _settle(context, rider, LedgerKind.earning, title: 'Pay ${rider.firstName}');

Future<void> _settle(
  BuildContext context,
  AppUser rider,
  LedgerKind kind, {
  required String title,
}) => showAppSheet<void>(
  context,
  title: title,
  builder: (_) => _Settle(rider: rider, kind: kind),
);

class _Settle extends ConsumerStatefulWidget {
  const _Settle({required this.rider, required this.kind});

  final AppUser rider;
  final LedgerKind kind;

  @override
  ConsumerState<_Settle> createState() => _SettleState();
}

class _SettleState extends ConsumerState<_Settle> {
  final _form = GlobalKey<FormState>();

  /// Everything there is, which is nearly always what changes hands. It stays as it was
  /// counted when more comes in meanwhile.
  late Money? _amount = Money(ref.read(balanceOfProvider((widget.rider.id, widget.kind))));

  bool get _cash => widget.kind == LedgerKind.cash;

  /// The same amount goes out again on every try, so the shop's records recognise it and
  /// never count it twice.
  Future<void> _confirm() async {
    final api = ref.read(apiProvider), amount = _amount!, rider = widget.rider;
    await (_cash ? api.settleCash(rider.id, amount) : api.payRider(rider.id, amount));
    if (!mounted) return;
    Haptics.success();
    popIfOnTop(context);
    Toast.show(
      context,
      _cash ? '$amount received from ${rider.firstName}' : '${rider.firstName} was paid $amount',
      tone: Tone.good,
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.rider.firstName;
    final all = Money(ref.watch(balanceOfProvider((widget.rider.id, widget.kind))));
    final amount = _amount ?? Money.zero;
    final rest = all - amount;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _cash
                ? 'Count it together, then confirm it here. $name gets a message.'
                : 'Hand over the money, then confirm it here. $name gets a message.',
          ),
          const SizedBox(height: Gap.l),
          MoneyField(
            label: _cash ? 'Cash received' : 'Paid to $name',
            value: _amount,
            onChanged: (amount) => setState(() => _amount = amount),
            helper: rest.isZero
                ? _cash
                      ? 'That is all the cash $name has'
                      : 'That is everything the shop owes'
                : _cash
                ? '$rest stays with $name'
                : '$rest stays to be paid',
            validator: (amount) => amount == null || !amount.isPositive
                ? 'Enter an amount above zero.'
                : amount > all
                ? _cash
                      ? '$name is only holding $all.'
                      : '$name is only owed $all.'
                : null,
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: _cash ? 'Cash received' : 'Paid',
            trailing: amount.isPositive && !isLargeText(context) ? '$amount' : null,
            onPressed: () => checkForm(_form) ? _confirm() : null,
          ),
        ],
      ),
    );
  }
}

/// What a rider earned and handed in lately.
Future<void> showRiderMoney(BuildContext context, AppUser rider) =>
    showAppSheet<void>(context, title: rider.name, builder: (_) => _RiderMoney(rider.id));

class _RiderMoney extends ConsumerStatefulWidget {
  const _RiderMoney(this.riderId);

  final String riderId;

  @override
  ConsumerState<_RiderMoney> createState() => _RiderMoneyState();
}

class _RiderMoneyState extends ConsumerState<_RiderMoney> {
  LedgerKind _kind = LedgerKind.cash;

  /// Older ones are rarely asked for, and a sheet has to open at once.
  static const _most = 40;

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final e in ref.rows(Col.ledger))
        if (e.userId == widget.riderId && e.kind == _kind) e,
    ]..sort((a, b) => b.at.compareTo(a.at));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CapsuleTabs(
          options: const [Choice(LedgerKind.cash, 'Cash'), Choice(LedgerKind.earning, 'Earned')],
          value: _kind,
          onChanged: (kind) => setState(() => _kind = kind),
        ),
        const SizedBox(height: Gap.s),
        Swap(
          child: entries.isEmpty
              ? EmptyState(
                  key: ValueKey(_kind),
                  art: const Spot(SpotKind.wallet, size: 140),
                  title: 'Nothing yet',
                  body: _kind == LedgerKind.cash
                      ? 'Cash from the doors is written down here.'
                      : 'Trips and payments are written down here.',
                )
              : LedgerPanel(
                  key: ValueKey(_kind),
                  entries: entries.take(_most).toList(),
                  now: ref.watch(clockProvider)(),
                  orderPath: Paths.shopOrder,
                ),
        ),
        if (entries.length > _most) ...[
          const SizedBox(height: Gap.m),
          Text(
            'The latest $_most of ${entries.length}',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
        ],
      ],
    );
  }
}
