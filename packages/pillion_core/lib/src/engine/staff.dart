part of 'engine.dart';

extension StaffWork on Engine {
  static const _admin = {Role.admin};
  static const _helpers = {Role.admin, Role.support};

  Map<String, _Command> get _staffCommands => {
    'saveSettings': _Command(_admin, _saveSettings),
    'saveCoupon': _Command(_admin, _saveCoupon),
    'deleteCoupon': _Command(_admin, _deleteCoupon),
    'savePromo': _Command(_admin, _savePromo),
    'deletePromo': _Command(_admin, _deletePromo),
    'setUserStatus': _Command(_admin, _setUserStatus),
    'createStaff': _Command(_admin, _createStaff),
    'resetPassword': _Command(_admin, _resetPassword),
    'setReviewHidden': _Command(_admin, _setReviewHidden),
    'broadcast': _Command(_admin, _broadcast),
    'creditWallet': _Command(_helpers, _creditWallet),
    'refundOrder': _Command(_helpers, _refundOrder),
    'updateTicket': _Command(_helpers, _updateTicket),
  };

  Object? _saveSettings(AppUser me, Json args) {
    final s = ShopSettings.fromJson(args);
    if (s.name.trim().isEmpty) Engine._refuse('bad-input', 'Give the shop a name.');
    if (phoneKey(s.phone).length < 8) Engine._refuse('bad-input', 'Add a phone number.');
    if (s.currency.trim().isEmpty) Engine._refuse('bad-input', 'Choose a currency symbol.');
    if (s.radiusKm <= 0 || s.radiusKm > 100) {
      Engine._refuse('bad-input', 'The delivery area must be between 1 and 100 km.');
    }
    final minutes = [s.opensAt, s.closesAt];
    if (minutes.any((m) => m < 0 || m > 1440) || s.opensAt == s.closesAt) {
      Engine._refuse('bad-input', 'Check the opening hours.');
    }
    final amounts = [
      s.minOrder,
      s.deliveryFee,
      s.freeDeliveryAbove,
      s.expressFee,
      s.handlingFee,
      s.riderBase,
      s.riderPerKm,
      s.pointValue,
      s.referralReward,
    ];
    if (amounts.any((m) => m.isNegative) || s.pointsPer100 < 0) {
      Engine._refuse('bad-input', 'Amounts cannot be negative.');
    }
    _put(Col.settings, s.copyWith(id: 'shop', name: s.name.trim(), updatedAt: now));
    _log(me, 'Changed shop settings');
    return null;
  }

  Object? _saveCoupon(AppUser me, Json args) {
    final c = Coupon.fromJson(args);
    final code = c.code.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{3,16}$').hasMatch(code)) {
      Engine._refuse('bad-input', 'Use 3 to 16 letters and numbers for the code.');
    }
    if (db.all(Col.coupons).any((o) => o.id != c.id && o.code == code)) {
      Engine._refuse('taken', 'There is already a coupon called $code.');
    }
    if (c.title.trim().isEmpty) Engine._refuse('bad-input', 'Give the coupon a title.');
    if (c.kind == CouponKind.percent && (c.value < 1 || c.value > 100)) {
      Engine._refuse('bad-input', 'Percent off must be between 1 and 100.');
    }
    if (c.kind == CouponKind.flat && c.value < 1) {
      Engine._refuse('bad-input', 'Enter how much to take off.');
    }
    if (!c.endsAt.isAfter(c.startsAt)) {
      Engine._refuse('bad-input', 'The end date must be after the start date.');
    }
    final old = c.id.isEmpty ? null : db.get(Col.coupons, c.id);
    _put(Col.coupons, c.copyWith(id: old?.id ?? _newId('cpn'), code: code, used: old?.used ?? 0));
    _log(me, old == null ? 'Created a coupon' : 'Changed a coupon', code);
    return null;
  }

  Object? _deleteCoupon(AppUser me, Json args) {
    final c = db.get(Col.coupons, args.str('id'));
    _remove(Col.coupons, c.id);
    _log(me, 'Deleted a coupon', c.code);
    return null;
  }

  Object? _savePromo(AppUser me, Json args) {
    final p = Promo.fromJson(args);
    if (p.title.trim().isEmpty) Engine._refuse('bad-input', 'Give the banner a title.');
    if (p.id.isNotEmpty) db.get(Col.promos, p.id);
    _put(Col.promos, p.copyWith(id: p.id.isEmpty ? _newId('prm') : p.id));
    return null;
  }

  Object? _deletePromo(AppUser me, Json args) {
    _remove(Col.promos, db.get(Col.promos, args.str('id')).id);
    return null;
  }

  Object? _setUserStatus(AppUser me, Json args) {
    final user = db.get(Col.users, args.str('id'));
    final status = args.pick('status', UserStatus.values);
    if (user.id == me.id) Engine._refuse('bad-input', 'You cannot change your own access.');
    if (status == UserStatus.pending) Engine._refuse('bad-input', 'Choose active or blocked.');
    if (user.status == status) return null;
    final approved = user.status == UserStatus.pending && status == UserStatus.active;
    final offline = status == UserStatus.blocked && user.rider != null;
    _put(
      Col.users,
      user.copyWith(
        status: status,
        rider: offline ? () => user.rider!.copyWith(online: false) : null,
      ),
    );
    if (approved) {
      _notify(user.id, NoticeKind.account, 'You are approved', body: 'Welcome to the team.');
    }
    _log(
      me,
      approved
          ? 'Approved an account'
          : status == UserStatus.blocked
          ? 'Blocked an account'
          : 'Unblocked an account',
      '${user.name}, ${user.role.label.toLowerCase()}',
    );
    return null;
  }

  Object? _createStaff(AppUser me, Json args) {
    final role = args.pick('role', Role.values);
    if (role == Role.customer) Engine._refuse('bad-input', 'Customers sign up themselves.');
    final user = _createUser(
      name: args.str('name'),
      phone: args.str('phone'),
      role: role,
      password: args.str('password'),
      rider: role == Role.rider ? const RiderInfo(vehicle: VehicleType.scooter) : null,
    );
    _log(me, 'Added a team member', '${user.name}, ${role.label.toLowerCase()}');
    return null;
  }

  Object? _resetPassword(AppUser me, Json args) {
    final user = db.get(Col.users, args.str('id'));
    final next = args.str('next');
    _checkPassword(next);
    vault[user.id] = _passwords.hash(next, _random);
    _log(me, 'Reset a password', user.name);
    return null;
  }

  Object? _setReviewHidden(AppUser me, Json args) {
    final r = db.get(Col.reviews, args.str('id'));
    _put(Col.reviews, r.copyWith(hidden: args.flag('hidden')));
    _refreshRating(r.productId);
    return null;
  }

  Object? _broadcast(AppUser me, Json args) {
    final title = Engine._text(args, 'title', max: 80, need: 'Write a title.');
    final body = Engine._text(args, 'body', or: '', max: 300);
    final names = args.strings('roles').toSet();
    final roles = Role.values.where((r) => names.contains(r.name)).toSet();
    if (roles.isEmpty) Engine._refuse('bad-input', 'Choose who should get it.');
    for (final role in roles) {
      _notifyRole(
        role,
        role == Role.customer ? NoticeKind.offer : NoticeKind.system,
        title,
        body: body,
        route: args.str('route', or: ''),
        except: me.id,
      );
    }
    _log(me, 'Sent a message to ${roles.map((r) => r.label.toLowerCase()).join(', ')}', title);
    return null;
  }

  Object? _creditWallet(AppUser me, Json args) {
    final user = db.get(Col.users, args.str('userId'));
    if (user.role != Role.customer) Engine._refuse('bad-input', 'Only customers have a wallet.');
    final amount = args.money('amount');
    const most = Money(500000);
    if (!amount.isPositive || amount > most) {
      Engine._refuse('bad-input', 'Enter an amount up to $most.');
    }
    final reason = Engine._text(args, 'reason', max: 120, need: 'Please give a reason.');
    _enter(user.id, LedgerKind.wallet, amount.minor, reason);
    _notify(
      user.id,
      NoticeKind.wallet,
      '$amount added to your wallet',
      body: reason,
      route: Paths.customerWallet,
    );
    _log(me, 'Credited a wallet', '$amount to ${user.name}. $reason');
    return null;
  }

  Object? _refundOrder(AppUser me, Json args) {
    final o = _order(args);
    if (o.isCounter || db.find(Col.users, o.customer.id) == null) {
      Engine._refuse('bad-input', 'This order has no wallet to refund to.');
    }
    if (o.status != OrderStatus.delivered) {
      Engine._refuse('wrong-step', 'Only delivered orders can be refunded here.');
    }
    final amount = args.money('amount');
    final most = o.bill.total - o.refunded;
    if (!amount.isPositive || amount > most) {
      Engine._refuse('bad-input', 'You can refund up to $most on this order.');
    }
    final reason = Engine._text(args, 'reason', max: 200, need: 'Please give a reason.');
    final refunded = o.refunded + amount;
    _edit(
      o.copyWith(
        refunded: refunded,
        payStatus: refunded == o.bill.total ? PayStatus.refunded : o.payStatus,
      ),
    );
    _enter(o.customer.id, LedgerKind.wallet, amount.minor, 'Refund for ${o.number}', orderId: o.id);
    _notify(
      o.customer.id,
      NoticeKind.wallet,
      '$amount refunded for ${o.number}',
      body: reason,
      route: Paths.customerWallet,
    );
    _log(me, 'Refunded an order', '$amount on ${o.number}. $reason');
    return null;
  }

  Object? _updateTicket(AppUser me, Json args) {
    final t = db.get(Col.threads, args.str('id'));
    if (t.kind != ThreadKind.support) throw const AppFault.notFound();
    final status = args.pickOrNull('status', TicketStatus.values);
    final take = args.flag('assignToMe', or: false);
    _put(
      Col.threads,
      t.copyWith(
        status: status,
        priority: args.pickOrNull('priority', TicketPriority.values),
        agentId: take ? () => me.id : null,
        agentName: take ? () => me.name : null,
        updatedAt: now,
      ),
    );
    if (status == TicketStatus.resolved && t.status != TicketStatus.resolved) {
      _notify(
        t.customerId,
        NoticeKind.chat,
        'We marked "${t.subject}" as solved',
        body: 'Reply if you still need help.',
        route: Paths.chat(t.id),
      );
    }
    return null;
  }
}
