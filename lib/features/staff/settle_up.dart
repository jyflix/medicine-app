import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../common/order_parts.dart' show PayMethodWords;
import 'money_halves.dart';
import 'rider_money.dart' show RiderHead;

/// Settles the money between the shop and [rider]: the cash from the doors against the pay for
/// the trips, so that only the difference changes hands. Or only one of the two, all of it or a
/// part.
Future<void> settleUp(BuildContext context, AppUser rider) =>
    showAppSheet<void>(context, title: 'Settle up', builder: (_) => _SettleUp(rider));

class _SettleUp extends ConsumerStatefulWidget {
  const _SettleUp(this.rider);

  final AppUser rider;

  @override
  ConsumerState<_SettleUp> createState() => _SettleUpState();
}

class _SettleUpState extends ConsumerState<_SettleUp> {
  /// What to settle. Null is both.
  LedgerKind? _only;
  PayMethod _by = PayMethod.cash;

  /// What was between them before it was settled. It stays on show while the sheet leaves, when
  /// both may be zero already.
  ({Money cash, Money pay})? _before;

  Money _balance(LedgerKind kind) => Money(ref.watch(balanceOfProvider((widget.rider.id, kind))));

  /// Does the [work], says [done] and closes the sheet.
  Future<void> _settle(Future<void> Function(Rpc api) work, String done) async {
    final id = widget.rider.id;
    Money now(LedgerKind kind) => Money(ref.read(balanceOfProvider((id, kind))));
    setState(() => _before = (cash: now(LedgerKind.cash), pay: now(LedgerKind.earning)));
    try {
      await work(ref.read(apiProvider));
    } catch (_) {
      // More came in meanwhile, or the shop did not answer. The current sums count again.
      if (mounted) setState(() => _before = null);
      rethrow;
    }
    if (!mounted) return;
    Haptics.success();
    popIfOnTop(context);
    Toast.show(context, done, tone: Tone.good);
  }

  @override
  Widget build(BuildContext context) {
    final rider = widget.rider;
    final (:cash, :pay) =
        _before ?? (cash: _balance(LedgerKind.cash), pay: _balance(LedgerKind.earning));
    final both = cash.isPositive && pay.isPositive;
    final only = both ? _only : (pay.isPositive ? LedgerKind.earning : LedgerKind.cash);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RiderHead(rider),
        const SizedBox(height: Gap.l),
        MoneyHalves(cash: cash, pay: pay, only: only),
        if (both)
          _Choices(
            title: 'Settle',
            options: const [
              Choice(null, 'All'),
              Choice(LedgerKind.cash, 'Cash only'),
              Choice(LedgerKind.earning, 'Pay only'),
            ],
            value: _only,
            onChanged: (only) => setState(() => _only = only),
          ),
        Unfold(
          child: !pay.isPositive || only == LedgerKind.cash
              ? null
              : _Choices(
                  key: const ValueKey('by'),
                  title: 'Pay by',
                  options: [
                    for (final way in const [PayMethod.cash, PayMethod.upi])
                      Choice(way, way.label, icon: way.icon),
                  ],
                  value: _by,
                  onChanged: (by) => setState(() => _by = by),
                ),
        ),
        const SizedBox(height: Gap.xl),
        if (only == null)
          _Both(
            cash: cash,
            pay: pay,
            by: _by,
            onSettle: () => _settle(
              (api) => api.settleRider(rider.id, cash: cash, pay: pay, by: _by),
              'Settled with ${rider.firstName}',
            ),
          )
        else
          _OneSide(
            key: ValueKey(only),
            all: only == LedgerKind.cash ? cash : pay,
            kind: only,
            name: rider.firstName,
            onSettle: (amount) => only == LedgerKind.cash
                ? _settle((api) => api.settleCash(rider.id, amount), '$amount collected')
                : _settle((api) => api.payRider(rider.id, amount, by: _by), '$amount paid'),
          ),
      ],
    );
  }
}

/// A question with its answers as chips.
class _Choices<T> extends StatelessWidget {
  const _Choices({
    super.key,
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final List<Choice<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.xs,
      children: [
        Text(title, style: context.text.titleSmall!.copyWith(color: context.pal.muted)),
        ChoiceChips(options: options, value: value, wraps: true, onChanged: onChanged),
      ],
    ),
  );
}

/// Settles everything. In cash only the difference changes hands, by UPI both sums move.
class _Both extends StatelessWidget {
  const _Both({required this.cash, required this.pay, required this.by, required this.onSettle});

  final Money cash, pay;
  final PayMethod by;
  final Future<void> Function() onSettle;

  /// Where the sum on the button comes from.
  String get _sum => cash == pay
      ? 'Cash and pay are equal'
      : cash > pay
      ? '$cash cash minus $pay pay'
      : '$pay pay minus $cash cash';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Unfold(
        child: by == PayMethod.upi
            ? null
            : Container(
                key: const ValueKey('difference'),
                width: double.infinity,
                padding: const EdgeInsets.only(bottom: Gap.m),
                child: Text(_sum, textAlign: TextAlign.center, style: context.text.bodySmall),
              ),
      ),
      CapsuleButton(
        label: settleWords(cash: cash, pay: pay, by: by),
        onPressed: onSettle,
      ),
    ],
  );
}

/// Settles the cash or the pay, all of it or a part.
class _OneSide extends StatefulWidget {
  const _OneSide({
    super.key,
    required this.all,
    required this.kind,
    required this.name,
    required this.onSettle,
  });

  /// What there is of it now.
  final Money all;
  final LedgerKind kind;

  /// Of the rider.
  final String name;
  final Future<void> Function(Money amount) onSettle;

  @override
  State<_OneSide> createState() => _OneSideState();
}

class _OneSideState extends State<_OneSide> {
  final _form = GlobalKey<FormState>();

  /// Everything there is, which is nearly always what changes hands. It stays as it was counted
  /// when more comes in meanwhile. The same amount goes out again on every try, so the shop's
  /// records recognise it and never count it twice.
  late Money? _amount = widget.all;

  bool get _isCash => widget.kind == LedgerKind.cash;

  @override
  Widget build(BuildContext context) {
    final all = widget.all, amount = _amount ?? Money.zero, rest = all - amount;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyField(
            label: 'Amount',
            value: _amount,
            onChanged: (amount) => setState(() => _amount = amount),
            helper: rest.isPositive ? '$rest left' : null,
            validator: (amount) => amount == null || !amount.isPositive
                ? 'Enter an amount'
                : amount > all
                ? _isCash
                      ? '${widget.name} has only $all'
                      : 'Only $all is due'
                : null,
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: !amount.isPositive
                ? (_isCash ? 'Collect' : 'Pay')
                : _isCash
                ? settleWords(cash: amount, pay: Money.zero)
                : settleWords(cash: Money.zero, pay: amount),
            onPressed: () => checkForm(_form) ? widget.onSettle(amount) : null,
          ),
        ],
      ),
    );
  }
}
