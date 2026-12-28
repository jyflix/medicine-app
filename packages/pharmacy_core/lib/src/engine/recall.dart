part of 'engine.dart';

/// Batches that a maker or an inspector calls back. From then on nobody gets packs of them, and
/// whoever has some at home is told.
extension Recalls on Engine {
  Map<String, _Command> get _recallCommands => {
    'recallBatch': _Command(_staff, _recallBatch),
    'undoRecall': _Command(_staff, _undoRecall),
    'whoGotBatch': _Command(_staff, _whoGotBatch),
    'setTold': _Command(_staff, _setTold),
  };

  Object? _recallBatch(AppUser me, Json args) {
    final (p, no, at) = _batchOf(args);
    final reason = Engine._text(
      args,
      'reason',
      max: 200,
      need: 'Give a reason. Customers will read it.',
    );
    final orders = _ordersWith(p, no);
    final sold = orders.lastOrNull?.packsOf(p.id, no).first;
    if (at < 0 && sold == null) {
      throw AppFault.notFound(
        'We never had batch $no of ${p.name}. Check the number. If it is right, there is '
        'nothing to recall.',
      );
    }
    // One that is sold out comes back as an empty row.
    final row = at < 0 ? StockBatch(batchNo: no, expiry: sold!.expiry, qty: 0) : p.batches[at];
    if (row.recalled != null) Engine._refuse('wrong-step', 'Batch $no is already recalled.');
    _putBatch(
      p,
      at,
      row.copyWith(
        recalled: () => Recall(reason: reason, at: now),
      ),
    );
    for (final o in orders) {
      // What a failed order had is back on the shelf, unless its bag is still on the road.
      if (o.status.isFailed && !o.comingBack) continue;
      final marked = _mark(o, p, no, recalled: true);
      if (marked.status.isOpen) _holdBack(marked, '${p.name}, batch $no');
    }
    _tellTeam(me, p, no, 'Batch $no of ${p.name} is recalled', 'Take it off the shelf. $reason');
    _warnBuyers(p, no, [...orders.where((o) => _stillOut(o, p, no) > 0)], reason);
    _log(me, 'Recalled a batch', '${p.name}, batch $no. $reason');
    return null;
  }

  void _warnBuyers(Product p, String no, List<Order> orders, String reason) {
    const eaten = {DosageForm.tablet, DosageForm.capsule, DosageForm.syrup, DosageForm.sachet};
    _tellBuyers(
      p,
      no,
      orders,
      'Stop ${eaten.contains(p.form) ? 'taking' : 'using'} ${p.name} from batch $no',
      'The batch number is on the pack. Ask our pharmacist what to do now, or bring the pack '
          'back to us. The reason: $reason',
    );
  }

  /// Tells the customer of [o] about packs that were recalled just when they got them.
  void _warnBuyer(Order o) {
    _dropRecallNews(o);
    for (final l in o.lines) {
      final p = db.find(Col.products, l.productId);
      for (final b in l.batches.where((b) => b.recalled)) {
        final no = b.batchNo.toUpperCase();
        final row = p?.batches.where((r) => r.batchNo.toUpperCase() == no).firstOrNull;
        if (row?.recalled case final recall?) _warnBuyers(p!, no, [o], recall.reason);
      }
    }
  }

  /// How many packs of a batch the customer of [o] has not brought back.
  int _stillOut(Order o, Product p, String no) =>
      o.packsOf(p.id, no).fold(0, (packs, b) => packs + b.out);

  Object? _undoRecall(AppUser me, Json args) {
    final (p, no, at) = _batchOf(args);
    _recallAt(p, no, at);
    _putBatch(p, at, p.batches[at].copyWith(recalled: () => null));
    final orders = _ordersWith(p, no);
    for (final o in orders.where((o) => o.packsOf(p.id, no).any((b) => b.recalled))) {
      final free = _mark(o, p, no, recalled: false);
      if (!free.status.isOpen || free.hasRecalled) continue;
      _dropRecallNews(free);
      if (free.status.index < OrderStatus.pickedUp.index) continue;
      _notify(
        free.rider!.id,
        NoticeKind.order,
        'You can deliver ${free.number} after all',
        body: 'Nothing in the bag is recalled. It was a mistake.',
        route: Paths.riderJob(free.id),
        instead: _onHold(free),
      );
    }
    _tellTeam(
      me,
      p,
      no,
      'Batch $no of ${p.name} is not recalled after all',
      'It can go back on the shelf.',
    );
    _tellBuyers(
      p,
      no,
      orders,
      '${p.name} from batch $no is not recalled',
      'Our earlier message was a mistake, and we are sorry. Ask our pharmacist if you are not '
          'sure what to do.',
    );
    _log(me, 'Took back a recall', '${p.name}, batch $no');
    return null;
  }

  /// Everybody who was handed packs of a batch and did not bring them back, newest first. Phones
  /// only have the latest orders, and a recall may be about older ones.
  Object? _whoGotBatch(AppUser me, Json args) {
    final (p, no, at) = _batchOf(args);
    final recall = at < 0 ? null : p.batches[at].recalled;
    Told told(Order o) {
      if (recall == null) return Told.no;
      if (recall.told.contains(o.id)) return Told.yes;
      if (db.find(Col.users, o.customer.id) == null) return Told.no;
      final notice = db.find(Col.notices, Engine._onceId(_newsOf(p, no), o.customer.id));
      return notice?.read ?? false ? Told.yes : Told.sent;
    }

    final found = [
      for (final o in _ordersWith(p, no))
        if (_stillOut(o, p, no) case final qty when qty > 0 && o.status == OrderStatus.delivered)
          BatchBuyer(
            orderId: o.id,
            number: o.number,
            name: o.customer.name,
            phone: o.customer.phone,
            qty: qty,
            at: o.timeOf(OrderStatus.delivered) ?? o.updatedAt,
            told: told(o),
          ),
    ]..sort((a, b) => b.at.compareTo(a.at));
    return [for (final b in found) b.toJson()];
  }

  /// Ticks off whom the shop has spoken to, so that nobody is called twice.
  Object? _setTold(AppUser me, Json args) {
    final (p, no, at) = _batchOf(args);
    final recall = _recallAt(p, no, at);
    final o = db.get(Col.orders, args.str('orderId'));
    if (o.status != OrderStatus.delivered || o.packsOf(p.id, no).isEmpty) {
      throw const AppFault.notFound();
    }
    final told = [
      for (final id in recall.told)
        if (id != o.id) id,
      if (args.flag('told')) o.id,
    ];
    _putBatch(p, at, p.batches[at].copyWith(recalled: () => recall.copyWith(told: told)));
    return null;
  }

  /// The product and the batch number of a request, and where the batch stands among the others
  /// of the product: -1 when there is nothing of it on the shelf.
  (Product, String no, int at) _batchOf(Json args) {
    final p = db.get(Col.products, args.str('id'));
    final no = Engine._text(
      args,
      'batchNo',
      max: 40,
      need: 'Enter the batch number.',
      code: true,
    ).toUpperCase();
    return (p, no, p.batches.indexWhere((b) => b.batchNo.toUpperCase() == no));
  }

  Recall _recallAt(Product p, String no, int at) =>
      (at < 0 ? null : p.batches[at].recalled) ??
      Engine._refuse('wrong-step', 'Batch $no is not recalled.');

  /// Stores [row] as the batch at place [at] of [p], or as one more when that is -1. An empty one
  /// that is not recalled goes.
  void _putBatch(Product p, int at, StockBatch row) {
    final batches = [...p.batches];
    if (at < 0) {
      batches.add(row);
    } else if (row.qty == 0 && row.recalled == null) {
      batches.removeAt(at);
    } else {
      batches[at] = row;
    }
    _put(Col.products, p.copyWith(batches: batches));
  }

  List<Order> _ordersWith(Product p, String no) => [
    ...db.all(Col.orders).where((o) => o.packsOf(p.id, no).isNotEmpty),
  ];

  /// Marks the packs of a batch in [o] as recalled, or takes that mark off.
  Order _mark(Order o, Product p, String no, {required bool recalled}) => _put(
    Col.orders,
    o.copyWith(
      lines: [
        for (final l in o.lines)
          l.productId != p.id
              ? l
              : l.copyWith(
                  batches: [
                    for (final b in l.batches)
                      b.batchNo.toUpperCase() == no ? b.copyWith(recalled: recalled) : b,
                  ],
                ),
      ],
    ),
  );

  /// Speaks up about an open order with recalled packs in it, while there is still time.
  void _holdBack(Order o, String what) {
    final left = o.status.index >= OrderStatus.pickedUp.index;
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.order,
      '${o.number} has recalled packs in it',
      body: left
          ? '$what. ${o.rider!.name} was told to bring the bag back.'
          : '$what. Swap them for another batch, or '
                '${o.lines.length > 1 ? 'take them off' : 'cancel'} the order.',
      route: Paths.shopOrder(o.id),
      instead: _onHold(o),
    );
    if (!left) return;
    _notify(
      o.rider!.id,
      NoticeKind.order,
      'Bring ${o.number} back to the shop',
      body:
          'Something in the bag is recalled. Do not hand it over. You are still paid for the trip.',
      route: Paths.riderJob(o.id),
      instead: _onHold(o),
    );
  }

  /// The name of what the shop and the rider hear about recalled packs in [o].
  static String _onHold(Order o) => 'recall_${o.id}';

  /// Takes back what [_holdBack] said, once it is no longer true.
  void _dropRecallNews(Order o) => _dropNotices((n) => n.id.startsWith('ntc_${_onHold(o)}_'));

  /// The name of what the staff and the buyers hear about the recall of batch [no].
  static String _newsOf(Product p, String no) => 'recall_${p.id}_$no';

  /// Tells the rest of the staff, who may have packs of the batch in their hands.
  void _tellTeam(AppUser me, Product p, String no, String title, String body) {
    for (final role in _staff) {
      _notifyRole(
        role,
        NoticeKind.stock,
        title,
        body: body,
        route: Paths.shopProduct(p.id),
        except: me.id,
        instead: _newsOf(p, no),
      );
    }
  }

  /// Tells everybody with an account who was handed packs of the batch, each of them once.
  void _tellBuyers(Product p, String no, List<Order> orders, String title, String body) {
    final latest = {
      for (final o in orders)
        if (o.status == OrderStatus.delivered) o.customer.id: o.id,
    };
    latest.forEach(
      (customer, order) => _notify(
        customer,
        NoticeKind.order,
        title,
        body: body,
        route: Paths.customerOrder(order),
        instead: _newsOf(p, no),
      ),
    );
  }
}
