// Running the business: settings, coupons, banners, the team, reviews, messages to everybody,
// wallet credit and tickets.

part of 'engine.dart';

/// Commands for admins. Support can also credit a wallet and update tickets, and shopkeepers can
/// update the tickets that are for the pharmacist.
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
    'updateTicket': _Command({..._helpers, Role.shopkeeper}, _updateTicket),
  };

  Object? _saveSettings(AppUser me, Json args) {
    final s = ShopSettings.fromJson(args);
    final old = db.find(Col.settings, 'shop');
    if (s.radiusKm < 1 || s.radiusKm > 100) {
      Engine._refuse('bad-input', 'The delivery area must be between 1 and 100 km.');
    }
    final minutes = [s.opensAt, s.closesAt];
    if (minutes.any((m) => m < 0 || m > 1440) || s.opensAt == s.closesAt) {
      Engine._refuse('bad-input', 'Check the opening hours.');
    }
    final daysOff = {...s.closedWeekdays}.toList()..sort();
    if (daysOff.any((d) => d < 1 || d > 7)) {
      Engine._refuse('bad-input', 'Check the days on which the shop is closed.');
    }
    if (daysOff.length == 7) {
      Engine._refuse(
        'bad-input',
        'The shop has to open on one day of the week. To close it for longer, pull the shutter '
            'down.',
      );
    }
    final holidays = {
      for (final d in s.closedDates)
        if (!dayOf(d).isBefore(dayOf(now))) dayOf(d),
    }.toList()..sort();
    if (holidays.length > maxHolidays) {
      Engine._refuse('too-many', 'You can plan up to $maxHolidays holidays ahead.');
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
    if (amounts.any((m) => m > ShopWork._mostMoney)) {
      Engine._refuse('bad-input', 'Check the amounts. One of them is far too high.');
    }
    // Points worth more than the purchase that earned them would be free money.
    if (s.pointsPer100 > Money.of(100).minor ~/ max(1, s.pointValue.minor)) {
      Engine._refuse('bad-input', 'Points would be worth more than what customers spend.');
    }
    final whatsapp = Engine._text(args, 'whatsapp', or: '');
    final email = Engine._text(args, 'email', or: '', code: true).toLowerCase();
    if (email.isNotEmpty && !Accounts._isEmail(email)) {
      Engine._refuse('bad-input', 'Please enter a valid email address.');
    }
    final upiId = Engine._text(args, 'upiId', or: '', max: 100, code: true);
    if (upiId.isNotEmpty && !RegExp(r'^[\w.-]{2,}@[A-Za-z][\w.-]+$').hasMatch(upiId)) {
      Engine._refuse('bad-input', 'Check the UPI ID. It looks like name@bank.');
    }
    final policy = Engine._text(args, 'privacyUrl', or: '', max: 300, code: true);
    final privacyUrl = policy.isEmpty ? '' : webAddress(policy);
    if (privacyUrl == null) {
      Engine._refuse(
        'bad-input',
        'Check the address of the privacy policy. It looks like yourshop.com/privacy.',
      );
    }
    final saved = _put(
      Col.settings,
      s.copyWith(
        id: 'shop',
        name: Engine._text(args, 'name', max: 60, need: 'Give the shop a name.'),
        tagline: Engine._text(args, 'tagline', or: '', max: 120, lines: true),
        phone: Accounts._dialable(s.phone, 'Add a phone number customers can call.'),
        whatsapp: whatsapp.isEmpty
            ? ''
            : Accounts._dialable(whatsapp, 'Check the WhatsApp number.'),
        email: email,
        addressLine: Engine._text(
          args,
          'addressLine',
          max: 200,
          need: "Add the shop's address.",
          lines: true,
        ),
        licenceNo: Engine._text(args, 'licenceNo', or: '', max: 60),
        gstin: Engine._text(args, 'gstin', or: '', max: 20).toUpperCase(),
        currency: Engine._text(
          args,
          'currency',
          or: '₹',
          max: 5,
          need: 'Choose a currency symbol.',
        ),
        upiId: upiId,
        privacyUrl: privacyUrl,
        closedWeekdays: args.containsKey('closedWeekdays') ? daysOff : old?.closedWeekdays,
        closedDates: args.containsKey('closedDates') ? holidays : old?.closedDates,
        // The shutter has its own switch. A form that was open for a while must not undo it.
        open: old?.open,
        openDates: old?.openDates,
        utcOffset: () => old?.utcOffset,
        updatedAt: now,
      ),
    );
    // Whoever controls this address gets the customers' money, so it is spelled out.
    final moved = old != null && old.upiId != saved.upiId;
    _log(
      me,
      'Changed shop settings',
      moved ? 'UPI payments now go to ${saved.upiId.isEmpty ? 'nobody' : saved.upiId}' : '',
    );
    return null;
  }

  Object? _saveCoupon(AppUser me, Json args) {
    final c = Coupon.fromJson(args);
    final old = c.id.isEmpty ? null : db.get(Col.coupons, c.id);
    final code = tidy(c.code, max: 16, code: true)?.toUpperCase();
    if (code == null || !RegExp(r'^[A-Z0-9]{3,16}$').hasMatch(code)) {
      Engine._refuse('bad-input', 'Use 3 to 16 letters and numbers for the code.');
    }
    if (db.all(Col.coupons).any((o) => o.id != c.id && o.code == code)) {
      Engine._refuse('taken', 'There is already a coupon called $code.');
    }
    // Bills show the code, and people look for the one they used.
    final renamed = old != null && old.code != code;
    if (renamed && old.used > 0) {
      Engine._refuse('in-use', '${old.code} has been used, so its code has to stay.');
    }
    if (c.kind == CouponKind.percent && (c.value < 1 || c.value > 100)) {
      Engine._refuse('bad-input', 'Percent off must be between 1 and 100.');
    }
    if (c.kind == CouponKind.flat && c.value < 1) {
      Engine._refuse('bad-input', 'Enter how much to take off.');
    }
    if (c.maxOff case final cap? when !cap.isPositive) {
      Engine._refuse('bad-input', 'The most it can take off must be above zero.');
    }
    if (c.minOrder.isNegative) {
      Engine._refuse('bad-input', 'The smallest order cannot be negative.');
    }
    if (c.perUser < 0) {
      Engine._refuse('bad-input', 'Enter how often one person can use it, or 0 for no limit.');
    }
    if (!c.endsAt.isAfter(c.startsAt)) {
      Engine._refuse('bad-input', 'The end date must be after the start date.');
    }
    _put(
      Col.coupons,
      c.copyWith(
        id: old?.id ?? _newId('cpn'),
        code: code,
        title: Engine._text(args, 'title', max: 60, need: 'Give the coupon a title.'),
        details: Engine._text(args, 'details', or: '', max: 300, lines: true),
        used: old?.used ?? 0,
      ),
    );
    _log(me, old == null ? 'Created a coupon' : 'Changed a coupon', code);
    if (renamed) _takeDownBanners(me, 'coupon:${old.code}');
    return null;
  }

  Object? _deleteCoupon(AppUser me, Json args) {
    final c = db.get(Col.coupons, args.str('id'));
    _remove(Col.coupons, c.id);
    _log(me, 'Deleted a coupon', c.code);
    _takeDownBanners(me, 'coupon:${c.code}');
    return null;
  }

  Object? _savePromo(AppUser me, Json args) {
    final p = Promo.fromJson(args);
    if (p.id.isNotEmpty) db.get(Col.promos, p.id);
    final target = Engine._text(args, 'target', or: '', max: 200);
    if (!_leadsSomewhere(target)) {
      Engine._refuse('bad-input', 'Choose where the banner leads. That link does not exist.');
    }
    if (p.active) _requireAdvertisable(target);
    _put(
      Col.promos,
      p.copyWith(
        id: p.id.isEmpty ? _newId('prm') : p.id,
        title: Engine._text(args, 'title', max: 60, need: 'Give the banner a title.'),
        body: Engine._text(args, 'body', max: 160, lines: true),
        cta: Engine._text(args, 'cta', or: 'Shop now', max: 24),
        art: Engine._text(args, 'art', or: p.art, max: 40),
        target: target,
      ),
    );
    return null;
  }

  /// Checks a banner's link, written like `category:<id>`. An empty one goes nowhere on purpose.
  bool _leadsSomewhere(String target) {
    if (target.isEmpty) return true;
    final at = target.indexOf(':');
    if (at < 0) return false;
    final to = target.substring(at + 1);
    return switch (target.substring(0, at)) {
      'category' => db.find(Col.categories, to) != null,
      'product' => db.find(Col.products, to) != null,
      'coupon' => db.all(Col.coupons).any((c) => c.code == to.toUpperCase()),
      'route' => Paths.allowed(Role.customer, to),
      _ => false,
    };
  }

  /// Refuses a link to something that may not be advertised, such as a prescription medicine.
  void _requireAdvertisable(String target) {
    final problem = whyNotAdvertised(target, db.all(Col.products));
    if (problem != null) Engine._refuse('bad-input', problem);
  }

  /// Hides the banners that lead to [target], which is gone for good.
  void _takeDownBanners(AppUser me, String target) {
    final gone = target.toLowerCase();
    for (final p in db.all(Col.promos).toList()) {
      if (!p.active || p.target.toLowerCase() != gone) continue;
      _put(Col.promos, p.copyWith(active: false));
      _log(me, 'Took down a banner', '${p.title}. What it led to is gone');
    }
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
    final approved = user.needsApproval && status == UserStatus.active;
    final blocked = status == UserStatus.blocked, offline = blocked && user.rider != null;
    final next = _put(
      Col.users,
      user.copyWith(
        status: status,
        turnedDown: user.needsApproval && blocked,
        rider: offline ? () => user.rider!.copyWith(online: false) : null,
      ),
    );
    if (offline) _releaseJobs(next, me);
    if (blocked) _stopOrders(user, me);
    // A new account with their number starts like any other again.
    if (!blocked) db.counters.remove(_markOf('blocked', user.phone));
    _markRead(user.id, (_) => true);
    if (approved) {
      _notify(user.id, NoticeKind.account, 'You are approved', body: 'Welcome to the team.');
    }
    _log(
      me,
      approved
          ? 'Approved an account'
          : blocked
          ? 'Blocked an account'
          : 'Unblocked an account',
      '${user.name}, ${user.role.label.toLowerCase()}',
      user.id,
    );
    return null;
  }

  /// A blocked customer has no code for the rider any more, so nothing else goes out to them.
  void _stopOrders(AppUser customer, AppUser by) {
    final open = db.all(Col.orders).where((o) => o.customer.id == customer.id && o.status.isOpen);
    for (final o in open.toList()) {
      final stop = o.status.index < OrderStatus.pickedUp.index ? _cancelOrder : _failDelivery;
      stop(by, {'id': o.id, 'reason': 'The account was blocked.'});
    }
  }

  /// A blocked rider cannot finish anything, and the customers would wait for ever. Orders
  /// still at the shop go to someone else. The ones on the road are closed and refunded.
  void _releaseJobs(AppUser rider, AppUser by) {
    for (final o in _openJobsOf(rider.id).toList()) {
      if (o.status.index >= OrderStatus.pickedUp.index) {
        const reason = 'The rider could not finish the trip.';
        _failDelivery(by, {'id': o.id, 'reason': reason});
        continue;
      }
      _freeJob(o);
      _notifyRole(
        Role.shopkeeper,
        NoticeKind.order,
        '${o.number} needs a new rider',
        body: 'The rider can no longer deliver it.',
        route: Paths.shopOrder(o.id),
      );
    }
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
    _log(me, 'Added a team member', '${user.name}, ${role.label.toLowerCase()}', user.id);
    return null;
  }

  Object? _resetPassword(AppUser me, Json args) {
    final user = db.get(Col.users, args.str('id'));
    // Otherwise a phone left unlocked would be enough to take over an admin's account.
    if (user.id == me.id) {
      Engine._refuse('bad-input', 'Change your own password from your profile.');
    }
    final next = args.str('next');
    Accounts._checkPassword(next, user.phone);
    vault[user.id] = _passwords.hash(next, _random);
    _notify(
      user.id,
      NoticeKind.account,
      'Your password was reset',
      body: 'The pharmacy set a new one for you. Contact us if you did not ask for this.',
    );
    _log(me, 'Reset a password', user.name, user.id);
    return null;
  }

  Object? _setReviewHidden(AppUser me, Json args) {
    final r = db.get(Col.reviews, args.str('id'));
    final hidden = args.flag('hidden');
    if (r.hidden == hidden) return null;
    if (!hidden) Orders._requireRatable(_product(r.productId));
    _put(Col.reviews, r.copyWith(hidden: hidden));
    _refreshRating(r.productId);
    final about = db.find(Col.products, r.productId)?.name ?? 'a product';
    _log(me, hidden ? 'Hid a review' : 'Showed a review again', 'On $about');
    return null;
  }

  Object? _broadcast(AppUser me, Json args) {
    final title = Engine._text(args, 'title', max: 80, need: 'Write a title.');
    final body = Engine._text(args, 'body', or: '', max: 300, lines: true);
    final route = Engine._text(args, 'route', or: '', max: 200);
    _requireAdvertisable(route);
    final names = args.strings('roles').toSet();
    final roles = Role.values.where((r) => names.contains(r.name)).toSet();
    if (roles.isEmpty || roles.length < names.length) {
      Engine._refuse('bad-input', 'Choose who should get it.');
    }
    // Not [_notifyRole], which has the owner stand in when there are no shopkeepers.
    final to = roles.expand(_activeUsers).where((u) => u.id != me.id).toList();
    if (to.isEmpty) Engine._refuse('bad-input', 'Nobody would get this. Choose someone else.');
    for (final u in to) {
      _notify(
        u.id,
        u.role == Role.customer ? NoticeKind.offer : NoticeKind.system,
        title,
        body: body,
        // A link to one role's screens would be a dead end for the others.
        route: Paths.allowed(u.role, route) ? route : '',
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
    _log(me, 'Credited a wallet', '$amount to ${user.name}: $reason', user.id);
    return null;
  }

  /// Changes who works on a ticket, how urgent it is and whether it is solved. Another topic can
  /// pass it on from support to the pharmacist, or back.
  Object? _updateTicket(AppUser me, Json args) {
    final t = db.get(Col.threads, args.str('id'));
    final isTheirs = switch (me.role) {
      Role.shopkeeper => t.isForPharmacist,
      Role.support => !t.isReport,
      _ => true,
    };
    if (t.kind != ThreadKind.support || !isTheirs) throw const AppFault.notFound();
    final topic = args.containsKey('topic') ? Engine._text(args, 'topic', or: '', max: 40) : null;
    // The other team starts anew, and so does the same one when somebody gives a ticket back.
    final passesOn = t.copyWith(topic: topic).isForPharmacist != t.isForPharmacist;
    final isFree = passesOn || args.flag('release', or: false);
    final status =
        args.pickOrNull('status', TicketStatus.values) ?? (passesOn ? TicketStatus.open : null);
    final take = args.flag('assignToMe', or: false);
    final next = _put(
      Col.threads,
      t.copyWith(
        topic: topic,
        status: status,
        priority: args.pickOrNull('priority', TicketPriority.values),
        agentId: take || isFree ? () => take ? me.id : null : null,
        agentName: take || isFree ? () => take ? me.name : null : null,
        updatedAt: now,
      ),
    );
    if (passesOn) {
      _dropNotices((n) => n.id == Engine._onceId(t.id, n.userId) && n.userId != t.customerId);
    }
    if (take || status == TicketStatus.resolved) {
      _markAnswered(t);
    } else if (isFree && next.status == TicketStatus.open) {
      _callTeam(next, me);
    }
    if (status == TicketStatus.resolved && t.status != TicketStatus.resolved) {
      if (db.find(Col.users, t.customerId) case final owner?) {
        const body = 'Reply if you still need help.';
        _notifyChat(owner, t, 'We marked "${t.subject}" as solved', body);
      }
    }
    return null;
  }
}
