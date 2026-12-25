import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

/// Puts money of the pharmacy into a customer's wallet, for example to make up for a mistake.
Future<void> showCredit(BuildContext context, AppUser customer) => showAppSheet<void>(
  context,
  title: "Credit ${customer.firstName}'s wallet",
  builder: (context) => _Credit(customer),
);

class _Credit extends ConsumerStatefulWidget {
  const _Credit(this.customer);

  final AppUser customer;

  @override
  ConsumerState<_Credit> createState() => _CreditState();
}

class _CreditState extends ConsumerState<_Credit> {
  /// The pharmacy takes no more than this at once.
  static const _most = Money(500000);
  static const _amounts = [Money(5000), Money(10000), Money(20000), Money(50000)];
  static const _reasons = ['Sorry for the delay', 'Sorry for the mistake', 'Thank you'];

  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  Money? _amount;

  /// How often a shortcut has filled in the amount. The field starts over each time, because a
  /// form does not take a new text for a field while it is building.
  int _filled = 0;

  /// The balance from before the money went in. The sheet shows that until it is gone.
  Money? _before;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send(Money balance) async {
    if (!checkForm(_form)) return;
    // Trying again sends the very same words, so nothing is ever credited twice.
    final amount = _amount!, reason = _reason.text.trim();
    _before = balance;
    try {
      await ref.read(apiProvider).creditWallet(widget.customer.id, amount, reason);
    } on Object {
      _before = null;
      rethrow;
    }
    if (!mounted) return;
    Toast.show(context, "$amount is in ${widget.customer.firstName}'s wallet", tone: Tone.good);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, who = widget.customer.firstName;
    final balance =
        _before ?? Money(ref.watch(balanceOfProvider((widget.customer.id, LedgerKind.wallet))));
    final amount = _amount ?? Money.zero;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'The wallet will hold',
                    style: context.text.bodyMedium!.copyWith(color: pal.muted),
                  ),
                ),
                const SizedBox(width: Gap.m),
                RollingMoney(
                  value: balance + amount,
                  style: numberStyle(26, weight: FontWeight.w700, color: pal.ink),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.l),
          MoneyField(
            key: ValueKey(_filled),
            label: 'Amount',
            value: _amount,
            helper: 'Up to $_most at once',
            validator: (typed) => typed == null || !typed.isPositive
                ? 'How much should go in?'
                : typed > _most
                ? 'No more than $_most at once.'
                : null,
            onChanged: (typed) => setState(() => _amount = typed),
          ),
          const SizedBox(height: Gap.m),
          ChoiceChips<Money>(
            options: [for (final a in _amounts) Choice(a, '$a')],
            value: _amount,
            onChanged: (a) => setState(() {
              _amount = a;
              _filled++;
            }),
          ),
          const SizedBox(height: Gap.xl),
          AppField(
            label: 'Reason',
            hint: '$who reads this in a message',
            controller: _reason,
            maxLength: 120,
            capitalization: TextCapitalization.sentences,
            validator: (typed) => (typed ?? '').trim().isEmpty ? 'Please give a reason.' : null,
            // Lights up the shortcut that says the same.
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Gap.m),
          ChoiceChips<String>(
            options: [for (final r in _reasons) Choice(r, r)],
            value: _reason.text,
            onChanged: (r) => setState(() => _reason.text = r),
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: amount.isPositive ? 'Credit $amount' : 'Credit wallet',
            onPressed: () => _send(balance),
          ),
        ],
      ),
    );
  }
}
