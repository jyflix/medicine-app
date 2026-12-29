// The life of an order: from the basket to the door, or over the counter, and back again when
// something goes wrong.

part of 'engine.dart';

/// The road to a door, and when somebody gets there.
typedef _Way = ({List<GeoPoint> path, double km, DateTime eta});

/// Commands for everybody who has a hand in an order: the customer, the shop and the rider. The
/// steps an order can take are in [nextStatuses].
extension Orders on Engine {
  Map<String, _Command> get _orderCommands => {
    'placeOrder': _Command(const {Role.customer}, _placeOrder),
    'cancelOrder': _Command(const {Role.customer, Role.shopkeeper, Role.admin}, _cancelOrder),
    'swapPrescription': _Command(const {Role.customer}, _swapPrescription),
    'rateOrder': _Command(const {Role.customer}, _rateOrder),
    'reviewProduct': _Command(const {Role.customer}, _reviewProduct),
    'addTestMoney': _Command(const {Role.customer}, _addTestMoney),
    'acceptOrder': _Command(_staff, _acceptOrder),
    'setLinePacked': _Command(_staff, _setLinePacked),
    'dropLine': _Command(_staff, _dropLine),
    'offerInstead': _Command(_staff, _offerInstead),
    'answerOffer': _Command(const {Role.customer}, _answerOffer),
    'swapBatch': _Command(_staff, _swapBatch),
    'packOrder': _Command(_staff, _packOrder),
    'reopenBag': _Command(_staff, _reopenBag),
    'bagIsBack': _Command(_staff, _bagIsBack),
    'assignRider': _Command(_staff, _assignRider),
    'markPaid': _Command(_staff, _markPaid),
    'setShopNote': _Command(_staff, _setShopNote),
    'counterSale': _Command(_staff, _counterSale),
    'phoneOrder': _Command(_staff, _phoneOrder),
    'addressesOf': _Command(_staff, _addressesOf),
    'pastOrders': _Command(const {..._staff, Role.support}, _pastOrders),
    'setOnline': _Command(const {Role.rider}, _setOnline),
    'updateVehicle': _Command(const {Role.rider}, _updateVehicle, whilePending: true),
    'takeJob': _Command(const {Role.rider}, _takeJob),
    'passJob': _Command(const {Role.rider}, _passJob),
    'atCounter': _Command(const {Role.rider}, _atCounter),
    'pickUp': _Command(const {Role.rider}, _pickUp),
    'moveRider': _Command(const {Role.rider}, _moveRider),
    'arrive': _Command(const {Role.rider}, _arrive),
    // Staff can close a delivery too. It would stay open for ever when a rider is blocked or
    // unreachable with the bag, or was handing it over just when something in it was recalled.
    'deliver': _Command(const {Role.rider, ..._staff}, _deliver),
    'failDelivery': _Command(const {Role.rider, ..._staff}, _failDelivery),
  };

  /// Open orders one customer may have, and orders they may cancel in a day.
  static const maxOrders = 10;

  /// The largest tip. It catches a slipped finger, such as 5000 for 50.
  static const maxTip = Money(100000);

  // ── Placing ───────────────────────────────────────────────────────────────

  /// Takes an order from the app. Prices, stock and the coupon are checked here again, whatever
  /// the phone showed, and the packs leave the shelf at once.
  Object? _placeOrder(AppUser me, Json args) {
    final draft = OrderDraft.fromJson(args);
    final shop = db.shop;
    if (!shop.onTheMap) {
      Engine._refuse('not-ready', 'We are still setting up. Please order in a few days.');
    }
    _checkSlot(shop, draft.slot);
    final mine = db.all(Col.orders).where((o) => o.customer.id == me.id).toList();
    _checkPace(me, mine);

    final address = db.find(Col.addresses, draft.addressId);
    if (address == null || address.userId != me.id) {
      Engine._refuse('no-address', 'Choose a delivery address.');
    }
    final way = _wayTo(address, draft.slot, answerIn: 10);
    if (draft.tip.isNegative || draft.tip > maxTip) {
      Engine._refuse('bad-input', 'Tips can be up to $maxTip.');
    }
    // Packs that expire before they arrive must not be promised.
    final items = _pricedItems(draft.items, day: way.eta);

    final rxId = _prescriptionFor(me, {
      for (final i in items)
        if (i.product.needsRx) i.product.id: i.product.name,
    }, draft.prescriptionId);

    final coupon = draft.couponCode == null ? null : _coupon(draft.couponCode!);
    final history = couponHistory(mine, coupon);
    // Their phone cannot know this and shows the code as good, so the words say what to do.
    if (coupon != null && coupon.firstOrderOnly && history.firstOrder && _hasOrdered(me.phone)) {
      Engine._refuse(
        'coupon',
        '${coupon.code} is for first orders, and your number has ordered here before. '
            'Take the code off to go on.',
      );
    }
    final wallet = Money(_balance(me.id, LedgerKind.wallet));
    final result = quote(
      shop: shop,
      items: items,
      now: now,
      slot: draft.slot.kind,
      coupon: coupon,
      couponUses: history.uses,
      firstOrder: history.firstOrder,
      points: min(draft.points, _balance(me.id, LedgerKind.points)),
      wallet: draft.useWallet || draft.payMethod == PayMethod.wallet ? wallet : Money.zero,
      tip: draft.tip,
    );
    if (result.couponProblem case final problem?) Engine._refuse('coupon', problem);
    final bill = result.bill;
    if (bill.subtotal < shop.minOrder) {
      Engine._refuse('min-order', 'The smallest order we deliver is ${shop.minOrder}.');
    }
    if (draft.expectedTotal != null && draft.expectedTotal != bill.total) {
      Engine._refuse(
        'price-changed',
        'Prices changed while you were shopping. Your new total is ${bill.total}.',
      );
    }
    if (draft.payMethod == PayMethod.wallet && bill.payable.isPositive) {
      Engine._refuse('wallet-low', 'Your wallet is ${bill.total - wallet} short for this order.');
    }
    final order = _put(
      Col.orders,
      _newDelivery(
        me,
        steps: const [OrderStatus.placed],
        customerId: me.id,
        address: address,
        slot: draft.slot,
        way: way,
        lines: [for (final i in items) _takeFromShelf(i, day: way.eta)],
        bill: bill,
        payMethod: draft.payMethod,
        payWith: draft.payWith,
      ).copyWith(
        prescriptionId: () => rxId,
        customerNote: Engine._text({'n': draft.note}, 'n', max: 300, lines: true),
      ),
    );
    _enter(
      me.id,
      LedgerKind.wallet,
      -bill.walletUsed.minor,
      'Order ${order.number}',
      orderId: order.id,
    );
    _enter(
      me.id,
      LedgerKind.points,
      -bill.pointsUsed,
      'Used on ${order.number}',
      orderId: order.id,
    );
    if (coupon != null) _put(Col.coupons, coupon.copyWith(used: coupon.used + 1));
    _settleUse(rxId);
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.order,
      'New order ${order.number}',
      body: '${Engine._count(order.units, 'pack')} for ${bill.total}. ${order.summary}',
      route: Paths.shopOrder(order.id),
    );
    return _asSeenBy(me, order);
  }

  /// The way to [address], and when somebody who wants it in [slot] has it if the shop says yes
  /// in [answerIn] minutes.
  _Way _wayTo(Address address, DeliverySlot slot, {int answerIn = 0}) {
    final shop = db.shop;
    if (!shop.delivers(address.at)) {
      final radius = shop.radiusKm.toStringAsFixed(shop.radiusKm % 1 == 0 ? 0 : 1);
      Engine._refuse('too-far', 'That address is outside our $radius km delivery area.');
    }
    final path = _planner(shop.at, address.at), km = pathKm(path);
    final eta = slot.kind == SlotKind.scheduled
        ? slot.end
        : now.add(Duration(minutes: answerIn + etaMinutes(km)));
    return (path: path, km: km, eta: eta);
  }

  /// An order that a rider will bring to [address]. [by] has taken it through all [steps].
  Order _newDelivery(
    AppUser by, {
    required List<OrderStatus> steps,
    required String customerId,
    required Address address,
    required DeliverySlot slot,
    required _Way way,
    required List<OrderLine> lines,
    required Bill bill,
    required PayMethod payMethod,
    Money? payWith,
    OrderChannel channel = OrderChannel.app,
  }) {
    final inCash = payMethod == PayMethod.cash && bill.payable.isPositive;
    if (inCash && payWith != null) _requireCovered(payWith, bill.payable);
    return Order(
      id: _newId('ord'),
      number: 'P-${_next('order', 1001)}',
      channel: channel,
      customer: Contact(id: customerId, name: address.recipient, phone: address.phone),
      lines: lines,
      bill: bill,
      payMethod: payMethod,
      payStatus: bill.payable.isZero ? PayStatus.paid : PayStatus.due,
      payWith: inCash ? payWith : null,
      address: address,
      slot: slot.kind == SlotKind.scheduled
          ? slot
          : DeliverySlot(kind: SlotKind.express, start: now, end: way.eta),
      status: steps.last,
      events: [for (final s in steps) OrderEvent(status: s, at: now, byUserId: by.id)],
      pickupCode: _newCode(),
      deliveryCode: _newCode(),
      path: way.path,
      distanceKm: way.km,
      riderPay: riderPayFor(db.shop, way.km),
      eta: way.eta,
      createdAt: now,
      updatedAt: now,
    );
  }

  static void _requireCovered(Money given, Money due) {
    if (cashProblem(given, due) case final problem?) Engine._refuse('bad-input', problem);
  }

  /// Refuses another order to somebody who has too many open ones, or has cancelled too many in a
  /// day. Each order takes packs off the shelf and stays in the books for good, so one customer
  /// could empty the shop with orders that nobody pays for.
  void _checkPace(AppUser me, List<Order> mine) {
    if (mine.where((o) => o.status.isOpen).length >= maxOrders) {
      Engine._refuse(
        'too-many',
        'You have $maxOrders orders on the way. Wait until one arrives, or call us.',
      );
    }
    final dayAgo = now.subtract(const Duration(days: 1));
    bool cancelledIt(OrderEvent e) =>
        e.status == OrderStatus.cancelled && e.byUserId == me.id && e.at.isAfter(dayAgo);
    if (mine.where((o) => o.events.any(cancelledIt)).length >= maxOrders) {
      Engine._refuse(
        'too-many',
        'You cancelled $maxOrders orders since yesterday. Please call us to order again today.',
      );
    }
  }

  /// An order as a reply to [who], with the same parts left out as in their own data.
  Json _asSeenBy(AppUser who, Order o) =>
      viewOf((id: who.id, role: who.role), Col.orders, o)!.toJson();

  /// Merges repeats and checks each product can be sold in that quantity on [day].
  List<PricedItem> _pricedItems(
    List<CartItem> wanted, {
    required DateTime day,
    bool counter = false,
  }) {
    if (wanted.isEmpty) Engine._refuse('empty', 'Your basket is empty.');
    final items = [
      for (final MapEntry(key: id, value: qty) in _merged(wanted).entries)
        () {
          final p = db.find(Col.products, id);
          if (p == null || !p.active) {
            Engine._refuse('out-of-stock', 'One of your items is no longer sold here.');
          }
          final have = p.stockOn(day), fair = counter ? qty : min(qty, p.maxPerOrder);
          // How much is on the shelf is for the shop to know. When it is more than one order may
          // take, the limit further down answers instead.
          if (have < qty && (counter || have <= p.maxPerOrder)) {
            Engine._refuse(
              'out-of-stock',
              have < fair && p.stockOn(now) >= fair
                  ? 'Our ${p.name} expires before that delivery. Pick an earlier slot or leave it '
                        'out.'
                  : have == 0
                  ? '${p.name} just went out of stock.'
                  : 'Only $have of ${p.name} left.',
            );
          }
          return (product: p, qty: qty);
        }(),
    ];
    // At the counter the pharmacist decides.
    if (!counter) {
      for (final i in items) {
        _requireRoom(i, items);
      }
    }
    return items;
  }

  /// Refuses more of a product than may go in one bag next to the other [items].
  static void _requireRoom(PricedItem i, List<PricedItem> items) {
    if (i.qty <= i.product.roomBeside(items)) return;
    final code = i.product.schedule.counterOnly ? 'counter-only' : 'too-many';
    Engine._refuse(code, i.product.limitBeside(items));
  }

  /// How many of each product somebody asks for. A list goes through here before anything else
  /// looks at it.
  static Map<String, int> _merged(List<CartItem> wanted) {
    final counts = <String, int>{};
    for (final i in wanted) {
      if (i.qty < 1) Engine._refuse('bad-input', 'Quantities must be at least 1.');
      // More than any shelf holds, and small enough that adding repeats cannot overflow
      // into a negative count.
      final qty = min(i.qty, 1000000);
      counts.update(i.productId, (q) => q + qty, ifAbsent: () => qty);
    }
    if (counts.length > maxProducts) Engine._refuse('too-many', tooManyProducts);
    return counts;
  }

  void _checkSlot(ShopSettings shop, DeliverySlot slot) {
    if (slot.kind == SlotKind.express) {
      if (!shop.openOn(now)) {
        Engine._refuse('closed', 'The shop is closed right now. Pick a later time slot.');
      }
      return;
    }
    final offered = slotsFrom(shop, now).any((s) => s.start == slot.start && s.end == slot.end);
    if (!offered) {
      Engine._refuse('slot-gone', 'That time slot is no longer available. Pick another.');
    }
  }

  /// The prescription [id] of [me], checked to be good for [medicines]: their names by product id.
  /// [order] is the number of the order it is for, once that has one. Null when none of them needs
  /// a prescription.
  String? _prescriptionFor(AppUser me, Map<String, String> medicines, String? id, {String? order}) {
    if (medicines.isEmpty) return null;
    final rx = db.find(Col.prescriptions, id);
    if (rx == null || rx.userId != me.id) {
      final name = medicines.values.first;
      Engine._refuse('needs-rx', '$name needs a prescription. Add one to continue.');
    }
    final problem = rx.whyNotFor(medicines, _product, now: now, order: order);
    if (problem != null) Engine._refuse('needs-rx', problem);
    return rx.id;
  }

  /// A prescription for one order goes with the first that has it, until that one is cancelled,
  /// comes back or can do without. Call this whenever an order got or lost the prescription [id].
  void _settleUse(String? id) {
    final rx = db.find(Col.prescriptions, id);
    if (rx == null || !rx.onceOnly) return;
    final on = [
      ...db.all(Col.orders).where((o) => o.prescriptionId == id && o.needsRx && !o.status.isFailed),
    ];
    if (rx.usedOn == null ? on.isEmpty : on.any((o) => o.number == rx.usedOn)) return;
    _put(Col.prescriptions, rx.copyWith(usedOn: () => on.firstOrNull?.number));
    if (on.firstOrNull case final next?) _dropRxNews(next);
  }

  Coupon _coupon(String code) {
    final typed = tidy(code, max: 30, code: true)?.toUpperCase() ?? '';
    return db.all(Col.coupons).where((c) => c.code == typed).firstOrNull ??
        Engine._refuse(
          'coupon',
          typed.isEmpty ? 'We could not find that code.' : 'We could not find the code "$typed".',
        );
  }

  // ── Stock ─────────────────────────────────────────────────────────────────

  /// Takes [qty] units that are good until [day] off the shelf, soonest expiry first. Returns
  /// which batches they came from.
  List<BatchUse> _pick(String productId, int qty, DateTime day) {
    final p = db.get(Col.products, productId);
    final before = p.stockOn(now);
    var need = qty;
    final used = <BatchUse>[];
    final sorted = [...p.batches]..sort((a, b) => a.expiry.compareTo(b.expiry));
    final left = <StockBatch>[];
    for (final b in sorted) {
      final take = b.sellsOn(day) ? min(need, b.qty) : 0;
      if (take > 0) {
        used.add(BatchUse(batchNo: b.batchNo, expiry: b.expiry, qty: take, cost: b.cost));
      }
      need -= take;
      // A recalled batch keeps its row, or packs of it that come back would be sold again.
      if (b.qty > take || b.recalled != null) left.add(b.copyWith(qty: b.qty - take));
    }
    final updated = _put(Col.products, p.copyWith(batches: left));
    if (before > p.lowAt && updated.stockOn(now) <= p.lowAt) {
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.stock,
        '${p.name} is running low',
        body: '${updated.stockOn(now)} left on the shelf.',
        route: Paths.shopProduct(p.id),
      );
    }
    return used;
  }

  /// A line for [item] with packs off the shelf that are good until [day].
  OrderLine _takeFromShelf(PricedItem item, {required DateTime day, bool packed = false}) {
    final (:product, :qty) = item;
    return newLine(product, qty).copyWith(packed: packed, batches: _pick(product.id, qty, day));
  }

  /// Puts the packs of [line] back into their batches. A batch that has no row on the shelf any
  /// more gets one again.
  void _returnToShelf(OrderLine line) {
    final p = db.find(Col.products, line.productId);
    if (p == null) return;
    final batches = [...p.batches];
    for (final use in line.batches) {
      // The number alone identifies a batch. Its row may have been counted out and entered
      // again since, with the expiry corrected.
      final no = use.batchNo.toUpperCase();
      final at = batches.indexWhere((b) => b.batchNo.toUpperCase() == no);
      if (at < 0) {
        batches.add(
          StockBatch(batchNo: use.batchNo, expiry: use.expiry, qty: use.qty, cost: use.cost),
        );
      } else {
        batches[at] = batches[at].copyWith(qty: batches[at].qty + use.qty);
      }
    }
    _put(Col.products, p.copyWith(batches: batches));
  }

  // ── Moving an order along ─────────────────────────────────────────────────

  Order _order(Json args) => db.get(Col.orders, args.str('id'));

  /// Takes [o] on to [next], if that can follow, and writes down that [by] did it.
  Order _move(Order o, OrderStatus next, AppUser by, {String note = ''}) {
    if (!o.canMoveTo(next)) Engine._refuse('wrong-step', _whyNot(o, next));
    return _edit(
      o.copyWith(
        status: next,
        events: [
          ...o.events,
          OrderEvent(status: next, at: now, note: note, byUserId: by.id),
        ],
        // Whoever has the bag, or no longer has to get it, is not waiting for it.
        riderHereAt: next == OrderStatus.packed ? null : () => null,
      ),
    );
  }

  /// Stores [o] with the time of this change, and keeps the notice about a rider at the counter in
  /// step with it. What is no step of the order, such as where the rider is, goes through [_put]
  /// and leaves that time alone.
  Order _edit(Order o) {
    final before = db.find(Col.orders, o.id);
    final next = _put(Col.orders, o.copyWith(updatedAt: now));
    for (final x in [?before, next]) {
      if (x case Order(riderHereAt: _?, rider: Contact(:final id))) _updateCounter(id);
    }
    return next;
  }

  /// Why [o] cannot become [next] now, for whoever just tapped the button. Often somebody
  /// else got there first on another phone.
  static String _whyNot(Order o, OrderStatus next) {
    final n = o.number;
    final passed = o.status.index >= next.index;
    return switch (o.status) {
      OrderStatus.cancelled => '$n was cancelled.',
      OrderStatus.returned => '$n was brought back to the shop.',
      OrderStatus.delivered => '$n was already delivered.',
      OrderStatus.pickedUp || OrderStatus.arrived when next == OrderStatus.cancelled =>
        '$n has left the shop, so it can no longer be cancelled.',
      OrderStatus.placed => 'Accept $n first.',
      OrderStatus.accepted => passed ? '$n is already accepted.' : '$n is still being packed.',
      OrderStatus.packed => passed ? '$n is already packed.' : 'Collect $n from the shop first.',
      OrderStatus.pickedUp =>
        passed ? '$n is already on the way.' : 'Mark that you have arrived, then enter the code.',
      OrderStatus.arrived => '$n is already at the door.',
    };
  }

  /// The shop cannot accept an order until a pharmacist has found everything on it that needs a
  /// prescription on the paper. It cannot close the bag while that paper is not approved.
  void _requireRx(AppUser me, Order o) {
    if (o.onRx.isEmpty) return;
    final rx = db.find(Col.prescriptions, o.prescriptionId);
    final need = rxNeedOf(o, rx, _product);
    if (need == RxNeed.nothing) return;
    final names = shortList([for (final l in uncovered(o, rx, _product)) l.name]);
    Engine._refuse(
      'needs-rx',
      need == RxNeed.another
          ? 'The customer has to add another prescription first.'
          : me.role != Role.shopkeeper
          ? 'A shopkeeper has to check the prescription first.'
          : rx?.status == RxStatus.approved
          ? 'Look for $names on the prescription first.'
          : 'Check and approve the prescription first.',
    );
  }

  /// What may only go over the counter has to come off [o] before the bag is closed. A bag that is
  /// closed already goes on, because somebody is waiting for it.
  void _requireForDoor(Order o) {
    final own = counterOnlyIn(o, _product);
    if (own == null) return;
    final todo = o.lines.length > 1 ? 'Take it off the order.' : 'Cancel the order.';
    Engine._refuse('counter-only', '${own.name} is only handed over in the shop. $todo');
  }

  /// Until when the packs in [o] have to be good. It may have waited for longer than anybody
  /// thought.
  DateTime _arrivalOf(Order o) {
    final soonest = now.add(rideTime(o.distanceKm)), promised = o.eta ?? soonest;
    return promised.isAfter(soonest) ? promised : soonest;
  }

  /// Nothing leaves the shop that is recalled or out of date by the time it arrives. [todo] tells
  /// whoever is asking what to do.
  void _requireGood(Order o, String todo) {
    _refuseRecalled(o.lines, todo);
    final day = _arrivalOf(o);
    final old = o.lines.where((l) => l.batches.any((b) => b.expiredOn(day))).firstOrNull;
    if (old == null) return;
    Engine._refuse('expired', '${old.name} will be out of date when ${o.number} arrives. $todo');
  }

  static void _refuseRecalled(Iterable<OrderLine> lines, String todo) {
    for (final l in lines) {
      final batch = l.batches.where((b) => b.recalled).firstOrNull?.batchNo;
      if (batch != null) {
        Engine._refuse('recalled', 'Batch $batch of ${l.name} is recalled. $todo');
      }
    }
  }

  /// What the counter can do about packs that must not go out.
  static String _swapOrDrop(Order o) => o.lines.length > 1
      ? 'Swap it for another batch, or take it off the order.'
      : 'Swap it for another batch, or cancel the order.';

  /// Puts another prescription on an order that is still waiting, because the pharmacist could
  /// not use the first one.
  Object? _swapPrescription(AppUser me, Json args) {
    final o = _order(args);
    if (o.customer.id != me.id) throw const AppFault.notFound();
    if (o.status != OrderStatus.placed) {
      Engine._refuse('wrong-step', 'The pharmacist has already checked ${o.number}.');
    }
    final id = _prescriptionFor(me, o.onRx, args.str('prescriptionId'), order: o.number);
    if (id == null || id == o.prescriptionId) return null;
    _edit(o.copyWith(prescriptionId: () => id));
    _settleUse(o.prescriptionId);
    _settleUse(id);
    _dropRxNews(o);
    _notifyPharmacists(
      NoticeKind.prescription,
      'New prescription for ${o.number}',
      body: 'From ${me.name}.',
      route: Paths.shopOrder(o.id),
      instead: ShopWork._anotherRx(o),
    );
    return null;
  }

  /// Takes back that [o] needs another prescription.
  void _dropRxNews(Order o) =>
      _remove(Col.notices, Engine._onceId(ShopWork._anotherRx(o), o.customer.id));

  Object? _acceptOrder(AppUser me, Json args) {
    final o = _order(args);
    if (o.status == OrderStatus.placed) {
      _requireForDoor(o);
      _requireRx(me, o);
    }
    var next = _move(o, OrderStatus.accepted, me);
    _dropRxNews(o);
    // Express counts from the shop's yes, however long the order waited for it.
    if (!o.isScheduled) {
      next = _edit(next.copyWith(eta: () => now.add(Duration(minutes: etaMinutes(o.distanceKm)))));
    }
    _notify(
      o.customer.id,
      NoticeKind.order,
      'We are packing ${o.number}',
      body: 'The pharmacist accepted your order.',
      route: Paths.customerOrder(o.id),
    );
    _markRead(o.id, (user) => user != o.customer.id);
    _offerToRiders(next);
    return null;
  }

  Iterable<AppUser> _onlineRiders() =>
      _activeUsers(Role.rider).where((r) => r.rider?.online ?? false);

  void _offerToRiders(Order o) {
    if (!o.isOpenJob) return;
    for (final r in _onlineRiders()) {
      if (o.declinedBy.contains(r.id)) continue;
      _notify(
        r.id,
        NoticeKind.order,
        'New delivery, ${o.distanceKm.toStringAsFixed(1)} km',
        body: 'Earn ${o.riderPay + o.bill.tip}.',
        route: Paths.riderHome,
        instead: _offer(o),
      );
    }
  }

  /// The name of the notice that offers [o] to riders. Notices with a name can be replaced and
  /// taken back.
  static String _offer(Order o) => '${o.id}_offer';

  /// The name of the question whether something else will do for an item.
  static String _question(Order o) => '${o.id}_question';

  /// The name of what the rider hears about the bag: that it is ready, or open again.
  static String _bag(Order o) => '${o.id}_bag';

  Object? _setLinePacked(AppUser me, Json args) {
    final o = _order(args);
    if (o.status != OrderStatus.accepted) {
      Engine._refuse('wrong-step', _whyNot(o, OrderStatus.packed));
    }
    final id = args.str('productId');
    final packed = args.flag('packed');
    final line = o.lineOf(id);
    if (line == null) throw const AppFault.notFound();
    if (packed) _refuseRecalled([line], _swapOrDrop(o));
    // They have found it after all.
    final isAnswered = packed && o.offer?.productId == id;
    if (isAnswered) _takeBack(_question(o));
    _edit(
      o.copyWith(
        lines: [for (final l in o.lines) l.productId == id ? l.copyWith(packed: packed) : l],
        offer: () => isAnswered ? null : o.offer,
      ),
    );
    return null;
  }

  Object? _dropLine(AppUser me, Json args) {
    final o = _order(args);
    if (o.status.index > OrderStatus.packed.index) {
      Engine._refuse('wrong-step', _whyNot(o, OrderStatus.packed));
    }
    final line = o.lineOf(args.str('productId'));
    if (line == null) throw const AppFault.notFound();
    if (o.lines.length == 1) {
      Engine._refuse('last-line', 'That is the only item. Cancel the order instead.');
    }
    _leaveOut(o, line);
    _log(me, 'Took an item off an order', '${line.qty} × ${line.name}, ${o.number}', o.id);
    return null;
  }

  /// Whether [line] is something that may only go over the counter.
  bool _staysInShop(OrderLine line) => (_product(line.productId) ?? line).schedule.counterOnly;

  /// Takes [line] off [o] because the customer cannot have it, and tells them.
  Order _leaveOut(Order o, OrderLine line) {
    final isForShop = _staysInShop(line);
    final rx = db.find(Col.prescriptions, o.prescriptionId);
    final medicine = {line.productId: line.name};
    // Without a paper that is good for it, that is the reason. Otherwise the shelf is.
    final isUncovered =
        line.needsRx &&
        (rx == null
            ? o.status == OrderStatus.placed
            : rx.whyNotFor(medicine, _product, now: o.createdAt, order: o.number) != null);
    final reason = !isUncovered
        ? 'out of stock'
        : rx?.misses(line.productId, _product) ?? false
        ? 'not on your prescription'
        : 'not covered by a prescription';
    final why = '${line.name} was $reason';
    final (:next, :back) = _changeLine(o, line, null, why, isHere: isUncovered);
    _settleUse(rx?.id);
    if (rxNeedOf(next, rx, _product) != RxNeed.another) _dropRxNews(o);
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${line.name} is ${isForShop ? 'only handed over in the shop' : reason}',
      body: [
        back.isPositive
            ? 'We took it off ${o.number} and put $back in your wallet.'
            : 'We took it off ${o.number}.',
        'Your new total is ${next.bill.total}.',
        if (isForShop) 'Bring the paper prescription and we give it to you here.',
      ].join(' '),
      route: Paths.customerOrder(o.id),
    );
    return next;
  }

  /// Puts [other] in the place of [old] on [o], or nothing, and gives back what is paid too much.
  /// [why] is what their wallet says about it, and [isHere] whether the packs are in the shop.
  ({Order next, Money back}) _changeLine(
    Order o,
    OrderLine old,
    OrderLine? other,
    String why, {
    bool isHere = false,
  }) {
    // Packs that must not go out are still in the shop too. Any other item is taken off because
    // its units were counted as stock but were not on the shelf.
    if (isHere || _staysInShop(old) || old.batches.any(_mustStay(o))) _returnToShelf(old);
    final lines = [
      for (final l in o.lines)
        if (l.productId != old.productId) l else ?other,
    ];
    final (:bill, :back, :points) = billFor(o, lines, shop: db.shop);
    if (back.isPositive && !o.hasAccount) {
      Engine._refuse(
        'wrong-step',
        '${o.number} is paid already, and there is no wallet for the $back that go back. Cancel '
            'it, return the money and take the order again.',
      );
    }
    _enter(o.customer.id, LedgerKind.wallet, back.minor, why, orderId: o.id);
    _returnPoints(o, points, why);
    final isAnswered = o.offer?.productId == old.productId;
    if (isAnswered) _takeBack(_question(o));
    // `refunded` counts money given back out of the bill as it stands. This money is
    // already off the bill, so counting it there too would block a later refund.
    final next = _edit(
      o.copyWith(
        lines: lines,
        bill: bill,
        payStatus: bill.payable.isZero ? PayStatus.paid : o.payStatus,
        // The note they wanted to pay with may no longer be enough.
        payWith: () => (o.payWith ?? Money.zero) < bill.payable ? null : o.payWith,
        offer: () => isAnswered ? null : o.offer,
      ),
    );
    if (!next.hasRecalled) _dropRecallNews(next);
    return (next: next, back: back);
  }

  /// Asks the customer whether something else will do for an item that is not there.
  Object? _offerInstead(AppUser me, Json args) {
    final o = _order(args);
    if (o.status != OrderStatus.accepted) {
      Engine._refuse('wrong-step', _whyNot(o, OrderStatus.packed));
    }
    final line = o.lineOf(args.str('productId'));
    if (line == null) throw const AppFault.notFound();
    // One question at a time. The same one can be put in another way.
    if (o.offer?.productId != line.productId) _requireAnswered(o);
    final wanted = CartItem(productId: args.str('insteadId'), qty: args.integer('qty'));
    final (:product, :qty) = _pricedItems([wanted], day: _arrivalOf(o), counter: true).single;
    if (offerProblem(o, line, product, qty, shop: db.shop) case final problem?) {
      Engine._refuse('bad-offer', problem);
    }
    final offer = ItemOffer(
      productId: line.productId,
      insteadId: product.id,
      qty: qty,
      price: product.price,
      until: now.add(offerOpenFor),
    );
    _edit(
      o.copyWith(
        // It may have been ticked off by mistake.
        lines: [
          for (final l in o.lines) l.productId == line.productId ? l.copyWith(packed: false) : l,
        ],
        offer: () => offer,
      ),
    );
    final other = '$qty × ${nameBeside(product, line)}';
    final otherwise = o.lines.length > 1 ? 'we leave it out' : 'we call you';
    _notify(
      o.customer.id,
      NoticeKind.order,
      'Something else for ${line.name}?',
      body:
          'We do not have it. We can send $other for ${product.price * qty} instead. Tell us '
          'within ${offerOpenFor.inMinutes} minutes, or $otherwise.',
      route: Paths.customerOrder(o.id),
      instead: _question(o),
    );
    _log(me, 'Offered another item', '$other for ${line.name}, ${o.number}', o.id);
    return null;
  }

  Object? _answerOffer(AppUser me, Json args) {
    final o = _order(args);
    if (o.customer.id != me.id) throw const AppFault.notFound();
    final offer = o.offer;
    if (offer == null) {
      Engine._refuse('wrong-step', 'That is settled already. Your order shows what is in it.');
    }
    final line = o.lineOf(offer.productId)!;
    if (!args.flag('yes')) {
      final other = db.find(Col.products, offer.insteadId);
      final name = other == null ? 'the other one' : nameBeside(other, line);
      _dropOffer(o, line, '${o.customer.name} does not want $name');
      return null;
    }
    final wanted = CartItem(productId: offer.insteadId, qty: offer.qty), day = _arrivalOf(o);
    final item = _pricedItems([wanted], day: day, counter: true).single;
    final (:product, :qty) = item;
    if (offerProblem(o, line, product, qty, price: offer.price, shop: db.shop) != null) {
      Engine._refuse('bad-offer', 'We cannot send ${product.name} after all. Please call us.');
    }
    final other = _takeFromShelf(item, day: day).copyWith(price: offer.price);
    final name = nameBeside(product, line);
    final (:next, back: _) = _changeLine(o, line, other, '$name instead of ${line.name}');
    _tellAnswer(
      o,
      '${o.customer.name} takes $name',
      '$qty × $name instead of ${line.name} on ${o.number}. The total is ${next.bill.total}.',
    );
    return null;
  }

  /// Leaves [line] out because nobody wants what was offered for it.
  void _dropOffer(Order o, OrderLine line, String title) {
    if (o.lines.length > 1) {
      final total = _leaveOut(o, line).bill.total;
      _tellAnswer(o, title, '${line.name} is off ${o.number} now. The total is $total.');
      return;
    }
    _takeBack(_question(o));
    _edit(o.copyWith(offer: () => null));
    _tellAnswer(o, title, '${line.name} is all there is on ${o.number}. Call them, or cancel it.');
  }

  void _tellAnswer(Order o, String title, String body) => _notifyRole(
    Role.shopkeeper,
    NoticeKind.order,
    title,
    body: body,
    route: Paths.shopOrder(o.id),
  );

  /// Closes the offers that nobody answered in time. The rest of the bag cannot wait for ever.
  void _closeOffers() {
    bool isLate(Order o) => o.offer != null && !now.isBefore(o.offer!.until);
    for (final o in db.all(Col.orders).where(isLate).toList()) {
      _dropOffer(o, o.lineOf(o.offer!.productId)!, 'No answer from ${o.customer.name}');
    }
  }

  /// While the customer has to choose, nobody knows what goes into the bag and what it costs.
  static void _requireAnswered(Order o) {
    final name = o.lineOf(o.offer?.productId ?? '')?.name;
    if (name == null) return;
    Engine._refuse(
      'offer-open',
      '${o.customer.name} has not answered yet what to do about $name. Wait a little, or take it '
          'off the order.',
    );
  }

  /// Tells which packs must not go out with [o].
  bool Function(BatchUse b) _mustStay(Order o) {
    final day = _arrivalOf(o);
    return (b) => b.recalled || b.expiredOn(day);
  }

  /// Swaps the packs of an item that must not go out for others from the shelf.
  Object? _swapBatch(AppUser me, Json args) {
    final o = _order(args);
    if (o.status.index > OrderStatus.packed.index) {
      Engine._refuse('wrong-step', _whyNot(o, OrderStatus.packed));
    }
    final id = args.str('productId');
    final line = o.lineOf(id);
    if (line == null) throw const AppFault.notFound();
    final mustStay = _mustStay(o);
    final old = [...line.batches.where(mustStay)];
    // Somebody else was quicker.
    if (old.isEmpty) return null;
    final qty = old.fold(0, (t, b) => t + b.qty), day = _arrivalOf(o);
    final have = db.get(Col.products, id).stockOn(day);
    if (have < qty) {
      final found = have == 0
          ? 'There is no other batch of ${line.name} on the shelf.'
          : 'Only $have of ${line.name} left in other batches.';
      final then = o.lines.length > 1
          ? 'Take it off the order, or cancel the order.'
          : 'Cancel the order.';
      Engine._refuse('out-of-stock', '$found $then');
    }
    _returnToShelf(line.copyWith(batches: old));
    final fresh = _pick(id, qty, day);
    final batches = {
      for (final b in line.batches)
        if (!mustStay(b)) b.batchNo: b,
    };
    for (final b in fresh) {
      batches.update(b.batchNo, (a) => a.copyWith(qty: a.qty + b.qty), ifAbsent: () => b);
    }
    // In an open bag the new packs are ticked off like all others. A bag that was closed is
    // only opened to swap them.
    final swapped = line.copyWith(
      packed: o.status == OrderStatus.packed,
      batches: [...batches.values],
    );
    final next = _edit(
      o.copyWith(lines: [for (final l in o.lines) l.productId == id ? swapped : l]),
    );
    if (!next.hasRecalled) _dropRecallNews(next);
    String numbers(List<BatchUse> packs) => [for (final b in packs) b.batchNo].join(', ');
    _log(
      me,
      'Swapped a batch',
      '$qty × ${line.name}, ${o.number}: ${numbers(old)} for ${numbers(fresh)}',
      o.id,
    );
    return null;
  }

  Object? _packOrder(AppUser me, Json args) {
    final o = _order(args);
    if (o.status == OrderStatus.accepted) {
      _requireAnswered(o);
      if (!o.allPacked) Engine._refuse('not-packed', 'Tick off every item first.');
      _requireForDoor(o);
      _requireRx(me, o);
      _requireGood(o, _swapOrDrop(o));
    }
    final next = _move(o, OrderStatus.packed, me);
    if (o.rider case final rider?) {
      _notify(
        rider.id,
        NoticeKind.order,
        '${o.number} is ready to collect',
        body: o.changeWords ?? '',
        route: Paths.riderJob(o.id),
        instead: _bag(o),
      );
    } else {
      _offerToRiders(next);
    }
    return null;
  }

  /// Opens a closed bag again, because something has to go in or come out. What was ticked stays
  /// ticked.
  Object? _reopenBag(AppUser me, Json args) {
    final o = _order(args);
    if (o.status != OrderStatus.packed) {
      Engine._refuse('wrong-step', switch (o.status) {
        OrderStatus.placed || OrderStatus.accepted => 'The bag of ${o.number} is still open.',
        OrderStatus.pickedUp ||
        OrderStatus.arrived => '${o.rider?.name ?? 'The rider'} has already collected ${o.number}.',
        _ => _whyNot(o, OrderStatus.packed),
      });
    }
    // As if it had never been closed. Whoever closes it next is the one who did it.
    final next = _edit(
      o.copyWith(
        status: OrderStatus.accepted,
        events: [
          for (final e in o.events)
            if (e.status != OrderStatus.packed) e,
        ],
      ),
    );
    if (!next.isOpenJob) _takeBack(_offer(o));
    // What [_remindShop] says when no rider takes a packed bag.
    _takeBack('${o.id}_packed');
    if (o.rider case final rider?) {
      _notify(
        rider.id,
        NoticeKind.order,
        'The shop opened ${o.number} again',
        body: 'You will hear as soon as it is ready.',
        route: Paths.riderJob(o.id),
        instead: _bag(o),
      );
    }
    _log(me, 'Opened a bag again', o.number, o.id);
    return null;
  }

  /// A note to the customer, such as what was swapped or how to store something.
  Object? _setShopNote(AppUser me, Json args) {
    final o = _order(args);
    final note = Engine._text(args, 'note', max: 300, lines: true);
    if (note == o.shopNote) return null;
    _edit(o.copyWith(shopNote: note));
    if (note.isNotEmpty) {
      _notify(
        o.customer.id,
        NoticeKind.order,
        'A note about ${o.number}',
        body: note,
        route: Paths.customerOrder(o.id),
      );
    }
    return null;
  }

  /// The shop has the money for an order already, so the rider collects nothing at the door.
  Object? _markPaid(AppUser me, Json args) {
    final o = _order(args);
    if (o.status.isFailed) Engine._refuse('wrong-step', _whyNot(o, OrderStatus.delivered));
    if (o.payStatus != PayStatus.due) {
      Engine._refuse('wrong-step', '${o.number} is already settled.');
    }
    _requireAnswered(o);
    final method = args.pick('method', PayMethod.values);
    if (method == PayMethod.wallet) Engine._refuse('bad-input', 'Choose how they paid.');
    _edit(
      o.copyWith(
        payMethod: method,
        payStatus: PayStatus.paid,
        tillCash: method == PayMethod.cash ? () => (at: now, amount: o.bill.payable) : null,
      ),
    );
    final paid = '${o.bill.payable} ${method == PayMethod.cash ? 'in cash' : 'by ${method.label}'}';
    _notify(
      o.customer.id,
      NoticeKind.order,
      'We received your payment for ${o.number}',
      body: '$paid. There is nothing left to pay at the door.',
      route: Paths.customerOrder(o.id),
    );
    if (o.rider case final rider?) {
      _notify(
        rider.id,
        NoticeKind.order,
        '${o.number} is already paid',
        body: 'Do not collect money at the door.',
        route: Paths.riderJob(o.id),
      );
    }
    _log(me, 'Marked an order as paid', '$paid for ${o.number}', o.id);
    return null;
  }

  // ── Cancelling and returns ────────────────────────────────────────────────

  /// Ends an order that has not left the shop. Customers can do that until their bag is packed. A
  /// sale over the counter is undone instead.
  Object? _cancelOrder(AppUser me, Json args) {
    final o = _order(args);
    final byCustomer = me.role == Role.customer;
    if (byCustomer) {
      if (o.customer.id != me.id) throw const AppFault.notFound();
      if (o.isCounter) {
        Engine._refuse(
          'wrong-step',
          'You bought ${o.number} at the counter. Bring it back to the shop.',
        );
      }
      if (o.status == OrderStatus.packed) {
        Engine._refuse(
          'wrong-step',
          'Your order is already packed, so it can no longer be cancelled.',
        );
      }
    }
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please give a reason.');
    if (o.isCounter) return _undoSale(me, o, reason);
    final next = _move(o, OrderStatus.cancelled, me, note: reason);
    o.lines.forEach(_returnToShelf);
    final back = _undo(next.copyWith(cancelReason: reason, offer: () => null), me);
    [_offer(o), _question(o)].forEach(_takeBack);
    _tellShop(o, '${o.number} was cancelled', reason, back, me);
    if (!byCustomer) {
      _notify(
        o.customer.id,
        NoticeKind.order,
        'We could not fulfil ${o.number}',
        body: _withRefund(reason, back),
        route: Paths.customerOrder(o.id),
      );
    }
    if (o.rider case final rider?) {
      _notify(rider.id, NoticeKind.order, '${o.number} was cancelled', route: Paths.riderHome);
    }
    return null;
  }

  static String _withRefund(String reason, Money back) =>
      back.isPositive ? '$back is back in your wallet. $reason' : reason;

  /// Tells the shop that [by] has ended [o]. Whoever paid for it and has no account gets [back]
  /// by hand, so then somebody has to do that.
  void _tellShop(Order o, String title, String reason, Money back, AppUser by, {String? instead}) {
    final byHand = back.isPositive && !o.hasAccount;
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.order,
      title,
      body: byHand
          ? '${o.customer.name} has paid and gets $back back ${o.backBy.phrase}. $reason'
          : reason,
      route: Paths.shopOrder(o.id),
      except: byHand ? '' : by.id,
      instead: instead,
    );
  }

  /// Puts wallet, points and coupon back the way they were before the order that [by] has ended.
  /// The packs go back on the shelf on their own, once they are in the shop. Returns what the
  /// customer got back, tip included. It goes to their wallet however they paid, if they have one.
  Money _undo(Order o, AppUser by) {
    if (o.hasRecalled) _dropRecallNews(o);
    _refreshChat(o);
    if (db.find(Col.coupons, o.bill.couponId) case final c?) {
      _put(Col.coupons, c.copyWith(used: max(0, c.used - 1)));
    }
    final paid = o.payStatus == PayStatus.paid ? o.bill.total : o.bill.walletUsed;
    _giveBack(
      _offTheRegister(o),
      paid,
      by: by,
      how: o.backBy,
      reason: o.cancelReason,
      points: o.bill.pointsUsed,
    );
    _returnPoints(o, o.bill.pointsUsed, 'Points back from ${o.number}');
    _settleUse(o.prescriptionId);
    _dropRxNews(o);
    return paid;
  }

  /// [o] without the details for the register of prescription medicines. Nothing was sold in the
  /// end, so nobody has to know who it was for.
  static Order _offTheRegister(Order o) =>
      o.copyWith(patientName: '', doctorName: '', doctorAddress: '', checkedBy: '');

  /// Gives back the [points] that were used on [o]. Then it takes away what the customer still has
  /// of points from orders that were refunded in full, [o] included. Some of those may have been
  /// spent when the money went back.
  void _returnPoints(Order o, int points, String title) {
    final who = o.customer.id;
    _enter(who, LedgerKind.points, points, title, orderId: o.id);
    final kept = <String?, int>{};
    for (final e in db.all(Col.ledger)) {
      if (e.userId != who || e.kind != LedgerKind.points) continue;
      kept.update(e.orderId, (n) => n + e.amount, ifAbsent: () => e.amount);
    }
    var left = kept.values.fold(0, (t, n) => t + n);
    for (final MapEntry(key: id, value: amount) in kept.entries) {
      final from = db.find(Col.orders, id);
      final back = from?.payStatus == PayStatus.refunded ? min(amount, left) : 0;
      if (back <= 0) continue;
      _enter(who, LedgerKind.points, -back, 'Refund for ${from!.number}', orderId: id);
      left -= back;
    }
  }

  // ── Riders ────────────────────────────────────────────────────────────────

  Order _myJob(AppUser me, Json args) {
    final o = _order(args);
    if (o.rider?.id != me.id) throw const AppFault.notFound('This job is no longer yours.');
    return o;
  }

  Iterable<Order> _openJobsOf(String riderId) =>
      db.all(Col.orders).where((o) => o.rider?.id == riderId && o.status.isOpen);

  /// An order for tomorrow morning does not keep anyone at work tonight.
  bool _isDue(Order o) =>
      !o.isScheduled || o.isOut || !o.slot!.start.isAfter(now.add(const Duration(hours: 1)));

  Object? _setOnline(AppUser me, Json args) {
    final online = args.flag('online');
    final jobs = _openJobsOf(me.id).where(_isDue);
    if (!online && jobs.isNotEmpty) {
      final waiting = jobs.every((o) => o.status.index < OrderStatus.pickedUp.index);
      Engine._refuse(
        'busy',
        waiting
            ? 'You still have a delivery to collect. Finish it or pass on it first.'
            : 'Finish your current delivery before going offline.',
      );
    }
    final info = me.rider ?? const RiderInfo(vehicle: VehicleType.scooter);
    _put(Col.users, me.copyWith(rider: () => info.copyWith(online: online)));
    return null;
  }

  Object? _updateVehicle(AppUser me, Json args) {
    final info = me.rider ?? const RiderInfo(vehicle: VehicleType.scooter);
    final licence = Engine._text(args, 'licenceNo', or: '', max: 30).toUpperCase();
    final updated = _put(
      Col.users,
      me.copyWith(
        rider: () => info.copyWith(
          vehicle: args.pick('vehicle', VehicleType.values),
          plate: Engine._text(args, 'plate', or: '', max: 20).toUpperCase(),
          licenceNo: licence,
        ),
      ),
    );
    // An admin checked the old one before they let this rider in.
    if (me.isActive && licence != info.licenceNo) {
      _put(Col.users, _withPast(updated, me));
      String named(String number) => number.isEmpty ? 'none' : number;
      _log(me, Accounts._newLicence, '${named(info.licenceNo)} to ${named(licence)}');
      final route = Paths.adminPerson(me.id);
      _dropNotices((n) => n.route == route);
      _notifyRole(
        Role.admin,
        NoticeKind.account,
        '${me.firstName} changed their licence number',
        body: licence.isEmpty ? 'There is none now.' : 'Please check the new one.',
        route: route,
      );
    }
    // Customers look for this plate at their door.
    for (final o in _openJobsOf(me.id).toList()) {
      _edit(o.copyWith(rider: () => _riderContact(updated)));
    }
    return null;
  }

  Contact _riderContact(AppUser u) => Contact(
    id: u.id,
    name: u.name,
    phone: u.phone,
    rating: u.rider?.rating ?? 0,
    detail: [
      u.rider?.vehicle.label ?? '',
      u.rider?.plate ?? '',
    ].where((s) => s.isNotEmpty).join(' · '),
  );

  /// Gives [o] to [rider]. Their position is not on the order until they collect it: when they say
  /// yes to a job they may still be at home.
  void _giveJob(Order o, AppUser rider) {
    _dropRiderNews(o);
    final others = _openJobsOf(rider.id).map((x) => x.riderHereAt);
    final next = _edit(
      o.copyWith(
        rider: () => _riderContact(rider),
        declinedBy: [...o.declinedBy.where((id) => id != rider.id)],
        // One more for somebody who already stands there.
        riderHereAt: () => others.nonNulls.firstOrNull,
      ),
    );
    _refreshChat(next);
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${rider.firstName} will bring ${o.number}',
      route: Paths.customerOrder(o.id),
    );
  }

  /// Takes the rider off [o] and offers it to the others.
  void _freeJob(Order o) {
    _dropRiderNews(o);
    final next = _edit(o.copyWith(rider: () => null, riderHereAt: () => null));
    _refreshChat(next);
    _offerToRiders(next);
  }

  /// Takes back what people were told about who brings [o]. It is out of date as soon as the job
  /// changes hands.
  void _dropRiderNews(Order o) {
    [_offer(o), _bag(o), '${o.id}_packed'].forEach(_takeBack);
    _dropNotices(
      (n) =>
          n.route.endsWith('/${o.id}') &&
          (n.title.endsWith(' will bring ${o.number}') ||
              n.title.startsWith('${o.number} needs a ') ||
              n.title == _notCollected(o)),
    );
  }

  /// The title of what [_remindShop] says when a rider does not come for a packed bag.
  static String _notCollected(Order o) => 'Nobody has collected ${o.number} yet';

  Object? _takeJob(AppUser me, Json args) {
    final o = _order(args);
    // A second tap, or a retry after a lost reply, is not a second rider.
    if (o.rider?.id == me.id && o.status.isOpen) return null;
    if (!(me.rider?.online ?? false)) Engine._refuse('off-duty', 'Go online to take jobs.');
    if (!o.isOpenJob) {
      Engine._refuse(
        'gone',
        o.rider == null ? 'This job is no longer available.' : 'Another rider got there first.',
      );
    }
    // Taking it back would ring everybody again and again. The shop can still give it to them.
    if (o.declinedBy.contains(me.id)) {
      Engine._refuse('gone', 'You passed on this job. Ask the shop if you want it after all.');
    }
    if (_openJobsOf(me.id).length >= maxJobs) {
      Engine._refuse('too-many', 'You can carry up to $maxJobs orders at a time.');
    }
    _giveJob(o, me);
    return null;
  }

  Object? _passJob(AppUser me, Json args) {
    final o = _order(args);
    final mine = o.rider?.id == me.id;
    if (!mine && (!o.isOpenJob || o.declinedBy.contains(me.id))) return null;
    if (mine && !o.status.isOpen) {
      Engine._refuse('wrong-step', _whyNot(o, OrderStatus.accepted));
    }
    if (mine && o.status.index >= OrderStatus.pickedUp.index) {
      Engine._refuse('wrong-step', 'You already collected this order.');
    }
    final next = o.copyWith(declinedBy: [...o.declinedBy.where((id) => id != me.id), me.id]);
    if (mine) {
      _freeJob(next);
    } else {
      _edit(next);
      _remove(Col.notices, Engine._onceId(_offer(o), me.id));
    }
    // Once everybody has said no, no rider can see the job and nobody would take it.
    final nobody = _onlineRiders().every((r) => next.declinedBy.contains(r.id));
    if (mine || nobody) {
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.order,
        '${o.number} needs a ${mine ? 'new ' : ''}rider',
        body:
            '${me.firstName} passed on it.'
            '${nobody ? ' Nobody else is available, so please choose someone yourself.' : ''}',
        route: Paths.shopOrder(o.id),
      );
    }
    return null;
  }

  Object? _assignRider(AppUser me, Json args) {
    final o = _order(args);
    if (o.isCounter || (o.status != OrderStatus.accepted && o.status != OrderStatus.packed)) {
      Engine._refuse('wrong-step', 'This order cannot be given to a rider now.');
    }
    final rider = db.get(Col.users, args.str('riderId'));
    if (rider.role != Role.rider || !rider.isActive) throw const AppFault.notFound();
    if (o.rider?.id == rider.id) return null;
    if (_openJobsOf(rider.id).length >= maxJobs) {
      Engine._refuse('too-many', '${rider.firstName} already has $maxJobs orders.');
    }
    if (o.rider case final before?) {
      _notify(
        before.id,
        NoticeKind.order,
        '${o.number} went to another rider',
        route: Paths.riderHome,
      );
    }
    _giveJob(o, rider);
    _notify(
      rider.id,
      NoticeKind.order,
      'The shop gave you ${o.number}',
      route: Paths.riderJob(o.id),
    );
    return null;
  }

  /// The rider stands in the shop and has come for everything that is packed or being packed.
  Object? _atCounter(AppUser me, Json args) {
    final jobs = [
      for (final o in _openJobsOf(me.id))
        if (!o.isOut && (_isDue(o) || o.status == OrderStatus.packed)) o,
    ];
    if (jobs.isEmpty) {
      Engine._refuse('wrong-step', 'There is nothing for you to collect right now.');
    }
    final fresh = [...jobs.where((o) => o.riderHereAt == null)];
    // They tapped again while they wait.
    if (fresh.isEmpty) return null;
    for (final o in fresh) {
      _edit(o.copyWith(riderHereAt: () => now));
    }
    final (:body, :route) = _waitsFor(_openJobsOf(me.id).where((o) => o.riderHereAt != null));
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.order,
      '${me.firstName} is here',
      body: body,
      route: route,
      instead: _here(me.id),
    );
    return null;
  }

  /// The name of the notice that this rider stands at the counter.
  static String _here(String riderId) => 'here_$riderId';

  /// What the shop reads about a rider who waits for [jobs], and where that leads: to a bag they
  /// can have at once, if there is one.
  static ({String body, String route}) _waitsFor(Iterable<Order> jobs) {
    final ready = [...jobs.where((o) => o.status == OrderStatus.packed)];
    final open = [...jobs.where((o) => o.status != OrderStatus.packed)];
    String about(List<Order> some, String how) {
      final numbers = [for (final o in some) o.number], last = numbers.removeLast();
      return numbers.isEmpty ? '$last is $how.' : '${numbers.join(', ')} and $last are $how.';
    }

    return (
      body: [
        if (ready.isNotEmpty) about(ready, 'packed'),
        if (open.isNotEmpty) about(open, 'not packed yet'),
      ].join(' '),
      route: Paths.shopOrder((ready + open).first.id),
    );
  }

  /// Keeps the notice about a rider at the counter in step with what they still wait for, without
  /// ringing again. Once they have it all, it is taken back.
  void _updateCounter(String riderId) {
    final jobs = _openJobsOf(riderId).where((o) => o.riderHereAt != null);
    if (jobs.isEmpty) return _takeBack(_here(riderId));
    final (:body, :route) = _waitsFor(jobs);
    bool isOld(Notice n) => n.id == Engine._onceId(_here(riderId), n.userId) && n.body != body;
    for (final n in db.all(Col.notices).where(isOld).toList()) {
      _put(Col.notices, n.copyWith(body: body, route: route));
    }
  }

  /// Whoever is on the road does not wait in the shop, also not for a bag that they left there.
  void _leaveCounter(String riderId) {
    for (final o in _openJobsOf(riderId).toList()) {
      if (o.riderHereAt != null) _edit(o.copyWith(riderHereAt: () => null));
    }
  }

  /// The rider has the bag. They need the code that the shop reads out, so that nobody rides off
  /// with the wrong one.
  Object? _pickUp(AppUser me, Json args) {
    final o = _myJob(me, args);
    if (o.status == OrderStatus.accepted) {
      Engine._refuse('not-packed', 'The shop is still packing this order.');
    }
    if (o.status == OrderStatus.packed && args.str('code').trim() != o.pickupCode) {
      Engine._refuse('bad-code', 'That code does not match. Ask the shopkeeper to read it again.');
    }
    if (o.status == OrderStatus.packed) {
      _requireGood(o, 'Leave it here and ask the shop to look at it.');
    }
    final next = _move(o, OrderStatus.pickedUp, me);
    _edit(next.copyWith(riderAt: () => db.shop.at));
    _timeStops(me.id);
    _takeBack(_bag(o));
    final stops = _order(args).stopsLabel;
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${o.number} is on the way',
      body: ['${me.firstName} has your order.', if (stops != null) '$stops.'].join(' '),
      route: Paths.customerOrder(o.id),
    );
    return null;
  }

  /// How long a stop takes: until the customer has come to the door, found the code and paid.
  static const _atDoor = Duration(minutes: 4);

  /// Works out when a rider gets to each door, one after the other, and how many come before it.
  /// They are at [from], or in the shop.
  void _timeStops(String riderId, [GeoPoint? from]) {
    // `there` is when they reach a door, and `ridesOn` is when they leave it again.
    var at = from ?? db.shop.at, there = now, ridesOn = now, doors = 0;
    String? whose;
    for (final o in stopsOf(_openJobsOf(riderId))) {
      final door = o.address?.at ?? at;
      // Two bags for one house are one stop.
      final person = o.customer.id.isEmpty ? o.customer.phone : o.customer.id;
      if (doors == 0 || person != whose || door.kmTo(at) > 0.05) {
        there = ridesOn.add(rideTime(doors == 0 && from == null ? o.distanceKm : o.kmFrom(at)));
        ridesOn = there.add(_atDoor);
        doors++;
      }
      if (o.status == OrderStatus.arrived) {
        final done = o.timeOf(OrderStatus.arrived)!.add(_atDoor);
        there = now;
        ridesOn = done.isAfter(now) ? done : now;
      } else {
        _put(Col.orders, o.copyWith(eta: () => there, stopsBefore: doors - 1));
      }
      (at, whose) = (door, person);
    }
  }

  Object? _moveRider(AppUser me, Json args) {
    final at = args.obj('at', GeoPoint.fromJson);
    // A phone that does not know where it is often says 0, 0, which is in the sea off Africa.
    if (db.shop.at.kmTo(at) > 200) return null;
    final heading = args.number('heading', or: 0) % 360;
    final info = me.rider ?? const RiderInfo(vehicle: VehicleType.scooter);
    _put(
      Col.users,
      me.copyWith(
        rider: () => info.copyWith(at: () => at, heading: heading),
      ),
    );
    // Whoever is waiting must not see at whose door the rider stops first, also not while they
    // are still standing there after handing over the bag.
    final justNow = now.subtract(const Duration(minutes: 15));
    if (db.shop.at.kmTo(at) > 0.5 && _openJobsOf(me.id).any((o) => o.isOut)) _leaveCounter(me.id);
    final near = [
      for (final o in db.all(Col.orders))
        if (o.rider?.id == me.id && (o.status.isOpen || o.updatedAt.isAfter(justNow)))
          if (o.address case final a? when a.at.kmTo(at) < 0.3) o.customer.id,
    ];
    for (final o in _openJobsOf(me.id).toList()) {
      if (o.status != OrderStatus.pickedUp || near.any((id) => id != o.customer.id)) continue;
      _put(Col.orders, o.copyWith(riderAt: () => at, riderHeading: heading));
    }
    _timeStops(me.id, at);
    return null;
  }

  Object? _arrive(AppUser me, Json args) {
    final o = _move(_myJob(me, args), OrderStatus.arrived, me);
    _edit(o.copyWith(riderAt: () => o.address?.at, eta: () => now, stopsBefore: 0));
    _leaveCounter(me.id);
    _timeStops(me.id, o.address?.at);
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${me.firstName} is at your door',
      body: 'Share your 4-digit code to get your order.',
      route: Paths.customerOrder(o.id),
    );
    return null;
  }

  /// The end of a delivery. The rider needs the code of the customer for it. Money, points and the
  /// register of prescription medicines are written down here.
  Object? _deliver(AppUser me, Json args) {
    final byRider = me.role == Role.rider;
    var o = byRider ? _myJob(me, args) : _order(args);
    if (!byRider && o.isOut) {
      // The code at the door is the proof. Without it the shop only takes the rider's word where
      // the rider has no way to go on.
      if (!o.hasRecalled) {
        Engine._refuse(
          'wrong-step',
          '${o.rider!.name} closes ${o.number} with the code from the customer.',
        );
      }
      if (o.status == OrderStatus.pickedUp) o = _move(o, OrderStatus.arrived, me);
    } else if (o.status == OrderStatus.arrived) {
      _refuseRecalled(
        o.lines,
        'Do not hand it over. Bring the bag back to the shop. If the customer has it already, '
        'call the shop.',
      );
      if (args.str('code').trim() != o.deliveryCode) {
        Engine._refuse('bad-code', 'That code does not match. Ask the customer to read it again.');
      }
    }
    final due = o.payStatus == PayStatus.due ? o.bill.payable : Money.zero;
    final paidBy = args.pickOrNull('paidBy', PayMethod.values) ?? o.payMethod;
    if (due.isPositive && paidBy == PayMethod.wallet) {
      Engine._refuse('bad-input', 'Choose how the customer paid.');
    }
    final change = _changeFor(o, due, paidBy, args.moneyOrNull('given'));
    final rx = o.needsRx ? db.find(Col.prescriptions, o.prescriptionId) : null;
    o = _edit(
      _move(o, OrderStatus.delivered, me).copyWith(
        payMethod: due.isPositive ? paidBy : o.payMethod,
        payStatus: PayStatus.paid,
        patientName: rx?.patientName,
        doctorName: rx?.doctorName,
        doctorAddress: rx?.doctorAddress,
        checkedBy: rx?.reviewedBy,
      ),
    );
    _refreshChat(o);
    final riderId = o.rider!.id;
    _timeStops(riderId, o.address?.at);
    if (paidBy == PayMethod.cash) {
      // The rider has the whole note, and the shop owes the customer the rest.
      final cash = due + change;
      _enter(riderId, LedgerKind.cash, cash.minor, 'Cash for ${o.number}', orderId: o.id);
      final what = 'Change from ${o.number}';
      _enter(o.customer.id, LedgerKind.wallet, change.minor, what, orderId: o.id);
    }
    _enter(
      riderId,
      LedgerKind.earning,
      (o.riderPay + o.bill.tip).minor,
      'Delivered ${o.number}',
      orderId: o.id,
    );
    _finishSale(o);
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${o.number} was delivered',
      body: [
        if (change.isPositive) 'Your change of $change is in your wallet.',
        'How did we do? Tap to rate it.',
      ].join(' '),
      route: Paths.customerOrder(o.id),
    );
    if (!byRider) {
      _warnBuyer(o);
      _notify(
        riderId,
        NoticeKind.order,
        'The shop closed ${o.number}',
        body: 'The customer has the bag. You are paid for the trip.',
        route: Paths.riderEarnings,
      );
      final paid = due.isPositive
          ? '$due ${RefundWay.of(paidBy).phrase} at the door'
          : 'Nothing was left to pay';
      _log(me, 'Marked an order as delivered', '${o.number}. $paid', o.id);
    }
    return null;
  }

  /// What goes into the customer's wallet because they gave more than was [due], and the rider
  /// could not give the rest back.
  Money _changeFor(Order o, Money due, PayMethod paidBy, Money? given) {
    if (given == null || o.status != OrderStatus.arrived) return Money.zero;
    if (due.isZero) {
      Engine._refuse('wrong-step', '${o.number} is already paid. Give the money back.');
    }
    if (paidBy != PayMethod.cash) {
      Engine._refuse('bad-input', 'Only somebody who pays in cash gets change.');
    }
    _requireCovered(given, due);
    final change = given - due;
    if (change.isPositive && db.find(Col.users, o.customer.id) == null) {
      Engine._refuse(
        'no-wallet',
        '${o.customer.name} has no wallet with us. Give $change back in cash.',
      );
    }
    return change;
  }

  /// Sales counts, points and invite rewards, once an order is really done.
  void _finishSale(Order o) {
    for (final l in o.lines) {
      final p = db.find(Col.products, l.productId);
      if (p != null) _put(Col.products, p.copyWith(sold: p.sold + l.qty));
    }
    final customer = db.find(Col.users, o.customer.id);
    if (customer == null) return;
    final goods = o.bill.subtotal - o.bill.couponOff - o.bill.pointsOff;
    _enter(
      customer.id,
      LedgerKind.points,
      pointsFor(goods, db.shop),
      'Earned on ${o.number}',
      orderId: o.id,
    );
    // The reward is for a first order from home, not for walking past.
    if (o.isCounter) return;
    final delivered = db
        .all(Col.orders)
        .where((x) => x.customer.id == customer.id && x.status == OrderStatus.delivered)
        .where((x) => !x.isCounter);
    final reward = db.shop.referralReward;
    if (customer.referredBy != null && delivered.length == 1 && reward.isPositive) {
      _enter(customer.id, LedgerKind.wallet, reward.minor, 'Welcome reward');
      _notify(
        customer.id,
        NoticeKind.wallet,
        '$reward welcome reward',
        body: 'It is in your wallet, ready for your next order.',
        route: Paths.customerWallet,
      );
      final inviter = db.find(Col.users, customer.referredBy);
      if (inviter != null) {
        _enter(inviter.id, LedgerKind.wallet, reward.minor, '${customer.firstName} joined');
        _notify(
          inviter.id,
          NoticeKind.wallet,
          '$reward for inviting ${customer.firstName}',
          route: Paths.customerWallet,
        );
      }
    }
  }

  /// A delivery that did not work out. The customer gets their money back, the rider is paid for
  /// the trip, and the bag has to come back to the shop.
  Object? _failDelivery(AppUser me, Json args) {
    final byRider = me.role == Role.rider;
    final o = byRider ? _myJob(me, args) : _order(args);
    if (o.status.index < OrderStatus.pickedUp.index) {
      Engine._refuse(
        'wrong-step',
        byRider
            ? 'You have not collected ${o.number} yet. You can still pass on it.'
            : '${o.number} is still in the shop. You can cancel it instead.',
      );
    }
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please give a reason.');
    final next = _move(o, OrderStatus.returned, me, note: reason);
    // Nobody can buy what is still in the rider's box.
    final back = _undo(next.copyWith(cancelReason: reason, comingBack: true), me);
    // The trip still happened, so the rider is still paid for it. The tip was for bringing
    // the order, and went back to the customer with the rest.
    final riderId = o.rider!.id;
    _enter(riderId, LedgerKind.earning, o.riderPay.minor, 'Trip for ${o.number}', orderId: o.id);
    _timeStops(riderId, o.status == OrderStatus.arrived ? o.address?.at : o.riderAt);
    _notify(
      o.customer.id,
      NoticeKind.order,
      'We could not deliver ${o.number}',
      body: _withRefund(reason, back),
      route: Paths.customerOrder(o.id),
    );
    _tellShop(o, '${o.number} is coming back', reason, back, me, instead: _back(o));
    if (!byRider) {
      _notify(
        riderId,
        NoticeKind.order,
        'The shop closed ${o.number}',
        body: 'Please bring it back. You are still paid for the trip.',
        route: Paths.riderEarnings,
        instead: _back(o),
      );
      _log(me, 'Closed a delivery', '${o.number}. $reason', o.id);
    }
    return null;
  }

  /// The name of what everybody is told about a bag on its way back, until it is unpacked.
  static String _back(Order o) => '${o.id}_back';

  /// The shop has the bag of a failed delivery again and looks at every item in it.
  Object? _bagIsBack(AppUser me, Json args) {
    final o = _order(args);
    if (!o.comingBack) {
      Engine._refuse('wrong-step', switch (o.status) {
        OrderStatus.returned => '${o.number} is already unpacked.',
        OrderStatus.pickedUp ||
        OrderStatus.arrived => '${o.number} is still on its way to the customer.',
        OrderStatus.delivered || OrderStatus.cancelled => _whyNot(o, OrderStatus.returned),
        _ => '${o.number} has not left the shop yet.',
      });
    }
    final waste = args.strings('waste').toSet();
    if (!o.lines.map((l) => l.productId).toSet().containsAll(waste)) {
      throw const AppFault.notFound();
    }
    final gone = [...o.lines.where((l) => waste.contains(l.productId))];
    o.lines.where((l) => !waste.contains(l.productId)).forEach(_returnToShelf);
    _edit(o.copyWith(comingBack: false, backAt: () => now));
    [_back(o), _lost(o)].forEach(_takeBack);
    _log(
      me,
      'Unpacked a bag that came back',
      gone.isEmpty
          ? o.number
          : '${o.number}. Thrown away: '
                '${[for (final l in gone) '${l.qty} × ${l.name}'].join(', ')}',
      o.id,
    );
    return null;
  }

  /// The name of the reminder about a bag that is not back after hours.
  static String _lost(Order o) => '${o.id}_lost';

  // ── After delivery ────────────────────────────────────────────────────────

  static int _stars(Json args, String key) {
    final n = args.integer(key);
    if (n < 1 || n > 5) Engine._refuse('bad-input', 'Choose 1 to 5 stars.');
    return n;
  }

  Object? _rateOrder(AppUser me, Json args) {
    final o = _order(args);
    if (o.customer.id != me.id) throw const AppFault.notFound();
    if (o.status != OrderStatus.delivered) {
      Engine._refuse('wrong-step', 'You can rate an order once it is delivered.');
    }
    if (o.isCounter) {
      Engine._refuse(
        'wrong-step',
        'You bought ${o.number} at the counter, so there is no delivery to rate.',
      );
    }
    if (o.rating != null) Engine._refuse('done', 'You already rated this order. Thank you!');
    final rating = OrderRating(
      shopStars: _stars(args, 'shopStars'),
      riderStars: _stars(args, 'riderStars'),
      comment: Engine._text(args, 'comment', or: '', lines: true),
      at: now,
    );
    _edit(o.copyWith(rating: () => rating));
    final rider = db.find(Col.users, o.rider?.id);
    if (rider?.rider case final info?) {
      final count = info.ratingCount + 1;
      _put(
        Col.users,
        rider!.copyWith(
          rider: () => info.copyWith(
            rating: (info.rating * info.ratingCount + rating.riderStars) / count,
            ratingCount: count,
          ),
        ),
      );
    }
    return null;
  }

  Object? _reviewProduct(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    _requireRatable(p);
    final bought = db
        .all(Col.orders)
        .any(
          (o) =>
              o.customer.id == me.id &&
              o.status == OrderStatus.delivered &&
              o.lines.any((l) => l.productId == p.id),
        );
    if (!bought) Engine._refuse('not-bought', 'You can review products you have received.');
    final text = Engine._text(args, 'text', or: '', lines: true);
    if (hasRudeWord(text)) Engine._refuse('bad-input', 'Please say it without that word.');
    final old = db
        .all(Col.reviews)
        .where((r) => r.productId == p.id && r.userId == me.id)
        .firstOrNull;
    _put(
      Col.reviews,
      Review(
        id: old?.id ?? _newId('rev'),
        productId: p.id,
        userId: me.id,
        userName: me.name,
        stars: _stars(args, 'stars'),
        text: text,
        // Writing it again must not undo a moderator's decision.
        hidden: old?.hidden ?? false,
        reportedBy: old?.reportedBy ?? const [],
        createdAt: now,
      ),
    );
    _refreshRating(p.id);
    return null;
  }

  static void _requireRatable(Product? p) {
    if (p?.mayPromote ?? true) return;
    Engine._refuse('not-rated', 'Prescription medicines are not rated here.');
  }

  /// Hides what people said about medicines that only a doctor chooses, and takes down banners
  /// that lead to them. The books can hold both from a time when a product did not need a
  /// prescription. Give [me] when their change to a product is the reason, so that it is written
  /// down who took a banner down.
  void _dropPraise([AppUser? me]) {
    for (final r in db.all(Col.reviews).where((r) => !r.hidden).toList()) {
      if (_product(r.productId)?.mayPromote ?? true) continue;
      _put(Col.reviews, r.copyWith(hidden: true));
      _refreshRating(r.productId);
    }
    for (final b in db.all(Col.promos).where((b) => b.active).toList()) {
      if (whyNotAdvertised(b.target, db.all(Col.products)) == null) continue;
      _put(Col.promos, b.copyWith(active: false));
      if (me == null) continue;
      _log(me, 'Took down a banner', '${b.title}. What it leads to needs a prescription');
    }
  }

  /// Works out the stars of a product again, from the reviews that are shown.
  void _refreshRating(String productId) {
    final p = db.find(Col.products, productId);
    if (p == null) return;
    final shown = db.all(Col.reviews).where((r) => r.productId == productId && !r.hidden).toList();
    final total = shown.fold(0, (t, r) => t + r.stars);
    _put(
      Col.products,
      p.copyWith(rating: shown.isEmpty ? 0 : total / shown.length, ratingCount: shown.length),
    );
  }

  Object? _addTestMoney(AppUser me, Json args) {
    if (!testMoney) {
      Engine._refuse('no-gateway', 'Online top-up is not set up yet. Please ask at the pharmacy.');
    }
    final amount = args.money('amount');
    if (amount < const Money(100) || amount > const Money(1000000)) {
      Engine._refuse('bad-input', 'Choose an amount up to ${const Money(1000000)}.');
    }
    _enter(me.id, LedgerKind.wallet, amount.minor, 'Demo money');
    return null;
  }

  // ── Counter ───────────────────────────────────────────────────────────────

  /// A sale over the counter. It is paid and handed over at once, so it starts as delivered.
  Object? _counterSale(AppUser me, Json args) {
    final items = _pricedItems(args.list('items', CartItem.fromJson), day: now, counter: true);
    final method = args.pick('method', PayMethod.values);
    if (method == PayMethod.wallet) Engine._refuse('bad-input', 'Choose cash, UPI or card.');
    final needsRx = _sawPaper(items, args);
    final plain = db.shop.copyWith(
      deliveryFee: Money.zero,
      expressFee: Money.zero,
      handlingFee: Money.zero,
    );
    final account = _accountFor(args);
    final name = account?.name ?? Engine._text(args, 'customerName', or: '', max: 60);
    final patient = _patientOf(account, args)?.name ?? name;
    final doctor = Engine._text(args, 'doctorName', or: '', max: 60);
    final doctorAddress = Engine._text(args, 'doctorAddress', or: '', max: 200);
    final missing = missingForRegister(
      [for (final i in items) i.product],
      patient: patient,
      doctor: doctor,
      doctorAddress: doctorAddress,
    );
    if (missing != null) Engine._refuse('needs-doctor', missing);
    final sale = _put(
      Col.orders,
      Order(
        id: _newId('ord'),
        number: 'P-${_next('order', 1001)}',
        channel: OrderChannel.counter,
        customer: Contact(
          id: _fileOf(account),
          name: name.isEmpty ? walkInCustomer : name,
          phone: account?.phone ?? Engine._text(args, 'customerPhone', or: '', max: 20),
        ),
        patientName: needsRx ? (patient.isEmpty ? walkInCustomer : patient) : '',
        doctorName: needsRx ? doctor : '',
        doctorAddress: needsRx ? doctorAddress : '',
        checkedBy: needsRx ? me.name : '',
        lines: [for (final i in items) _takeFromShelf(i, day: now, packed: true)],
        bill: quote(shop: plain, items: items, now: now, slot: SlotKind.scheduled).bill,
        payMethod: method,
        payStatus: PayStatus.paid,
        status: OrderStatus.delivered,
        events: [OrderEvent(status: OrderStatus.delivered, at: now, byUserId: me.id)],
        createdAt: now,
        updatedAt: now,
      ),
    );
    _finishSale(sale);
    final points = pointsFor(sale.bill.subtotal, db.shop);
    _notify(
      sale.customer.id,
      NoticeKind.order,
      'Your receipt',
      body: [
        '${sale.number} for ${sale.bill.total}, bought at the counter.',
        if (points > 0) 'It brought you ${Engine._count(points, 'point')}.',
      ].join(' '),
      route: Paths.customerOrder(sale.id),
      instead: _receipt(sale),
    );
    return _asSeenBy(me, sale);
  }

  /// The name of the notice with the receipt, which goes when the sale is undone.
  static String _receipt(Order sale) => '${sale.id}_receipt';

  /// Whether something in [items] is on prescription. Then whoever sells them has to say that
  /// they saw it.
  static bool _sawPaper(List<PricedItem> items, Json args) {
    final needsRx = items.any((i) => i.product.needsRx);
    if (needsRx && !args.flag('rxChecked', or: false)) {
      Engine._refuse('needs-rx', 'Confirm that you checked the paper prescription.');
    }
    return needsRx;
  }

  /// An order that somebody gives by phone, or at the counter to have it brought home. Whoever
  /// takes it has said yes, and may have the packs in the bag already.
  Object? _phoneOrder(AppUser me, Json args) {
    final shop = db.shop;
    if (!shop.onTheMap) {
      Engine._refuse('not-ready', 'First an admin has to say where the shop is, in its settings.');
    }
    final slot = args.obj('slot', DeliverySlot.fromJson);
    // Somebody is there to take the call, whatever the opening hours say.
    if (slot.kind == SlotKind.scheduled) _checkSlot(shop, slot);
    final method = args.pick('payMethod', PayMethod.values);
    if (method == PayMethod.wallet) Engine._refuse('bad-input', 'Choose cash, UPI or card.');
    final account = _accountFor(args);
    final address = _whereTo(account, args);
    final way = _wayTo(address, slot);
    // How much is sensible is for the pharmacist to say, as at the counter.
    final items = _pricedItems(args.list('items', CartItem.fromJson), day: way.eta, counter: true);
    if (items.where((i) => i.product.schedule.counterOnly).firstOrNull case final own?) {
      Engine._refuse(
        'counter-only',
        '${own.product.name} is only handed over in the shop. Take it off the bill.',
      );
    }
    final needsRx = _sawPaper(items, args);
    final patient = Engine._text(args, 'patientName', or: '', max: 60);
    final doctor = Engine._text(args, 'doctorName', or: '', max: 60);
    final packed = args.flag('packed', or: false);
    final order = _put(
      Col.orders,
      _newDelivery(
        me,
        steps: [OrderStatus.placed, OrderStatus.accepted, if (packed) OrderStatus.packed],
        customerId: _fileOf(account),
        address: address,
        slot: slot,
        way: way,
        lines: [for (final i in items) _takeFromShelf(i, day: way.eta, packed: packed)],
        bill: quote(shop: shop, items: items, now: now, slot: slot.kind).bill,
        payMethod: method,
        payWith: args.moneyOrNull('payWith'),
        channel: OrderChannel.phone,
      ).copyWith(
        patientName: needsRx ? (patient.isEmpty ? address.recipient : patient) : '',
        doctorName: needsRx ? doctor : '',
        checkedBy: needsRx ? me.name : '',
        customerNote: Engine._text(args, 'note', or: '', max: 300, lines: true),
      ),
    );
    if (!packed) {
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.order,
        'New order ${order.number}',
        body:
            '${me.firstName} took it by phone. ${Engine._count(order.units, 'pack')} for '
            '${order.bill.total}. ${order.summary}',
        route: Paths.shopOrder(order.id),
        except: me.id,
      );
    }
    _offerToRiders(order);
    _notify(
      order.customer.id,
      NoticeKind.order,
      'We have your order ${order.number}',
      body: 'We wrote it down for you. It comes to ${order.bill.total}.',
      route: Paths.customerOrder(order.id),
    );
    return _asSeenBy(me, order);
  }

  /// Where an order by phone goes: to a door that [account] has saved, or to one that was typed.
  Address _whereTo(AppUser? account, Json args) {
    final id = args.str('addressId', or: '');
    if (id.isEmpty) {
      return args.objOrNull(
            'address',
            (typed) => Accounts._addressFrom(typed, account?.name ?? ''),
          ) ??
          Engine._refuse('no-address', 'Choose where it goes.');
    }
    final saved = db.find(Col.addresses, id);
    if (saved != null && saved.userId == _fileOf(account)) return saved;
    Engine._refuse('no-address', 'That address is no longer on the list. Choose again.');
  }

  /// The doors that an account has saved, for whoever is on the phone with them. None as long as
  /// it is not sure whose account it is.
  Object? _addressesOf(AppUser me, Json args) {
    final who = _accountFor(args) ?? (throw const AppFault.notFound());
    final theirs = db.all(Col.addresses).where((a) => a.userId == _fileOf(who));
    return [
      for (final isFirst in const [true, false])
        for (final a in theirs)
          if (a.isDefault == isFirst) a.toJson(),
    ];
  }

  /// The account that a sale is for, if it is for one. Never found by a typed number: a slip
  /// would put one person's medicines into the hands of another.
  AppUser? _accountFor(Json args) {
    final id = args.str('customerId', or: '');
    if (id.isEmpty) return null;
    final who = db.find(Col.users, id);
    if (who != null && who.role == Role.customer && who.isActive) return who;
    Engine._refuse(
      'no-account',
      'That account is closed or blocked. Take the customer off the bill to go on.',
    );
  }

  /// The account that a sale to [who] shows up in. Anybody can sign up with the number of a
  /// neighbour, and would then see what that person buys and where they live. So until the shop
  /// has confirmed the number, it is a sale to a name and a number, as for anybody without an
  /// account.
  static String _fileOf(AppUser? who) => who != null && who.isConfirmed ? who.id : '';

  /// Whom in the family of [account] it is for. Null when it is for themselves.
  static Patient? _patientOf(AppUser? account, Json args) {
    final id = args.str('patientId', or: '');
    if (id.isEmpty) return null;
    return account?.patients.where((p) => p.id == id).firstOrNull ??
        (throw const AppFault.notFound('That person is no longer on the list. Choose again.'));
  }

  /// Takes back a sale that was rung up wrongly. The money went back over the counter.
  Object? _undoSale(AppUser me, Order o, String reason) {
    if (o.status == OrderStatus.cancelled) {
      Engine._refuse('wrong-step', '${o.number} was already undone.');
    }
    if (now.difference(o.createdAt) > undoSaleFor) {
      Engine._refuse(
        'wrong-step',
        '${o.number} is over a day old, so it can no longer be undone. You can still refund it.',
      );
    }
    if (o.payStatus == PayStatus.refunded) {
      Engine._refuse('wrong-step', '${o.number} is already refunded in full.');
    }
    // Some of it may have gone back before.
    final left = o.refundLeft, items = o.itemsLeft, how = RefundWay.of(o.payMethod);
    final next = _restock(_move(o, OrderStatus.cancelled, me, note: reason), items);
    final undone = _giveBack(
      _offTheRegister(next).copyWith(cancelReason: reason),
      left,
      by: me,
      how: how,
      reason: reason,
      items: items,
      restocked: true,
    );
    _returnPoints(undone, 0, '');
    _notify(
      o.customer.id,
      NoticeKind.order,
      'The shop took back ${o.number}',
      body: '$left went back ${how.phrase}. $reason',
      instead: _receipt(o),
    );
    // Money left the till, so the owner hears of it.
    _notifyRole(
      Role.admin,
      NoticeKind.order,
      '${me.firstName} undid ${o.number}',
      body: '$left went back ${how.phrase}. $reason',
      route: Paths.adminOrder(o.id),
      except: me.id,
    );
    _log(me, 'Undid a counter sale', '${o.number}, $left. $reason', o.id);
    return null;
  }

  // ── Looking back ──────────────────────────────────────────────────────────

  /// Orders that were finished between two moments, a month at most, and older ones that money
  /// went back for in that time. Phones only carry the latest ones.
  Object? _pastOrders(AppUser me, Json args) {
    final from = args.date('from'), to = args.date('to');
    if (!from.isBefore(to) || to.difference(from) > const Duration(days: 32)) {
      Engine._refuse('bad-input', 'Choose a month or less.');
    }
    final onlyRx = args.flag('onlyRx', or: false), refunds = args.flag('refunds', or: false);
    bool within(DateTime at) => !at.isBefore(from) && at.isBefore(to);
    return [
      for (final o in db.all(Col.orders))
        if (!o.status.isOpen && (!onlyRx || o.needsRx))
          if (within(o.timeOf(o.status) ?? o.updatedAt) ||
              refunds && o.refunds.any((r) => within(r.at)))
            ?viewOf((id: me.id, role: me.role), Col.orders, o)?.toJson(),
    ];
  }

  // ── Reminders ─────────────────────────────────────────────────────────────

  /// Speaks up about orders that are stuck, once for each step, while the shop is open. Returns
  /// the names of the notices that are due. They have to stay, or they would be sent again.
  Set<String> _remindShop() {
    final isOpen = db.shop.openOn(now);
    final due = <String>{};
    bool leavesWithin(Order o, int minutes) =>
        !o.isScheduled || !now.isBefore(o.slot!.start.subtract(Duration(minutes: minutes)));

    for (final o in db.all(Col.orders).where((o) => o.status.isOpen).toList()) {
      final waited = now.difference(o.timeOf(o.status) ?? o.createdAt).inMinutes;
      // The rider may have got it long after it was packed.
      final untouched = now.difference(o.updatedAt).inMinutes;
      final words = switch (o.status) {
        OrderStatus.placed when waited >= answerWithin.inMinutes => (
          '${o.number} is waiting for your yes',
          o.summary,
        ),
        OrderStatus.accepted when o.isScheduled && leavesWithin(o, packAhead.inMinutes) => (
          'Time to pack ${o.number}',
          'Riders are offered it once it is packed.',
        ),
        OrderStatus.accepted when !o.isScheduled && waited >= 45 => (
          '${o.number} is still not packed',
          'The customer is waiting for it.',
        ),
        OrderStatus.packed
            when o.rider == null && waited >= riderWithin.inMinutes && leavesWithin(o, 30) =>
          ('Nobody has taken ${o.number} yet', 'Choose a rider for it yourself.'),
        OrderStatus.packed when o.rider != null && untouched >= 75 && leavesWithin(o, 0) => (
          _notCollected(o),
          'Call ${o.rider!.name}, or give it to another rider.',
        ),
        OrderStatus.pickedUp when waited >= 90 => (
          '${o.number} has been on the road for a long time',
          'Call ${o.rider?.name ?? 'the rider'} to ask how it is going.',
        ),
        OrderStatus.arrived when waited >= 30 => (
          '${o.number} has been at the door for a long time',
          'Call ${o.rider?.name ?? 'the rider'} to ask what is wrong.',
        ),
        _ => null,
      };
      if (words case (final title, final body)) {
        // Waiting for a rider and waiting for this rider are two things.
        final isLate = o.status == OrderStatus.packed && o.rider != null;
        final once = '${o.id}_${isLate ? 'late' : o.status.name}';
        due.add(once);
        if (!isOpen) continue;
        final rx = db.find(Col.prescriptions, o.prescriptionId);
        final route = Paths.shopOrder(o.id);
        if (o.status == OrderStatus.placed && rxNeedOf(o, rx, _product) == RxNeed.check) {
          _notifyPharmacists(NoticeKind.order, title, body: body, route: route, once: once);
        } else {
          _notifyRole(
            Role.shopkeeper,
            NoticeKind.order,
            title,
            body: body,
            route: route,
            once: once,
          );
        }
      }
    }

    // A bag that nobody ever asks for is lost, and with it what was in it.
    for (final o in db.all(Col.orders).where((o) => o.comingBack).toList()) {
      final waited = now.difference(o.timeOf(OrderStatus.returned) ?? o.updatedAt);
      if (waited < const Duration(hours: 2)) continue;
      due.add(_lost(o));
      if (!isOpen) continue;
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.order,
        '${o.number} is not back yet',
        body: 'Ask ${o.rider?.name ?? 'the rider'} for the bag. If it is here, unpack it.',
        route: Paths.shopOrder(o.id),
        once: _lost(o),
      );
    }
    return due;
  }
}
