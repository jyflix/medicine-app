part of 'engine.dart';

extension ShopWork on Engine {
  Map<String, _Command> get _shopCommands => {
    'setShopOpen': _Command(_staff, _setShopOpen),
    'saveProduct': _Command(_staff, _saveProduct),
    'setProductActive': _Command(_staff, _setProductActive),
    'addStock': _Command(_staff, _addStock),
    'adjustStock': _Command(_staff, _adjustStock),
    'saveCategory': _Command(_staff, _saveCategory),
    'deleteCategory': _Command(_staff, _deleteCategory),
    'addPrescription': _Command(const {Role.customer}, _addPrescription),
    'deletePrescription': _Command(const {Role.customer}, _deletePrescription),
    'reviewPrescription': _Command(const {Role.shopkeeper}, _reviewPrescription),
    'settleCash': _Command(_staff, _settleCash),
    'payRider': _Command(_staff, _payRider),
  };

  Object? _setShopOpen(AppUser me, Json args) {
    final open = args.flag('open');
    if (db.shop.open == open) return null;
    _put(Col.settings, db.shop.copyWith(open: open, updatedAt: now));
    _log(me, open ? 'Opened the shop' : 'Closed the shop');
    return null;
  }

  // ── Catalogue and stock ───────────────────────────────────────────────────

  Object? _saveProduct(AppUser me, Json args) {
    final typed = Product.fromJson(args);
    final old = typed.id.isEmpty ? null : db.get(Col.products, typed.id);
    if (typed.name.trim().isEmpty) Engine._refuse('bad-input', 'Give the product a name.');
    if (typed.pack.trim().isEmpty) {
      Engine._refuse('bad-input', 'Describe the pack, such as "Strip of 10 tablets".');
    }
    if (!typed.price.isPositive) Engine._refuse('bad-input', 'Set a price above zero.');
    if (typed.price > typed.mrp) {
      Engine._refuse('bad-input', 'The price cannot be above the printed price (MRP).');
    }
    if (typed.maxPerOrder < 1) Engine._refuse('bad-input', 'Allow at least 1 per order.');
    if (typed.lowAt < 0) Engine._refuse('bad-input', 'The low-stock level cannot be negative.');
    if (typed.gstPercent < 0 || typed.gstPercent > 40) {
      Engine._refuse('bad-input', 'GST must be between 0 and 40 percent.');
    }
    if (db.find(Col.categories, typed.categoryId) == null) {
      Engine._refuse('bad-input', 'Choose a category.');
    }
    final barcode = typed.barcode?.trim() ?? '';
    if (barcode.isNotEmpty &&
        db.all(Col.products).any((p) => p.id != typed.id && p.barcode == barcode)) {
      Engine._refuse('taken', 'Another product already has this barcode.');
    }
    if (old == null) typed.batches.forEach(_checkBatch);
    final saved = _put(
      Col.products,
      typed.copyWith(
        id: old?.id ?? _newId('prd'),
        name: typed.name.trim(),
        salt: typed.salt.trim().isEmpty ? typed.name.trim() : typed.salt.trim(),
        barcode: () => barcode.isEmpty ? null : barcode,
        // Stock and sales history only change through their own commands.
        batches: old?.batches ?? typed.batches,
        rating: old?.rating ?? 0,
        ratingCount: old?.ratingCount ?? 0,
        sold: old?.sold ?? 0,
        createdAt: old?.createdAt ?? now,
      ),
    );
    if (old != null && old.price != saved.price) {
      _log(me, 'Changed a price', '${saved.name}: ${old.price} to ${saved.price}');
    }
    return saved.toJson();
  }

  Object? _setProductActive(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    _put(Col.products, p.copyWith(active: args.flag('active')));
    return null;
  }

  void _checkBatch(StockBatch b) {
    if (b.batchNo.trim().isEmpty) Engine._refuse('bad-input', 'Enter the batch number.');
    if (b.qty < 1 || b.qty > 100000) Engine._refuse('bad-input', 'Enter how many units arrived.');
    if (b.expiredOn(now)) Engine._refuse('expired', 'This batch has already expired.');
  }

  Object? _addStock(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    final batch = args.obj('batch', StockBatch.fromJson);
    _checkBatch(batch);
    final no = batch.batchNo.trim().toUpperCase();
    final batches = [...p.batches];
    final at = batches.indexWhere((b) => b.batchNo == no);
    if (at >= 0) {
      if (dayOf(batches[at].expiry) != dayOf(batch.expiry)) {
        Engine._refuse('bad-input', 'Batch $no is already on the shelf with a different expiry.');
      }
      batches[at] = batches[at].copyWith(qty: batches[at].qty + batch.qty);
    } else {
      batches.add(batch.copyWith(batchNo: no));
    }
    _put(Col.products, p.copyWith(batches: batches));
    _log(me, 'Added stock', '${batch.qty} × ${p.name}, batch $no');
    return null;
  }

  Object? _adjustStock(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    final no = args.str('batchNo');
    final qty = args.integer('qty');
    if (qty < 0 || qty > 100000) Engine._refuse('bad-input', 'Enter a count of zero or more.');
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please say why.');
    final at = p.batches.indexWhere((b) => b.batchNo == no);
    if (at < 0) throw const AppFault.notFound('That batch is no longer on the shelf.');
    final batches = [...p.batches];
    final was = batches[at].qty;
    if (qty == 0) {
      batches.removeAt(at);
    } else {
      batches[at] = batches[at].copyWith(qty: qty);
    }
    _put(Col.products, p.copyWith(batches: batches));
    _log(me, 'Corrected stock', '${p.name}, batch $no: $was to $qty. $reason');
    return null;
  }

  Object? _saveCategory(AppUser me, Json args) {
    final c = Category.fromJson(args);
    if (c.name.trim().isEmpty) Engine._refuse('bad-input', 'Give the category a name.');
    if (c.id.isNotEmpty) db.get(Col.categories, c.id);
    _put(Col.categories, c.copyWith(id: c.id.isEmpty ? _newId('cat') : c.id, name: c.name.trim()));
    return null;
  }

  Object? _deleteCategory(AppUser me, Json args) {
    final id = db.get(Col.categories, args.str('id')).id;
    final used = db.all(Col.products).where((p) => p.categoryId == id).length;
    if (used > 0) {
      Engine._refuse('in-use', 'Move its $used ${used == 1 ? 'product' : 'products'} first.');
    }
    _remove(Col.categories, id);
    return null;
  }

  // ── Prescriptions ─────────────────────────────────────────────────────────

  Object? _addPrescription(AppUser me, Json args) {
    final photos = args.strings('photos');
    if (photos.isEmpty) Engine._refuse('bad-input', 'Add a photo of the prescription.');
    if (photos.length > 5) Engine._refuse('bad-input', 'Add up to 5 photos.');
    if (photos.any((p) => p.length > 100)) Engine._refuse('bad-input', 'Upload the photo again.');
    final rx = _put(
      Col.prescriptions,
      Prescription(
        id: _newId('rx'),
        userId: me.id,
        customerName: me.name,
        customerPhone: me.phone,
        patientName: Engine._text(args, 'patientName', max: 60, need: 'Who is it for?'),
        doctorName: Engine._text(args, 'doctorName', or: '', max: 60),
        photos: photos,
        note: Engine._text(args, 'note', or: ''),
        createdAt: now,
      ),
    );
    _notifyRole(
      Role.shopkeeper,
      NoticeKind.prescription,
      'New prescription to check',
      body: 'From ${me.name}, for ${rx.patientName}.',
      route: Paths.shopPrescription(rx.id),
    );
    return rx.toJson();
  }

  Object? _deletePrescription(AppUser me, Json args) {
    final rx = db.get(Col.prescriptions, args.str('id'));
    if (rx.userId != me.id) throw const AppFault.notFound();
    if (db.all(Col.orders).any((o) => o.prescriptionId == rx.id && o.status.isOpen)) {
      Engine._refuse('in-use', 'An open order uses this prescription.');
    }
    _remove(Col.prescriptions, rx.id);
    return null;
  }

  Object? _reviewPrescription(AppUser me, Json args) {
    final rx = db.get(Col.prescriptions, args.str('id'));
    final approve = args.flag('approve');
    final note = Engine._text(args, 'note', or: '');
    if (!approve && note.isEmpty) {
      Engine._refuse('bad-input', 'Tell the customer what is wrong, so they can fix it.');
    }
    final days = args.integer('validDays', or: 90);
    if (days < 1 || days > 365) Engine._refuse('bad-input', 'Choose between 1 day and a year.');
    final suggested = args.list('suggested', CartItem.fromJson);
    for (final i in suggested) {
      if (i.qty < 1) Engine._refuse('bad-input', 'Quantities must be at least 1.');
      db.get(Col.products, i.productId);
    }
    _put(
      Col.prescriptions,
      rx.copyWith(
        status: approve ? RxStatus.approved : RxStatus.rejected,
        reviewNote: note,
        reviewedBy: () => me.name,
        reviewedAt: () => now,
        validUntil: () => approve ? dayOf(now).add(Duration(days: days)) : null,
        suggested: approve ? suggested : const [],
      ),
    );
    _notify(
      rx.userId,
      NoticeKind.prescription,
      approve ? 'Prescription approved' : 'Please check your prescription',
      body: approve
          ? (suggested.isEmpty
                ? 'You can now order the medicines on it.'
                : 'Your basket is ready. Review it and order in one tap.')
          : note,
      route: Paths.customerPrescription(rx.id),
    );
    return null;
  }

  // ── Money with riders ─────────────────────────────────────────────────────

  AppUser _rider(Json args) {
    final rider = db.get(Col.users, args.str('riderId'));
    if (rider.role != Role.rider) throw const AppFault.notFound();
    return rider;
  }

  Object? _settleCash(AppUser me, Json args) {
    final rider = _rider(args);
    final amount = args.money('amount');
    final held = Money(_balance(rider.id, LedgerKind.cash));
    if (!amount.isPositive) Engine._refuse('bad-input', 'Enter an amount above zero.');
    if (amount > held) Engine._refuse('bad-input', '${rider.firstName} is only holding $held.');
    _enter(rider.id, LedgerKind.cash, -amount.minor, 'Handed to ${me.firstName}');
    _notify(
      rider.id,
      NoticeKind.wallet,
      '$amount cash received by the shop',
      route: Paths.riderEarnings,
    );
    _log(me, 'Received cash', '$amount from ${rider.name}');
    return null;
  }

  Object? _payRider(AppUser me, Json args) {
    final rider = _rider(args);
    final amount = args.money('amount');
    final owed = Money(_balance(rider.id, LedgerKind.earning));
    if (!amount.isPositive) Engine._refuse('bad-input', 'Enter an amount above zero.');
    if (amount > owed) Engine._refuse('bad-input', '${rider.firstName} is only owed $owed.');
    _enter(rider.id, LedgerKind.earning, -amount.minor, 'Paid out');
    _notify(rider.id, NoticeKind.wallet, 'You were paid $amount', route: Paths.riderEarnings);
    _log(me, 'Paid a rider', '$amount to ${rider.name}');
    return null;
  }
}
