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
      Engine._refuse('bad-input', 'Please keep each entry to $max characters or fewer.');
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

    // Their prescriptions go, but the register still has to name the doctor.
    for (final o in db.all(Col.orders).where((o) => o.customer.id == me.id).toList()) {
      final rx = db.find(Col.prescriptions, o.prescriptionId);
      if (rx == null || o.status != OrderStatus.delivered) continue;
      _put(Col.orders, o.copyWith(doctorName: rx.doctorName));
    }
    drop(Col.addresses, (a) => a.userId == me.id);
    drop(Col.prescriptions, (p) => p.userId == me.id);
    drop(Col.reminders, (r) => r.userId == me.id);
    drop(Col.doses, (d) => d.userId == me.id);
    drop(Col.refills, (r) => r.userId == me.id);
    drop(Col.notices, (n) => n.userId == me.id);
    drop(Col.threads, (t) => t.customerId == me.id);
    _Eraser(this, me, gone).run();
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

/// Takes someone out of the records that outlive their account.
///
/// A customer disappears from all of them. A team member's name stays in three places where
/// the pharmacy must be able to say who did what: the audit trail, cash handovers and the
/// prescriptions they checked.
final class _Eraser {
  _Eraser(this._engine, this._me, this._gone);

  final Engine _engine;
  final AppUser _me;

  /// Ids of the records that were removed with the account.
  final Set<String> _gone;

  /// Ids of other people's records that are about this person, and numbers of their bills.
  final _shared = <String>{}, _bills = <String>{};

  /// Whom their orders went to and on which number, which need not be themselves.
  final _recipients = <String>{}, _recipientPhones = <String>{};

  Db get _db => _engine.db;
  late final bool _isCustomer = _me.role == Role.customer;
  late final String _alias = _isCustomer ? formerCustomer : 'Former team member';

  /// Every name they have used here. The audit trail remembers the earlier ones.
  late final Set<String> _names = {
    _me.name,
    for (final a in _db.all(Col.audit))
      if (a.actorId == _me.id) a.actorName,
  };
  late final Set<String> _firstNames = {for (final n in _names) _firstOf(n)};

  /// Everyone a record about them may mention.
  late final Set<String> _household = {
    ..._names,
    ..._recipients,
    for (final p in _me.patients) p.name,
  };
  late final Set<String> _numbers = _private([_me.phone]);
  late final RegExp _contact = () {
    final isShops = _me.email == _db.find(Col.settings, 'shop')?.email;
    return _anyOf([if (!isShops) ?_me.email], numbers: _numbers);
  }();
  late final RegExp _fullName = _anyOf(_household, numbers: _private(_recipientPhones));
  late final RegExp _firstName = _anyOf({
    for (final n in _household) ...[_firstOf(n), _capital(_firstOf(n))],
  }, alone: true);

  /// What the person who invited them was told.
  late final RegExp _invited = () {
    final first = '(?:${_firstNames.map(RegExp.escape).join('|')})';
    return RegExp('^$first(?= joined\$)|(?<= for inviting )$first\$', unicode: true);
  }();

  void run() {
    _orders();
    _reviews();
    _chats();
    _notices();
    _ledger();
    _audit();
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

  static String _firstOf(String name) => name.trim().split(RegExp(r'\s+')).first;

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

  /// Names go only from text known to be about them: a customer called "Paracetamol" must
  /// not be able to spoil other people's records by leaving.
  String _hide(String text) =>
      _hideContact(text).replaceAll(_fullName, _alias).replaceAll(_firstName, _alias);

  void _orders() {
    final all = _db.all(Col.orders).toList();
    // First every name and number to look for, then the looking.
    for (final o in all) {
      final atCounter = o.isCounter && _numbers.contains(phoneKey(o.customer.phone));
      if (o.customer.id != _me.id && !atCounter) continue;
      _gone.add(o.id);
      _bills.add(o.number);
      _recipients.add(o.customer.name);
      _recipientPhones.add(o.customer.phone);
    }
    for (final o in all) {
      if (_gone.contains(o.id)) {
        _engine._put(Col.orders, _billOnly(o));
      } else if (o.rider?.id == _me.id) {
        _shared.add(o.id);
        _engine._put(
          Col.orders,
          (_reworded(o, _hide) ?? o).copyWith(
            rider: () => Contact(id: _me.id, name: _alias, phone: ''),
          ),
        );
      } else {
        if (o.declinedBy.contains(_me.id)) _shared.add(o.id);
        // A rider on the way may still need the number somebody left in the note.
        final next = o.status.isOpen ? null : _reworded(o, _hideContact);
        if (next != null) _engine._put(Col.orders, next);
      }
    }
  }

  /// [o] with [change] made to everything people wrote on it, or null if that changes nothing.
  static Order? _reworded(Order o, String Function(String) change) {
    var changed = false;
    String edit(String text) {
      final next = change(text);
      changed |= next != text;
      return next;
    }

    final next = o.copyWith(
      events: [for (final e in o.events) e.copyWith(note: edit(e.note))],
      customerNote: edit(o.customerNote),
      shopNote: edit(o.shopNote),
      cancelReason: edit(o.cancelReason),
      rating: () => o.rating?.copyWith(comment: edit(o.rating!.comment)),
    );
    return changed ? next : null;
  }

  /// Bills must be kept, so a past order stays with everything personal taken out.
  Order _billOnly(Order o) => o.copyWith(
    customer: Contact(id: o.customer.id, name: formerCustomer, phone: ''),
    address: () => null,
    riderAt: () => null,
    path: const [],
    prescriptionId: () => null,
    doctorName: _hideContact(o.doctorName).replaceAll(_fullName, _alias),
    events: [for (final e in o.events) e.copyWith(note: '')],
    customerNote: '',
    shopNote: '',
    cancelReason: '',
    rating: () => o.rating?.copyWith(comment: ''),
  );

  void _reviews() {
    for (final r in _db.all(Col.reviews).toList()) {
      final isTheirs = r.userId == _me.id;
      final text = isTheirs ? _hide(r.text) : _hideContact(r.text);
      if (!isTheirs && text == r.text) continue;
      _engine._put(Col.reviews, r.copyWith(userName: isTheirs ? _alias : null, text: text));
    }
  }

  void _chats() {
    for (final t in _db.all(Col.threads).toList()) {
      final isAgent = t.agentId == _me.id;
      final people = {...t.members, ...t.readAt.keys, for (final m in t.messages) m.senderId};
      final tookPart = isAgent || people.contains(_me.id);
      final isAbout = tookPart || _gone.contains(t.orderId) || _shared.contains(t.orderId);
      if (isAbout) _shared.add(t.id);
      final change = isAbout ? _hide : _hideContact;
      final texts = [t.subject, for (final m in t.messages) m.text];
      if (!tookPart && texts.every((s) => change(s) == s)) continue;
      _engine._put(
        Col.threads,
        t.copyWith(
          members: [...t.members.where((id) => id != _me.id)],
          agentId: isAgent ? () => null : null,
          agentName: isAgent ? () => null : null,
          subject: change(t.subject),
          messages: [
            for (final m in t.messages)
              m.copyWith(senderName: m.senderId == _me.id ? _alias : null, text: change(m.text)),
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
    const onAccounts = {
      'Credited a wallet',
      'Blocked an account',
      'Unblocked an account',
      'Reset a password',
    };
    final named = RegExp(
      '(?:^| to )(?:${_names.map(RegExp.escape).join('|')})(?:[.,]|\$)',
      unicode: true,
    );
    final billed = _anyOf(_bills);
    for (final a in _db.all(Col.audit).toList()) {
      if (_isCustomer && a.actorId == _me.id) {
        _engine._remove(Col.audit, a.id);
        continue;
      }
      final isAbout =
          _isCustomer &&
          (onAccounts.contains(a.action) && named.hasMatch(a.details) ||
              billed.hasMatch(a.details));
      final details = isAbout ? _hide(a.details) : _hideContact(a.details);
      if (details != a.details) _engine._put(Col.audit, a.copyWith(details: details));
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
    final longestFirst = words.where((w) => w.isNotEmpty).map(RegExp.escape).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      [
        if (longestFirst.isNotEmpty)
          '(?<!$letter)(?:${longestFirst.join('|')})(?!$letter)${alone ? r'(?! \p{Lu})' : ''}',
        for (final n in numbers)
          // A key of ten digits has lost its country code or leading zero. Digits set apart from
          // it, as in "P-1001 98450 12345", are something else unless they start with + or 00.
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
