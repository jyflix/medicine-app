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
    final stored = user == null ? null : vault[user.id];
    if (user == null || stored == null || !_passwords.matches(password, stored)) {
      throw const AppFault('bad-login', 'That phone number or password is not right.');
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
      final inviter = form.referralCode.trim().isEmpty
          ? null
          : db
                .all(Col.users)
                .where((u) => u.referralCode == form.referralCode.trim().toUpperCase())
                .firstOrNull;
      if (form.referralCode.trim().isNotEmpty && inviter == null) {
        Engine._refuse('bad-input', 'That invite code does not exist.');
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
                plate: form.plate.trim().toUpperCase(),
                licenceNo: form.licenceNo.trim().toUpperCase(),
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
    _checkName(name);
    _checkPhone(phone);
    _checkEmail(email);
    _checkPassword(password);
    final id = _newId('usr');
    final user = _put(
      Col.users,
      AppUser(
        id: id,
        role: role,
        name: name.trim(),
        phone: phone.trim(),
        email: email.trim().isEmpty ? null : email.trim().toLowerCase(),
        status: status,
        tint: _random.nextInt(8),
        referralCode: role == Role.customer ? _newReferralCode(name) : '',
        referredBy: referredBy,
        rider: rider,
        createdAt: now,
      ),
    );
    vault[id] = _passwords.hash(password, _random);
    return user;
  }

  AppUser? _findByLogin(String login) {
    final typed = login.trim().toLowerCase();
    if (typed.isEmpty) return null;
    if (typed.contains('@')) return db.all(Col.users).where((u) => u.email == typed).firstOrNull;
    final key = phoneKey(typed);
    if (key.length < 6) return null;
    return db.all(Col.users).where((u) => phoneKey(u.phone) == key).firstOrNull;
  }

  String _newReferralCode(String name) {
    final stem = name.toUpperCase().replaceAll(RegExp('[^A-Z]'), '').padRight(4, 'X');
    while (true) {
      final code = '${stem.substring(0, 4)}${100 + _random.nextInt(900)}';
      if (db.all(Col.users).every((u) => u.referralCode != code)) return code;
    }
  }

  void _checkName(String name) {
    final n = name.trim();
    if (n.length < 2) Engine._refuse('bad-input', 'Please enter a full name.');
    if (n.length > 60) Engine._refuse('bad-input', 'That name is too long.');
  }

  void _checkPhone(String phone, {String? except}) {
    final key = phoneKey(phone);
    if (key.length < 8) Engine._refuse('bad-input', 'Please enter a valid phone number.');
    if (db.all(Col.users).any((u) => u.id != except && phoneKey(u.phone) == key)) {
      Engine._refuse('taken', 'There is already an account with this phone number.');
    }
  }

  void _checkEmail(String email, {String? except}) {
    final e = email.trim().toLowerCase();
    if (e.isEmpty) return;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      Engine._refuse('bad-input', 'Please enter a valid email address.');
    }
    if (db.all(Col.users).any((u) => u.id != except && u.email == e)) {
      Engine._refuse('taken', 'There is already an account with this email address.');
    }
  }

  void _checkPassword(String password) {
    if (password.length < Passwords.minLength) {
      Engine._refuse('bad-input', 'Use at least ${Passwords.minLength} characters.');
    }
    if (password.length > 128) Engine._refuse('bad-input', 'That password is too long.');
  }

  Object? _updateProfile(AppUser me, Json args) {
    final name = args.strOrNull('name');
    final phone = args.strOrNull('phone');
    final email = args.strOrNull('email');
    if (name != null) _checkName(name);
    if (phone != null) _checkPhone(phone, except: me.id);
    if (email != null) _checkEmail(email, except: me.id);
    _put(
      Col.users,
      me.copyWith(
        name: name?.trim(),
        phone: phone?.trim(),
        email: email == null
            ? null
            : () => email.trim().isEmpty ? null : email.trim().toLowerCase(),
      ),
    );
    return null;
  }

  Object? _changePassword(AppUser me, Json args) {
    if (!_passwords.matches(args.str('current'), vault[me.id] ?? '')) {
      Engine._refuse('bad-login', 'Your current password is not right.');
    }
    _checkPassword(args.str('next'));
    vault[me.id] = _passwords.hash(args.str('next'), _random);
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
    if (me.role == Role.rider && _balance(me.id, LedgerKind.cash) > 0) {
      Engine._refuse('busy', 'Please hand over the cash you collected first.');
    }
    if (me.role == Role.admin && _activeUsers(Role.admin).length < 2) {
      Engine._refuse('last-admin', 'Add another admin before deleting this account.');
    }
    void drop<T extends Entity>(Col<T> col, bool Function(T) mine) {
      for (final row in db.all(col).where(mine).toList()) {
        _remove(col, row.id);
      }
    }

    drop(Col.addresses, (a) => a.userId == me.id);
    drop(Col.prescriptions, (p) => p.userId == me.id);
    drop(Col.reminders, (r) => r.userId == me.id);
    drop(Col.doses, (d) => d.userId == me.id);
    drop(Col.refills, (r) => r.userId == me.id);
    drop(Col.notices, (n) => n.userId == me.id);
    drop(Col.threads, (t) => t.customerId == me.id);
    // Bills must be kept, so past orders stay with the personal details taken out.
    for (final o in db.all(Col.orders).where((o) => o.customer.id == me.id).toList()) {
      _put(
        Col.orders,
        o.copyWith(
          customer: Contact(id: me.id, name: 'Former customer', phone: ''),
          address: () => null,
          customerNote: '',
          prescriptionId: () => null,
          path: const [],
        ),
      );
    }
    for (final r in db.all(Col.reviews).where((r) => r.userId == me.id).toList()) {
      _put(Col.reviews, r.copyWith(userName: 'Former customer'));
    }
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
    final old = typed.id.isEmpty ? null : db.find(Col.addresses, typed.id);
    if (typed.id.isNotEmpty && old?.userId != me.id) throw const AppFault.notFound();
    if (old == null && mine.length >= 10) {
      Engine._refuse('too-many', 'You can save up to 10 addresses.');
    }
    if (typed.line1.trim().isEmpty) {
      Engine._refuse('bad-input', 'Add a house or flat number and street.');
    }
    if (typed.city.trim().isEmpty) Engine._refuse('bad-input', 'Add the city.');
    if (phoneKey(typed.phone).length < 8) {
      Engine._refuse('bad-input', 'Add a phone number the rider can call.');
    }
    final others = mine.where((a) => a.id != typed.id);
    final isDefault = typed.isDefault || others.isEmpty || (old?.isDefault ?? false);
    final saved = _put(
      Col.addresses,
      typed.copyWith(
        id: old?.id ?? _newId('adr'),
        userId: me.id,
        label: typed.label.trim().isEmpty ? 'Home' : typed.label.trim(),
        recipient: typed.recipient.trim().isEmpty ? me.name : typed.recipient.trim(),
        isDefault: isDefault,
      ),
    );
    if (isDefault) {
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
    var patient = Patient.fromJson(args);
    if (patient.name.trim().isEmpty) Engine._refuse('bad-input', 'Please enter a name.');
    if (patient.id.isEmpty) patient = patient.copyWith(id: _newId('pat'));
    final rest = me.patients.where((p) => p.id != patient.id).toList();
    if (rest.length >= 10) Engine._refuse('too-many', 'You can add up to 10 people.');
    final at = me.patients.indexWhere((p) => p.id == patient.id);
    _put(Col.users, me.copyWith(patients: [...rest]..insert(at < 0 ? rest.length : at, patient)));
    return null;
  }

  Object? _deletePatient(AppUser me, Json args) {
    final id = args.str('id');
    _put(Col.users, me.copyWith(patients: [...me.patients.where((p) => p.id != id)]));
    return null;
  }

  Object? _toggleFavourite(AppUser me, Json args) {
    final id = db.get(Col.products, args.str('id')).id;
    final has = me.favourites.contains(id);
    _put(
      Col.users,
      me.copyWith(
        favourites: has ? [...me.favourites.where((f) => f != id)] : [id, ...me.favourites],
      ),
    );
    return null;
  }
}
