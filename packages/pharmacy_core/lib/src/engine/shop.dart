// Behind the counter: the shutter, the catalogue and the shelves, prescriptions, and the money
// that goes between the shop and its riders.

part of 'engine.dart';

/// Commands for the people who run the shop. Two are for customers: adding a prescription and
/// deleting one. Only a shopkeeper can check them, because that is the pharmacist here.
extension ShopWork on Engine {
  /// More than anything in a local pharmacy costs: one crore rupees.
  static const _mostMoney = Money(1000000000);

  Map<String, _Command> get _shopCommands => {
    'setShopOpen': _Command(_staff, _setShopOpen),
    'saveProduct': _Command(_staff, _saveProduct),
    'setProductActive': _Command(_staff, _setProductActive),
    'addStock': _Command(_staff, _addStock),
    'adjustStock': _Command(_staff, _adjustStock),
    'setCost': _Command(_staff, _setCost),
    'saveCategory': _Command(_staff, _saveCategory),
    'deleteCategory': _Command(_staff, _deleteCategory),
    'addPrescription': _Command(const {Role.customer}, _addPrescription),
    'deletePrescription': _Command(const {Role.customer}, _deletePrescription),
    'reviewPrescription': _Command(const {Role.shopkeeper}, _reviewPrescription),
    'settleCash': _Command(_staff, _settleCash),
    'payRider': _Command(_staff, _payRider),
    'settleRider': _Command(_staff, _settleRider),
  };

  Object? _setShopOpen(AppUser me, Json args) {
    final open = args.flag('open'), shop = db.shop, today = shop.shopDayOf(now);
    if (shop.shutterUpOn(now) == open) return null;
    final later = [...shop.openDates.where((d) => d.isAfter(today))];
    final isDayOff = !shop.copyWith(openDates: later).opensOnDay(today);
    _put(
      Col.settings,
      shop.copyWith(
        // On a day off this is about that day only. On the next one the shop opens by itself.
        open: open || isDayOff,
        openDates: [if (open && isDayOff) today, ...later],
        updatedAt: now,
      ),
    );
    _log(me, open ? 'Opened the shop' : 'Closed the shop', open && isDayOff ? 'For one day' : '');
    return null;
  }

  // ── Catalogue and stock ───────────────────────────────────────────────────

  Object? _saveProduct(AppUser me, Json args) {
    final typed = Product.fromJson(args);
    final old = typed.id.isEmpty ? null : db.get(Col.products, typed.id);
    final name = Engine._text(args, 'name', max: 80, need: 'Give the product a name.');
    final pack = Engine._text(
      args,
      'pack',
      max: 80,
      need: 'Describe the pack, such as "Strip of 10 tablets".',
    );
    final salt = Engine._text(args, 'salt', max: 300);
    if (!typed.price.isPositive) Engine._refuse('bad-input', 'Set a price above zero.');
    if (typed.price > typed.mrp) {
      Engine._refuse('bad-input', 'The price cannot be above the printed price (MRP).');
    }
    // A barcode scanned into the price field is a very large number.
    if (typed.mrp > _mostMoney) Engine._refuse('bad-input', 'Check the price. It is far too high.');
    if (typed.maxPerOrder < 1) Engine._refuse('bad-input', 'Allow at least 1 per order.');
    if (typed.lowAt < 0) Engine._refuse('bad-input', 'The low-stock level cannot be negative.');
    // A form that leaves something out comes from an app that has never heard of it.
    final from = typed.needsRx
        ? null
        : args.containsKey('fromYears')
        ? typed.fromYears
        : old?.fromYears;
    if (from != null && (from < 1 || from > 21)) {
      Engine._refuse('bad-input', 'Choose an age between 1 and 21, or leave it empty.');
    }
    if (typed.gstPercent < 0 || typed.gstPercent > 40) {
      Engine._refuse('bad-input', 'GST must be between 0 and 40 percent.');
    }
    if (db.find(Col.categories, typed.categoryId) == null) {
      Engine._refuse('bad-input', 'Choose a category.');
    }
    final barcode = Engine._text(args, 'barcode', or: '', max: 60, code: true);
    if (barcode.isNotEmpty) {
      final holder = db
          .all(Col.products)
          .where((p) => p.id != typed.id && p.barcode == barcode)
          .firstOrNull;
      if (holder != null) Engine._refuse('taken', '${holder.name} already has this barcode.');
    }
    final photo = _photoRef(typed.photo);
    if (photo != null && photo != old?.photo && _isPrivatePhoto(photo)) {
      Engine._refuse(
        'bad-input',
        'That photo is from a prescription or a chat, and everybody would see it here. '
            'Take a new one.',
      );
    }
    final saved = _put(
      Col.products,
      typed.copyWith(
        id: old?.id ?? _newId('prd'),
        name: name,
        alsoKnownAs: args.containsKey('alsoKnownAs')
            ? Accounts._labels(args, 'alsoKnownAs')
            : old?.alsoKnownAs,
        fromYears: () => from,
        // Substitutes are found by matching salt and strength, so stray spaces matter.
        salt: salt.isEmpty ? name : salt,
        strength: Engine._text(args, 'strength', or: '', max: 60),
        maker: Engine._text(args, 'maker', max: 80),
        pack: pack,
        about: Engine._text(args, 'about', or: '', max: 2000, lines: true),
        uses: Accounts._labels(args, 'uses', max: 200),
        howToUse: Engine._text(args, 'howToUse', or: '', max: 1000, lines: true),
        sideEffects: Accounts._labels(args, 'sideEffects', max: 200),
        warnings: Accounts._labels(args, 'warnings', max: 300),
        storage: Engine._text(args, 'storage', or: typed.storage, max: 300, lines: true),
        schedule: args['schedule'] == null && typed.needsRx == old?.needsRx ? old!.schedule : null,
        cold: args.flag('cold', or: old?.cold ?? false),
        photo: () => photo,
        barcode: () => barcode.isEmpty ? null : barcode,
        // Stock and sales history only change through their own commands.
        batches: old?.batches ?? typed.batches.fold<List<StockBatch>>(const [], _shelve),
        rating: old?.rating ?? 0,
        ratingCount: old?.ratingCount ?? 0,
        sold: old?.sold ?? 0,
        featured: typed.featured && typed.mayPromote,
        lastCost: () => old == null ? typed.batches.lastOrNull?.cost : old.lastCost,
        lastCostBatch: old == null ? '' : old.lastCostBatch,
        createdAt: old?.createdAt ?? now,
      ),
    );
    if (old == null) {
      _log(me, 'Added a product', '${saved.name}, ${saved.price}');
    } else {
      _logChanges(me, old, saved);
    }
    if (!saved.mayPromote) _dropPraise(me);
    return db.get(Col.products, saved.id).toJson();
  }

  void _logChanges(AppUser me, Product old, Product saved) {
    if (old.price != saved.price) {
      _log(me, 'Changed a price', '${saved.name}: ${old.price} to ${saved.price}');
    }
    if (old.mrp != saved.mrp) {
      _log(me, 'Changed a printed price', '${saved.name}: ${old.mrp} to ${saved.mrp}');
    }
    if (old.schedule != saved.schedule) {
      final list = saved.schedule.namesDoctor ? ', ${saved.schedule.label}' : '';
      final change = old.needsRx && saved.needsRx
          ? '${saved.name}: ${old.schedule.label} to ${saved.schedule.label}'
          : '${saved.name} ${saved.needsRx ? 'now needs' : 'no longer needs'} a prescription$list';
      _log(me, 'Changed a prescription rule', change);
    }
    if (old.active != saved.active) _logOnSale(me, saved);
  }

  Object? _setProductActive(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    final active = args.flag('active');
    if (p.active == active) return null;
    _logOnSale(me, _put(Col.products, p.copyWith(active: active)));
    return null;
  }

  void _logOnSale(AppUser me, Product p) =>
      _log(me, p.active ? 'Put a product on sale' : 'Took a product off sale', p.name);

  /// Whether somebody sent the photo [ref] with a prescription or in a chat.
  bool _isPrivatePhoto(String ref) =>
      db.all(Col.prescriptions).any((p) => p.photos.contains(ref)) ||
      db.all(Col.threads).any((t) => t.messages.any((m) => m.photo == ref));

  /// The reference to a photo in [typed], or null when there is none. Records hold such a short
  /// reference to a stored photo, never the picture itself.
  static String? _photoRef(String? typed) {
    final ref = tidy(typed ?? '', max: 100, code: true);
    if (ref == null) Engine._refuse('bad-input', 'Upload the photo again.');
    return ref.isEmpty ? null : ref;
  }

  /// [shelf] with a delivery added, joined to the same batch if some is left.
  List<StockBatch> _shelve(List<StockBatch> shelf, StockBatch arrived) {
    if (batchFault(shelf, arrived, now) case final fault?) throw fault;
    final no = batchNoOf(arrived.batchNo)!;
    final at = shelf.indexWhere((b) => b.batchNo.toUpperCase() == no);
    if (at < 0) {
      return [
        ...shelf,
        StockBatch(batchNo: no, expiry: arrived.expiry, qty: arrived.qty, cost: arrived.cost),
      ];
    }
    final there = shelf[at];
    return [...shelf]
      ..[at] = there.copyWith(qty: there.qty + arrived.qty, cost: () => _costOf(there, arrived));
  }

  /// What a pack cost on average when more of a batch came for another price. Where only one of
  /// the two is known, that is the best there is.
  static Money? _costOf(StockBatch there, StockBatch arrived) {
    final (old, fresh) = (there.cost, arrived.cost);
    if (old == null || fresh == null || there.qty == 0) return fresh ?? old;
    final sum = old * there.qty + fresh * arrived.qty;
    return Money((sum.minor / (there.qty + arrived.qty)).round());
  }

  /// Puts a delivery on the shelf. Only the first packs of a new product do not go through here, see
  /// [_saveProduct].
  void _receive(Product p, StockBatch batch) => _put(
    Col.products,
    p.copyWith(
      batches: _shelve(p.batches, batch),
      lastCost: batch.cost == null ? null : () => batch.cost,
      lastCostBatch: batch.cost == null ? null : batchNoOf(batch.batchNo),
    ),
  );

  Object? _addStock(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    final batch = args.obj('batch', StockBatch.fromJson);
    _receive(p, batch);
    _log(me, 'Added stock', '${batch.qty} × ${p.name}, batch ${batchNoOf(batch.batchNo)}');
    return null;
  }

  Object? _adjustStock(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    final no = batchNoOf(args.str('batchNo'));
    final qty = args.integer('qty');
    if (qty < 0 || qty > 100000) Engine._refuse('bad-input', 'Enter a count of zero or more.');
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please say why.');
    final at = p.batches.indexWhere((b) => b.batchNo.toUpperCase() == no);
    if (at < 0) throw const AppFault.notFound('That batch is no longer on the shelf.');
    final row = p.batches[at];
    final batches = [...p.batches];
    // A recalled batch stays as long as packs of it could still be sold when they come back.
    if (qty == 0 && (row.recalled == null || row.expiredOn(now))) {
      batches.removeAt(at);
    } else {
      batches[at] = row.copyWith(qty: qty);
    }
    _put(Col.products, p.copyWith(batches: batches));
    _log(me, 'Corrected stock', '${p.name}, batch $no: ${row.qty} to $qty. $reason');
    return null;
  }

  /// Puts right what a pack of a batch cost, on the shelf and on the orders that packs of it went
  /// out with for the wrong price.
  Object? _setCost(AppUser me, Json args) {
    final p = db.get(Col.products, args.str('id'));
    final no = batchNoOf(args.str('batchNo')), cost = args.moneyOrNull('cost');
    if (costFault(cost) case final fault?) throw fault;
    bool isIt(BatchUse b) => b.batchNo.toUpperCase() == no;
    final sold = [
      for (final o in db.all(Col.orders))
        if (o.lineOf(p.id)?.batches.any(isIt) ?? false) o,
    ];
    final at = p.batches.indexWhere((b) => b.batchNo.toUpperCase() == no);
    if (no == null || at < 0 && sold.isEmpty) {
      throw const AppFault.notFound('That batch is no longer on the shelf.');
    }
    // Once it is sold out, the last packs of it still say what it cost.
    final old = at < 0 ? sold.last.lineOf(p.id)!.batches.lastWhere(isIt).cost : p.batches[at].cost;
    if (old == cost) return null;

    // A price that nobody had written down before is the latest one there is.
    final isLatest =
        old == null || (p.lastCostBatch.isEmpty ? p.lastCost == old : p.lastCostBatch == no);
    final batches = [...p.batches];
    if (at >= 0) batches[at] = batches[at].copyWith(cost: () => cost);
    _put(
      Col.products,
      p.copyWith(
        batches: batches,
        lastCost: isLatest ? () => cost : null,
        lastCostBatch: isLatest ? no : null,
      ),
    );
    BatchUse right(BatchUse b) => isIt(b) && b.cost == old ? b.copyWith(cost: () => cost) : b;
    for (final o in sold) {
      if (!o.lineOf(p.id)!.batches.any((b) => isIt(b) && b.cost == old)) continue;
      // Not an edit: nothing happened to the order, so it stays where it is in every list.
      _put(
        Col.orders,
        o.copyWith(
          lines: [
            for (final l in o.lines)
              l.productId == p.id ? l.copyWith(batches: [...l.batches.map(right)]) : l,
          ],
        ),
      );
    }
    String said(Money? cost) => cost == null ? 'unknown' : '$cost';
    _log(
      me,
      'Corrected what a pack cost',
      '${p.name}, batch $no: ${said(old)} to ${said(cost)}',
      p.id,
    );
    return null;
  }

  Object? _saveCategory(AppUser me, Json args) {
    final c = Category.fromJson(args);
    final name = Engine._text(args, 'name', max: 40, need: 'Give the category a name.');
    if (c.id.isNotEmpty) db.get(Col.categories, c.id);
    final clash = db
        .all(Col.categories)
        .any((o) => o.id != c.id && o.name.toLowerCase() == name.toLowerCase());
    if (clash) Engine._refuse('taken', 'There is already a category called $name.');
    _put(
      Col.categories,
      c.copyWith(
        id: c.id.isEmpty ? _newId('cat') : c.id,
        name: name,
        art: Engine._text(args, 'art', or: c.art, max: 40),
      ),
    );
    return null;
  }

  Object? _deleteCategory(AppUser me, Json args) {
    final id = db.get(Col.categories, args.str('id')).id;
    final used = db.all(Col.products).where((p) => p.categoryId == id).length;
    if (used > 0) {
      Engine._refuse('in-use', 'Move its $used ${used == 1 ? 'product' : 'products'} first.');
    }
    _remove(Col.categories, id);
    _takeDownBanners(me, 'category:$id');
    return null;
  }

  // ── Prescriptions ─────────────────────────────────────────────────────────

  Object? _addPrescription(AppUser me, Json args) {
    final sent = args.strings('photos');
    if (sent.length > 5) Engine._refuse('bad-input', 'Add up to 5 photos.');
    final photos = sent.map(_photoRef).nonNulls.toList();
    if (photos.isEmpty) Engine._refuse('bad-input', 'Add a photo of the prescription.');
    final waiting = db
        .all(Col.prescriptions)
        .where((p) => p.userId == me.id && p.status == RxStatus.pending);
    if (waiting.length >= 10) {
      Engine._refuse('too-many', 'We are still checking 10 of yours. Please wait for those first.');
    }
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
        note: Engine._text(args, 'note', or: '', lines: true),
        createdAt: now,
      ),
    );
    _notifyPharmacists(
      NoticeKind.prescription,
      'New prescription to check',
      body: 'From ${me.name}, for ${rx.patientName}.',
      route: Paths.shopPrescription(rx.id),
    );
    return rx.toJson();
  }

  /// Tells the shopkeepers about a prescription, which only they may open and check. When there
  /// are none the admins hear that somebody has to be added, once until they have read it.
  void _notifyPharmacists(
    NoticeKind kind,
    String title, {
    required String body,
    required String route,
    String? once,
    String? instead,
  }) {
    if (_activeUsers(Role.shopkeeper).isNotEmpty) {
      _notifyRole(
        Role.shopkeeper,
        kind,
        title,
        body: body,
        route: route,
        once: once,
        instead: instead,
      );
      return;
    }
    final told = {
      for (final n in db.all(Col.notices))
        if (!n.read && n.route == Paths.newStaff) n.userId,
    };
    for (final admin in _activeUsers(Role.admin).where((u) => !told.contains(u.id))) {
      _notify(
        admin.id,
        NoticeKind.prescription,
        'A prescription is waiting',
        body:
            'Only a shopkeeper account can check it, and there is none yet. '
            'Add one under People.',
        route: Paths.newStaff,
        once: once,
      );
    }
  }

  Object? _deletePrescription(AppUser me, Json args) {
    final rx = db.get(Col.prescriptions, args.str('id'));
    if (rx.userId != me.id) throw const AppFault.notFound();
    final uses = db.all(Col.orders).where((o) => o.prescriptionId == rx.id && !o.status.isFailed);
    if (uses.any((o) => o.status.isOpen)) {
      Engine._refuse('in-use', 'An open order uses this prescription.');
    }
    if (uses.firstOrNull case final o?) {
      Engine._refuse(
        'in-use',
        '${o.number} was filled with this prescription, so it stays with that order.',
      );
    }
    _remove(Col.prescriptions, rx.id);
    _dropNotices((n) => n.route.endsWith('/${rx.id}'));
    return null;
  }

  /// Reads which medicines are on a prescription and which are not, by product id.
  Map<String, bool> _foundIn(Json found) {
    if (found.length > maxProducts) {
      Engine._refuse('too-many', 'You can answer for up to $maxProducts medicines at once.');
    }
    return {for (final id in found.keys) db.get(Col.products, id).id: found.flag(id)};
  }

  /// Reads how each medicine is taken, by product id. The pharmacist copies this from the paper,
  /// and only what fits into a reminder gets through.
  Map<String, Directions> _directionsIn(Json typed) {
    if (typed.length > maxProducts) {
      Engine._refuse('too-many', 'You can answer for up to $maxProducts medicines at once.');
    }
    return {
      for (final id in typed.keys) db.get(Col.products, id).id: _directions(asJson(typed[id])),
    };
  }

  Directions _directions(Json typed) {
    final d = Directions.fromJson(typed);
    if (d.amounts.any((a) => !doseAmounts.contains(a))) {
      Engine._refuse('bad-input', 'Choose nothing, a half, 1 or 2 for each time of the day.');
    }
    if (d.days case final days? when days < 1 || days > 365) {
      Engine._refuse('bad-input', 'Choose between 1 day and a year.');
    }
    return d.copyWith(note: Engine._text(typed, 'note', or: '', max: 200));
  }

  /// The answer of the pharmacist about a prescription. The same paper can be looked at again, for
  /// what somebody orders with it later. A no to that is not a no to the whole paper.
  Object? _reviewPrescription(AppUser me, Json args) {
    final rx = db.get(Col.prescriptions, args.str('id'));
    final approve = args.flag('approve');
    final wasGood = rx.status == RxStatus.approved;
    final note = Engine._text(
      args,
      'note',
      or: approve && wasGood ? rx.reviewNote : '',
      lines: true,
    );
    final waiting = orderWaitingOn(rx, db.all(Col.orders), _product);
    bool isNew(String id) => !rx.lists(id, _product) && !rx.misses(id, _product);
    // When nothing is said about each of them, the answer is for all that the order needs.
    final found =
        args.objOrNull('found', _foundIn) ??
        {
          for (final id in waiting?.onRx.keys ?? const <String>[])
            if (approve || isNew(id)) id: approve,
        };

    final Prescription reviewed;
    if (!approve && wasGood && found.containsValue(false)) {
      // It stays good for what is on it, whatever else somebody ordered with it.
      reviewed = rx.withFound(found, _product);
    } else {
      final signed = rx.copyWith(
        reviewNote: note,
        doctorName: Engine._text(args, 'doctorName', or: rx.doctorName, max: 60),
        doctorAddress: Engine._text(args, 'doctorAddress', or: rx.doctorAddress, max: 200),
        reviewedBy: () => me.name,
        reviewedAt: () => now,
      );
      reviewed = approve ? _approved(signed, args, found, waiting) : _turnedDown(signed);
    }
    _put(
      Col.prescriptions,
      reviewed.copyWith(
        directions: {
          for (final e in reviewed.directions.entries)
            if (!e.value.isEmpty && !reviewed.misses(e.key, _product)) e.key: e.value,
        },
      ),
    );
    _settleUse(rx.id);
    _markRead(rx.id, (user) => user != rx.userId);

    final isStuck = _askForAnother(rx.id, note: approve ? '' : note);
    // They need no news of a paper that was good already when all goes on as they expect.
    if (isStuck || wasGood && waiting != null) return null;
    _notify(
      rx.userId,
      NoticeKind.prescription,
      approve ? 'Prescription approved' : 'Please check your prescription',
      body: !approve
          ? note
          : waiting != null
          ? 'The pharmacy can pack ${waiting.number} now.'
          : reviewed.hasSuggestion
          ? 'Your basket is ready. Review it and order in one tap.'
          : 'You can now order the medicines on it.',
      route: waiting == null ? Paths.customerPrescription(rx.id) : Paths.customerOrder(waiting.id),
    );
    return null;
  }

  /// [rx] with a no from the pharmacist. Nothing stays of an earlier yes.
  Prescription _turnedDown(Prescription rx) {
    if (rx.reviewNote.isEmpty) {
      Engine._refuse('bad-input', 'Tell the customer what is wrong, so they can fix it.');
    }
    // Turning it down now would leave these medicines on their way without a prescription.
    final accepted = db
        .all(Col.orders)
        .where(
          (o) => o.prescriptionId == rx.id && o.status.isOpen && o.status != OrderStatus.placed,
        )
        .firstOrNull;
    if (accepted != null) {
      final onRoad = accepted.status.index >= OrderStatus.pickedUp.index;
      final stop = onRoad ? 'Close the delivery of' : 'Cancel';
      Engine._refuse('in-use', '$stop ${accepted.number} first. You accepted it with this one.');
    }
    return rx.copyWith(
      status: RxStatus.rejected,
      validUntil: () => null,
      suggested: const [],
      covers: const [],
      lacks: const [],
      onceOnly: false,
      usedOn: () => null,
      directions: const {},
    );
  }

  /// [rx] with a yes from the pharmacist. What [args] leave out stays as it was, so that a second
  /// look for one medicine changes nothing about the others.
  Prescription _approved(Prescription rx, Json args, Map<String, bool> found, Order? waiting) {
    final isGood = rx.status == RxStatus.approved && !rx.expiredOn(now);
    final days = args.integer('validDays', or: 90);
    if (days < 1 || days > 365) Engine._refuse('bad-input', 'Choose between 1 day and a year.');
    final keepsDate = isGood && args['validDays'] == null;
    final suggested = args['suggested'] == null
        ? rx.suggested
        : _basket(args.list('suggested', CartItem.fromJson));
    final basket = {for (final i in suggested) i.productId};
    final onceOnly = args.flag('onceOnly', or: rx.onceOnly);
    // What the pharmacist took out of the basket again may not be on the paper after all.
    final takenOut = {for (final i in rx.suggested) i.productId}.difference(basket);
    final directions = args.objOrNull('directions', _directionsIn) ?? const {};
    return rx
        .copyWith(
          status: RxStatus.approved,
          validUntil: () =>
              keepsDate ? rx.validUntil : DateTime(now.year, now.month, now.day + days),
          suggested: suggested,
          covers: [...rx.covers.where((id) => !takenOut.contains(id))],
          onceOnly: onceOnly,
          usedOn: () => onceOnly ? waiting?.number ?? rx.usedOn : null,
          directions: {
            for (final e in rx.directions.entries)
              if (!takenOut.contains(e.key)) e.key: e.value,
            ...directions,
          },
        )
        .withFound({
          ...found,
          for (final id in basket)
            if (db.get(Col.products, id).needsRx) id: true,
        }, _product);
  }

  /// Tells the customer which of their orders cannot go on with the prescription [id], with the
  /// words of the pharmacist in [note] if there are any. Returns whether there is one.
  bool _askForAnother(String id, {required String note}) {
    final rx = db.get(Col.prescriptions, id);
    var any = false;
    for (final o in db.all(Col.orders).toList()) {
      if (o.prescriptionId != id || o.status != OrderStatus.placed) continue;
      if (rxNeedOf(o, rx, _product) != RxNeed.another) {
        _dropRxNews(o);
        continue;
      }
      any = true;
      _notify(
        o.customer.id,
        NoticeKind.prescription,
        '${o.number} needs another prescription',
        body: note.isNotEmpty
            ? note
            : rx.whyNotFor(o.onRx, _product, now: o.createdAt, order: o.number) ?? '',
        route: Paths.customerOrder(o.id),
        instead: _anotherRx(o),
      );
    }
    return any;
  }

  /// The name of the notice that [o] needs another prescription.
  static String _anotherRx(Order o) => 'rx_${o.id}';

  /// Fills in which medicines are on approved prescriptions that do not say so, because they are
  /// from a time when the shop did not write it down. Those are the ones that the pharmacist put
  /// in the basket, and the ones that the shop handed out. Once is enough.
  void _readOldPapers() {
    const done = 'papers-read';
    if (db.counters.containsKey(done) || db.all(Col.prescriptions).isEmpty) return;
    db.counters[done] = 1;
    final handedOut = <String?, Set<String>>{};
    for (final o in db.all(Col.orders)) {
      if (o.status == OrderStatus.placed || o.status.isFailed) continue;
      for (final l in o.lines.where((l) => l.needsRx)) {
        (handedOut[o.prescriptionId] ??= {}).add(l.productId);
      }
    }
    for (final rx in db.all(Col.prescriptions).toList()) {
      if (rx.status != RxStatus.approved || rx.covers.isNotEmpty) continue;
      final covers = {
        for (final i in rx.suggested)
          if (_product(i.productId)?.needsRx ?? false) i.productId,
        ...?handedOut[rx.id],
      };
      if (covers.isNotEmpty) _put(Col.prescriptions, rx.copyWith(covers: [...covers]));
    }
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
    _log(me, 'Received cash', '$amount from ${rider.name}', rider.id);
    return null;
  }

  Object? _payRider(AppUser me, Json args) {
    final rider = _rider(args), by = _payingBy(args);
    final amount = args.money('amount');
    final owed = Money(_balance(rider.id, LedgerKind.earning));
    if (!amount.isPositive) Engine._refuse('bad-input', 'Enter an amount above zero.');
    if (amount > owed) Engine._refuse('bad-input', '${rider.firstName} is only owed $owed.');
    _enter(rider.id, LedgerKind.earning, -amount.minor, 'Paid out', paidBy: by);
    final paid = '$amount${by == PayMethod.upi ? ' by UPI' : ''}';
    _notify(rider.id, NoticeKind.wallet, 'You were paid $paid', route: Paths.riderEarnings);
    _log(me, 'Paid a rider', '$paid to ${rider.name}', rider.id);
    return null;
  }

  /// How a rider is paid: out of the drawer unless the shop says that it sent the money.
  static PayMethod _payingBy(Json args) =>
      args.pick('by', const [PayMethod.cash, PayMethod.upi], or: PayMethod.cash);

  /// Takes the shop's cash from a rider and pays what they earned, both in full.
  Object? _settleRider(AppUser me, Json args) {
    final rider = _rider(args), by = _payingBy(args);
    final cash = args.money('cash'), pay = args.money('pay');
    final held = Money(_balance(rider.id, LedgerKind.cash));
    final owed = Money(_balance(rider.id, LedgerKind.earning));
    // The person has counted the money for the sums they saw.
    if (held.isZero && owed.isZero) {
      Engine._refuse('changed', settleWords(rider.firstName, cash: held, pay: owed));
    }
    if (cash != held || pay != owed) {
      Engine._refuse(
        'changed',
        '${rider.firstName} has $held and is owed $owed now. Check the sums and settle again.',
      );
    }
    _enter(rider.id, LedgerKind.cash, -cash.minor, 'Handed to ${me.firstName}');
    _enter(rider.id, LedgerKind.earning, -pay.minor, 'Paid out', paidBy: by);
    final paid = '$pay ${by == PayMethod.upi ? 'by UPI' : 'in cash'}';
    _notify(
      rider.id,
      NoticeKind.wallet,
      'You settled up with the shop',
      body: cash.isZero
          ? 'You were paid $paid.'
          : 'You handed in $cash${pay.isZero ? '' : ' and were paid $paid'}.',
      route: Paths.riderEarnings,
    );
    final sums = [if (cash.isPositive) 'received $cash', if (pay.isPositive) 'paid $paid'];
    _log(me, 'Settled up with a rider', '${rider.name}: ${sums.join(', ')}', rider.id);
    return null;
  }
}
