import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import 'detail_panels.dart';
import 'older_orders.dart';

/// What can still be given back for an order. Nothing for sales at the counter, which are
/// undone there, and for orders that were never delivered.
Money refundLeft(Order order) => order.isCounter || order.status != OrderStatus.delivered
    ? Money.zero
    : order.bill.total - order.refunded;

/// Gives money back for a delivered order: all of it, what one item cost, or any amount.
Future<void> showRefund(BuildContext context, Order order) => showAppSheet<void>(
  context,
  title: 'Refund for ${order.number}',
  builder: (context) => _Refund(orderId: order.id),
);

class _Refund extends ConsumerStatefulWidget {
  const _Refund({required this.orderId});

  final String orderId;

  @override
  ConsumerState<_Refund> createState() => _RefundState();
}

class _RefundState extends ConsumerState<_Refund> {
  /// The first shortcut. The others are the places of the items.
  static const _everything = -1;

  static const _reasons = ['Wrong item', 'Item missing', 'Damaged pack', 'Arrived too late'];

  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  Money? _amount;
  int? _picked;

  /// How often a shortcut has filled in the amount. The field starts over each time, because a
  /// form does not take a new text for a field while it is building.
  int _filled = 0;

  /// The order as it was when the money went out. The sheet shows that until it is gone.
  Order? _sent;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _send(Order order) async {
    if (!checkForm(_form)) return;
    // Trying again sends the very same words, so nothing is ever paid twice.
    final amount = _amount!, reason = _reason.text.trim();
    _sent = order;
    try {
      await ref.read(apiProvider).refundOrder(order.id, amount, reason);
    } on Object {
      _sent = null;
      rethrow;
    }
    if (!mounted) return;
    Toast.show(context, '$amount is back in the wallet', tone: Tone.good);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final order = _sent ?? ref.watch(anyOrderProvider(widget.orderId));
    final left = order == null ? Money.zero : refundLeft(order);
    if (order == null || !left.isPositive) {
      return const EmptyState(
        art: Spot(SpotKind.wallet, size: 140),
        title: 'Nothing left to refund',
        body: 'All of it has gone back to the wallet.',
      );
    }
    final who = order.customer.name.split(' ').first;
    final amount = _amount ?? Money.zero, total = order.bill.total;
    final stays = (left - amount).clamp(Money.zero, left);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text("It goes into $who's wallet straight away."),
          const SizedBox(height: Gap.l),
          MoneyField(
            key: ValueKey(_filled),
            label: 'Amount',
            value: _amount,
            helper: order.refunded.isPositive
                ? 'Up to $left. ${order.refunded} was refunded before.'
                : 'Up to $left',
            validator: (typed) => typed == null || !typed.isPositive
                ? 'How much should go back?'
                : typed > left
                ? 'No more than $left can go back.'
                : null,
            onChanged: (typed) => setState(() {
              _amount = typed;
              _picked = null;
            }),
          ),
          const SizedBox(height: Gap.m),
          ChoiceChips<int>(
            options: [
              const Choice(_everything, 'Full amount'),
              if (order.lines.length > 1)
                for (final (i, line) in order.lines.indexed) Choice(i, line.name),
            ],
            value: _picked,
            onChanged: (i) => setState(() {
              _picked = i;
              _amount = i == _everything ? left : Money.min(order.lines[i].total, left);
              _filled++;
            }),
          ),
          const SizedBox(height: Gap.l),
          _Stays(stays: stays, share: total.isZero ? 0 : stays.ratioOf(total)),
          const SizedBox(height: Gap.xl),
          AppField(
            label: 'Reason',
            hint: '$who reads this in a message',
            controller: _reason,
            maxLength: 200,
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
            label: amount.isPositive ? 'Refund $amount' : 'Refund',
            onPressed: () => _send(order),
          ),
        ],
      ),
    );
  }
}

/// What is left of the sale once this has gone back.
class _Stays extends StatelessWidget {
  const _Stays({required this.stays, required this.share});

  final Money stays;
  final double share;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      spacing: Gap.s,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'The pharmacy keeps',
                style: context.text.bodyMedium!.copyWith(color: context.pal.muted),
              ),
            ),
            RollingMoney(
              value: stays,
              style: numberStyle(18, weight: FontWeight.w700, color: context.pal.ink),
            ),
          ],
        ),
        ShareBar(share: share),
      ],
    ),
  );
}
