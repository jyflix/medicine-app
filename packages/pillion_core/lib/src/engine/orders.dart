part of 'engine.dart';

extension Orders on Engine {
  Map<String, _Command> get _orderCommands => {
    'placeOrder': _Command(const {Role.customer}, _placeOrder),
    'cancelOrder': _Command(const {Role.customer, Role.shopkeeper, Role.admin}, _cancelOrder),
    'rateOrder': _Command(const {Role.customer}, _rateOrder),
    'reviewProduct': _Command(const {Role.customer}, _reviewProduct),
    'addTestMoney': _Command(const {Role.customer}, _addTestMoney),
    'acceptOrder': _Command(_staff, _acceptOrder),
    'setLinePacked': _Command(_staff, _setLinePacked),
    'dropLine': _Command(_staff, _dropLine),
    'packOrder': _Command(_staff, _packOrder),
    'assignRider': _Command(_staff, _assignRider),
    'markPaid': _Command(_staff, _markPaid),
    'setShopNote': _Command(_staff, _setShopNote),
    'counterSale': _Command(_staff, _counterSale),
    'setOnline': _Command(const {Role.rider}, _setOnline),
    'updateVehicle': _Command(const {Role.rider}, _updateVehicle, whilePending: true),
    'takeJob': _Command(const {Role.rider}, _takeJob),
    'passJob': _Command(const {Role.rider}, _passJob),
    'pickUp': _Command(const {Role.rider}, _pickUp),
    'moveRider': _Command(const {Role.rider}, _moveRider),
    'arrive': _Command(const {Role.rider}, _arrive),
    'deliver': _Command(const {Role.rider}, _deliver),
    'failDelivery': _Command(const {Role.rider}, _failDelivery),
  };

  /// Jobs a rider may carry at once.
  static const maxJobs = 3;

  // ── Placing ───────────────────────────────────────────────────────────────

  Object? _placeOrder(AppUser me, Json args) {
    final draft = OrderDraft.fromJson(args);
    final shop = db.shop;
    final items = _pricedItems(draft.items);

    final address = db.find(Col.addresses, draft.addressId);
    if (address == null || address.userId != me.id) {
      Engine._refuse('no-address', 'Choose a delivery address.');
    }
    if (!shop.delivers(address.at)) {
      Engine._refuse(
        'too-far',
        'That address is outside our ${shop.radiusKm.toStringAsFixed(0)} km delivery area.',
      );
    }
    _checkSlot(shop, draft.slot);

    final rxId = _prescriptionFor(me, items, draft.prescriptionId);

    final past = db.all(Col.orders).where((o) => o.customer.id == me.id && !o.status.isFailed);
    final coupon = draft.couponCode == null ? null : _coupon(draft.couponCode!);
    final result = quote(
      shop: shop,
      items: items,
      now: now,
      slot: draft.slot.kind,
      coupon: coupon,
      couponUses: past.where((o) => o.bill.couponCode == coupon?.code).length,
      firstOrder: past.isEmpty,
      points: min(draft.points, _balance(me.id, LedgerKind.points)),
      wallet: draft.useWallet || draft.payMethod == PayMethod.wallet
          ? Money(max(0, _balance(me.id, LedgerKind.wallet)))
          : Money.zero,
      tip: Money.max(draft.tip, Money.zero),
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
      Engine._refuse('wallet-low', 'Your wallet is ${bill.payable} short for this order.');
    }

    final path = _planner(shop.at, address.at);
    final km = pathKm(path);
    final order = _put(
      Col.orders,
      Order(
        id: _newId('ord'),
        number: 'P-${_next('order', 1001)}',
        customer: Contact(id: me.id, name: address.recipient, phone: address.phone),
        lines: [for (final i in items) _takeFromShelf(i)],
        bill: bill,
        payMethod: draft.payMethod,
        payStatus: bill.payable.isZero ? PayStatus.paid : PayStatus.due,
        address: address,
        slot: draft.slot,
        events: [OrderEvent(status: OrderStatus.placed, at: now, byUserId: me.id)],
        prescriptionId: rxId,
        pickupCode: _newCode(),
        deliveryCode: _newCode(),
        path: path,
        distanceKm: km,
        riderPay: shop.riderBase + shop.riderPerKm * km,
        customerNote: Engine._text({'n': draft.note}, 'n', max: 300),
        eta: draft.slot.kind == SlotKind.scheduled
            ? draft.slot.end
            : now.add(Duration(minutes: 10 + etaMinutes(km))),
        createdAt: now,
        updatedAt: now,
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
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.order,
      'New order ${order.number}',
      body: '${order.units} items for ${bill.total}. ${order.summary}',
      route: Paths.shopOrder(order.id),
    );
    return order.toJson();
  }

  /// Merges repeats and checks each product can be sold in that quantity.
  List<PricedItem> _pricedItems(List<CartItem> wanted, {bool counter = false}) {
    if (wanted.isEmpty) Engine._refuse('empty', 'Your basket is empty.');
    final counts = <String, int>{};
    for (final i in wanted) {
      if (i.qty < 1) Engine._refuse('bad-input', 'Quantities must be at least 1.');
      counts.update(i.productId, (q) => q + i.qty, ifAbsent: () => i.qty);
    }
    return [
      for (final MapEntry(key: id, value: qty) in counts.entries)
        () {
          final p = db.find(Col.products, id);
          if (p == null || !p.active) {
            Engine._refuse('out-of-stock', 'One of your items is no longer sold here.');
          }
          final have = p.stockOn(now);
          if (have < qty) {
            Engine._refuse(
              'out-of-stock',
              have == 0 ? '${p.name} just went out of stock.' : 'Only $have of ${p.name} left.',
            );
          }
          if (!counter && qty > p.maxPerOrder) {
            Engine._refuse('too-many', 'You can order up to ${p.maxPerOrder} of ${p.name}.');
          }
          return (product: p, qty: qty);
        }(),
    ];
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

  String? _prescriptionFor(AppUser me, List<PricedItem> items, String? id) {
    final needing = items.where((i) => i.product.needsRx).map((i) => i.product.name);
    if (needing.isEmpty) return null;
    final rx = db.find(Col.prescriptions, id);
    if (rx == null || rx.userId != me.id) {
      Engine._refuse('needs-rx', '${needing.first} needs a prescription. Add one to continue.');
    }
    if (!rx.usableOn(now)) {
      Engine._refuse(
        'needs-rx',
        rx.status == RxStatus.rejected
            ? 'That prescription was not accepted. Please add another.'
            : 'That prescription has expired. Please add a new one.',
      );
    }
    return rx.id;
  }

  Coupon _coupon(String code) {
    final typed = code.trim().toUpperCase();
    return db.all(Col.coupons).where((c) => c.code == typed).firstOrNull ??
        Engine._refuse('coupon', 'We could not find the code "$typed".');
  }

  // ── Stock ─────────────────────────────────────────────────────────────────

  /// Takes units off the shelf, soonest expiry first, and remembers which batches.
  OrderLine _takeFromShelf(PricedItem item, {bool packed = false}) {
    final p = db.get(Col.products, item.product.id);
    final before = p.stockOn(now);
    var need = item.qty;
    final used = <BatchUse>[];
    final sorted = [...p.batches]..sort((a, b) => a.expiry.compareTo(b.expiry));
    final left = <StockBatch>[];
    for (final b in sorted) {
      final take = b.expiredOn(now) ? 0 : min(need, b.qty);
      if (take > 0) used.add(BatchUse(batchNo: b.batchNo, expiry: b.expiry, qty: take));
      need -= take;
      if (b.qty - take > 0) left.add(b.copyWith(qty: b.qty - take));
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
    return OrderLine(
      productId: p.id,
      name: p.name,
      pack: p.pack,
      form: p.form,
      colorA: p.colorA,
      colorB: p.colorB,
      qty: item.qty,
      price: p.price,
      mrp: p.mrp,
      needsRx: p.needsRx,
      gstPercent: p.gstPercent,
      packed: packed,
      batches: used,
    );
  }

  void _returnToShelf(OrderLine line) {
    final p = db.find(Col.products, line.productId);
    if (p == null) return;
    final batches = [...p.batches];
    for (final use in line.batches) {
      final at = batches.indexWhere((b) => b.batchNo == use.batchNo && b.expiry == use.expiry);
      if (at < 0) {
        batches.add(StockBatch(batchNo: use.batchNo, expiry: use.expiry, qty: use.qty));
      } else {
        batches[at] = batches[at].copyWith(qty: batches[at].qty + use.qty);
      }
    }
    _put(Col.products, p.copyWith(batches: batches));
  }

  // ── Moving an order along ─────────────────────────────────────────────────

  Order _order(Json args) => db.get(Col.orders, args.str('id'));

  Order _move(Order o, OrderStatus next, AppUser by, {String note = ''}) {
    if (!o.canMoveTo(next)) {
      Engine._refuse('wrong-step', '${o.number} is already ${o.status.label.toLowerCase()}.');
    }
    return _put(
      Col.orders,
      o.copyWith(
        status: next,
        updatedAt: now,
        events: [
          ...o.events,
          OrderEvent(status: next, at: now, note: note, byUserId: by.id),
        ],
      ),
    );
  }

  Order _edit(Order o) => _put(Col.orders, o.copyWith(updatedAt: now));

  Object? _acceptOrder(AppUser me, Json args) {
    final o = _order(args);
    if (o.needsRx) {
      final rx = db.find(Col.prescriptions, o.prescriptionId);
      if (rx?.status != RxStatus.approved) {
        Engine._refuse('needs-rx', 'Check and approve the prescription first.');
      }
    }
    final next = _move(o, OrderStatus.accepted, me);
    _notify(
      o.customer.id,
      NoticeKind.order,
      'We are packing ${o.number}',
      body: 'The pharmacist accepted your order.',
      route: Paths.customerOrder(o.id),
    );
    _offerToRiders(next);
    return null;
  }

  void _offerToRiders(Order o) {
    if (!o.isOpenJob) return;
    for (final r in _activeUsers(Role.rider)) {
      if (!(r.rider?.online ?? false) || o.declinedBy.contains(r.id)) continue;
      _notify(
        r.id,
        NoticeKind.order,
        'New delivery, ${o.distanceKm.toStringAsFixed(1)} km',
        body: 'Earn ${o.riderPay + o.bill.tip}.',
        route: Paths.riderHome,
      );
    }
  }

  Object? _setLinePacked(AppUser me, Json args) {
    final o = _order(args);
    if (o.status != OrderStatus.accepted) {
      Engine._refuse('wrong-step', 'Accept the order before packing it.');
    }
    final id = args.str('productId');
    final packed = args.flag('packed');
    _edit(
      o.copyWith(
        lines: [for (final l in o.lines) l.productId == id ? l.copyWith(packed: packed) : l],
      ),
    );
    return null;
  }

  Object? _dropLine(AppUser me, Json args) {
    final o = _order(args);
    if (o.status != OrderStatus.placed && o.status != OrderStatus.accepted) {
      Engine._refuse('wrong-step', 'This order is already packed.');
    }
    final id = args.str('productId');
    final line = o.lines.where((l) => l.productId == id).firstOrNull;
    if (line == null) throw const AppFault.notFound();
    if (o.lines.length == 1) {
      Engine._refuse('last-line', 'That is the only item. Cancel the order instead.');
    }
    final lines = [...o.lines.where((l) => l.productId != id)];
    // The discount the customer was promised stays, up to what is left to pay for.
    final old = o.bill;
    final subtotal = Money.sum(lines.map((l) => l.total));
    final couponOff = Money.min(old.couponOff, subtotal);
    final pointsOff = Money.min(old.pointsOff, subtotal - couponOff);
    final total =
        subtotal -
        couponOff -
        pointsOff +
        old.deliveryFee +
        old.expressFee +
        old.handlingFee +
        old.tip;
    final walletUsed = Money.min(old.walletUsed, total);
    final bill = old.copyWith(
      mrpTotal: Money.sum(lines.map((l) => l.mrpValue)),
      subtotal: subtotal,
      couponOff: couponOff,
      pointsOff: pointsOff,
      total: total,
      walletUsed: walletUsed,
      gstIncluded: gstInside([
        for (final l in lines) (total: l.total, percent: l.gstPercent),
      ], off: couponOff + pointsOff),
    );
    var back = old.walletUsed - walletUsed;
    if (o.payStatus == PayStatus.paid) back += old.payable - bill.payable;
    _enter(
      o.customer.id,
      LedgerKind.wallet,
      back.minor,
      '${line.name} was unavailable',
      orderId: o.id,
    );
    _edit(o.copyWith(lines: lines, bill: bill, refunded: o.refunded + back));
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${line.name} is unavailable',
      body: 'We took it off ${o.number}. Your new total is $total.',
      route: Paths.customerOrder(o.id),
    );
    return null;
  }

  Object? _packOrder(AppUser me, Json args) {
    final o = _order(args);
    if (o.status == OrderStatus.accepted && !o.allPacked) {
      Engine._refuse('not-packed', 'Tick off every item first.');
    }
    final next = _move(o, OrderStatus.packed, me);
    if (o.rider case final rider?) {
      _notify(
        rider.id,
        NoticeKind.order,
        '${o.number} is ready to collect',
        route: Paths.riderJob(o.id),
      );
    } else {
      _offerToRiders(next);
    }
    return null;
  }

  Object? _setShopNote(AppUser me, Json args) {
    _edit(_order(args).copyWith(shopNote: Engine._text(args, 'note', max: 300)));
    return null;
  }

  Object? _markPaid(AppUser me, Json args) {
    final o = _order(args);
    if (o.payStatus != PayStatus.due) {
      Engine._refuse('wrong-step', '${o.number} is already settled.');
    }
    if (o.status.isFailed) Engine._refuse('wrong-step', 'This order is closed.');
    final method = args.pick('method', PayMethod.values);
    if (method == PayMethod.wallet) Engine._refuse('bad-input', 'Choose how they paid.');
    _edit(o.copyWith(payMethod: method, payStatus: PayStatus.paid));
    return null;
  }

  // ── Cancelling and returns ────────────────────────────────────────────────

  Object? _cancelOrder(AppUser me, Json args) {
    final o = _order(args);
    final byCustomer = me.role == Role.customer;
    if (byCustomer) {
      if (o.customer.id != me.id) throw const AppFault.notFound();
      if (o.status.isOpen && !o.customerCanCancel) {
        Engine._refuse(
          'wrong-step',
          'Your order is already packed, so it can no longer be cancelled.',
        );
      }
    }
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please give a reason.');
    final next = _move(o, OrderStatus.cancelled, me, note: reason);
    _undo(next.copyWith(cancelReason: reason));
    if (byCustomer) {
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.order,
        '${o.number} was cancelled',
        body: reason,
        route: Paths.shopOrder(o.id),
      );
    } else {
      _notify(
        o.customer.id,
        NoticeKind.order,
        'We could not fulfil ${o.number}',
        body: reason,
        route: Paths.customerOrder(o.id),
      );
    }
    if (o.rider case final rider?) {
      _notify(rider.id, NoticeKind.order, '${o.number} was cancelled', route: Paths.riderHome);
    }
    return null;
  }

  /// Puts stock, wallet, points and coupon back the way they were before the order.
  void _undo(Order o) {
    o.lines.forEach(_returnToShelf);
    final paid = o.bill.walletUsed + (o.payStatus == PayStatus.paid ? o.bill.payable : Money.zero);
    _enter(o.customer.id, LedgerKind.wallet, paid.minor, 'Refund for ${o.number}', orderId: o.id);
    _enter(
      o.customer.id,
      LedgerKind.points,
      o.bill.pointsUsed,
      'Points back from ${o.number}',
      orderId: o.id,
    );
    if (o.bill.couponCode case final code?) {
      final c = db.all(Col.coupons).where((c) => c.code == code).firstOrNull;
      if (c != null) _put(Col.coupons, c.copyWith(used: max(0, c.used - 1)));
    }
    _edit(
      o.copyWith(
        refunded: o.refunded + paid,
        payStatus: paid.isPositive ? PayStatus.refunded : o.payStatus,
      ),
    );
  }

  // ── Riders ────────────────────────────────────────────────────────────────

  Order _myJob(AppUser me, Json args) {
    final o = _order(args);
    if (o.rider?.id != me.id) throw const AppFault.notFound('This job is no longer yours.');
    return o;
  }

  Iterable<Order> _openJobsOf(String riderId) =>
      db.all(Col.orders).where((o) => o.rider?.id == riderId && o.status.isOpen);

  Object? _setOnline(AppUser me, Json args) {
    final online = args.flag('online');
    if (!online && _openJobsOf(me.id).isNotEmpty) {
      Engine._refuse('busy', 'Finish your current delivery before going offline.');
    }
    final info = me.rider ?? const RiderInfo(vehicle: VehicleType.scooter);
    _put(Col.users, me.copyWith(rider: () => info.copyWith(online: online)));
    return null;
  }

  Object? _updateVehicle(AppUser me, Json args) {
    final info = me.rider ?? const RiderInfo(vehicle: VehicleType.scooter);
    _put(
      Col.users,
      me.copyWith(
        rider: () => info.copyWith(
          vehicle: args.pick('vehicle', VehicleType.values),
          plate: Engine._text(args, 'plate', or: '', max: 20).toUpperCase(),
          licenceNo: Engine._text(args, 'licenceNo', or: '', max: 30).toUpperCase(),
        ),
      ),
    );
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

  void _giveJob(Order o, AppUser rider) {
    _edit(o.copyWith(rider: () => _riderContact(rider), riderAt: () => rider.rider?.at));
    final chat = db.all(Col.threads).where((t) => t.orderId == o.id && t.kind == ThreadKind.order);
    for (final t in chat.toList()) {
      _put(Col.threads, t.copyWith(members: {o.customer.id, rider.id}.toList()));
    }
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${rider.firstName} will bring ${o.number}',
      route: Paths.customerOrder(o.id),
    );
  }

  Object? _takeJob(AppUser me, Json args) {
    final o = _order(args);
    if (!(me.rider?.online ?? false)) Engine._refuse('offline', 'Go online to take jobs.');
    if (!o.isOpenJob) Engine._refuse('gone', 'Another rider got there first.');
    if (_openJobsOf(me.id).length >= maxJobs) {
      Engine._refuse('too-many', 'You can carry up to $maxJobs orders at a time.');
    }
    _giveJob(o, me);
    return null;
  }

  Object? _passJob(AppUser me, Json args) {
    final o = _order(args);
    if (o.rider?.id == me.id) {
      if (o.status.index >= OrderStatus.pickedUp.index) {
        Engine._refuse('wrong-step', 'You already collected this order.');
      }
      final next = _edit(o.copyWith(rider: () => null, declinedBy: [...o.declinedBy, me.id]));
      _offerToRiders(next);
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.order,
        '${o.number} needs a new rider',
        body: '${me.firstName} passed on it.',
        route: Paths.shopOrder(o.id),
      );
    } else if (o.isOpenJob && !o.declinedBy.contains(me.id)) {
      _put(Col.orders, o.copyWith(declinedBy: [...o.declinedBy, me.id]));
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

  Object? _pickUp(AppUser me, Json args) {
    final o = _myJob(me, args);
    if (o.status == OrderStatus.accepted) {
      Engine._refuse('not-packed', 'The shop is still packing this order.');
    }
    if (o.status == OrderStatus.packed && args.str('code').trim() != o.pickupCode) {
      Engine._refuse('bad-code', 'That code does not match. Ask the shopkeeper to read it again.');
    }
    final next = _move(o, OrderStatus.pickedUp, me);
    _edit(
      next.copyWith(
        riderAt: () => db.shop.at,
        eta: () => now.add(Duration(minutes: etaMinutes(o.distanceKm))),
      ),
    );
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${o.number} is on the way',
      body: '${me.firstName} has your order.',
      route: Paths.customerOrder(o.id),
    );
    return null;
  }

  Object? _moveRider(AppUser me, Json args) {
    final at = args.obj('at', GeoPoint.fromJson);
    final heading = args.number('heading', or: 0) % 360;
    final info = me.rider ?? const RiderInfo(vehicle: VehicleType.scooter);
    _put(
      Col.users,
      me.copyWith(
        rider: () => info.copyWith(at: () => at, heading: heading),
      ),
    );
    for (final o in _openJobsOf(me.id).toList()) {
      if (o.status != OrderStatus.pickedUp) continue;
      final to = o.address?.at;
      _put(
        Col.orders,
        o.copyWith(
          riderAt: () => at,
          riderHeading: heading,
          // Roads run about a third longer than the straight line.
          eta: () => to == null
              ? o.eta
              : now.add(Duration(seconds: (at.kmTo(to) * 1.35 * 3.5 * 60).round() + 60)),
        ),
      );
    }
    return null;
  }

  Object? _arrive(AppUser me, Json args) {
    final o = _move(_myJob(me, args), OrderStatus.arrived, me);
    _edit(o.copyWith(riderAt: () => o.address?.at, eta: () => now));
    _notify(
      o.customer.id,
      NoticeKind.order,
      '${me.firstName} is at your door',
      body: 'Share your 4-digit code to get your order.',
      route: Paths.customerOrder(o.id),
    );
    return null;
  }

  Object? _deliver(AppUser me, Json args) {
    var o = _myJob(me, args);
    if (o.status == OrderStatus.arrived && args.str('code').trim() != o.deliveryCode) {
      Engine._refuse('bad-code', 'That code does not match. Ask the customer to read it again.');
    }
    final due = o.payStatus == PayStatus.due ? o.bill.payable : Money.zero;
    final paidBy = args.pickOrNull('paidBy', PayMethod.values) ?? o.payMethod;
    if (due.isPositive && paidBy == PayMethod.wallet) {
      Engine._refuse('bad-input', 'Choose how the customer paid.');
    }
    o = _edit(
      _move(
        o,
        OrderStatus.delivered,
        me,
      ).copyWith(payMethod: due.isPositive ? paidBy : o.payMethod, payStatus: PayStatus.paid),
    );
    if (paidBy == PayMethod.cash) {
      _enter(me.id, LedgerKind.cash, due.minor, 'Cash for ${o.number}', orderId: o.id);
    }
    _enter(
      me.id,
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
      body: 'How did we do? Tap to rate it.',
      route: Paths.customerOrder(o.id),
    );
    return null;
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
      goods.minor ~/ 10000 * db.shop.pointsPer100,
      'Earned on ${o.number}',
      orderId: o.id,
    );
    final delivered = db
        .all(Col.orders)
        .where((x) => x.customer.id == customer.id && x.status == OrderStatus.delivered);
    final reward = db.shop.referralReward;
    if (customer.referredBy != null && delivered.length == 1 && reward.isPositive) {
      _enter(customer.id, LedgerKind.wallet, reward.minor, 'Welcome reward');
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

  Object? _failDelivery(AppUser me, Json args) {
    final o = _myJob(me, args);
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please give a reason.');
    final next = _move(o, OrderStatus.returned, me, note: reason);
    _undo(next.copyWith(cancelReason: reason));
    // The trip still happened, so the rider is still paid for it.
    _enter(me.id, LedgerKind.earning, o.riderPay.minor, 'Trip for ${o.number}', orderId: o.id);
    _notify(
      o.customer.id,
      NoticeKind.order,
      'We could not deliver ${o.number}',
      body: reason,
      route: Paths.customerOrder(o.id),
    );
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.order,
      '${o.number} is coming back',
      body: reason,
      route: Paths.shopOrder(o.id),
    );
    return null;
  }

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
    if (o.rating != null) Engine._refuse('done', 'You already rated this order. Thank you!');
    final rating = OrderRating(
      shopStars: _stars(args, 'shopStars'),
      riderStars: _stars(args, 'riderStars'),
      comment: Engine._text(args, 'comment', or: ''),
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
    final bought = db
        .all(Col.orders)
        .any(
          (o) =>
              o.customer.id == me.id &&
              o.status == OrderStatus.delivered &&
              o.lines.any((l) => l.productId == p.id),
        );
    if (!bought) Engine._refuse('not-bought', 'You can review products you have received.');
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
        text: Engine._text(args, 'text', or: ''),
        createdAt: now,
      ),
    );
    _refreshRating(p.id);
    return null;
  }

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
    _enter(me.id, LedgerKind.wallet, amount.minor, 'Test top-up');
    return null;
  }

  // ── Counter ───────────────────────────────────────────────────────────────

  Object? _counterSale(AppUser me, Json args) {
    final items = _pricedItems(args.list('items', CartItem.fromJson), counter: true);
    final method = args.pick('method', PayMethod.values);
    if (method == PayMethod.wallet) Engine._refuse('bad-input', 'Choose cash, UPI or card.');
    if (items.any((i) => i.product.needsRx) && !args.flag('rxChecked', or: false)) {
      Engine._refuse('needs-rx', 'Confirm that you checked the paper prescription.');
    }
    final plain = db.shop.copyWith(
      deliveryFee: Money.zero,
      expressFee: Money.zero,
      handlingFee: Money.zero,
    );
    final name = Engine._text(args, 'customerName', or: '', max: 60);
    final sale = _put(
      Col.orders,
      Order(
        id: _newId('ord'),
        number: 'P-${_next('order', 1001)}',
        channel: OrderChannel.counter,
        customer: Contact(
          id: '',
          name: name.isEmpty ? 'Walk-in customer' : name,
          phone: Engine._text(args, 'customerPhone', or: '', max: 20),
        ),
        lines: [for (final i in items) _takeFromShelf(i, packed: true)],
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
    return sale.toJson();
  }
}
