import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'detail_panels.dart';
import 'older_orders.dart';
import 'pack_chips.dart';

/// What can still be given back for an order. Nothing for sales at the counter, which are
/// undone there, and for orders that were never delivered.
Money refundLeft(Order order) => order.isCounter || order.status != OrderStatus.delivered
    ? Money.zero
    : order.bill.total - order.refunded;

/// The points of an order that was paid with nothing else, as long as they can go back.
int refundPoints(Order order) =>
    order.isCounter ||
        order.status != OrderStatus.delivered ||
        order.payStatus == PayStatus.refunded ||
        !order.bill.total.isZero
    ? 0
    : order.bill.pointsUsed;

/// Whether there is anything to give back for an order.
bool canRefund(Order order) => refundLeft(order).isPositive || refundPoints(order) > 0;

/// What went back to a customer, for whoever has to tell them.
typedef GivenBack = ({
  Money amount,
  int points,

  /// "Zinc 20 and 2 packs of Baby wipes". Empty when it was not about single items.
  String what,
  String reason,
});

/// Gives money back for a delivered order: what was paid for some of its items, any amount, or
/// all of it. Opens with the line [item] of the order chosen, if there is one. Completes with
/// null when nothing went back.
Future<GivenBack?> showRefund(BuildContext context, Order order, {int? item}) =>
    showAppSheet<GivenBack>(
      context,
      title: 'Refund for ${order.number}',
      builder: (context) => _Refund(orderId: order.id, item: item),
    );

class _Refund extends ConsumerStatefulWidget {
  const _Refund({required this.orderId, required this.item});

  final String orderId;
  final int? item;

  @override
  ConsumerState<_Refund> createState() => _RefundState();
}

class _RefundState extends ConsumerState<_Refund> {
  /// The last shortcut. The others are the places of the items.
  static const _everything = -1;

  static const _reasons = ['Wrong item', 'Item missing', 'Damaged pack', 'Arrived too late'];

  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  Money? _amount;
  Set<int> _picked = const {};

  /// How many packs of an item, where it is not all of them.
  final _packs = <int, int>{};

  /// How often a shortcut has filled in the amount. The field starts over each time, because a
  /// form does not take a new text for a field while it is building.
  int _filled = 0;

  /// The order as it was when the money went out. The sheet shows that until it is gone.
  Order? _sent;

  @override
  void initState() {
    super.initState();
    final order = ref.read(anyOrderProvider(widget.orderId)), item = widget.item;
    if (order == null || item == null || !refundLeft(order).isPositive) return;
    _picked = {item};
    _fill(order);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  int _packsOf(Order order, int item) => _packs[item] ?? order.lines[item].qty;

  /// All of it is one thing, single items are another.
  void _pick(Order order, Set<int> picked) => setState(() {
    final all = picked.contains(_everything) && !_picked.contains(_everything);
    _picked = all ? const {_everything} : picked.difference(const {_everything});
    _fill(order);
  });

  /// Writes down what was paid for whatever is chosen.
  void _fill(Order order) {
    final left = refundLeft(order);
    _filled++;
    _amount = _picked.isEmpty
        ? null
        : _picked.contains(_everything)
        ? left
        : Money.min(
            Money.sum([
              for (final i in _picked) paidFor(order, order.lines[i], _packsOf(order, i)),
            ]),
            left,
          );
  }

  /// Why the amount is not the price on the pack, or how much there is to give back.
  String _helper(Order order) {
    final bill = order.bill, items = _picked.difference(const {_everything});
    final price = Money.sum([for (final i in items) order.lines[i].price * _packsOf(order, i)]);
    final paid = Money.sum([
      for (final i in items) paidFor(order, order.lines[i], _packsOf(order, i)),
    ]);
    if (paid < price && _amount == paid) {
      final with_ = joinWords([
        if (bill.couponOff.isPositive) bill.couponCode ?? 'the coupon',
        if (bill.pointsOff.isPositive) 'points',
      ]);
      return 'With $with_ ${items.length == 1 ? 'it' : 'they'} cost $paid instead of $price.';
    }
    return order.refunded.isPositive
        ? 'Up to ${refundLeft(order)}. ${order.refunded} was refunded before.'
        : 'Up to ${refundLeft(order)}';
  }

  Future<void> _send(Order order) async {
    // Trying again sends the very same words, so nothing is ever paid twice.
    final points = refundPoints(order);
    final amount = points > 0 ? Money.zero : _amount!, reason = _reason.text.trim();
    _sent = order;
    try {
      await ref.read(apiProvider).refundOrder(order.id, amount, reason);
    } on Object {
      _sent = null;
      rethrow;
    }
    if (!mounted) return;
    Toast.show(
      context,
      points > 0
          ? '${count(points, 'point')} ${points == 1 ? 'is' : 'are'} back'
          : '$amount is back in the wallet',
      tone: Tone.good,
    );
    final items = _picked.difference(const {_everything}).toList()..sort();
    Navigator.pop<GivenBack>(context, (
      amount: amount,
      points: points,
      what: joinWords([for (final i in items) packsOf(order.lines[i], _packsOf(order, i))]),
      reason: reason,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final order = _sent ?? ref.watch(anyOrderProvider(widget.orderId));
    if (order == null || !canRefund(order)) {
      return const EmptyState(
        art: Spot(SpotKind.wallet, size: 140),
        title: 'Nothing left to refund',
        body: 'All of it has gone back to the wallet.',
      );
    }
    final who = order.customer.name.split(' ').first;
    final left = refundLeft(order), points = refundPoints(order);
    final amount = _amount ?? Money.zero, total = order.bill.total;
    final stays = (left - amount).clamp(Money.zero, left);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            points > 0
                ? 'This order was paid with ${count(points, 'point')}. All of them go back to $who.'
                : "It goes into $who's wallet straight away.",
          ),
          const SizedBox(height: Gap.l),
          if (points == 0) ...[
            ChoiceChips<int>.multi(
              options: [
                if (order.lines.length > 1 || order.lines.any((l) => l.qty > 1))
                  ...packChoices(context, order),
                const Choice(_everything, 'Full amount'),
              ],
              values: _picked,
              wraps: true,
              onChanged: (picked) => _pick(order, picked),
            ),
            for (final (i, line) in order.lines.indexed)
              if (line.qty > 1)
                Unfold(
                  key: ValueKey(line.productId),
                  child: !_picked.contains(i)
                      ? null
                      : _HowMany(
                          of: line,
                          packs: _packsOf(order, i),
                          onChanged: (packs) => setState(() {
                            _packs[i] = packs;
                            _fill(order);
                          }),
                        ),
                ),
            const SizedBox(height: Gap.m),
            MoneyField(
              key: ValueKey(_filled),
              label: 'Amount',
              value: _amount,
              helper: _helper(order),
              validator: (typed) => typed == null || !typed.isPositive
                  ? 'How much should go back?'
                  : typed > left
                  ? 'No more than $left can go back.'
                  : null,
              onChanged: (typed) => setState(() {
                _amount = typed;
                _picked = _picked.difference(const {_everything});
              }),
            ),
            const SizedBox(height: Gap.l),
            _Stays(stays: stays, share: total.isZero ? 0 : stays.ratioOf(total)),
            Unfold(
              child: order.bill.pointsUsed > 0 && amount == left
                  ? Padding(
                      padding: const EdgeInsets.only(top: Gap.m),
                      child: Text(
                        'The ${count(order.bill.pointsUsed, 'point')} from this order '
                        '${order.bill.pointsUsed == 1 ? 'goes' : 'go'} back too.',
                        style: context.text.bodySmall,
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: Gap.xl),
          ],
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
            label: points > 0
                ? 'Give ${count(points, 'point')} back'
                : amount.isPositive
                ? 'Refund $amount'
                : 'Refund',
            onPressed: () => checkForm(_form) ? _send(order) : null,
          ),
        ],
      ),
    );
  }
}

/// Usually only one of three is broken.
class _HowMany extends StatelessWidget {
  const _HowMany({required this.of, required this.packs, required this.onChanged});

  final OrderLine of;
  final int packs;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.xs,
      children: [
        Text('How many packs of ${of.name}?', style: context.text.bodySmall),
        ChoiceChips<int>(
          options: [for (var n = 1; n <= of.qty; n++) Choice(n, '$n')],
          value: packs,
          onChanged: onChanged,
        ),
      ],
    ),
  );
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
