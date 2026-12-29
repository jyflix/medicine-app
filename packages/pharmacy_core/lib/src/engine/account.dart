// Accounts: signing in and up, what people say about themselves, and leaving. The second half of
// the file takes somebody who leaves out of everybody else's records.

part of 'engine.dart';

/// Digits only, without a leading country code or zero, so "+91 98765 43210",
/// "098765 43210" and "9876543210" are the same person.
String phoneKey(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

/// The phone number or email address in [login] as a key that stays the same however somebody
/// writes or pastes it. Whoever counts wrong guesses at a password has to count by this, or one
/// invisible character more would start the count again.
String loginKey(String login) {
  final typed = tidy(login, max: 254, code: true)?.toLowerCase() ?? '';
  return typed.contains('@') ? typed : phoneKey(typed);
}

/// Commands about accounts, nearly all of them for one's own. [signIn] and [signUp] stand apart:
/// [Engine.run] has to know who is asking, and before them nobody does.
extension Accounts on Engine {
  Map<String, _Command> get _accountCommands => {
    'updateProfile': _Command(_everyone, _updateProfile, whilePending: true),
    'changePassword': _Command(_everyone, _changePassword, whilePending: true),
    // Whoever is blocked may still have their details taken away.
    'deleteAccount': _Command(_everyone, _deleteAccount, whilePending: true, whileBlocked: true),
    'readNotices': _Command(_everyone, _readNotices, whilePending: true),
    'clearNotices': _Command(_everyone, _clearNotices, whilePending: true),
    'saveAddress': _Command(const {Role.customer}, _saveAddress),
    'deleteAddress': _Command(const {Role.customer}, _deleteAddress),
    'savePatient': _Command(const {Role.customer}, _savePatient),
    'deletePatient': _Command(const {Role.customer}, _deletePatient),
    'toggleFavourite': _Command(const {Role.customer}, _toggleFavourite),
    'confirmNumber': _Command(_staff, _confirmNumber),
  };

  /// Checks a phone number or email with a password. The reply never says which was wrong.
  AppUser signIn(String login, String password) {
    final user = findByLogin(login);
    final right = _passwords.matches(password, vault[user?.id] ?? _passwords.decoy);
    if (user == null || !right) {
      final typed = login.contains('@') ? 'email address' : 'mobile number';
      throw AppFault('bad-login', 'Wrong $typed or password.');
    }
    if (user.status == UserStatus.blocked) {
      throw const AppFault.blocked();
    }
    return user;
  }

  /// Creates an account. Customers can order at once. Shopkeepers and riders wait until an admin
  /// approves them. Admins and support do not sign up: an admin adds them with `createStaff`.
  ///
  /// An invite code counts for customers only. It brings no reward when their number has ordered
  /// here before. A customer whose last account was blocked when they deleted it starts blocked, or
  /// anybody could shake that off by starting again.
  AppUser signUp(SignUp form) {
    if (!const {Role.customer, Role.shopkeeper, Role.rider}.contains(form.role)) {
      throw const AppFault.denied('Ask an admin to create this kind of account.');
    }
    if (!form.acceptsTerms) {
      Engine._refuse('bad-input', 'Agree to the terms of use and the privacy policy first.');
    }
    return transact(() {
      final waits = form.role != Role.customer;
      // Invite rewards are for customers, so a code on a staff form means nothing.
      final code = waits ? '' : tidy(form.referralCode, max: 30, code: true)?.toUpperCase();
      final inviter = code == ''
          ? null
          : db.all(Col.users).where((u) => u.referralCode == code && u.isActive).firstOrNull;
      if (code != '' && inviter == null) {
        Engine._refuse('bad-input', 'This invite code does not exist.');
      }
      var user = _createUser(
        name: form.name,
        phone: form.phone,
        email: form.email,
        role: form.role,
        password: form.password,
        status: waits
            ? UserStatus.pending
            : _wasBlocked(form.phone)
            ? UserStatus.blocked
            : UserStatus.active,
        referredBy: inviter?.id,
        rider: form.role == Role.rider
            ? RiderInfo(
                vehicle: form.vehicle,
                plate: Engine._text(form.toJson(), 'plate', max: 20).toUpperCase(),
                licenceNo: Engine._text(form.toJson(), 'licenceNo', max: 30).toUpperCase(),
              )
            : null,
      );
      if (inviter != null && _hasOrdered(user.phone)) {
        user = _put(Col.users, user.copyWith(referredBy: () => null));
        _notify(
          user.id,
          NoticeKind.account,
          'No reward for your invite code',
          body: 'It is for new customers. Your number has ordered here before.',
        );
      }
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
      referralCode: role == Role.customer ? _newReferralCode(name) : '',
      referredBy: referredBy,
      rider: rider,
      createdAt: now,
    );
    _checkPassword(password, user.phone);
    vault[user.id] = _passwords.hash(password, _random);
    return _put(Col.users, user);
  }

  /// Makes [phone] the number of [user], and puts it wherever the old one stands beside their name.
  ///
  /// This is for the demo, which lets everybody in with any number they like. Unlike a change in
  /// the profile it leaves no trace in their past, and what the shop has confirmed stays confirmed.
  AppUser renumber(AppUser user, String phone) => transact(() {
    final next = user.copyWith(phone: _phoneFrom(phone, except: user.id));
    String change(String phone) => phoneKey(phone) == phoneKey(user.phone) ? next.phone : phone;
    Contact changed(Contact who) => who.copyWith(phone: change(who.phone));
    for (final a in db.all(Col.addresses).where((a) => a.userId == user.id).toList()) {
      _put(Col.addresses, a.copyWith(phone: change(a.phone)));
    }
    for (final rx in db.all(Col.prescriptions).where((p) => p.userId == user.id).toList()) {
      _put(Col.prescriptions, rx.copyWith(customerPhone: change(rx.customerPhone)));
    }
    for (final o in db.all(Col.orders).toList()) {
      if (o.customer.id == user.id) {
        final home = o.address;
        _put(
          Col.orders,
          o.copyWith(
            customer: changed(o.customer),
            address: () => home?.copyWith(phone: change(home.phone)),
          ),
        );
      } else if (o.rider?.id == user.id) {
        _put(Col.orders, o.copyWith(rider: () => changed(o.rider!)));
      }
    }
    return _put(Col.users, next);
  });

  /// Remembers the number of [customer] as one that has ordered here, if it has, when they give
  /// it up. As long as they have it, nobody else can sign up with it.
  void _markNumber(AppUser customer) {
    final mine = db.all(Col.orders).where((o) => o.customer.id == customer.id);
    if (!couponHistory(mine, null).firstOrder) db.counters[_markOf('ordered', customer.phone)] = 1;
  }

  bool _hasOrdered(String phone) => db.counters.containsKey(_markOf('ordered', phone));

  /// Whether the last account with this number was blocked when its owner deleted it.
  bool _wasBlocked(String phone) => db.counters.containsKey(_markOf('blocked', phone));

  /// The name of the counter that marks [phone] as a number that has 'ordered' here or was
  /// 'blocked'. It does not tell whose number that is without the secret of this shop, which is
  /// made when it is first needed. The counters hold both: they are saved and never sent to a
  /// phone.
  String _markOf(String what, String phone) {
    final secret = [
      for (var i = 0; i < 4; i++)
        db.counters.putIfAbsent('secret$i', () => _random.nextInt(0x100000000)),
    ];
    final hash = Hmac(sha256, utf8.encode(secret.join(' ')));
    return '$what ${hash.convert(utf8.encode(phoneKey(phone)))}';
  }

  /// Whose phone number or email [login] is.
  AppUser? findByLogin(String login) {
    final key = loginKey(login);
    if (key.isEmpty) return null;
    return key.contains('@')
        ? db.all(Col.users).where((u) => u.email?.toLowerCase() == key).firstOrNull
        : db.all(Col.users).where((u) => phoneKey(u.phone) == key).firstOrNull;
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
    final name = tidy(typed, max: 60);
    if (name == null) Engine._refuse('bad-input', 'This name is too long.');
    if (name.length < 2 || !RegExp(r'\p{L}', unicode: true).hasMatch(name)) {
      Engine._refuse('bad-input', 'Enter a full name.');
    }
    // Every script is welcome. Emoji and symbols are not: names go on bills and avatars.
    if (RegExp(r'[^\p{L}\p{M}\p{N}\p{P}\p{Zs}`´\u200C\u200D]', unicode: true).hasMatch(name)) {
      Engine._refuse('bad-input', 'Leave emoji and symbols out of the name.');
    }
    return name;
  }

  /// The number as typed, without the invisible marks that come along when it is pasted.
  static String _dialable(String typed, String problem) {
    final phone = tidy(typed, max: 25, code: true)?.replaceAll(_dash, '-') ?? '';
    final digits = phone.replaceAll(RegExp(r'\D'), '').length;
    // Words, a slash or a comma mean that there is more than one number, or none.
    if (digits < 8 || digits > 15 || !RegExp(r'^\(?\+?[\d() .-]+$').hasMatch(phone)) {
      Engine._refuse('bad-input', problem);
    }
    return phone;
  }

  static final _dash = RegExp(r'[\p{Pd}\u2212]', unicode: true);

  String _phoneFrom(String typed, {String? except}) {
    final phone = _dialable(typed, 'Enter a valid phone number.');
    final key = phoneKey(phone);
    if (db.all(Col.users).any((u) => u.id != except && phoneKey(u.phone) == key)) {
      Engine._refuse('taken', 'This number already has an account.');
    }
    return phone;
  }

  static bool _isEmail(String typed) =>
      typed.length <= 254 && RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(typed);

  String? _emailFrom(String typed, {String? except}) {
    final email = tidy(typed, max: 254, code: true)?.toLowerCase();
    if (email == '') return null;
    if (email == null || !_isEmail(email)) {
      Engine._refuse('bad-input', 'Enter a valid email address.');
    }
    if (db.all(Col.users).any((u) => u.id != except && u.email?.toLowerCase() == email)) {
      Engine._refuse('taken', 'This email address already has an account.');
    }
    return email;
  }

  static void _checkPassword(String password, String phone) {
    if (password.length < Passwords.minLength) {
      Engine._refuse('bad-input', 'Use at least ${Passwords.minLength} characters.');
    }
    if (password.length > Passwords.maxLength) {
      Engine._refuse('bad-input', 'This password is too long.');
    }
    final isPhone =
        RegExp(r'^[\d+() .-]+$').hasMatch(password) && phoneKey(password) == phoneKey(phone);
    if (isPhone || Passwords.isEasyToGuess(password)) {
      Engine._refuse('bad-input', 'This password is too easy to guess.');
    }
  }

  /// Short entries such as allergies, without blanks and repeats.
  static List<String> _labels(Json args, String key, {int max = 60}) {
    final labels = <String, String>{};
    for (final (i, typed) in args.strings(key).indexed) {
      final label = tidy(typed, max: max);
      if (label == null) {
        Engine._refuse('bad-input', 'Keep each entry to $max characters or fewer.');
      }
      if (label.isNotEmpty) labels.putIfAbsent(label.toLowerCase(), () => label);
      if (labels.length > 20 || i > 200) {
        Engine._refuse('too-many', 'Keep the list to 20 entries.');
      }
    }
    return [...labels.values];
  }

  Object? _updateProfile(AppUser me, Json args) {
    final name = args.strOrNull('name');
    final phone = args.strOrNull('phone');
    final email = args.strOrNull('email');
    var next = me.copyWith(
      name: name == null ? null : _nameFrom(name),
      phone: phone == null ? null : _phoneFrom(phone, except: me.id),
      email: email == null ? null : () => _emailFrom(email, except: me.id),
    );
    if ((next.name, next.phone, next.email) == (me.name, me.phone, me.email)) return null;
    final hasNewNumber = phoneKey(next.phone) != phoneKey(me.phone);
    if (hasNewNumber) next = next.copyWith(confirmedAt: () => null);
    _put(Col.users, _withPast(next, me));
    if (hasNewNumber) _markNumber(me);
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

  /// Somebody in the shop has made sure that an account and its number belong to the customer
  /// they are talking to. The request repeats the number, so that nobody confirms one that has
  /// changed in the meantime.
  Object? _confirmNumber(AppUser me, Json args) {
    final who = _accountFor(args) ?? (throw const AppFault.notFound());
    if (who.phone != args.str('phone')) {
      Engine._refuse('wrong-step', '${who.firstName} has another number now. Check that one.');
    }
    if (who.isConfirmed) return null;
    _put(Col.users, who.copyWith(confirmedAt: () => now));
    _log(me, 'Confirmed a phone number', who.name, who.id);
    return null;
  }

  /// [next] with the details of [me] added to its past. The past is kept, so there is a limit to
  /// the changes of one day.
  AppUser _withPast(AppUser next, AppUser me) {
    final today = me.past.where((p) => now.difference(p.until) < const Duration(days: 1));
    if (today.length >= 10) {
      Engine._refuse('too-many', 'You changed your details 10 times today. Try again tomorrow.');
    }
    final before = PastProfile(name: me.name, phone: me.phone, email: me.email, until: now);
    return next.copyWith(past: [...me.past, before]);
  }

  /// What the audit trail calls it when an approved rider changes their licence number.
  static const _newLicence = 'Changed their licence number';

  Object? _changePassword(AppUser me, Json args) {
    final next = args.str('next');
    if (!_passwords.matches(args.str('current'), vault[me.id] ?? '')) {
      Engine._refuse('bad-login', 'Your current password is wrong.');
    }
    if (next == args.str('current')) {
      Engine._refuse('bad-input', 'This is your current password.');
    }
    _checkPassword(next, me.phone);
    vault[me.id] = _passwords.hash(next, _random);
    return null;
  }

  Object? _deleteAccount(AppUser me, Json args) {
    if (!_passwords.matches(args.str('password'), vault[me.id] ?? '')) {
      Engine._refuse('bad-login', 'Wrong password.');
    }
    final number = phoneKey(me.phone);
    bool isMine(Order o) =>
        o.customer.id == me.id ||
        o.rider?.id == me.id ||
        o.customer.id.isEmpty && phoneKey(o.customer.phone) == number;
    if (db.all(Col.orders).any((o) => o.status.isOpen && isMine(o))) {
      Engine._refuse('busy', 'Finish or cancel your open orders first.');
    }
    if (me.role == Role.rider) {
      final bag = db.all(Col.orders).where((o) => o.comingBack && o.rider?.id == me.id);
      if (bag.firstOrNull case final o?) {
        Engine._refuse('busy', 'Return ${o.number} to the shop first.');
      }
      if (_balance(me.id, LedgerKind.cash) > 0) {
        Engine._refuse('busy', 'Deposit the collected cash first.');
      }
      final owed = Money(_balance(me.id, LedgerKind.earning));
      if (owed.isPositive) {
        Engine._refuse('busy', 'The shop still owes you $owed. Ask to be paid first.');
      }
    }
    // Whoever blocked an admin is one too, and stays.
    if (me.role == Role.admin && me.isActive && _activeUsers(Role.admin).length < 2) {
      Engine._refuse('last-admin', 'Add another admin before deleting this account.');
    }

    _markNumber(me);
    // An applicant who was turned down can apply again, and an admin decides again.
    if (me.status == UserStatus.blocked && !me.turnedDown) {
      db.counters[_markOf('blocked', me.phone)] = 1;
    }
    _Eraser(this, me).run();
    if (me.role == Role.customer) {
      // Closes the books, so the shop does not go on owing money to nobody.
      for (final kind in const [LedgerKind.wallet, LedgerKind.points]) {
        _enter(me.id, kind, -_balance(me.id, kind), 'Account closed');
      }
    }
    _log(
      me.role == Role.customer ? me.copyWith(name: formerCustomer) : me,
      'Deleted their account',
    );
    _remove(Col.users, me.id);
    vault.remove(me.id);
    return null;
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
    final saved = _put(
      Col.addresses,
      _addressFrom(args, me.name).copyWith(
        id: old?.id ?? _newId('adr'),
        userId: me.id,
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

  /// An address as it was typed, checked and tidied up. It is for [name] if it names nobody.
  static Address _addressFrom(Json args, String name) {
    final label = Engine._text(args, 'label', max: 30);
    final recipient = Engine._text(args, 'recipient', max: 60);
    if (recipient.isEmpty && name.isEmpty) Engine._refuse('bad-input', 'Add who it is for.');
    return Address(
      id: '',
      userId: '',
      label: label.isEmpty ? 'Home' : label,
      recipient: recipient.isEmpty ? name : recipient,
      phone: _dialable(args.str('phone'), 'Add a phone number the rider can call.'),
      line1: Engine._text(args, 'line1', max: 120, need: 'Add a house or flat number and street.'),
      line2: Engine._text(args, 'line2', or: '', max: 120),
      landmark: Engine._text(args, 'landmark', or: '', max: 120),
      city: Engine._text(args, 'city', max: 60, need: 'Add the city.'),
      pincode: Engine._text(args, 'pincode', max: 12),
      at: args.obj('at', GeoPoint.fromJson),
    );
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
      name: Engine._text(args, 'name', max: 60, need: 'Enter a name.'),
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
    _dropReminders({
      for (final r in db.all(Col.reminders))
        if (r.userId == me.id && r.patientId == id) r.id,
    });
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

/// Takes someone out of the records that outlive their account.
///
/// A customer disappears from all of them, except that the names of the patient and the doctor stay
/// on bills for prescription medicines, see [_billOnly]. A team member's name stays where the
/// pharmacy must be able to say who did what: the audit trail, cash handovers, and the prescriptions
/// they checked with the orders that were filled from them.
final class _Eraser {
  _Eraser(this._engine, this._me);

  final Engine _engine;
  final AppUser _me;

  /// Ids of the records that go with the account, and of other people's that are about it.
  late final Set<String> _gone = {_me.id};
  final _shared = <String>{};

  /// Whom their orders and prescriptions were for, which need not be themselves, and where that
  /// was.
  final _others = <String>{}, _otherPhones = <String>{}, _homes = <String>{};

  /// The photos of their prescriptions.
  final _photos = <String>{};

  /// What the pharmacy wrote to customers.
  final _advice = <String>{};

  Db get _db => _engine.db;
  late final bool _isCustomer = _me.role == Role.customer;
  late final String _alias = _isCustomer ? formerCustomer : 'Former team member';

  /// Every name they have used here.
  late final Set<String> _names = {_me.name, for (final p in _me.past) p.name};

  /// Everyone a record about them may mention.
  late final Set<String> _household = {..._names, ..._others, for (final p in _me.patients) p.name};
  late final Set<String> _numbers = _private([_me.phone, for (final p in _me.past) p.phone]);
  late final RegExp _contact = _anyOf(
    {?_me.email, for (final p in _me.past) ?p.email}..remove(_db.find(Col.settings, 'shop')?.email),
    numbers: _numbers,
  );
  late final RegExp _fullName = _anyOf(
    _household.where((name) => givenNameOf(name) != name.trim()),
    numbers: _private(_otherPhones),
  );

  /// First names, and names that are nothing more. These may be words too, so they count only
  /// the way they were typed or with a capital, and "A Kumar" is no reason to look for an A.
  late final RegExp _firstName = _anyOf({
    for (final name in _household.map(givenNameOf))
      if (_letter.allMatches(name).length > 1) ...[name, _capital(name)],
  }, alone: true);

  /// Where they live. A line of a single word, such as "Temple", may be about anything.
  late final RegExp _home = _anyOf(
    _homes.where((l) => l.contains(_letter) && (l.contains(' ') || l.contains(RegExp(r'\d')))),
  );

  /// Finds their first name in what the person who invited them was told.
  late final RegExp _invited = () {
    final first = '(?:${_names.map(givenNameOf).map(RegExp.escape).join('|')})';
    return RegExp('^$first(?= joined\$)|(?<= for inviting )$first\$', unicode: true);
  }();

  static final _letter = RegExp(r'\p{L}', unicode: true);

  void run() {
    _own();
    _orders();
    _prescriptions();
    _reviews();
    _chats();
    _notices();
    _ledger();
    _audit();
    _recalls();
    _purchases();
    _dayCloses();
  }

  /// Contact details only mean this person, so they go wherever somebody typed them.
  String _hideContact(String text) {
    // Years of records go through here, and nearly all of them hold no contact details.
    var digits = 0;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit >= 0x30 && unit <= 0x39) digits++;
    }
    return digits < 8 && !text.contains('@') ? text : text.replaceAll(_contact, _alias);
  }

  /// Names go only from text known to be about them: a customer called "Paracetamol" must
  /// not be able to spoil other people's records by leaving. In what the pharmacy wrote about a
  /// medicine a first name stays, because a lost "May" or "One" could do harm there.
  String _hide(String text) {
    final next = _hideContact(
      text,
    ).replaceAll(_home, 'their address').replaceAll(_fullName, _alias);
    return _advice.contains(text) ? next : next.replaceAll(_firstName, _alias);
  }

  /// Somebody who signed up as "asha rao" is Asha to everyone else.
  static String _capital(String name) =>
      name.isEmpty ? '' : '${name[0].toUpperCase()}${name.substring(1).toLowerCase()}';

  /// [phones] as [phoneKey] writes them. The shop's own number has to stay, also when its owner
  /// signed up with it.
  Set<String> _private(Iterable<String> phones) {
    final shop = _db.find(Col.settings, 'shop');
    return {for (final p in phones) phoneKey(p)}..removeAll([
      for (final p in [shop?.phone, shop?.whatsapp, '']) phoneKey(p ?? ''),
    ]);
  }

  /// What is theirs alone goes, after a look at whom and which place it names.
  void _own() {
    void drop<T extends Entity>(Col<T> col, String Function(T row) owner, [void Function(T)? see]) {
      for (final row in _db.all(col).where((row) => owner(row) == _me.id).toList()) {
        see?.call(row);
        _gone.add(row.id);
        _engine._remove(col, row.id);
      }
    }

    drop(Col.addresses, (a) => a.userId, _remember);
    drop(Col.prescriptions, (p) => p.userId, (p) {
      _others.add(p.patientName);
      _photos.addAll(p.photos);
    });
    drop(Col.reminders, (r) => r.userId);
    drop(Col.doses, (d) => d.userId);
    drop(Col.refills, (r) => r.userId);
    drop(Col.notices, (n) => n.userId);
    drop(Col.threads, (t) => t.customerId);
  }

  /// Notes the names, numbers and lines in [a] that other records may repeat.
  void _remember(Address a) {
    _others.add(a.recipient);
    _otherPhones.add(a.phone);
    _homes.addAll([a.line1, a.landmark]);
  }

  void _orders() {
    final all = _db.all(Col.orders).toList();
    // First every name and number to look for, then the looking.
    for (final o in all) {
      if (o.shopNote.isNotEmpty) _advice.add(o.shopNote);
      if (o.customer.id != _me.id && !_soldToThem(o)) continue;
      _gone.add(o.id);
      _others.addAll([o.customer.name, o.patientName]);
      _otherPhones.add(o.customer.phone);
      if (o.address case final a?) _remember(a);
    }
    for (final o in all) {
      if (_gone.contains(o.id)) {
        _engine._put(Col.orders, _billOnly(o));
        continue;
      }
      final isRider = o.rider?.id == _me.id;
      final tookPart =
          isRider ||
          o.declinedBy.contains(_me.id) ||
          o.events.any((event) => event.byUserId == _me.id) ||
          o.refunds.any((refund) => refund.byUserId == _me.id);
      if (tookPart) _shared.add(o.id);
      // A rider on the way may still need the number somebody left in the note.
      final next = o.status.isOpen ? null : _reworded(o, tookPart ? _hide : _hideContact);
      if (isRider) {
        final nobody = Contact(id: _me.id, name: _alias, phone: '');
        _engine._put(Col.orders, (next ?? o).copyWith(rider: () => nobody));
      } else if (next != null) {
        _engine._put(Col.orders, next);
      }
    }
  }

  /// Whether [o] was sold to them over the counter, or by phone, without their account. Nobody
  /// checks whose number somebody gives as theirs, so only sales from the time when this account
  /// had it count.
  bool _soldToThem(Order o) {
    if (o.customer.id.isNotEmpty || o.status.isOpen) return false;
    if (o.createdAt.isBefore(_me.createdAt)) return false;
    final phone = _me.past.where((p) => p.until.isAfter(o.createdAt)).firstOrNull?.phone;
    final key = phoneKey(o.customer.phone);
    return _numbers.contains(key) && key == phoneKey(phone ?? _me.phone);
  }

  /// Refunds say who gave the money back.
  Refund _nameless(Refund r) => r.byUserId == _me.id ? r.copyWith(byName: _alias) : r;

  /// [o] with [change] made to everything people wrote on it, or null if that changes nothing.
  Order? _reworded(Order o, String Function(String) change) {
    var changed = false;
    String edit(String text) {
      final next = change(text);
      changed |= next != text;
      return next;
    }

    final next = o.copyWith(
      events: [for (final e in o.events) e.copyWith(note: edit(e.note))],
      refunds: [
        for (final r in o.refunds)
          () {
            final next = _nameless(r);
            changed |= next.byName != r.byName;
            return next.copyWith(reason: edit(r.reason));
          }(),
      ],
      customerNote: edit(o.customerNote),
      shopNote: edit(o.shopNote),
      cancelReason: edit(o.cancelReason),
      rating: () => o.rating?.copyWith(comment: edit(o.rating!.comment)),
    );
    return changed ? next : null;
  }

  /// Bills must be kept, so a past order stays with everything personal taken out, and without the
  /// stars they gave it. Pharmacies also have to be able to show for years who a prescription
  /// medicine was for, so on those the names of the patient and the doctor stay, and where the
  /// doctor works.
  Order _billOnly(Order o) => o.copyWith(
    customer: Contact(id: o.customer.id, name: formerCustomer, phone: ''),
    address: () => null,
    riderAt: () => null,
    path: const [],
    prescriptionId: () => null,
    doctorName: _hideContact(o.doctorName),
    doctorAddress: _hideContact(o.doctorAddress),
    events: [for (final e in o.events) e.copyWith(note: '')],
    refunds: [for (final r in o.refunds) _nameless(r).copyWith(reason: '')],
    customerNote: '',
    shopNote: '',
    cancelReason: '',
    rating: () => null,
  );

  /// The prescriptions of other people, which may say whom to ring about them.
  void _prescriptions() {
    for (final p in _db.all(Col.prescriptions).toList()) {
      final typed = (p.note, p.reviewNote, p.doctorName, p.doctorAddress);
      final (note, answer, doctor, clinic) = (
        _hideContact(p.note),
        _hideContact(p.reviewNote),
        _hideContact(p.doctorName),
        _hideContact(p.doctorAddress),
      );
      final how = {
        for (final MapEntry(key: id, value: d) in p.directions.entries)
          id: d.copyWith(note: _hideContact(d.note)),
      };
      final isSame = how.entries.every((e) => e.value.note == p.directions[e.key]!.note);
      if (isSame && (note, answer, doctor, clinic) == typed) continue;
      _engine._put(
        Col.prescriptions,
        p.copyWith(
          note: note,
          reviewNote: answer,
          doctorName: doctor,
          doctorAddress: clinic,
          directions: how,
        ),
      );
    }
  }

  /// What they wrote about products goes with them, and the stars are worked out again without it.
  void _reviews() {
    for (final r in _db.all(Col.reviews).toList()) {
      if (r.userId == _me.id) {
        _gone.add(r.id);
        _engine._remove(Col.reviews, r.id);
        _engine._refreshRating(r.productId);
        continue;
      }
      final text = _hideContact(r.text);
      final reportedBy = [...r.reportedBy.where((id) => id != _me.id)];
      if (text == r.text && reportedBy.length == r.reportedBy.length) continue;
      _engine._put(Col.reviews, r.copyWith(text: text, reportedBy: reportedBy));
    }
  }

  void _chats() {
    for (final t in _db.all(Col.threads).toList()) {
      final isAgent = t.agentId == _me.id;
      final people = {...t.members, ...t.readAt.keys, for (final m in t.messages) m.senderId};
      final tookPart = isAgent || people.contains(_me.id);
      final isTheirs = _gone.contains(t.orderId);
      // The report of something they wrote belongs to somebody else, who may have named them in it.
      final about = [t.orderId, t.reportedId, t.reportedIn];
      final isAbout = tookPart || about.any(_gone.contains) || about.any(_shared.contains);
      if (isAbout) _shared.add(t.id);
      if (t.kind == ThreadKind.order || t.isForPharmacist) {
        for (final m in t.messages) {
          final byShop = m.senderRole == Role.shopkeeper || m.senderRole == Role.admin;
          if (byShop) _advice.addAll([m.text, Talk._preview(m)]);
        }
      }
      final change = isAbout ? _hide : _hideContact;
      bool isPrivate(ChatMessage m) => m.photo != null && (isTheirs || _photos.contains(m.photo));
      final texts = [t.subject, for (final m in t.messages) m.text];
      if (!tookPart && !t.messages.any(isPrivate) && texts.every((s) => change(s) == s)) continue;
      _engine._put(
        Col.threads,
        t.copyWith(
          members: [...t.members.where((id) => id != _me.id)],
          agentId: isAgent ? () => null : null,
          agentName: isAgent ? () => null : null,
          subject: change(t.subject),
          messages: [
            for (final m in t.messages)
              m.copyWith(
                senderName: m.senderId == _me.id ? _alias : null,
                text: isPrivate(m) && m.text.isEmpty ? 'Photo removed' : change(m.text),
                photo: isPrivate(m) ? () => null : null,
              ),
          ],
          readAt: {...t.readAt}..remove(_me.id),
        ),
      );
    }
  }

  void _notices() {
    for (final n in _db.all(Col.notices).toList()) {
      final about = n.route.split('/').last;
      if (_gone.contains(about)) {
        _engine._remove(Col.notices, n.id);
        continue;
      }
      final change = _shared.contains(about) ? _hide : _hideContact;
      final title = n.userId == _me.referredBy ? n.title.replaceAll(_invited, _alias) : n.title;
      final next = n.copyWith(title: change(title), body: change(n.body));
      if (next.title != n.title || next.body != n.body) _engine._put(Col.notices, next);
    }
  }

  void _ledger() {
    for (final e in _db.all(Col.ledger).toList()) {
      final title = _isCustomer && e.userId == _me.id
          ? _hide(e.title)
          : _hideContact(
              e.userId == _me.referredBy ? e.title.replaceAll(_invited, _alias) : e.title,
            );
      if (title != e.title) _engine._put(Col.ledger, e.copyWith(title: title));
    }
  }

  void _audit() {
    for (final a in _db.all(Col.audit).toList()) {
      if (_isCustomer && a.actorId == _me.id) {
        _engine._remove(Col.audit, a.id);
        continue;
      }
      final isAbout = _isCustomer && _gone.contains(a.subjectId);
      final isLicence = a.actorId == _me.id && a.action == Accounts._newLicence;
      final details = isLicence
          ? ''
          : isAbout
          ? _hide(a.details)
          : _hideContact(a.details);
      if (details != a.details) _engine._put(Col.audit, a.copyWith(details: details));
    }
  }

  void _recalls() {
    for (final p in _db.all(Col.products).toList()) {
      if (p.batches.every((b) => b.recalled == null)) continue;
      StockBatch edit(StockBatch b) => b.copyWith(
        recalled: () => b.recalled?.copyWith(reason: _hideContact(b.recalled!.reason)),
      );
      _engine._put(Col.products, p.copyWith(batches: [...p.batches.map(edit)]));
    }
  }

  /// The [name] of a colleague on a purchase or a count of the drawer, or their alias if they are
  /// the one who leaves. Customers have nothing to do with those, so one who has the same name
  /// changes nothing here.
  String _nameOnly(String name) => !_isCustomer && _names.contains(name) ? _alias : name;

  void _purchases() {
    for (final p in _db.all(Col.purchases).toList()) {
      final next = p.copyWith(
        supplier: _hideContact(p.supplier),
        byName: _nameOnly(p.byName),
        arrivedBy: _nameOnly(p.arrivedBy),
      );
      final before = (p.supplier, p.byName, p.arrivedBy);
      if ((next.supplier, next.byName, next.arrivedBy) != before) _engine._put(Col.purchases, next);
    }
  }

  void _dayCloses() {
    for (final c in _db.all(Col.dayCloses).toList()) {
      final next = c.copyWith(note: _hideContact(c.note), byName: _nameOnly(c.byName));
      if ((next.note, next.byName) != (c.note, c.byName)) _engine._put(Col.dayCloses, next);
    }
  }

  /// Finds any of [words] as a whole word, and any of [numbers] however it is spaced. [alone] is
  /// for first names: it minds capitals and skips "Ravi Sharma" when looking for "Ravi".
  static RegExp _anyOf(
    Iterable<String> words, {
    Iterable<String> numbers = const [],
    bool alone = false,
  }) {
    const letter = r'[\p{L}\p{M}\p{N}]';
    final longestFirst = [
      for (final w in words)
        if (w.trim().isNotEmpty) w.trim().split(RegExp(r'\s+')).map(RegExp.escape).join(r'\s+'),
    ]..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      [
        if (longestFirst.isNotEmpty)
          '(?<!$letter)(?:${longestFirst.join('|')})(?!$letter)${alone ? r'(?! \p{Lu})' : ''}',
        for (final n in numbers)
          // A key of ten digits has lost its country code or leading zero. Digits set apart from
          // it, as in "P-1001 55501 12345", are something else unless they start with + or 00.
          // A bracket in front belongs to the number only if it closes inside it.
          r'(?<![\d+])(?:\((?=(?:[\s+.-]*\d){1,6}[\s.-]*\)))?'
              '${n.length < 10 ? '' : r'(?:(?:\+|00)\d{1,4}[\s().-]*|\d{1,4})?'}'
              '\\+?${n.split('').join(r'[\s().-]*')}(?!\\d)',
        // Matches nothing, for when there is nothing to look for.
        '(?!)',
      ].join('|'),
      unicode: true,
      caseSensitive: alone,
    );
  }
}
