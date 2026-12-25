part of 'engine.dart';

/// Orders to wholesalers, and what comes of them.
extension Supplies on Engine {
  Map<String, _Command> get _supplyCommands => {
    'savePurchase': _Command(_staff, _savePurchase),
    'deletePurchase': _Command(_staff, _deletePurchase),
    'receiveStock': _Command(_staff, _receiveStock),
  };

  /// The order to a wholesaler with this id, as long as the shop waits for it.
  Purchase _awaited(String id) {
    final order = db.get(Col.purchases, id);
    if (!order.hasArrived) return order;
    final by = order.arrivedBy.isEmpty ? 'somebody' : order.arrivedBy;
    Engine._refuse('wrong-step', '${order.number} is on the shelves already. $by unpacked it.');
  }

  Object? _savePurchase(AppUser me, Json args) {
    final id = args.str('id', or: ''), old = id.isEmpty ? null : _awaited(id);
    final packs = <String, int>{};
    for (final item in args.list('lines', CartItem.fromJson)) {
      if (item.qty < 1 || item.qty > 100000) {
        Engine._refuse('bad-input', 'Enter how many packs to order.');
      }
      packs.update(item.productId, (n) => n + item.qty, ifAbsent: () => item.qty);
    }
    if (packs.isEmpty) Engine._refuse('bad-input', 'Put at least one product on the list.');
    if (packs.length > 500) Engine._refuse('too-many', 'Order at most 500 products at a time.');
    final next = Purchase(
      id: old?.id ?? _newId('pur'),
      number: old?.number ?? 'S-${_next('purchase', 101)}',
      supplier: Engine._text(args, 'supplier', or: '', max: 60),
      lines: [
        for (final MapEntry(key: id, value: qty) in packs.entries)
          if (db.get(Col.products, id) case final p)
            PurchaseLine(productId: id, name: p.name, pack: p.pack, qty: qty),
      ],
      createdAt: old?.createdAt ?? now,
      byName: old?.byName ?? me.name,
    );
    return _put(Col.purchases, next).toJson();
  }

  Object? _deletePurchase(AppUser me, Json args) {
    _remove(Col.purchases, _awaited(args.str('id')).id);
    return null;
  }

  /// Puts a whole box on the shelves, or nothing of it.
  Object? _receiveStock(AppUser me, Json args) {
    final id = args.str('purchaseId', or: ''), order = id.isEmpty ? null : _awaited(id);
    final items = args.list(
      'items',
      (j) => (id: j.str('productId'), batch: j.obj('batch', StockBatch.fromJson)),
    );
    if (items.isEmpty) {
      Engine._refuse('bad-input', 'Enter at least one product that was in the box.');
    }
    if (items.length > 1000) {
      Engine._refuse('too-many', 'Put at most 1,000 batches on the shelves at a time.');
    }
    final came = <String, int>{};
    for (final (:id, :batch) in items) {
      final p = db.get(Col.products, id);
      try {
        _receive(p, batch);
      } on AppFault catch (fault) {
        // There can be dozens of lines on the page.
        throw AppFault(fault.code, '${p.name}: ${fault.message}');
      }
      came.update(id, (n) => n + batch.qty, ifAbsent: () => batch.qty);
    }
    final arrived = order?.copyWith(
      lines: [for (final l in order.lines) l.copyWith(came: came[l.productId] ?? 0)],
      arrivedAt: () => now,
      arrivedBy: me.name,
    );
    if (arrived != null) _put(Col.purchases, arrived);

    final absent = [
      for (final l in arrived?.missing ?? const <PurchaseLine>[]) '${l.qty - l.came} × ${l.name}',
    ];
    final from = arrived == null || arrived.supplier.isEmpty ? '' : ' from ${arrived.supplier}';
    _log(
      me,
      'Unpacked new stock',
      [
        '${arrived == null ? '' : '${arrived.number}$from, '}'
            '${Engine._count(came.length, 'product')}, '
            '${Engine._count(came.values.fold(0, (t, n) => t + n), 'pack')}',
        if (absent.isNotEmpty) 'Not in the box: ${shortList(absent)}',
      ].join('. '),
      arrived?.id,
    );
    return null;
  }
}
