part of 'engine.dart';

/// Digits only, without a leading country code or zero, so "+91 98765 43210",
/// "098765 43210" and "9876543210" are the same person.
String phoneKey(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

extension Accounts on Engine {
  Map<String, _Command> get _accountCommands => {
    'updateProfile': _Command(_everyone, _updateProfile, whilePending: true),
    'changePassword': _Command(_everyone, _changePassword, whilePending: true),
    'deleteAccount': _Command(_everyone, _deleteAccount, whilePending: true),
    'readNotices': _Command(_everyone, _readNotices, whilePending: true),
    'clearNotices': _Command(_everyone, _clearNotices, whilePending: true),
    'saveAddress': _Command(const {Role.customer}, _saveAddress),
    'deleteAddress': _Command(const {Role.customer}, _deleteAddress),
    'savePatient': _Command(const {Role.customer}, _savePatient),
    'deletePatient': _Command(const {Role.customer}, _deletePatient),
    'toggleFavourite': _Command(const {Role.customer}, _toggleFavourite),
  };

  /// Checks a phone number or email with a password. The reply never says which was wrong.
  AppUser signIn(String login, String password) {
    final user = _findByLogin(login);
    final right = _passwords.matches(password, vault[user?.id] ?? _passwords.decoy);
    if (user == null || !right) {
      final typed = login.contains('@') ? 'email address' : 'phone number';
      throw AppFault('bad-login', 'That $typed or password is not right.');
    }
    if (user.status == UserStatus.blocked) {
      throw const AppFault('blocked', 'This account is blocked. Please contact the pharmacy.');
    }
    return user;
  }

  AppUser signUp(SignUp form) {
    if (!const {Role.customer, Role.shopkeeper, Role.rider}.contains(form.role)) {
      throw const AppFault.denied('Ask an admin to create this kind of account.');
    }
    return transact(() {
      final waits = form.role != Role.customer;
      // Invite rewards are for customers, so a code on a staff form means nothing.
      final code = waits ? '' : form.referralCode.trim().toUpperCase();
      final inviter = code.isEmpty
          ? null
          : db.all(Col.users).where((u) => u.referralCode == code && u.isActive).firstOrNull;
      if (code.isNotEmpty && inviter == null) {
        Engine._refuse('bad-input', 'That invite code does not exist. Check it or leave it out.');
      }
      final user = _createUser(
        name: form.name,
        phone: form.phone,
        email: form.email,
        role: form.role,
        password: form.password,
        status: waits ? UserStatus.pending : UserStatus.active,
        referredBy: inviter?.id,
        rider: form.role == Role.rider
            ? RiderInfo(
                vehicle: form.vehicle,
                plate: Engine._text(form.toJson(), 'plate', max: 20).toUpperCase(),
                licenceNo: Engine._text(form.toJson(), 'licenceNo', max: 30).toUpperCase(),
              )
            : null,
      );
      if (waits) {
        _notifyRole(
          Role.admin,
          NoticeKind.account,
          'New ${form.role.label.toLowerCase()} to approve',
          body: user.name,
          route: Paths.adminPerson(user.id),
        );
      }
      return user;
    });
  }

  AppUser _createUser({
    required String name,
    required String phone,
    required Role role,
    required String password,
    String email = '',
    UserStatus status = UserStatus.active,
    String? referredBy,
    RiderInfo? rider,
  }) {
    final user = AppUser(
      id: _newId('usr'),
      role: role,
      name: _nameFrom(name),
      phone: _phoneFrom(phone),
      email: _emailFrom(email),
      status: status,
      tint: _random.nextInt(8),
      referralCode: role == Role.customer ? _newReferralCode(name) : '',
      referredBy: referredBy,
      rider: rider,
      createdAt: now,
    );
    _checkPassword(password, user.phone);
    vault[user.id] = _passwords.hash(password, _random);
    return _put(Col.users, user);
  }

  AppUser? _findByLogin(String login) {
    final typed = login.trim().toLowerCase();
    if (typed.isEmpty) return null;
    if (typed.contains('@')) {
      return db.all(Col.users).where((u) => u.email?.toLowerCase() == typed).firstOrNull;
    }
    final key = phoneKey(typed);
    if (key.length < 6) return null;
    return db.all(Col.users).where((u) => phoneKey(u.phone) == key).firstOrNull;
  }

  String _newReferralCode(String name) {
    final stem = name.toUpperCase().replaceAll(RegExp('[^A-Z]'), '').padRight(4, 'X');
    final taken = {for (final u in db.all(Col.users)) u.referralCode};
    // Many people share a first name, so each clash adds a digit instead of trying again
    // among numbers that may all be gone.
    for (var low = 100; ; low *= 10) {
      final code = '${stem.substring(0, 4)}${low + _random.nextInt(low * 9)}';
      if (!taken.contains(code)) return code;
    }
  }

  static String _nameFrom(String typed) {
    // Pasted text can carry marks nobody sees. The two kept here join letters in some scripts.
    final invisible = RegExp(r'(?![\s\u200C\u200D])[\p{Cc}\p{Cf}]', unicode: true);
    final name = typed.replaceAll(invisible, '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.length < 2 || !RegExp(r'\p{L}', unicode: true).hasMatch(name)) {
      Engine._refuse('bad-input', 'Please enter a full name.');
    }
    if (name.length > 60) Engine._refuse('bad-input', 'That name is too long.');
    // Every script is welcome. Emoji and symbols are not: names go on bills and avatars.
    if (RegExp(r'[^\p{L}\p{M}\p{N}\p{P}\p{Zs}`´\u200C\u200D]', unicode: true).hasMatch(name)) {
      Engine._refuse('bad-input', 'Please leave emoji and symbols out of the name.');
    }
    return name;
  }

  /// The number as typed, without the invisible marks that come along when it is pasted.
  static String _dialable(String typed, String problem) {
    final phone = typed.replaceAll(RegExp(r'[^\d+() .-]'), '').trim();
    final digits = phone.replaceAll(RegExp(r'\D'), '').length;
    // Letters or a second number would leave something nobody can call.
    if (digits < 8 ||
        digits > 15 ||
        phone.length > 25 ||
        RegExp(r'\p{L}', unicode: true).hasMatch(typed)) {
      Engine._refuse('bad-input', problem);
    }
    return phone;
  }

  String _phoneFrom(String typed, {String? except}) {
    final phone = _dialable(typed, 'Please enter a valid phone number.');
    final key = phoneKey(phone);
    if (db.all(Col.users).any((u) => u.id != except && phoneKey(u.phone) == key)) {
      Engine._refuse('taken', 'There is already an account with this phone number.');
    }
    return phone;
  }

  static bool _isEmail(String typed) =>
      typed.length <= 254 && RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(typed);

  String? _emailFrom(String typed, {String? except}) {
    final email = typed.trim().toLowerCase();
    if (email.isEmpty) return null;
    if (!_isEmail(email)) Engine._refuse('bad-input', 'Please enter a valid email address.');
    if (db.all(Col.users).any((u) => u.id != except && u.email?.toLowerCase() == email)) {
      Engine._refuse('taken', 'There is already an account with this email address.');
    }
    return email;
  }

  static void _checkPassword(String password, String phone) {
    if (password.length < Passwords.minLength) {
      Engine._refuse('bad-input', 'Use at least ${Passwords.minLength} characters.');
    }
    if (password.length > Passwords.maxLength) {
      Engine._refuse('bad-input', 'That password is too long.');
    }
    final isPhone =
        RegExp(r'^[\d+() .-]+$').hasMatch(password) && phoneKey(password) == phoneKey(phone);
    if (isPhone || Passwords.isEasyToGuess(password)) {
      Engine._refuse('bad-input', 'That password is too easy to guess. Try a few words together.');
    }
  }

  /// Short entries such as allergies, without blanks and repeats.
  static List<String> _labels(Json args, String key, {int max = 60}) {
    final seen = <String>{};
    final labels = [
      for (final typed in args.strings(key).map((l) => l.trim()))
        if (typed.isNotEmpty && seen.add(typed.toLowerCase())) typed,
    ];
    if (labels.length > 20) Engine._refuse('too-many', 'Please keep the list to 20 entries.');
    if (labels.any((l) => l.length > max)) {
      Engine._refuse('bad-input', 'Please keep each entry under $max characters.');
    }
    return labels;
  }

  Object? _updateProfile(AppUser me, Json args) {
    final name = args.strOrNull('name');
    final phone = args.strOrNull('phone');
    final email = args.strOrNull('email');
    final next = _put(
      Col.users,
      me.copyWith(
        name: name == null ? null : _nameFrom(name),
        phone: phone == null ? null : _phoneFrom(phone, except: me.id),
        email: email == null ? null : () => _emailFrom(email, except: me.id),
      ),
    );
    if (next.name == me.name && next.phone == me.phone) return null;
    if (next.name != me.name) _log(me, 'Changed their name', 'Now ${next.name}');
    // Records that show this person hold a copy of their name and number. The pharmacist
    // rings the number on a prescription, and customers ring the one on their delivery.
    for (final rx in db.all(Col.prescriptions).where((p) => p.userId == me.id).toList()) {
      _put(Col.prescriptions, rx.copyWith(customerName: next.name, customerPhone: next.phone));
    }
    for (final t in db.all(Col.threads).where((t) => t.kind == ThreadKind.support).toList()) {
      if (t.customerId == me.id) _put(Col.threads, t.copyWith(customerName: next.name));
      if (t.agentId == me.id) _put(Col.threads, t.copyWith(agentName: () => next.name));
    }
    for (final r in db.all(Col.reviews).where((r) => r.userId == me.id).toList()) {
      _put(Col.reviews, r.copyWith(userName: next.name));
    }
    for (final o in _openJobsOf(me.id).toList()) {
      _put(Col.orders, o.copyWith(rider: () => _riderContact(next)));
    }
    return null;
  }

  Object? _changePassword(AppUser me, Json args) {
    final next = args.str('next');
    if (!_passwords.matches(args.str('current'), vault[me.id] ?? '')) {
      Engine._refuse('bad-login', 'Your current password is not right.');
    }
    if (next == args.str('current')) {
      Engine._refuse('bad-input', 'That is your current password. Choose a new one.');
    }
    _checkPassword(next, me.phone);
    vault[me.id] = _passwords.hash(next, _random);
    return null;
  }

  Object? _deleteAccount(AppUser me, Json args) {
    if (!_passwords.matches(args.str('password'), vault[me.id] ?? '')) {
      Engine._refuse('bad-login', 'That password is not right.');
    }
    final busy = db
        .all(Col.orders)
        .any((o) => o.status.isOpen && (o.customer.id == me.id || o.rider?.id == me.id));
    if (busy) Engine._refuse('busy', 'Please wait until your open orders are finished.');
    if (me.role == Role.rider) {
      if (_balance(me.id, LedgerKind.cash) > 0) {
        Engine._refuse('busy', 'Please hand over the cash you collected first.');
      }
      final owed = Money(_balance(me.id, LedgerKind.earning));
      if (owed.isPositive) {
        Engine._refuse('busy', 'The shop still owes you $owed. Ask to be paid first.');
      }
    }
    if (me.role == Role.admin && _activeUsers(Role.admin).length < 2) {
      Engine._refuse('last-admin', 'Add another admin before deleting this account.');
    }

    final gone = {me.id};
    void drop<T extends Entity>(Col<T> col, bool Function(T) mine) {
      for (final row in db.all(col).where(mine).toList()) {
        _remove(col, row.id);
        gone.add(row.id);
      }
    }

    drop(Col.addresses, (a) => a.userId == me.id);
    drop(Col.prescriptions, (p) => p.userId == me.id);
    drop(Col.reminders, (r) => r.userId == me.id);
    drop(Col.doses, (d) => d.userId == me.id);
    drop(Col.refills, (r) => r.userId == me.id);
    drop(Col.notices, (n) => n.userId == me.id);
    drop(Col.threads, (t) => t.customerId == me.id);
    _forget(me, gone);
    if (me.role == Role.customer) {
      // Closes the books, so the shop does not go on owing money to nobody.
      for (final kind in const [LedgerKind.wallet, LedgerKind.points]) {
        _enter(me.id, kind, -_balance(me.id, kind), 'Account closed');
      }
    }
    _log(
      me.role == Role.customer ? me.copyWith(name: _formerCustomer) : me,
      'Deleted their account',
    );
    _remove(Col.users, me.id);
    vault.remove(me.id);
    return null;
  }

  static const _formerCustomer = 'Former customer';

  /// Takes someone out of the records that outlive their account. [gone] holds the ids of
  /// everything already removed.
  ///
  /// A customer disappears from all of them. A team member's name stays in three places
  /// where the pharmacy must be able to say who did what: the audit trail, cash handovers
  /// and the prescriptions they checked.
  void _forget(AppUser me, Set<String> gone) {
    final isCustomer = me.role == Role.customer;
    final alias = isCustomer ? _formerCustomer : 'Former team member';
    final audit = db.all(Col.audit).toList();
    final names = {me.name, for (final a in audit.where((a) => a.actorId == me.id)) a.actorName};
    final firstNames = {for (final n in names) n.trim().split(RegExp(r'\s+')).first};
    // An owner may have signed up with the shop's own number, which has to stay.
    final shop = db.find(Col.settings, 'shop');
    final isShops = [
      shop?.phone ?? '',
      shop?.whatsapp ?? '',
    ].map(phoneKey).contains(phoneKey(me.phone));
    final number = isShops ? '' : phoneKey(me.phone);

    // Contact details only mean this person, so they go wherever somebody typed them. Names
    // go only from text known to be about them: a customer called "Paracetamol" must not be
    // able to spoil other people's records by leaving.
    final contact = _anyOf([if (me.email != shop?.email) ?me.email], number: number);
    final fullName = _anyOf(names), firstName = _anyOf(firstNames, alone: true);
    String hideContact(String text) => text.replaceAll(contact, alias);
    String hide(String text) =>
        hideContact(text).replaceAll(fullName, alias).replaceAll(firstName, alias);

    // Order numbers of their bills, and ids of other people's records that are about them.
    final bills = <String>{}, shared = <String>{};
    for (final o in db.all(Col.orders).toList()) {
      final atCounter = o.isCounter && number.isNotEmpty && phoneKey(o.customer.phone) == number;
      if (o.customer.id == me.id || atCounter) {
        gone.add(o.id);
        bills.add(o.number);
        _put(Col.orders, _billOnly(o));
      } else if (o.rider?.id == me.id) {
        shared.add(o.id);
        _put(
          Col.orders,
          o.copyWith(
            rider: () => Contact(id: me.id, name: alias, phone: ''),
            events: [for (final e in o.events) e.copyWith(note: hide(e.note))],
            customerNote: hide(o.customerNote),
            shopNote: hide(o.shopNote),
            cancelReason: hide(o.cancelReason),
            rating: () => o.rating?.copyWith(comment: hide(o.rating!.comment)),
          ),
        );
      } else if (o.declinedBy.contains(me.id)) {
        shared.add(o.id);
      }
    }

    for (final r in db.all(Col.reviews).where((r) => r.userId == me.id).toList()) {
      _put(Col.reviews, r.copyWith(userName: alias, text: hide(r.text)));
    }

    for (final t in db.all(Col.threads).toList()) {
      final isAgent = t.agentId == me.id;
      final tookPart =
          isAgent ||
          t.members.contains(me.id) ||
          t.readAt.containsKey(me.id) ||
          t.messages.any((m) => m.senderId == me.id);
      final isAbout = tookPart || gone.contains(t.orderId) || shared.contains(t.orderId);
      if (isAbout) shared.add(t.id);
      final change = isAbout ? hide : hideContact;
      if (!tookPart &&
          [t.subject, for (final m in t.messages) m.text].every((s) => change(s) == s)) {
        continue;
      }
      _put(
        Col.threads,
        t.copyWith(
          members: [...t.members.where((id) => id != me.id)],
          agentId: isAgent ? () => null : null,
          agentName: isAgent ? () => null : null,
          subject: change(t.subject),
          messages: [
            for (final m in t.messages)
              m.copyWith(senderName: m.senderId == me.id ? alias : null, text: change(m.text)),
          ],
          readAt: {...t.readAt}..remove(me.id),
        ),
      );
    }

    // What the person who invited them was told.
    final invited = RegExp(
      '^(?:${firstNames.map(RegExp.escape).join('|')})(?= joined\$)|'
      '(?<= for inviting )(?:${firstNames.map(RegExp.escape).join('|')})\$',
      unicode: true,
    );
    for (final n in db.all(Col.notices).toList()) {
      final target = n.route.split('/').last;
      if (gone.contains(target)) {
        _remove(Col.notices, n.id);
        continue;
      }
      final change = shared.contains(target) ? hide : hideContact;
      final title = n.userId == me.referredBy ? n.title.replaceAll(invited, alias) : n.title;
      final next = n.copyWith(title: change(title), body: change(n.body));
      if (next.title != n.title || next.body != n.body) _put(Col.notices, next);
    }
    for (final e in db.all(Col.ledger).toList()) {
      final title = isCustomer && e.userId == me.id
          ? hide(e.title)
          : hideContact(e.userId == me.referredBy ? e.title.replaceAll(invited, alias) : e.title);
      if (title != e.title) _put(Col.ledger, e.copyWith(title: title));
    }

    if (!isCustomer) return;
    const onAccounts = {
      'Credited a wallet',
      'Blocked an account',
      'Unblocked an account',
      'Reset a password',
    };
    final named = RegExp(
      '(?:^| to )(?:${names.map(RegExp.escape).join('|')})(?:[.,]|\$)',
      unicode: true,
    );
    for (final a in audit) {
      if (a.actorId == me.id) {
        _remove(Col.audit, a.id);
        continue;
      }
      final isAbout =
          onAccounts.contains(a.action) && named.hasMatch(a.details) ||
          bills.any(a.details.contains);
      final details = isAbout ? hide(a.details) : hideContact(a.details);
      if (details != a.details) _put(Col.audit, a.copyWith(details: details));
    }
  }

  /// Bills must be kept, so a past order stays with everything personal taken out.
  static Order _billOnly(Order o) => o.copyWith(
    customer: Contact(id: o.customer.id, name: _formerCustomer, phone: ''),
    address: () => null,
    riderAt: () => null,
    path: const [],
    prescriptionId: () => null,
    events: [for (final e in o.events) e.copyWith(note: '')],
    customerNote: '',
    shopNote: '',
    cancelReason: '',
    rating: () => o.rating?.copyWith(comment: ''),
  );

  /// Finds any of [words] as a whole word, and [number] however it is spaced. [alone] is for
  /// first names: it minds capitals and skips "Ravi Sharma" when looking for "Ravi".
  static RegExp _anyOf(Iterable<String> words, {String number = '', bool alone = false}) {
    const letter = r'[\p{L}\p{M}\p{N}]';
    final longestFirst = words.map(RegExp.escape).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      [
        if (longestFirst.isNotEmpty)
          '(?<!$letter)(?:${longestFirst.join('|')})(?!$letter)${alone ? r'(?! \p{Lu})' : ''}',
        if (number.isNotEmpty) '[+(\\d]*${number.split('').join(r'[\s().-]*')}',
        // Matches nothing, for when there is nothing to look for.
        '(?!)',
      ].join('|'),
      unicode: true,
      caseSensitive: alone,
    );
  }

  Object? _readNotices(AppUser me, Json args) {
    final ids = args['ids'] == null ? null : args.strings('ids').toSet();
    for (final n in db.all(Col.notices).where((n) => n.userId == me.id && !n.read).toList()) {
      if (ids == null || ids.contains(n.id)) _put(Col.notices, n.copyWith(read: true));
    }
    return null;
  }

  Object? _clearNotices(AppUser me, Json args) {
    for (final n in db.all(Col.notices).where((n) => n.userId == me.id).toList()) {
      _remove(Col.notices, n.id);
    }
    return null;
  }

  Object? _saveAddress(AppUser me, Json args) {
    final typed = Address.fromJson(args);
    final mine = db.all(Col.addresses).where((a) => a.userId == me.id).toList();
    final old = mine.where((a) => a.id == typed.id).firstOrNull;
    if (old == null && typed.id.isNotEmpty) throw const AppFault.notFound();
    if (old == null && mine.length >= 10) {
      Engine._refuse('too-many', 'You can save up to 10 addresses.');
    }
    final others = mine.where((a) => a.id != old?.id);
    final label = Engine._text(args, 'label', max: 30);
    final recipient = Engine._text(args, 'recipient', max: 60);
    final saved = _put(
      Col.addresses,
      typed.copyWith(
        id: old?.id ?? _newId('adr'),
        userId: me.id,
        label: label.isEmpty ? 'Home' : label,
        recipient: recipient.isEmpty ? me.name : recipient,
        phone: _dialable(typed.phone, 'Add a phone number the rider can call.'),
        line1: Engine._text(
          args,
          'line1',
          max: 120,
          need: 'Add a house or flat number and street.',
        ),
        line2: Engine._text(args, 'line2', or: '', max: 120),
        landmark: Engine._text(args, 'landmark', or: '', max: 120),
        city: Engine._text(args, 'city', max: 60, need: 'Add the city.'),
        pincode: Engine._text(args, 'pincode', max: 12),
        // Someone with addresses always has exactly one default.
        isDefault: typed.isDefault || others.every((a) => !a.isDefault),
      ),
    );
    if (saved.isDefault) {
      for (final a in others.where((a) => a.isDefault)) {
        _put(Col.addresses, a.copyWith(isDefault: false));
      }
    }
    return saved.toJson();
  }

  Object? _deleteAddress(AppUser me, Json args) {
    final address = db.get(Col.addresses, args.str('id'));
    if (address.userId != me.id) throw const AppFault.notFound();
    _remove(Col.addresses, address.id);
    if (address.isDefault) {
      final next = db.all(Col.addresses).where((a) => a.userId == me.id).firstOrNull;
      if (next != null) _put(Col.addresses, next.copyWith(isDefault: true));
    }
    return null;
  }

  Object? _savePatient(AppUser me, Json args) {
    final typed = Patient.fromJson(args);
    final at = me.patients.indexWhere((p) => p.id == typed.id);
    if (at < 0 && typed.id.isNotEmpty) throw const AppFault.notFound();
    if (at < 0 && me.patients.length >= 10) {
      Engine._refuse('too-many', 'You can add up to 10 people.');
    }
    final born = typed.birthYear;
    if (born != null && (born > now.year || born < now.year - 130)) {
      Engine._refuse('bad-input', 'Check the year of birth.');
    }
    final bloodGroup = Engine._text(args, 'bloodGroup', or: '', max: 10);
    final saved = typed.copyWith(
      id: at < 0 ? _newId('pat') : typed.id,
      name: Engine._text(args, 'name', max: 60, need: 'Please enter a name.'),
      relation: Engine._text(args, 'relation', max: 30),
      bloodGroup: () => bloodGroup.isEmpty ? null : bloodGroup,
      allergies: _labels(args, 'allergies'),
      conditions: _labels(args, 'conditions'),
    );
    _put(
      Col.users,
      me.copyWith(
        patients: at < 0
            ? [...me.patients, saved]
            : [for (final p in me.patients) p.id == saved.id ? saved : p],
      ),
    );
    return null;
  }

  Object? _deletePatient(AppUser me, Json args) {
    final id = args.str('id');
    if (me.patients.every((p) => p.id != id)) throw const AppFault.notFound();
    _put(Col.users, me.copyWith(patients: [...me.patients.where((p) => p.id != id)]));
    // Left behind, their reminders would look like the account holder's own.
    final theirs = db.all(Col.reminders).where((r) => r.userId == me.id && r.patientId == id);
    theirs.toList().forEach(_dropReminder);
    return null;
  }

  Object? _toggleFavourite(AppUser me, Json args) {
    final id = args.str('id');
    final has = me.favourites.contains(id);
    if (!has && !db.get(Col.products, id).active) throw const AppFault.notFound();
    _put(
      Col.users,
      me.copyWith(
        favourites: has ? [...me.favourites.where((f) => f != id)] : [id, ...me.favourites],
      ),
    );
    return null;
  }
}
