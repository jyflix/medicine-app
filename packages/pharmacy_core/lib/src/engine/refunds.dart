part of 'engine.dart';

/// Putting it right when somebody did not get what they paid for.
extension Refunds on Engine {
  Map<String, _Command> get _refundCommands => {
    'refundOrder': _Command(const {..._staff, Role.support}, _refundOrder),
  };

  Object? _refundOrder(AppUser me, Json args) {
    final o = _order(args), n = o.number;
    // Support does not have the sales over the counter.
    if (me.role == Role.support && o.isCounter) throw const AppFault.notFound();
    if (me.role == Role.shopkeeper && !o.isCounter && o.customer.id.isNotEmpty) {
      Engine._refuse('wrong-step', 'Only support and admins can refund $n. Ask one of them.');
    }
    if (o.status != OrderStatus.delivered) {
      Engine._refuse('wrong-step', 'Only delivered orders can be refunded here.');
    }
    if (o.payStatus == PayStatus.refunded) {
      Engine._refuse('bad-input', '$n is already refunded in full.');
    }
    final most = o.refundLeft, points = o.hasAccount ? o.refundPoints : 0;
    if (most.isZero && points == 0) {
      Engine._refuse('bad-input', '$n cost nothing, so there is nothing to give back.');
    }
    final how = args.pick('how', RefundWay.values, or: RefundWay.wallet);
    if (!o.refundWays(me.role).contains(how)) {
      const byHand = 'Give it back in cash or by UPI.';
      Engine._refuse('bad-input', switch (how) {
        RefundWay.wallet when o.hasAccount => 'Only an admin can put it in the wallet. $byHand',
        RefundWay.wallet => 'There is no account behind $n. $byHand',
        RefundWay.card when most.isPositive => '$n was not paid by card. $byHand',
        _ => 'Points paid for all of $n, so only points go back.',
      });
    }
    final amount = args.money('amount');
    // Points can have paid for everything. Then they are all that goes back.
    if (most.isZero ? !amount.isZero : !amount.isPositive || amount > most) {
      Engine._refuse('bad-input', 'You can refund up to $most on this order.');
    }
    final items = _itemsBack(o, args);
    final restock = args.flag('restock', or: false);
    if (restock && items.isEmpty) {
      Engine._refuse('bad-input', 'Choose the packs that go back on the shelf.');
    }
    if (restock && !o.isCounter) {
      Engine._refuse('bad-input', 'What was delivered cannot be sold again.');
    }
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please give a reason.');

    final isAll = amount == most;
    final next = _giveBack(
      restock ? _restock(o, items) : o,
      amount,
      by: me,
      how: how,
      reason: reason,
      points: isAll ? points : 0,
      items: items,
      restocked: restock,
    );
    // Nothing was bought in the end, so points earned go as well.
    if (isAll) _returnPoints(next, points, 'Points back from $n');

    final sum = amount.isPositive ? '$amount' : Engine._count(points, 'point');
    final byWallet = how == RefundWay.wallet;
    _notify(
      o.customer.id,
      NoticeKind.wallet,
      byWallet ? '$sum refunded for $n' : '$sum refunded ${how.phrase} for $n',
      body: reason,
      route: byWallet ? Paths.customerWallet : Paths.customerOrder(o.id),
    );
    // Whoever answers for the drawer hears of it.
    final byShop = me.role == Role.shopkeeper;
    if (byShop || how == RefundWay.cash) {
      _notifyRole(
        byShop ? Role.admin : Role.shopkeeper,
        NoticeKind.order,
        '${me.firstName} refunded $n',
        body: '$sum went back ${how.phrase}. $reason',
        route: byShop ? Paths.adminOrder(o.id) : Paths.shopOrder(o.id),
        except: me.id,
      );
    }
    final onShelf = [
      if (restock)
        for (final i in items) '${i.qty} × ${o.lineOf(i.productId)!.name}',
    ];
    _log(
      me,
      'Refunded an order',
      [
        byWallet ? '$sum on $n' : '$sum ${how.phrase} on $n',
        if (onShelf.isNotEmpty) 'Back on the shelf: ${onShelf.join(', ')}',
        reason,
      ].join('. '),
      o.id,
    );
    return null;
  }

  /// The packs of [o] that a request names, none of which may have gone back before.
  static List<CartItem> _itemsBack(Order o, Json args) => [
    for (final MapEntry(key: id, value: qty) in Orders._merged(
      args.list('items', CartItem.fromJson),
    ).entries)
      () {
        final line = o.lineOf(id) ?? (throw const AppFault.notFound());
        final left = o.packsLeft(line);
        if (qty > left) {
          Engine._refuse(
            'too-many',
            left == 0
                ? 'All of ${line.name} has gone back already.'
                : 'Only $left of ${line.name} can still go back.',
          );
        }
        return CartItem(productId: id, qty: qty);
      }(),
  ];

  /// Writes down that [amount] and [points] of [o] went back, and puts the money in the wallet if
  /// that is where it goes.
  Order _giveBack(
    Order o,
    Money amount, {
    required AppUser by,
    required RefundWay how,
    required String reason,
    int points = 0,
    List<CartItem> items = const [],
    bool restocked = false,
  }) {
    if (amount.isZero && points == 0 && items.isEmpty) return _edit(o);
    final sum = o.refunded + amount;
    final isOver = sum == o.bill.total || o.status.isFailed && sum.isPositive;
    if (how == RefundWay.wallet) {
      _enter(
        o.customer.id,
        LedgerKind.wallet,
        amount.minor,
        'Refund for ${o.number}',
        orderId: o.id,
      );
    }
    return _edit(
      o.copyWith(
        refunded: sum,
        payStatus: isOver ? PayStatus.refunded : null,
        refunds: [
          ...o.refunds,
          Refund(
            at: now,
            amount: amount,
            points: points,
            how: how,
            reason: reason,
            byUserId: by.id,
            byName: by.name,
            items: items,
            restocked: restocked,
          ),
        ],
      ),
    );
  }

  /// Puts [items] of [o] back into their batches. Nobody looks up which of two batches a pack is
  /// from. Recalled ones count first, or they could be sold again.
  Order _restock(Order o, List<CartItem> items) {
    final lines = [...o.lines];
    for (final item in items) {
      final at = lines.indexWhere((l) => l.productId == item.productId), line = lines[at];
      final back = <String, int>{};
      var left = item.qty;
      for (final recalled in const [true, false]) {
        for (final b in line.batches.where((b) => b.recalled == recalled)) {
          final some = back[b.batchNo] = min(left, b.out);
          left -= some;
        }
      }
      _returnToShelf(
        line.copyWith(
          batches: [
            for (final b in line.batches)
              if (back[b.batchNo]! > 0) b.copyWith(qty: back[b.batchNo]),
          ],
        ),
      );
      final p = db.find(Col.products, item.productId);
      if (p != null) _put(Col.products, p.copyWith(sold: max(0, p.sold - item.qty)));
      lines[at] = line.copyWith(
        batches: [for (final b in line.batches) b.copyWith(back: b.back + back[b.batchNo]!)],
      );
    }
    return o.copyWith(lines: lines);
  }
}
