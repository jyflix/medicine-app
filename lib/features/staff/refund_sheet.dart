import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import 'detail_panels.dart';
import 'older_orders.dart';
import 'pack_chips.dart';
import 'refunds.dart';

/// What went back to a customer, for whoever has to tell them.
typedef GivenBack = ({
  Money amount,
  int points,
  RefundWay how,

  /// "Zinc 20 and 2 packs of Baby wipes". Empty when it was not about single items.
  String what,
  String reason,
});

/// Gives money back for an order or a sale at the counter: what was paid for some of its packs,
/// any amount, or all of it, and in the way that suits the customer. Whoever may do that is said
/// by [OrderRules.refundWays]. Opens with the line [item] of the order chosen, if there is one.
/// Completes with null when nothing went back.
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
  /// The shortcut for all of the order. The others are its items, by their place in it.
  static const _everything = -1;

  static const _afterDelivery = ['Wrong item', 'Item missing', 'Damaged pack', 'Arrived too late'];
  static const _atCounter = ['Wrong item', 'Damaged pack', 'Not needed', 'Bought too many'];

  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  Money? _amount;
  Set<int> _picked = const {};

  /// How many packs of an item, where it is not all that are left.
  final _packs = <int, int>{};

  /// What the refund is for, as it was when that was chosen. From then on it does not follow the
  /// order, so that trying again sends the very same words and nothing is paid twice.
  List<CartItem> _items = const [];

  /// The likeliest way until somebody chooses.
  RefundWay? _how;
  bool _onShelf = false;

  /// How often a shortcut has filled in the amount. The field starts over each time, because a
  /// form does not take a new text for a field while it is building.
  int _filled = 0;

  /// The order as it was when the money went out. The sheet shows that until it is gone.
  Order? _sent;

  @override
  void initState() {
    super.initState();
    final order = ref.read(anyOrderProvider(widget.orderId)), item = widget.item;
    if (order == null || item == null || !order.refundLeft.isPositive) return;
    if (order.packsLeft(order.lines[item]) == 0) return;
    _picked = {item};
    _fill(order);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  int _packsOf(Order order, int item) => _packs[item] ?? order.packsLeft(order.lines[item]);

  bool get _isAll => _picked.contains(_everything);

  /// All of it is one thing, single items are another.
  void _pick(Order order, Set<int> picked) => setState(() {
    final all = picked.contains(_everything) && !_isAll;
    _picked = all ? const {_everything} : picked.difference(const {_everything});
    _fill(order);
  });

  /// Writes down what was paid for whatever is chosen.
  void _fill(Order order) {
    _filled++;
    _items = _isAll
        ? order.itemsLeft
        : [
            for (final i in _picked.toList()..sort())
              CartItem(productId: order.lines[i].productId, qty: _packsOf(order, i)),
          ];
    final worth = _isAll ? order.refundLeft : _paidFor(order);
    _amount = worth.isPositive ? worth : null;
  }

  Money _paidFor(Order order) => refundFor(order, _items, shop: ref.read(shopProvider));

  /// The names of the chosen packs that nobody should buy after this: what belongs in the fridge,
  /// and what is out of date.
  List<String> _spoilt(Order order) => [
    for (final id in notForShelf(order, ref.read(clockProvider)()))
      if (_items.any((i) => i.productId == id)) order.lineOf(id)!.name,
  ];

  /// Whether the packs are sold again. The switch and the request both ask here, because what is
  /// chosen can change after somebody has turned it on.
  bool _toShelf(Order order) =>
      order.isCounter && _onShelf && _items.isNotEmpty && _spoilt(order).isEmpty;

  /// Why the amount is not the price on the pack, or how much there is to give back.
  String _helper(Order order) {
    final bill = order.bill, left = order.refundLeft;
    if (!_isAll && _items.isNotEmpty && (bill.couponOff + bill.pointsOff).isPositive) {
      final price = Money.sum([
        for (final item in _items) order.lineOf(item.productId)!.price * item.qty,
      ]);
      final paid = _paidFor(order);
      if (paid < price && paid < left && _amount == paid) {
        final with_ = joinWords([
          if (bill.couponOff.isPositive) bill.couponCode ?? 'the coupon',
          if (bill.pointsOff.isPositive) 'points',
        ]);
        return 'With $with_ ${_items.length == 1 ? 'it' : 'they'} cost $paid instead of $price.';
      }
    }
    return order.refunded.isPositive
        ? 'Up to $left. ${order.refunded} was refunded before.'
        : 'Up to $left';
  }

  Future<void> _send(Order order, RefundWay how) async {
    final onlyPoints = order.refundLeft.isZero;
    final amount = onlyPoints ? Money.zero : _amount!, reason = _reason.text.trim();
    // All of it is about the whole order, unless its packs come back as well.
    final toShelf = _toShelf(order), items = _isAll && !toShelf ? const <CartItem>[] : _items;
    _sent = order;
    try {
      await ref
          .read(apiProvider)
          .refundOrder(order.id, amount, reason, how: how, items: items, restock: toShelf);
    } on Object {
      _sent = null;
      rethrow;
    }
    if (!mounted) return;
    final points = onlyPoints ? order.refundPoints : 0;
    Toast.show(
      context,
      onlyPoints
          ? '${count(points, 'point')} ${points == 1 ? 'is' : 'are'} back'
          : how == RefundWay.wallet
          ? '$amount is back in the wallet'
          : '$amount refunded ${how.phrase}',
      tone: Tone.good,
    );
    Navigator.pop<GivenBack>(context, (
      amount: amount,
      points: points,
      how: how,
      what: joinWords([
        if (!_isAll)
          for (final item in _items) packsOf(order.lineOf(item.productId)!, item.qty),
      ]),
      reason: reason,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final order = _sent ?? ref.watch(anyOrderProvider(widget.orderId));
    final role = ref.watch(roleProvider) ?? Role.support;
    final ways = order?.refundWays(role) ?? const [];
    if (order == null || ways.isEmpty) {
      return const EmptyState(
        art: Spot(SpotKind.wallet, size: 140),
        title: 'Nothing left to refund',
        body: 'All of it has gone back already.',
      );
    }
    final who = order.customer.name.isEmpty ? null : order.customer.name.split(' ').first;
    final left = order.refundLeft, points = order.hasAccount ? order.refundPoints : 0;
    final onlyPoints = left.isZero;
    final amount = _amount ?? Money.zero, total = order.bill.total;
    final stays = (left - amount).clamp(Money.zero, left);
    final how = ways.contains(_how) ? _how! : ways.first;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onlyPoints) ...[
            Text(
              'This order was paid with ${count(points, 'point')}. All of them go back to '
              '${who ?? 'the customer'}.',
            ),
            const SizedBox(height: Gap.l),
          ] else ...[
            ..._what(order),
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
                if (!_isAll) return;
                _picked = const {};
                _items = const [];
              }),
            ),
            const SizedBox(height: Gap.m),
            _Ways(
              ways: ways,
              how: how,
              // Support is not in the shop, where the drawer is.
              words: _todo(how, who: who, isAway: role == Role.support),
              onChanged: (how) => setState(() => _how = how),
            ),
            const SizedBox(height: Gap.l),
            _Stays(stays: stays, share: total.isZero ? 0 : stays.ratioOf(total)),
            Unfold(
              child: points > 0 && amount == left
                  ? Padding(
                      padding: const EdgeInsets.only(top: Gap.m),
                      child: Text(
                        'The ${count(points, 'point')} from this order '
                        '${points == 1 ? 'goes' : 'go'} back too.',
                        style: context.text.bodySmall,
                      ),
                    )
                  : null,
            ),
            // What was delivered has been at somebody's home. That is never sold again.
            if (order.isCounter) Unfold(child: _items.isEmpty ? null : _shelf(order)),
            const SizedBox(height: Gap.l),
          ],
          AppField(
            label: 'Reason',
            hint: order.hasAccount && who != null ? '$who reads this in a message' : null,
            controller: _reason,
            maxLength: 200,
            capitalization: TextCapitalization.sentences,
            validator: (typed) => (typed ?? '').trim().isEmpty ? 'Please give a reason.' : null,
            // Lights up the shortcut that says the same.
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Gap.m),
          ChoiceChips<String>(
            options: [for (final r in order.isCounter ? _atCounter : _afterDelivery) Choice(r, r)],
            value: _reason.text,
            onChanged: (r) => setState(() => _reason.text = r),
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: onlyPoints
                ? 'Give ${count(points, 'point')} back'
                : amount.isPositive
                ? 'Refund $amount'
                : 'Refund',
            onPressed: () => checkForm(_form) ? _send(order, how) : null,
          ),
        ],
      ),
    );
  }

  /// Which packs it is about, or all of it.
  List<Widget> _what(Order order) {
    final several = order.lines.length > 1 || order.lines.any((l) => l.qty > 1);
    return [
      ChoiceChips<int>.multi(
        options: [
          if (several) ...packChoices(context, order, packs: order.packsLeft),
          const Choice(_everything, 'Full amount'),
        ],
        values: _picked,
        wraps: true,
        onChanged: (picked) => _pick(order, picked),
      ),
      for (final (i, line) in order.lines.indexed)
        if (order.packsLeft(line) case final most when most > 1)
          Unfold(
            key: ValueKey(line.productId),
            child: !_picked.contains(i)
                ? null
                : _HowMany(
                    name: line.name,
                    most: most,
                    packs: _packsOf(order, i),
                    onChanged: (packs) => setState(() {
                      _packs[i] = packs;
                      _fill(order);
                    }),
                  ),
          ),
    ];
  }

  /// Asks whether the packs are sold again, or says why they cannot be.
  Widget _shelf(Order order) {
    final spoilt = _spoilt(order);
    return Padding(
      padding: const EdgeInsets.only(top: Gap.m),
      child: Panel(
        color: context.pal.sunken,
        nested: true,
        padding: EdgeInsets.zero,
        child: SwitchRow(
          title: 'Back on the shelf',
          subtitle: spoilt.isEmpty
              ? 'Only packs that are sealed and were never taken home'
              : '${joinWords(spoilt)} cannot be sold again',
          value: _toShelf(order),
          onChanged: spoilt.isEmpty ? (on) => setState(() => _onShelf = on) : null,
        ),
      ),
    );
  }

  /// What is left to do for whoever gives it back.
  static String _todo(RefundWay how, {required String? who, required bool isAway}) => switch (how) {
    RefundWay.wallet => "It is in ${who == null ? 'the' : "$who's"} wallet straight away.",
    RefundWay.cash when isAway => 'The shop hands it over, and gets a message now.',
    RefundWay.cash => 'Hand it over, then confirm it here.',
    RefundWay.upi => 'Send it by UPI, then confirm it here.',
    RefundWay.card => 'Put it back on the card, then confirm it here.',
  };
}

/// How the money goes back. When there is only one way, the words say enough.
class _Ways extends StatelessWidget {
  const _Ways({
    required this.ways,
    required this.how,
    required this.words,
    required this.onChanged,
  });

  final List<RefundWay> ways;
  final RefundWay how;
  final String words;
  final ValueChanged<RefundWay> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Gap.s,
    children: [
      if (ways.length > 1)
        ChoiceChips<RefundWay>(
          options: [for (final way in ways) Choice(way, way.label, icon: way.icon)],
          value: how,
          onChanged: onChanged,
        ),
      Swap(
        alignment: AlignmentDirectional.centerStart,
        child: Text(words, key: ValueKey(how), style: context.text.bodySmall),
      ),
    ],
  );
}

/// Asks how many packs of an item it is about. Usually only one of three is broken.
class _HowMany extends StatelessWidget {
  const _HowMany({
    required this.name,
    required this.most,
    required this.packs,
    required this.onChanged,
  });

  final String name;
  final int most, packs;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gap.s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Gap.xs,
      children: [
        Text('How many packs of $name?', style: context.text.bodySmall),
        ChoiceChips<int>(
          options: [for (var n = 1; n <= most; n++) Choice(n, '$n')],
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
