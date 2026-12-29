// The demo shop: a history of a month and a half, and what is going on in it right now. All of it
// is made up from a seed, by the prices and rules that every other shop has.

import 'dart:math';

import '../api.dart';
import '../db.dart';
import '../drawer.dart';
import '../engine/engine.dart';
import '../engine/passwords.dart';
import '../enums.dart';
import '../fault.dart';
import '../geo.dart';
import '../json.dart';
import '../models/care.dart';
import '../models/catalog.dart';
import '../models/orders.dart';
import '../models/people.dart';
import '../models/shop.dart';
import '../models/supply.dart';
import '../models/talk.dart';
import '../money.dart';
import '../paths.dart';
import '../pricing.dart';
import '../rules.dart';
import 'catalogue.dart';
import 'demo_people.dart';

/// A pharmacy that has delivered for a month and a half, with work waiting for every role.
final class DemoWorld {
  const DemoWorld({required this.db, required this.vault, required this.accounts});

  /// All records of the shop, ready for an [Engine].
  final Db db;

  /// Password hashes by user id, for `Engine.vault`.
  final Map<String, String> vault;

  /// Accounts worth signing in to: one for each role, a second rider, and a rider and a
  /// shopkeeper who wait for an admin's approval.
  final List<AppUser> accounts;
}

/// Fills a shop as if it had been running until [now]. The same [now] and [seed] always give the
/// same shop.
DemoWorld buildDemoWorld(DateTime now, {int seed = 7}) => _Builder(Db(), now, Random(seed)).build();

/// Carries a shop that was saved earlier on to [now]. While nobody had the demo open the
/// neighbours kept shopping, so its figures never end in a gap, and orders that were still on
/// their way arrived. What the person at the phone made stays as they left it.
///
/// Does nothing when the shop was busy within the last few hours.
void carryOnDemo(Db db, DateTime now, {int? seed}) =>
    _Builder(db, now, Random(seed ?? now.millisecondsSinceEpoch ~/ 60000)).carryOn();

/// An order somebody placed in the past, before it becomes a record.
final class _Plan {
  const _Plan(
    this.at,
    this.basket, {
    this.to,
    this.buyer,
    this.pay = PayMethod.upi,
    this.scheduled = false,
    this.end = OrderStatus.delivered,
    this.reason = '',
    this.stars,
    this.comment = '',
    this.note = '',
    this.coupon = false,
    this.points = 0,
    this.tip = Money.zero,
    this.byPhone = false,
    this.noChange = false,
  });

  final DateTime at;

  /// Packs by product id.
  final Map<String, int> basket;

  /// Null for a sale over the counter. [buyer] is who it was, if the shopkeeper knows them.
  final Address? to;
  final String? buyer;
  final PayMethod pay;
  final bool scheduled;
  final OrderStatus end;

  /// Why it was cancelled or came back.
  final String reason;
  final int? stars;
  final String comment;
  final String note;

  /// Uses the best coupon of the day.
  final bool coupon;
  final int points;
  final Money tip;

  /// They rang and the shop wrote it down, unless it is one that only works in the app.
  final bool byPhone;

  /// Paid in cash with a big note, and the rider could not give the rest back.
  final bool noChange;
}

/// Makes up the history of the demo shop. What is long over goes straight into the records, the way
/// the engine would have written it. The last hours, the tickets and orders that were left open go
/// through a real [Engine] with its clock set back.
final class _Builder {
  _Builder(this.db, this.now, this.random);

  /// How many days the history goes back.
  static const _days = 45;

  /// How busy each hour of the day is, midnight first.
  static const _hours = [
    1, 0, 0, 0, 0, 0, 1, 3, 6, 9, 11, 10, //
    8, 6, 5, 6, 9, 13, 18, 21, 19, 13, 7, 3,
  ];

  final Db db;
  final DateTime now;
  final Random random;

  late final ShopSettings shop = db.hasShop ? db.shop : _newShop();

  ShopSettings _newShop() => ShopSettings(
    id: 'shop',
    name: 'Copperpod Pharmacy',
    tagline: 'Your medicines, from just down the road',
    phone: '55500 00000',
    whatsapp: '55500 00000',
    email: 'hello@example.com',
    addressLine: '214, 100 Feet Road, Indiranagar, Bengaluru 560038',
    at: demoShopAt,
    licenceNo: 'KA-DEMO-20B-0001',
    gstin: 'DEMO-29-GSTIN-0001',
    // Open round the clock, so the demo works whenever someone tries it.
    opensAt: 0,
    closesAt: 1440,
    deliveryFee: Money.of(25),
    freeDeliveryAbove: Money.of(299),
    expressFee: Money.of(15),
    handlingFee: Money.of(5),
    riderBase: Money.of(25),
    riderPerKm: Money.of(7),
    referralReward: Money.of(50),
    upiId: 'copperpod@example',
    updatedAt: _ago(20, 11),
  );

  /// Prescription that covers each customer's regular medicines.
  final _rxOf = <String, String>{};
  final _sold = <String, int>{};

  /// When each product first reached each customer, by product and then customer.
  final _received = <String, Map<String, DateTime>>{};
  final _riderStars = <String, List<int>>{};

  /// Orders each customer kept, and how often each used a coupon.
  final _kept = <String, int>{};
  final _couponUses = <(String, String), int>{};
  final _delivered = <String, int>{};

  /// The road to each address and its length, by address id.
  final _roads = <String, (List<GeoPoint>, double)>{};
  final _batches = <String, BatchUse>{};

  /// How many deliveries came back. Two are enough for the whole history.
  var _returned = 0;

  /// Numbers for the ids of records made here. Saved with the shop, so that carrying on
  /// never uses one twice.
  static const _ids = 'demo';

  /// When the demo last caught up with the calendar, in milliseconds.
  static const _until = 'demo-until';
  late int _serial = db.counters[_ids] ?? 0;

  DemoWorld build() {
    db.put(Col.settings, shop);
    for (final c in demoCategories()) {
      db.put(Col.categories, c);
    }
    for (final p in demoProducts(now)) {
      db.put(Col.products, _bought(p));
    }
    for (final c in demoCoupons(now)) {
      db.put(Col.coupons, c);
    }
    for (final p in demoPromos()) {
      db.put(Col.promos, p);
    }
    for (final u in demoPeople(now)) {
      db.put(Col.users, u);
    }
    for (final a in demoAddresses()) {
      db.put(Col.addresses, a);
    }
    _regularPrescriptions();
    _wallets();
    for (final plan in _plans()) {
      plan.to == null ? _counterSale(plan) : _delivery(plan);
    }
    _settleWithRiders();
    _reviews();
    _tally();
    _care();
    _auditTrail();
    _supplies();
    _live();
    _countDrawer(_ago(_days));
    _notices();
    db.counters[_ids] = _serial;

    // Everyone shares a password that is printed on the sign-in screen, so a slow hash
    // would only slow down the first launch.
    final hash = const Passwords(rounds: 1).hash(demoPassword, random);
    return DemoWorld(
      db: db,
      vault: {for (final u in db.all(Col.users)) u.id: hash},
      accounts: [
        for (final id in {
          demoCustomerId,
          demoShopkeeperId,
          demoRiderId,
          demoAdminId,
          demoSupportId,
          demoOtherRiders.first,
          ...demoApplicants,
        })
          db.get(Col.users, id),
      ],
    );
  }

  /// What [carryOnDemo] does.
  void carryOn() {
    const pause = Duration(hours: 6);
    final past = db.all(Col.orders).toList();
    final last = past.fold(
      DateTime.fromMillisecondsSinceEpoch(db.counters[_until] ?? 0),
      (t, o) => o.createdAt.isAfter(t) ? o.createdAt : t,
    );
    if (!db.hasShop || now.difference(last) < pause) return;
    for (final o in past) {
      final due = o.slot?.end ?? o.createdAt;
      if ((o.status.isOpen || o.comingBack) && now.difference(due) > pause) _finish(o);
    }

    // What the neighbours have done so far decides what they do next.
    final lastOrder = <String, DateTime>{}, lastRefill = <String, DateTime>{};
    for (final rx in db.all(Col.prescriptions)) {
      if (rx.status != RxStatus.approved || !demoNeighbours.contains(rx.userId)) continue;
      if (rx.usableOn(now)) _rxOf[rx.userId] = rx.id;
    }
    for (final o in db.all(Col.orders)) {
      final me = o.customer.id;
      if (o.isCounter) continue;
      lastOrder[me] = o.createdAt;
      if (o.prescriptionId != null) lastRefill[me] = o.createdAt;
      if (o.status == OrderStatus.returned) _returned++;
      if (o.status.isFailed) continue;
      _kept.update(me, (n) => n + 1, ifAbsent: () => 1);
      if (o.status == OrderStatus.delivered) {
        _delivered.update(me, (n) => n + 1, ifAbsent: () => 1);
      }
      for (final c in db.all(Col.coupons).where((c) => c.code == o.bill.couponCode)) {
        _couponUses.update((c.id, me), (n) => n + 1, ifAbsent: () => 1);
      }
      if (o.rating case final r?) (_riderStars[o.rider!.id] ??= []).add(r.riderStars);
    }

    final start = last.isBefore(_ago(_days)) ? _ago(_days) : last;
    if (shop.open) {
      final plans = _shopping(start, lastOrder, lastRefill, busyWith: (_, _) => false).toList();
      plans.removeWhere((p) => !shop.opensOnDay(p.at));
      for (final plan in plans..sort((a, b) => a.at.compareTo(b.at))) {
        plan.to == null ? _counterSale(plan) : _delivery(plan);
      }
    }
    _settleWithRiders(start);
    _countDrawer(start);
    _tally();
    for (final r in db.all(Col.reminders).toList()) {
      if (r.userId == demoCustomerId && _regularDoses.contains(r.id)) _takeDoses(r, start);
    }
    db.counters[_ids] = _serial;
    db.counters[_until] = now.millisecondsSinceEpoch;
  }

  /// Takes an order that was still open when the app was closed through its last steps, the
  /// way the shop would have. The engine does it on a clock set back to that day.
  void _finish(Order left) {
    var clock = left.events.last.at;
    if (left.slot case final slot? when left.isScheduled && slot.start.isAfter(clock)) {
      clock = slot.start;
    }
    final engine = Engine(db: db, clock: () => clock, random: random, planner: demoPlanner);
    void run(int minutes, String userId, String method, [Json args = const {}]) {
      clock = clock.add(Duration(minutes: minutes));
      engine.run(userId, method, {'id': left.id, ...args});
    }

    Order now() => db.get(Col.orders, left.id);
    void unpack() => run(20, demoShopkeeperId, 'bagIsBack', {'waste': notForShelf(now(), clock)});
    if (now().comingBack) return unpack();
    try {
      if (now().status == OrderStatus.placed) {
        final rx = db.find(Col.prescriptions, left.prescriptionId);
        if (rxNeedOf(left, rx, (id) => db.find(Col.products, id)) == RxNeed.check) {
          final doctor = demoDoctorOn(rx!);
          run(3, demoShopkeeperId, 'reviewPrescription', {
            'id': rx.id,
            'approve': true,
            'doctorName': doctor.name,
            'doctorAddress': doctor.address,
          });
        }
        run(2, demoShopkeeperId, 'acceptOrder');
      }
      if (now().status == OrderStatus.accepted) {
        for (final l in now().lines.where((l) => !l.packed)) {
          run(1, demoShopkeeperId, 'setLinePacked', {'productId': l.productId, 'packed': true});
        }
        run(1, demoShopkeeperId, 'packOrder');
      }
      if (now().rider == null) run(2, demoShopkeeperId, 'assignRider', {'riderId': _any(_riders)});
      final rider = now().rider!.id;
      if (now().status == OrderStatus.packed) {
        run(4, rider, 'pickUp', {'code': now().pickupCode});
      }
      if (now().status == OrderStatus.pickedUp) run(9, rider, 'arrive');
      run(2, rider, 'deliver', {'code': now().deliveryCode});
    } on AppFault {
      // Something the person changed stands in the way, such as a refused prescription.
      final riding = now().status == OrderStatus.pickedUp || now().status == OrderStatus.arrived;
      const reason = 'The customer asked to leave it for another day';
      riding
          ? run(5, now().rider!.id, 'failDelivery', {'reason': reason})
          : run(5, demoShopkeeperId, 'cancelOrder', {'reason': reason});
    }
    if (now().comingBack) unpack();
  }

  DateTime _ago(int days, [int hour = 0, int minute = 0]) =>
      DateTime(now.year, now.month, now.day - days, hour, minute);

  /// A moment between [from] and [to] minutes after [t].
  DateTime _after(DateTime t, int from, int to) =>
      t.add(Duration(seconds: from * 60 + random.nextInt((to - from) * 60 + 1)));

  bool _chance(int percent) => random.nextInt(100) < percent;
  T _any<T>(List<T> from) => from[random.nextInt(from.length)];
  String _id(String prefix) => '${prefix}_${++_serial}';
  String _code() => '${1000 + random.nextInt(9000)}';

  void _enter(
    String userId,
    LedgerKind kind,
    int amount,
    String title,
    DateTime at, {
    String? orderId,
    PayMethod? paidBy,
  }) {
    if (amount == 0) return;
    final id = _id('led');
    db.put(
      Col.ledger,
      LedgerEntry(
        id: id,
        userId: userId,
        kind: kind,
        amount: amount,
        title: title,
        orderId: orderId,
        paidBy: paidBy,
        at: at,
      ),
    );
  }

  void _notice(
    String userId,
    NoticeKind kind,
    String title,
    DateTime at, {
    String body = '',
    String route = '',
    bool read = false,
  }) => db.put(
    Col.notices,
    Notice(
      id: _id('ntc'),
      userId: userId,
      kind: kind,
      title: title,
      body: body,
      route: route,
      read: read,
      at: at,
    ),
  );

  void _log(String actorId, String action, String details, DateTime at, [String? subjectId]) {
    final actor = db.get(Col.users, actorId);
    db.put(
      Col.audit,
      AuditEntry(
        id: _id('aud'),
        actorId: actor.id,
        actorName: actor.name,
        actorRole: actor.role,
        action: action,
        details: details,
        subjectId: subjectId,
        at: at,
      ),
    );
  }

  static const _hegde = 'Dr. S. Hegde', _menon = 'Dr. Rekha Menon';

  late final String _pharmacist = db.get(Col.users, demoShopkeeperId).name;

  /// Approved prescriptions for everyone who takes something regularly.
  void _regularPrescriptions() {
    const morning = '1 - 0 - 0', night = '0 - 0 - 1', twice = '1 - 0 - 1';
    // The packs last a month, and the doctor wants them taken for three. A course of antibiotics
    // is bought once.
    const long = '90 days', course = '5 days';
    final regulars =
        <String, (String doctor, String days, List<(String, String)>, Map<String, int>)>{
          // Two of them never ordered everything that is on their paper.
          'usr_zoya': (
            _menon,
            long,
            [('Tab Levothyroxine 50', morning), ('Tab Cetirizine 10', night)],
            {'levothyroxine-50': 2},
          ),
          'usr_thomas': (
            _hegde,
            long,
            [('Tab Amlodipine 5', morning), ('Tab Atorvastatin 10', night)],
            {'amlodipine-5': 2, 'atorvastatin-10': 2},
          ),
          'usr_harish': (
            _hegde,
            long,
            [
              ('Tab Metformin 500', twice),
              ('Tab Glimepiride 1', morning),
              ('Tab Pantoprazole 40', morning),
            ],
            {'metformin-500': 4, 'glimepiride-1': 2},
          ),
          'usr_meenakshi': (
            _menon,
            long,
            [('Tab Telmisartan 40', morning), ('Tab Levothyroxine 50', morning)],
            {'telmisartan-40': 2, 'levothyroxine-50': 2},
          ),
          'usr_sunita': (
            'Dr. Anita Paul',
            course,
            [('Cap Amoxicillin 500', '1 - 0 - 1  × 5 days')],
            {'amoxicillin-500': 1},
          ),
          'usr_gurpreet': (
            _hegde,
            '15 days',
            [('Tab Ibuprofen 400', twice), ('Tab Pantoprazole 40', morning)],
            {'ibuprofen-400': 2, 'pantoprazole-40': 1},
          ),
          'usr_maria': (
            'Dr. K. Srinivas',
            '1 inhaler',
            [('Inh Salbutamol 100 mcg', '2 puffs when needed')],
            {'salbutamol-inhaler': 1},
          ),
          'usr_vikram': (_menon, long, [('Tab Pantoprazole 40', morning)], {'pantoprazole-40': 2}),
          'usr_lalitha': (
            _hegde,
            long,
            [
              ('Tab Amlodipine 5', morning),
              ('Tab Metformin 500', twice),
              ('Tab Atorvastatin 10', night),
            ],
            {'amlodipine-5': 2, 'metformin-500': 4, 'atorvastatin-10': 2},
          ),
        };
    regulars.forEach((userId, rx) {
      final (doctor, days, lines, packs) = rx;
      final user = db.get(Col.users, userId);
      final at = _after(_ago(_days + 1, 9), 0, 600);
      final patient = user.patients.firstOrNull?.name ?? user.name;
      final paper = demoPaper(doctor, days, lines);
      _approved(user, patient, paper, doctor, packs, at, onceOnly: days == course);
    });
    final sample = samplePrescriptions['sample:1']!;
    _approved(
      db.get(Col.users, demoCustomerId),
      'Lakshmi Rao',
      'sample:1',
      sample.doctor,
      sample.packs,
      _ago(42, 18, 25),
      note: 'For my mother. Same tablets every month.',
      reply: 'Checked. A month of each is in your basket.',
      how: sample.how,
    );
  }

  /// Adds a prescription that [user] sent for [patient] and the pharmacist approved, good for 90
  /// days. [photo] shows the paper it is on.
  void _approved(
    AppUser user,
    String patient,
    String photo,
    String doctor,
    Map<String, int> packs,
    DateTime at, {
    String note = '',
    String reply = '',
    bool onceOnly = false,
    Map<String, Directions> how = const {},
  }) {
    final id = 'rx_${user.id.substring(4)}';
    final reviewed = _after(at, 4, 25);
    _rxOf[user.id] = id;
    db.put(
      Col.prescriptions,
      Prescription(
        id: id,
        userId: user.id,
        customerName: user.name,
        customerPhone: user.phone,
        patientName: patient,
        doctorName: doctor,
        doctorAddress: demoDoctors[doctor]!,
        photos: [photo],
        note: note,
        status: RxStatus.approved,
        reviewNote: reply,
        reviewedBy: _pharmacist,
        reviewedAt: reviewed,
        validUntil: DateTime(reviewed.year, reviewed.month, reviewed.day + 90),
        suggested: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
        covers: [...packs.keys],
        directions: how,
        onceOnly: onceOnly,
        createdAt: at,
      ),
    );
  }

  void _wallets() {
    _enter(demoCustomerId, LedgerKind.wallet, 50000, 'Demo money', _ago(43, 9, 40));
    _enter(demoCustomerId, LedgerKind.wallet, 30000, 'Demo money', _ago(12, 21, 5));
    final lately = now.subtract(const Duration(minutes: 196));
    _enter('usr_sunita', LedgerKind.wallet, 20000, 'Sorry for the delay', lately);
  }

  /// Every past order in the sequence it was placed, so the numbers run in order.
  List<_Plan> _plans() {
    // Harish got the wrong tablets this time and writes to support about it.
    final harish = now.subtract(const Duration(minutes: 170));
    final plans = [
      ..._ananyasOrders(),
      _Plan(harish, const {
        'zinc-20': 1,
        'throat-lozenges-8': 1,
      }, to: db.get(Col.addresses, 'adr_harish')),
    ];
    plans
      ..addAll(
        _shopping(
          _ago(_days),
          {},
          {},
          busyWith: (userId, at) => userId == 'usr_harish' && harish.difference(at).inHours < 12,
        ),
      )
      ..sort((a, b) => a.at.compareTo(b.at));
    // Ananya looked in on her way home once.
    final once = plans.lastIndexWhere((p) => p.to == null && p.at.isBefore(_ago(9, 21)));
    plans[once] = _Plan(plans[once].at, const {
      'baby-wipes-72': 1,
      'paracetamol-650': 1,
    }, buyer: demoCustomerId);
    return plans;
  }

  /// What the neighbours and people who walk in buy from [start] on. The maps say when each
  /// neighbour last ordered, and last ordered on prescription.
  Iterable<_Plan> _shopping(
    DateTime start,
    Map<String, DateTime> lastOrder,
    Map<String, DateTime> lastRefill, {
    required bool Function(String userId, DateTime at) busyWith,
  }) sync* {
    final homes = [
      for (final a in db.all(Col.addresses))
        if (a.userId != demoCustomerId && db.get(Col.users, a.userId).isActive) a,
    ];
    // The newest orders are the live ones, so history stops a little before now.
    final end = now.subtract(const Duration(minutes: 75));
    for (var day = _daysSince(start); day >= 0; day--) {
      final date = _ago(day);
      final weekend = date.weekday >= DateTime.saturday;
      final count = 6 + random.nextInt(4) + (_days - day) ~/ 16 + (weekend ? 3 : 0);
      for (final minute in [for (var i = 0; i < count; i++) _busyMinute()]..sort()) {
        final at = date.add(Duration(minutes: minute, seconds: random.nextInt(60)));
        if (at.isBefore(start)) continue;
        if (at.isAfter(end)) break;
        final free = [
          for (final a in homes)
            if (_wants(a.userId, at, lastOrder[a.userId]) && !busyWith(a.userId, at)) a,
        ];
        if (free.isEmpty || _chance(30)) {
          // Walk-in customers bring their paper prescription, so anything goes. Some of them are
          // neighbours whom the shopkeeper knows.
          final near = homes[at.minute % homes.length].userId;
          final isKnown =
              at.second.isEven && _isConfirmed(near) && _wants(near, at, lastOrder[near]);
          yield _Plan(
            at,
            _offTheShelf(at, onPrescription: true),
            buyer: isKnown ? near : null,
            pay: _any(_doorPay),
          );
          continue;
        }
        final home = _any(free);
        lastOrder[home.userId] = at;
        final before = lastRefill[home.userId];
        // One course of antibiotics is all there is of it. The others refill every month.
        final rx = db.find(Col.prescriptions, _rxOf[home.userId]);
        final due = before == null || !(rx?.onceOnly ?? false) && at.difference(before).inDays > 24;
        final refill = due && rx != null && _chance(60);
        if (refill) lastRefill[home.userId] = at;
        yield _neighbourPlan(home, at, refill: refill);
      }
    }
  }

  /// Midnights between [t] and now.
  int _daysSince(DateTime t) =>
      (_ago(0).difference(DateTime(t.year, t.month, t.day)).inHours / 24).round();

  /// Nobody shops before joining, or twice within half a day.
  bool _wants(String userId, DateTime at, DateTime? last) =>
      at.isAfter(db.get(Col.users, userId).createdAt) &&
      (last == null || at.difference(last).inHours >= 12);

  bool _isConfirmed(String userId) => db.get(Col.users, userId).isConfirmed;

  /// A minute of the day at random, more often in the busy hours.
  int _busyMinute() {
    var pick = random.nextInt(_hours.fold(0, (t, h) => t + h));
    var hour = 0;
    while (pick >= _hours[hour]) {
      pick -= _hours[hour++];
    }
    return hour * 60 + random.nextInt(60);
  }

  static const _doorPay = [
    PayMethod.upi,
    PayMethod.upi,
    PayMethod.upi,
    PayMethod.cash,
    PayMethod.cash,
    PayMethod.cash,
    PayMethod.card,
  ];

  /// One order of a neighbour: what is in it, how they pay for it, and how it goes. With [refill]
  /// it is what their doctor wrote down.
  _Plan _neighbourPlan(Address home, DateTime at, {required bool refill}) {
    final rx = db.find(Col.prescriptions, _rxOf[home.userId]);
    final basket = refill
        ? {for (final i in rx!.suggested) i.productId: i.qty}
        : _chance(55)
        ? {..._any(demoBaskets)}
        : _offTheShelf(at);
    if (_chance(30)) basket.addAll(_offTheShelf(at));

    final luck = random.nextInt(100);
    final end = luck < 4
        ? OrderStatus.cancelled
        : luck < 6 && _returned < 2
        ? OrderStatus.returned
        : OrderStatus.delivered;
    if (end == OrderStatus.returned) _returned++;
    final stars = _chance(62) ? _any(const [5, 5, 5, 5, 5, 5, 4, 4, 4, 3, 5, 5, 4, 3, 2]) : null;
    return _Plan(
      at,
      basket,
      to: home,
      pay: _any(_doorPay),
      scheduled: _chance(26),
      end: end,
      reason: switch (end) {
        OrderStatus.cancelled => _any(_cancelReasons),
        OrderStatus.returned => _any(_returnReasons),
        _ => '',
      },
      stars: stars,
      comment: stars != null && _chance(35) ? _any(demoComments[stars]!) : '',
      note: _chance(14) ? _any(demoOrderNotes) : '',
      coupon: _chance(18),
      tip: _chance(16) ? Money.of(_any(const [10, 20, 20, 30])) : Money.zero,
      byPhone: at.second % 6 == 1 && _isConfirmed(home.userId),
      noChange: demoBigNotes.contains(home.userId) && at.minute % 7 == 0,
    );
  }

  late final List<Product> _shelf = db.all(Col.products).where((p) => p.active).toList();
  late final int _shelfSold = _shelf.fold(0, (t, p) => t + p.sold + 1);

  /// One to three things the shop sold on [at], popular ones more often.
  Map<String, int> _offTheShelf(DateTime at, {bool onPrescription = false}) {
    final basket = <String, int>{};
    for (var left = 1 + random.nextInt(3); left > 0; left--) {
      Product p;
      do {
        var pick = random.nextInt(_shelfSold);
        p = _shelf.firstWhere((p) => (pick -= p.sold + 1) < 0);
      } while (p.createdAt.isAfter(at) || p.needsRx && !onPrescription);
      basket[p.id] = p.price < Money.of(60) && _chance(50) ? 2 : 1;
    }
    return basket;
  }

  static const _cancelReasons = [
    'Ordered by mistake',
    'Found a strip at home',
    'I will collect it from the shop instead',
    'The full quantity is not in stock today',
  ];

  static const _returnReasons = [
    'Nobody answered the door or the phone',
    'The customer is out of town and asked for another day',
  ];

  /// The main demo customer's own orders, the ones people look at most closely.
  List<_Plan> _ananyasOrders() {
    final home = db.get(Col.addresses, 'adr_home');
    final work = db.get(Col.addresses, 'adr_work');
    final amma = db.get(Col.addresses, 'adr_amma');
    return [
      _Plan(
        _ago(44, 19, 12),
        const {'digital-thermometer': 1, 'paracetamol-650': 1, 'ors-orange': 4},
        to: home,
        stars: 5,
        comment: 'First order and it came in half an hour. Neatly packed.',
        coupon: true,
      ),
      _Plan(
        _ago(41, 9, 48),
        samplePrescriptions['sample:1']!.packs,
        to: amma,
        scheduled: true,
        stars: 5,
        comment: 'Amma was happy that he carried it upstairs.',
        tip: Money.of(20),
      ),
      _Plan(
        _ago(35, 20, 36),
        const {'baby-wipes-72': 2, 'moisturiser-lotion-200': 1},
        to: home,
        pay: PayMethod.cash,
        stars: 4,
      ),
      _Plan(
        _ago(31, 13, 4),
        const {'antacid-gel-170': 1, 'eye-drops-10': 1},
        to: work,
        pay: PayMethod.wallet,
      ),
      _Plan(
        _ago(26, 21, 9),
        const {'cough-syrup-100': 1, 'throat-lozenges-8': 1, 'vitamin-c-500': 1},
        to: home,
        pay: PayMethod.card,
        stars: 5,
        comment: 'Late evening and still quick.',
      ),
      _Plan(
        _ago(22, 18, 31),
        const {'multivitamin-30': 1},
        to: home,
        pay: PayMethod.wallet,
        end: OrderStatus.cancelled,
        reason: 'Ordered by mistake',
      ),
      _Plan(
        _ago(19, 10, 22),
        const {'glucometer-strips-50': 1, 'metformin-500': 2},
        to: amma,
        stars: 4,
        comment: 'All good, though the lift was out and he had to climb.',
      ),
      _Plan(
        _ago(14, 19, 51),
        const {'zinc-20': 1, 'ors-orange': 6},
        to: home,
        pay: PayMethod.cash,
        points: 10,
        stars: 5,
        noChange: true,
      ),
      _Plan(
        _ago(11, 8, 40),
        samplePrescriptions['sample:1']!.packs,
        to: amma,
        scheduled: true,
        stars: 5,
        tip: Money.of(20),
      ),
      _Plan(
        _ago(7, 20, 17),
        const {'vitamin-d3-60k': 1, 'multivitamin-30': 1, 'bandage-roll': 1},
        to: home,
        stars: 5,
        coupon: true,
      ),
      _Plan(
        _ago(4, 17, 26),
        const {'vitamin-c-500': 2, 'antiseptic-liquid-100': 1},
        to: home,
        stars: 3,
        comment: 'Quick as ever, but one strip was missing from the bag.',
      ),
      _Plan(_ago(2, 19, 5), const {'paracetamol-650': 2, 'nasal-spray-10': 1}, to: home),
    ];
  }

  (String id, String number) _next() {
    final n = db.counters.update('order', (n) => n + 1, ifAbsent: () => 1001);
    return ('ord_$n', 'P-$n');
  }

  /// Leaves out anything the customer has no prescription for, and more than one order may hold.
  List<PricedItem> _items(_Plan p) {
    final rx = db.find(Col.prescriptions, _rxOf[p.to?.userId]);
    return [
      for (final MapEntry(key: id, value: qty) in p.basket.entries)
        if (db.get(Col.products, id) case final product
            when !product.needsRx || p.to == null || (rx?.covers.contains(id) ?? false))
          (product: product, qty: min(qty, product.maxPerOrder)),
    ];
  }

  /// The batch past sales came from: the one sold first today, or one that has since run out.
  BatchUse _batchOf(Product p) {
    final left = [...p.batches.where((b) => !b.expiredOn(now))]
      ..sort((a, b) => a.expiry.compareTo(b.expiry));
    return left.isEmpty
        ? BatchUse(batchNo: 'CP2601', expiry: _ago(-300), qty: 1)
        : BatchUse(
            batchNo: left.first.batchNo,
            expiry: left.first.expiry,
            qty: 1,
            cost: left.first.cost,
          );
  }

  /// [p] with what the wholesaler charges: 62 to 84 percent of the selling price before tax.
  static Product _bought(Product p) {
    final share = 62 + p.id.codeUnits.fold(0, (t, c) => t + c) % 23;
    final net = p.price - gstInside([(total: p.price, percent: p.gstPercent)]);
    final cost = Money((net.minor * share / 1000).round() * 10);
    return p.copyWith(
      batches: [for (final b in p.batches) b.copyWith(cost: () => cost)],
      lastCost: () => cost,
      lastCostBatch: p.batches.lastOrNull?.batchNo,
    );
  }

  OrderLine _line(PricedItem item, {required DateTime at, required bool packed}) {
    final (:product, :qty) = item;
    final batch = _batches[product.id] ??= _batchOf(product);
    // For the first two weeks nobody wrote down what the goods had cost.
    final isKnown = at.isAfter(_ago(30));
    return newLine(product, qty).copyWith(
      packed: packed,
      batches: [batch.copyWith(qty: qty, cost: isKnown ? null : () => null)],
    );
  }

  /// Writes down a past sale over the counter.
  void _counterSale(_Plan p) {
    final items = _items(p);
    final (id, number) = _next();
    final counter = shop.copyWith(
      deliveryFee: Money.zero,
      expressFee: Money.zero,
      handlingFee: Money.zero,
    );
    const names = ['Anil', 'Shobha', 'Prakash', 'Nazia', 'Mrs. Pinto', 'Deepak'];
    // The register needs a name for prescription medicines, so the shopkeeper asks for it.
    final needsRx = items.any((i) => i.product.needsRx);
    final serial = db.counters['order']!;
    final MapEntry(key: doctor, value: doctorAddress) = demoDoctors.entries.elementAt(
      serial % demoDoctors.length,
    );
    final told = _chance(70) ? null : _any(names);
    final who = db.find(Col.users, p.buyer);
    final name = who?.name ?? told ?? (needsRx ? names[serial % names.length] : walkInCustomer);
    final bill = quote(shop: counter, items: items, now: p.at, slot: SlotKind.scheduled).bill;
    db.put(
      Col.orders,
      Order(
        id: id,
        number: number,
        channel: OrderChannel.counter,
        customer: Contact(id: who?.id ?? '', name: name, phone: who?.phone ?? ''),
        patientName: needsRx ? name : '',
        doctorName: needsRx ? doctor : '',
        doctorAddress: needsRx ? doctorAddress : '',
        checkedBy: needsRx ? _pharmacist : '',
        lines: [for (final i in items) _line(i, at: p.at, packed: true)],
        bill: bill,
        payMethod: p.pay,
        payStatus: PayStatus.paid,
        status: OrderStatus.delivered,
        events: [OrderEvent(status: OrderStatus.delivered, at: p.at, byUserId: demoShopkeeperId)],
        createdAt: p.at,
        updatedAt: p.at,
      ),
    );
    if (who != null) {
      final points = pointsFor(bill.subtotal, shop);
      _enter(who.id, LedgerKind.points, points, 'Earned on $number', p.at, orderId: id);
    }
    for (final i in items) {
      _sold.update(i.product.id, (n) => n + i.qty, ifAbsent: () => i.qty);
    }
  }

  /// Writes down a past delivery with all that comes of it: money, points and stars.
  void _delivery(_Plan p) {
    final to = p.to!;
    final me = to.userId;
    final items = _items(p);
    if (items.isEmpty) return;
    final (id, number) = _next();
    final (path, km) = _roads[to.id] ??= _roadTo(to);
    final slot = _slot(p, km);

    final code = p.coupon ? _couponFor(p, items, slot) : null;
    final bill = _price(p, items, slot, code).bill;
    final done = p.end == OrderStatus.delivered;
    final rx = items.any((i) => i.product.needsRx) ? db.find(Col.prescriptions, _rxOf[me]) : null;

    if (rx != null && rx.onceOnly && !p.end.isFailed) {
      db.put(Col.prescriptions, rx.copyWith(usedOn: () => number));
    }

    final byPhone = p.byPhone && code == null && rx == null && p.tip.isZero;
    final riderId = _any(_riders);
    final events = _events(p, slot, km, riderId, byPhone: byPhone);
    final collected = events.any((e) => e.status == OrderStatus.pickedUp);
    final end = events.last.at;

    // The shop had unpacked the bag by the time the next one went out.
    final backAt = p.end == OrderStatus.returned ? end.add(const Duration(minutes: 22)) : null;

    final due = bill.payable;
    final note = p.noChange && done ? notesFor(due).firstOrNull ?? due : due;
    final paid = due.isZero || done;
    final back = done ? Money.zero : bill.walletUsed;
    final riderPay = riderPayFor(shop, km);

    final rated = done && p.stars != null ? _after(end, 4, 420) : null;
    final rating = rated == null || !rated.isBefore(now)
        ? null
        : OrderRating(
            shopStars: p.stars!,
            riderStars: min(5, p.stars! + random.nextInt(2)),
            comment: p.comment,
            at: rated,
          );

    db.put(
      Col.orders,
      Order(
        id: id,
        number: number,
        channel: byPhone ? OrderChannel.phone : OrderChannel.app,
        customer: Contact(id: me, name: to.recipient, phone: to.phone),
        lines: [
          for (final i in items)
            _line(i, at: p.at, packed: events.any((e) => e.status == OrderStatus.packed)),
        ],
        bill: bill,
        payMethod: p.pay,
        payStatus: back.isPositive
            ? PayStatus.refunded
            : paid
            ? PayStatus.paid
            : PayStatus.due,
        payWith: note == due ? null : note,
        address: to,
        slot: slot,
        status: p.end,
        events: events,
        prescriptionId: rx?.id,
        patientName: done ? rx?.patientName ?? '' : '',
        doctorName: done ? rx?.doctorName ?? '' : '',
        doctorAddress: done ? rx?.doctorAddress ?? '' : '',
        checkedBy: done ? rx?.reviewedBy ?? '' : '',
        rider: collected ? _contact(riderId) : null,
        pickupCode: _code(),
        deliveryCode: _code(),
        // The road is only kept where the customer can still open the map.
        path: me == demoCustomerId ? path : const [],
        distanceKm: km,
        riderPay: riderPay,
        customerNote: p.note,
        cancelReason: p.reason,
        backAt: backAt,
        refunded: back,
        refunds: [
          if (!done && (back.isPositive || bill.pointsUsed > 0))
            Refund(
              at: end,
              amount: back,
              points: bill.pointsUsed,
              how: RefundWay.wallet,
              reason: p.reason,
              byUserId: events.last.byUserId,
              byName: db.get(Col.users, events.last.byUserId).name,
            ),
        ],
        rating: rating,
        eta: events.where((e) => e.status == OrderStatus.arrived).firstOrNull?.at ?? slot.end,
        createdAt: p.at,
        updatedAt: rating?.at ?? backAt ?? end,
      ),
    );

    _enter(me, LedgerKind.wallet, -bill.walletUsed.minor, 'Order $number', p.at, orderId: id);
    _enter(me, LedgerKind.points, -bill.pointsUsed, 'Used on $number', p.at, orderId: id);
    if (!done) {
      _enter(me, LedgerKind.wallet, back.minor, 'Refund for $number', end, orderId: id);
      _enter(me, LedgerKind.points, bill.pointsUsed, 'Points back from $number', end, orderId: id);
      if (collected) {
        _enter(riderId, LedgerKind.earning, riderPay.minor, 'Trip for $number', end, orderId: id);
      }
      return;
    }

    _kept.update(me, (n) => n + 1, ifAbsent: () => 1);
    if (code != null) _couponUses.update((code.id, me), (n) => n + 1, ifAbsent: () => 1);
    if (rating != null) (_riderStars[riderId] ??= []).add(rating.riderStars);
    if (p.pay == PayMethod.cash) {
      _enter(riderId, LedgerKind.cash, note.minor, 'Cash for $number', end, orderId: id);
      final change = (note - due).minor;
      _enter(me, LedgerKind.wallet, change, 'Change from $number', end, orderId: id);
    }
    _enter(
      riderId,
      LedgerKind.earning,
      (riderPay + p.tip).minor,
      'Delivered $number',
      end,
      orderId: id,
    );
    final goods = bill.subtotal - bill.couponOff - bill.pointsOff;
    _enter(me, LedgerKind.points, pointsFor(goods, shop), 'Earned on $number', end, orderId: id);
    for (final i in items) {
      _sold.update(i.product.id, (n) => n + i.qty, ifAbsent: () => i.qty);
      (_received[i.product.id] ??= {}).putIfAbsent(me, () => end);
    }
    final user = db.get(Col.users, me);
    final first = _delivered.update(me, (n) => n + 1, ifAbsent: () => 1) == 1;
    if (first && user.referredBy != null) {
      final reward = shop.referralReward.minor;
      _enter(me, LedgerKind.wallet, reward, 'Welcome reward', end);
      _enter(user.referredBy!, LedgerKind.wallet, reward, '${user.firstName} joined', end);
    }
  }

  /// The riders at work, the busiest ones more often.
  late final List<String> _riders = [
    for (final id in const [
      demoRiderId,
      demoRiderId,
      demoRiderId,
      'usr_faizan',
      'usr_faizan',
      'usr_kiran',
    ])
      if (db.get(Col.users, id).isActive) id,
  ];

  (List<GeoPoint>, double) _roadTo(Address to) {
    final path = demoPlanner(demoShopAt, to.at);
    return (path, pathKm(path));
  }

  Quote _price(_Plan p, List<PricedItem> items, DeliverySlot slot, Coupon? coupon) => quote(
    shop: shop,
    items: items,
    now: p.at,
    slot: slot.kind,
    coupon: coupon,
    couponUses: _couponUses[(coupon?.id ?? '', p.to!.userId)] ?? 0,
    firstOrder: (_kept[p.to!.userId] ?? 0) == 0,
    points: p.points,
    wallet: p.pay == PayMethod.wallet
        ? Money(balanceOf(db, p.to!.userId, LedgerKind.wallet))
        : Money.zero,
    tip: p.tip,
  );

  /// The coupon that saves the most, if any does.
  Coupon? _couponFor(_Plan p, List<PricedItem> items, DeliverySlot slot) {
    if (p.end != OrderStatus.delivered) return null;
    Coupon? best;
    var least = _price(p, items, slot, null).bill.total;
    for (final c in db.all(Col.coupons)) {
      final total = _price(p, items, slot, c).bill.total;
      if (total < least) (best, least) = (c, total);
    }
    return best;
  }

  /// The promised time: right away, or a daytime window from those the shop offered.
  DeliverySlot _slot(_Plan p, double km) {
    if (p.scheduled) {
      // Windows last two hours, start on even hours and are at least an hour away.
      final soonest = (p.at.hour * 60 + p.at.minute + 180) ~/ 120 * 2;
      var hour = max(8, soonest + 2 * random.nextInt(3));
      // Hour 32 is eight in the morning of the next day.
      if (hour > 20) hour = 32;
      DateTime at(int hour) => DateTime(p.at.year, p.at.month, p.at.day, hour);
      if (at(hour + 2).isBefore(now)) {
        return DeliverySlot(kind: SlotKind.scheduled, start: at(hour), end: at(hour + 2));
      }
    }
    return DeliverySlot(
      kind: SlotKind.express,
      start: p.at,
      end: p.at.add(Duration(minutes: 10 + etaMinutes(km))),
    );
  }

  /// The steps that an order went through, at believable times.
  List<OrderEvent> _events(
    _Plan p,
    DeliverySlot slot,
    double km,
    String riderId, {
    required bool byPhone,
  }) {
    final me = p.to!.userId;
    var t = p.at;
    final by = byPhone ? demoShopkeeperId : me;
    final events = [OrderEvent(status: OrderStatus.placed, at: t, byUserId: by)];
    void then(OrderStatus status, int from, int to, String by, [String note = '']) {
      t = _after(t, from, to);
      events.add(OrderEvent(status: status, at: t, byUserId: by, note: note));
    }

    if (p.end == OrderStatus.cancelled) {
      final byShop = p.reason == _cancelReasons.last;
      if (byShop || byPhone) then(OrderStatus.accepted, 1, 4, demoShopkeeperId);
      then(OrderStatus.cancelled, 2, 7, byShop ? demoShopkeeperId : me, p.reason);
      return events;
    }
    then(OrderStatus.accepted, 1, 4, demoShopkeeperId);
    final ready = slot.start.subtract(const Duration(minutes: 6));
    if (slot.kind == SlotKind.scheduled && ready.isAfter(t)) t = ready;
    then(OrderStatus.packed, 3, 8, demoShopkeeperId);
    then(OrderStatus.pickedUp, 1, 5, riderId);
    then(OrderStatus.arrived, (km * 2.6).round() + 2, (km * 3.8).round() + 6, riderId);
    if (p.end == OrderStatus.returned) {
      then(OrderStatus.returned, 6, 12, riderId, p.reason);
    } else {
      then(OrderStatus.delivered, 1, 3, riderId);
    }
    return events;
  }

  /// A rider as the customer saw them that day.
  Contact _contact(String riderId) {
    final u = db.get(Col.users, riderId);
    final stars = _riderStars[riderId] ?? const [];
    return Contact(
      id: u.id,
      name: u.name,
      phone: u.phone,
      detail: '${u.rider!.vehicle.label} · ${u.rider!.plate}',
      rating: stars.isEmpty ? 0 : stars.reduce((a, b) => a + b) / stars.length,
    );
  }

  /// Riders hand in their cash every fourth night and are paid once a week, one of them by UPI.
  /// The latest rounds were two and three days ago, which leaves something to settle today.
  void _settleWithRiders([DateTime? from]) {
    void settle(String riderId, LedgerKind kind, DateTime at) {
      if (from != null && at.isBefore(from)) return;
      var held = 0, since = 0;
      for (final e in db.all(Col.ledger)) {
        if (e.userId != riderId || e.kind != kind) continue;
        e.at.isBefore(at) ? held += e.amount : since += e.amount;
      }
      // Someone with nothing new since then has skipped that round.
      if (held <= 0 || since <= 0) return;
      final rider = db.get(Col.users, riderId), amount = Money(held);
      if (kind == LedgerKind.cash) {
        _enter(riderId, kind, -held, 'Handed to Ravi', at);
        _log(demoShopkeeperId, 'Received cash', '$amount from ${rider.name}', at, riderId);
      } else {
        final byUpi = riderId == demoOtherRiders[1];
        final by = byUpi ? PayMethod.upi : PayMethod.cash,
            paid = '$amount${byUpi ? ' by UPI' : ''}';
        _enter(riderId, kind, -held, 'Paid out', at, paidBy: by);
        _log(demoShopkeeperId, 'Paid a rider', '$paid to ${rider.name}', at, riderId);
      }
    }

    for (final (i, riderId) in [demoRiderId, ...demoOtherRiders.take(2)].indexed) {
      for (var day = 42; day >= 2; day -= 4) {
        settle(riderId, LedgerKind.cash, _ago(day, 22, 40 + i * 3));
      }
      for (var day = 38; day >= 3; day -= 7) {
        settle(riderId, LedgerKind.earning, _ago(day, 11, 15 + i * 2));
      }
    }
  }

  /// Reviews by people who really received the product.
  void _reviews() {
    const texts = <String, List<(int, String)>>{
      'paracetamol-650': [
        (5, 'There is always a strip of this at home. Fresh stock, long expiry.'),
        (4, 'Same tablets I usually buy, a little cheaper here.'),
        (5, 'Ordered at eleven at night and had it before midnight.'),
      ],
      'vitamin-d3-60k': [
        (4, 'Once a week is easy to remember.'),
        (4, 'The strip lasts a month. Reordering took two taps.'),
        (5, 'Good price and it came with a proper bill.'),
      ],
      'ors-orange': [
        (5, 'The children actually drink this one.'),
        (4, 'I keep a few in the office drawer all summer.'),
        (5, 'Not too salty. Mixes in seconds.'),
        (3, 'One sachet had a small tear. The rest were fine.'),
      ],
      'cough-syrup-100': [
        (3, 'Far too sweet for me, but my son likes it.'),
        (4, 'A measuring cup is included, which helps.'),
        (2, 'The cap was loose and a little had leaked. The shop replaced it.'),
      ],
      'antacid-gel-170': [
        (4, 'Mild mint taste, not chalky.'),
        (5, 'A must after wedding season lunches.'),
        (4, 'The bottle is easy to pour from.'),
      ],
      'vitamin-c-500': [
        (4, 'Tastes like an orange sweet. I have to hide the strip.'),
        (4, 'Chewable and not chalky.'),
        (3, 'Nice taste, but the strip is hard to open.'),
      ],
      'multivitamin-30': [
        (4, 'The tablets are a bit large.'),
        (5, 'One bottle lasts exactly a month.'),
        (4, 'Good value compared with the imported ones.'),
      ],
      'bandage-roll': [
        (4, 'Soft and keeps its shape.'),
        (5, 'Good stretch. Stays in place all day.'),
      ],
      'antiseptic-liquid-100': [
        (5, 'Essential with a toddler in the house.'),
        (4, 'Small bottle, fits in a travel bag.'),
      ],
      'digital-thermometer': [
        (5, 'Beeps when it is done and the screen is clear.'),
        (4, 'Battery included. Good value.'),
        (2, 'Stopped after a week. The shop exchanged it without a fuss.'),
      ],
      'glucometer-strips-50': [
        (5, 'Genuine strips with more than a year left on them.'),
        (4, 'Cheaper than buying at the hospital.'),
      ],
      'bp-monitor': [
        (5, 'My mother uses it on her own. The numbers are big.'),
        (3, 'Works well, but the cuff is small for me.'),
      ],
      'baby-wipes-72': [
        (5, 'Thick, and no strong smell.'),
        (4, 'The lid keeps them moist to the last wipe.'),
        (5, 'We go through a pack a week. Always in stock here.'),
      ],
      'clotrimazole-cream-15': [(4, 'Small tube, but it lasts.')],
      'moisturiser-lotion-200': [
        (5, 'Not sticky at all, even in summer.'),
        (4, 'Light smell. A pump would be nicer than a cap.'),
        (5, 'The whole family uses this now.'),
      ],
      'eye-drops-10': [
        (4, 'Handy after long days at the screen.'),
        (3, 'The dropper takes some practice.'),
      ],
      'nasal-spray-10': [(4, 'Fine mist, no dripping.'), (4, 'Fits in a pocket.')],
      'zinc-20': [
        (4, 'Dissolves quickly in a spoon of water.'),
        (5, 'The doctor asked for this with ORS. Found both here.'),
      ],
      'throat-lozenges-8': [
        (4, 'You can taste the honey and the lemon.'),
        (3, 'Eight in a pack is not many for a family.'),
      ],
      'ors-orange-vellaroy': [(4, 'The same orange taste as the other one, for less.')],
      'sanitary-pads-xl-14': [
        (5, 'Came in a plain bag, which I was glad about.'),
        (4, 'Thin, and the wings hold.'),
      ],
      'saline-nasal-drops-10': [
        (5, 'The small tip is easy with a baby who wriggles.'),
        (4, 'Fits in the diaper bag.'),
      ],
      'calamine-lotion-100': [(4, 'The pink one my mother used. The cap closes well.')],
      'adhesive-bandages-20': [(5, 'They stay on through a bath.')],
      'vapour-rub-25': [(4, 'A tube is cleaner than the old jar.')],
      'calcium-d3-500': [
        (4, 'Big tablets, but they go down easily.'),
        (5, 'They bring it up to the third floor. My knees thank them.'),
      ],
      'isabgol-husk-100': [(4, 'The pack closes again, so it stays dry.')],
    };
    texts.forEach((productId, lines) {
      final buyers = [...?_received[productId]?.entries]..shuffle(random);
      for (final (i, (stars, text)) in lines.indexed.take(buyers.length)) {
        _review(productId, buyers[i], stars, text);
      }
      if (productId == 'multivitamin-30' && buyers.length > lines.length) {
        const spam = 'Message me for the same thing without a prescription.';
        final at = _review(productId, buyers[lines.length], 1, spam, hidden: true);
        final about = 'On ${db.get(Col.products, productId).name}';
        _log(demoAdminId, 'Hid a review', about, _between(at, _after(at, 20, 600)));
      }
    });
  }

  /// [wanted], or half-way from [start] to now if that is still to come.
  DateTime _between(DateTime start, DateTime wanted) =>
      wanted.isBefore(now) ? wanted : start.add(now.difference(start) ~/ 2);

  /// Adds a review that [buyer] wrote some time after the delivery. Returns when that was.
  DateTime _review(
    String productId,
    MapEntry<String, DateTime> buyer,
    int stars,
    String text, {
    bool hidden = false,
  }) {
    final written = _between(buyer.value, _after(buyer.value, 60, 4000));
    db.put(
      Col.reviews,
      Review(
        id: _id('rev'),
        productId: productId,
        userId: buyer.key,
        userName: db.get(Col.users, buyer.key).name,
        stars: stars,
        text: text,
        hidden: hidden,
        createdAt: written,
      ),
    );
    return written;
  }

  /// Copies what the history adds up to onto products, coupons and riders.
  void _tally() {
    for (final p in db.all(Col.products).toList()) {
      final shown = [
        for (final r in db.all(Col.reviews))
          if (r.productId == p.id && !r.hidden) r.stars,
      ];
      db.put(
        Col.products,
        p.copyWith(
          // On top of what the shop sold before it started delivering.
          sold: p.sold + (_sold[p.id] ?? 0),
          rating: shown.isEmpty ? 0 : shown.reduce((a, b) => a + b) / shown.length,
          ratingCount: shown.length,
        ),
      );
    }
    for (final c in db.all(Col.coupons).toList()) {
      var used = 0;
      _couponUses.forEach((key, n) => used += key.$1 == c.id ? n : 0);
      db.put(Col.coupons, c.copyWith(used: used));
    }
    _riderStars.forEach((id, stars) {
      final u = db.get(Col.users, id);
      final info = u.rider!.copyWith(
        rating: stars.reduce((a, b) => a + b) / stars.length,
        ratingCount: stars.length,
      );
      db.put(Col.users, u.copyWith(rider: () => info));
    });
  }

  /// The main customer's reminders with three weeks of doses, and what she buys every month.
  void _care() {
    const weeks = 3;
    Reminder remind(
      String id,
      String productId,
      List<int> times, {
      String patientId = '',
      List<int> weekdays = const [],
      MealTiming meal = MealTiming.any,
      int? stockLeft,
      String note = '',
    }) {
      final p = db.get(Col.products, productId);
      return Reminder(
        id: id,
        userId: demoCustomerId,
        patientId: patientId,
        medicine: p.name,
        form: p.form,
        dose: '1 ${p.form.label.toLowerCase()}',
        times: times,
        weekdays: weekdays,
        meal: meal,
        startsOn: _ago(weeks * 7),
        stockLeft: stockLeft,
        productId: p.id,
        colorA: p.colorA,
        colorB: p.colorB,
        note: note,
        createdAt: _ago(weeks * 7),
      );
    }

    final reminders = [
      remind(
        'rem_thyroid',
        'levothyroxine-50',
        const [6 * 60 + 30],
        meal: MealTiming.before,
        stockLeft: 22,
        note: 'With water, before tea.',
      ),
      remind(
        'rem_sugar',
        'metformin-500',
        const [8 * 60 + 30, 20 * 60 + 30],
        patientId: 'pat_lakshmi',
        meal: MealTiming.withFood,
        stockLeft: 4,
      ),
      remind(
        'rem_vitamin',
        'vitamin-d3-60k',
        const [13 * 60 + 30],
        weekdays: const [DateTime.sunday],
        meal: MealTiming.after,
        stockLeft: 6,
      ),
      remind(
        'rem_pressure',
        'telmisartan-40',
        const [21 * 60],
        patientId: 'pat_lakshmi',
        meal: MealTiming.after,
        stockLeft: 17,
      ),
    ];
    for (final r in reminders) {
      db.put(Col.reminders, r);
    }
    for (final r in reminders) {
      _takeDoses(r, _ago(weeks * 7));
    }

    void refill(String id, String title, Map<String, int> packs, int inDays, DateTime since) =>
        db.put(
          Col.refills,
          RefillPlan(
            id: id,
            userId: demoCustomerId,
            title: title,
            items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
            nextOn: _ago(-inDays),
            createdAt: since,
          ),
        );
    refill(
      'ref_amma',
      "Amma's monthly tablets",
      samplePrescriptions['sample:1']!.packs,
      3,
      _ago(41, 10),
    );
    refill(
      'ref_vitamins',
      'Vitamins for home',
      const {'multivitamin-30': 1, 'vitamin-d3-60k': 1},
      23,
      _ago(7, 20, 40),
    );
  }

  static const _regularDoses = {'rem_thyroid', 'rem_sugar', 'rem_vitamin', 'rem_pressure'};

  /// Ticks off the doses of [r] since [start] the way people do: most of them, not all.
  void _takeDoses(Reminder r, DateTime start) {
    // The last dose of today always stays open, so there is one to tick off at any hour.
    final lastToday = [
      for (final r in db.all(Col.reminders))
        if (_regularDoses.contains(r.id)) ...r.dosesOn(now),
    ].fold(start, (a, b) => a.isAfter(b) ? a : b);
    final settled = now.subtract(const Duration(minutes: 45));
    for (var day = _daysSince(start); day >= 0; day--) {
      for (final due in r.dosesOn(_ago(day))) {
        final luck = random.nextInt(100);
        final id = 'dose_${r.id}_${due.millisecondsSinceEpoch}';
        if (due.isBefore(start) || due.isAfter(settled) || due == lastToday || luck < 4) continue;
        if (db.find(Col.doses, id) != null) continue;
        db.put(
          Col.doses,
          DoseLog(
            id: id,
            userId: demoCustomerId,
            reminderId: r.id,
            dueAt: due,
            state: luck < 10 ? DoseState.skipped : DoseState.taken,
            at: _after(due, 0, 40),
          ),
        );
      }
    }
  }

  void _auditTrail() {
    final products = db.all(Col.products).toList();
    Product product(String id) => products.firstWhere((p) => p.id == id);
    final paracetamol = product('paracetamol-650'), ors = product('ors-orange');
    final lotion = product('moisturiser-lotion-200');

    final kiran = db.get(Col.users, demoOtherRiders[1]);
    _log(
      demoAdminId,
      'Approved an account',
      '${kiran.name}, ${kiran.role.label.toLowerCase()}',
      _ago(44, 12, 10),
      kiran.id,
    );
    _log(demoAdminId, 'Changed shop settings', '', _ago(20, 11));
    for (final c in db.all(Col.coupons).take(2)) {
      _log(demoAdminId, 'Created a coupon', c.code, c.startsAt.isBefore(now) ? c.startsAt : now);
    }
    _log(
      demoShopkeeperId,
      'Added stock',
      '60 × ${paracetamol.name}, batch ${_batchOf(paracetamol).batchNo}',
      _ago(9, 10, 30),
    );
    _log(
      demoShopkeeperId,
      'Changed a price',
      '${lotion.name}: ${lotion.price + Money.of(10)} to ${lotion.price}',
      _ago(6, 12, 45),
    );
    _log(
      demoShopkeeperId,
      'Corrected stock',
      '${ors.name}, batch ${_batchOf(ors).batchNo}: 82 to 80. Two sachets were torn',
      _ago(3, 9, 50),
    );
  }

  /// The drawer is counted every evening after [from]. Most of it goes to the bank in the morning
  /// when there is a lot in it.
  void _countDrawer(DateTime from) {
    final shopkeeper = db.get(Col.users, demoShopkeeperId).name;
    var alwaysFits = db.all(Col.dayCloses).isEmpty;
    for (var days = _days; days > 0; days--) {
      final at = _ago(days, 22, 55), closes = db.all(Col.dayCloses);
      if (!at.isAfter(from) || closes.any((c) => c.day == dayOf(at))) continue;
      final before = closes.lastOrNull?.counted ?? Money.of(4000);
      final bank = Money.of(before > Money.of(10000) ? (before.minor ~/ 100000 - 3) * 1000 : 0);
      final due = drawerSince(
        closes,
        shop: shop,
        orders: db.all(Col.orders),
        ledger: db.all(Col.ledger),
        now: at,
        until: at,
        opening: before - bank,
      );
      final isShort = alwaysFits && days <= 12 && due.sales.isPositive;
      if (isShort) alwaysFits = false;
      final close = due.copyWith(
        counted: Money.max(Money.zero, due.expected - Money.of(isShort ? 20 : 0)),
        note: isShort
            ? 'I think I gave somebody the wrong change'
            : bank.isPositive
            ? '$bank went to the bank in the morning'
            : '',
        byName: shopkeeper,
      );
      db.put(Col.dayCloses, close);
      _log(
        demoShopkeeperId,
        'Counted the drawer',
        ['${close.counted}. ${close.verdict}', if (close.note.isNotEmpty) close.note].join('. '),
        at,
        close.id,
      );
    }
  }

  /// The wholesaler forgot something last week, and brings it with the next box.
  void _supplies() {
    PurchaseLine line(String id, int qty, {int came = 0}) {
      final p = db.get(Col.products, id);
      return PurchaseLine(productId: id, name: p.name, pack: p.pack, qty: qty, came: came);
    }

    final shopkeeper = db.get(Col.users, demoShopkeeperId).name;
    final arrived = Purchase(
      id: _id('pur'),
      number: 'S-117',
      supplier: demoWholesaler,
      lines: [
        line('paracetamol-650-quillbark', 60, came: 60),
        line('ibuprofen-400', 40, came: 40),
        line('cold-relief-tablets-10', 30, came: 30),
        line('diaper-rash-cream-50', 12),
      ],
      createdAt: _ago(8, 18, 35),
      byName: shopkeeper,
      arrivedAt: _ago(7, 11, 5),
      arrivedBy: shopkeeper,
    );
    _log(
      demoShopkeeperId,
      'Unpacked new stock',
      '${arrived.number} from $demoWholesaler, 3 products, 130 packs. '
          'Not in the box: 12 × ${arrived.missing.single.name}',
      arrived.arrivedAt!,
      arrived.id,
    );
    final awaited = Purchase(
      id: _id('pur'),
      number: 'S-118',
      supplier: demoWholesaler,
      lines: [
        line('calcium-d3-500', 40),
        line('diaper-rash-cream-50', 12),
        line('insulin-30-70', 10),
      ],
      createdAt: _ago(1, 18, 20),
      byName: shopkeeper,
    );
    db
      ..put(Col.purchases, arrived)
      ..put(Col.purchases, awaited);
    db.counters['purchase'] = 118;
  }

  /// What is going on this minute. These go through the real engine on a clock set in the
  /// past, so every record is exactly what it would have written.
  void _live() {
    var clock = now;
    final engine = Engine(db: db, clock: () => clock, random: random, planner: demoPlanner);
    Object? run(num minutesAgo, String userId, String method, [Json args = const {}]) {
      clock = now.subtract(Duration(seconds: (minutesAgo * 60).round()));
      return engine.run(userId, method, args);
    }

    String idOf(Object? reply) => asJson(reply).str('id');

    String place(
      num minutesAgo,
      String userId,
      Map<String, int> packs, {
      PayMethod pay = PayMethod.upi,
      num? payWith,
      String? rx,
      String note = '',
      num tip = 0,
      bool byPhone = false,
    }) {
      final at = now.subtract(Duration(seconds: (minutesAgo * 60).round()));
      final home = db.all(Col.addresses).firstWhere((a) => a.userId == userId && a.isDefault);
      final draft = OrderDraft(
        items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
        addressId: home.id,
        slot: DeliverySlot(
          kind: SlotKind.express,
          start: at,
          end: at.add(const Duration(minutes: 30)),
        ),
        payMethod: pay,
        payWith: payWith == null ? null : Money.of(payWith),
        prescriptionId: rx,
        note: note,
        tip: Money.of(tip),
      );
      return idOf(
        byPhone
            ? run(minutesAgo, demoShopkeeperId, 'phoneOrder', {
                ...draft.toJson(),
                'customerId': userId,
              })
            : run(minutesAgo, userId, 'placeOrder', draft.toJson()),
      );
    }

    /// Accepts, ticks off [ticks] items (all when null) and seals the bag when all are in.
    void pack(String id, num accepted, num done, {int? ticks}) {
      if (db.get(Col.orders, id).status == OrderStatus.placed) {
        run(accepted, demoShopkeeperId, 'acceptOrder', {'id': id});
      }
      final lines = db.get(Col.orders, id).lines;
      final last = ticks ?? lines.length;
      for (final (i, l) in lines.take(last).indexed) {
        run(
          accepted - (accepted - done) * (i + 1) / (last + 1),
          demoShopkeeperId,
          'setLinePacked',
          {'id': id, 'productId': l.productId, 'packed': true},
        );
      }
      if (last == lines.length) run(done, demoShopkeeperId, 'packOrder', {'id': id});
    }

    /// Has [riderId] on the road, a [share] of the way there.
    void ride(String id, String riderId, num taken, num collected, double share) {
      run(taken, riderId, 'takeJob', {'id': id});
      run(collected, riderId, 'pickUp', {'id': id, 'code': db.get(Col.orders, id).pickupCode});
      final spot = pointAlong(db.get(Col.orders, id).path, share);
      run(0.1, riderId, 'moveRider', {'at': spot.at.toJson(), 'heading': spot.heading});
    }

    _tickets(run);
    _broughtBack(run);

    final cropped = samplePrescriptions['sample:3']!;
    final rejected = idOf(
      run(2 * 1440 + 65, demoCustomerId, 'addPrescription', {
        'patientName': 'Vihaan Rao',
        'photos': ['sample:3'],
        'doctorName': cropped.doctor,
      }),
    );
    run(2 * 1440 + 52, demoShopkeeperId, 'reviewPrescription', {
      'id': rejected,
      'approve': false,
      'note':
          'The date and the stamp at the bottom are cut off. '
          'Please take the photo again with the whole page in view.',
    });
    final fresh = samplePrescriptions['sample:2']!;
    run(38, demoCustomerId, 'addPrescription', {
      'patientName': 'Karthik Rao',
      'photos': ['sample:2'],
      'doctorName': fresh.doctor,
      'note': 'He saw the doctor this morning.',
    });

    // Nobody was home, so the insulin comes back, and it was out of the fridge for too long.
    final forThomas = idOf(
      run(72, 'usr_thomas', 'addPrescription', {
        'patientName': 'Thomas Mathew',
        'photos': [
          demoPaper(_menon, '90 days', const [
            ('Inj Human insulin 30/70', 'as shown at the clinic'),
          ]),
        ],
        'doctorName': _menon,
      }),
    );
    final toThomas = place(71, 'usr_thomas', const {
      'insulin-30-70': 1,
      'glucometer-strips-50': 1,
      'antiseptic-liquid-100': 1,
    }, rx: forThomas);
    run(69, demoShopkeeperId, 'reviewPrescription', {
      'id': forThomas,
      'approve': true,
      'doctorName': _menon,
      'doctorAddress': demoDoctors[_menon],
    });
    pack(toThomas, 68, 60);
    final pickup = db.get(Col.orders, toThomas).pickupCode;
    run(58, demoOtherRiders[0], 'takeJob', {'id': toThomas});
    run(51, demoOtherRiders[0], 'pickUp', {'id': toThomas, 'code': pickup});
    run(36, demoOtherRiders[0], 'arrive', {'id': toThomas});
    run(29, demoOtherRiders[0], 'failDelivery', {
      'id': toThomas,
      'reason': 'Nobody answered the door or the phone',
    });

    final toGurpreet = place(
      34,
      'usr_gurpreet',
      const {'antacid-gel-170': 1, 'paracetamol-650': 1},
      pay: PayMethod.cash,
      tip: 20,
    );
    pack(toGurpreet, 32, 26);
    ride(toGurpreet, demoOtherRiders[0], 25, 14, 0.5);

    final toAnanya = place(
      27,
      demoCustomerId,
      const {'cough-syrup-100': 1, 'vitamin-c-500': 1, 'ors-orange': 4},
      note: 'Please ring the bell once. My son is asleep.',
      tip: 20,
    );
    pack(toAnanya, 25, 17);
    ride(toAnanya, demoOtherRiders[1], 19, 6, 0.25);
    final chat = idOf(run(16, demoCustomerId, 'orderChat', {'id': toAnanya}));
    void say(num minutesAgo, String userId, String text) {
      run(minutesAgo, userId, 'readThread', {'id': chat});
      run(minutesAgo, userId, 'sendMessage', {'id': chat, 'text': text});
    }

    say(16, demoCustomerId, 'Hello, could you add a measuring cup for the syrup?');
    say(15, demoShopkeeperId, 'Of course. There is one inside the box, and I have added a spare.');
    say(14, demoCustomerId, 'Thank you.');
    say(5, demoOtherRiders[1], 'I have your order and I am on my way. I will ring just once.');

    // She rang the shop for this one.
    final waiting = place(
      17,
      'usr_meenakshi',
      const {'paracetamol-650': 2, 'ors-orange': 4, 'digital-thermometer': 1},
      pay: PayMethod.cash,
      byPhone: true,
      payWith: 500,
    );
    pack(waiting, 15, 6);

    final halfPacked = place(
      12,
      'usr_lalitha',
      const {'amlodipine-5': 2, 'atorvastatin-10': 2, 'glucometer-strips-50': 1, 'eye-drops-10': 1},
      rx: _rxOf['usr_lalitha'],
      note: 'Please use the ramp at the side entrance.',
    );
    pack(halfPacked, 7, 1, ticks: 2);

    final rx = idOf(
      run(5, 'usr_pooja', 'addPrescription', {
        'patientName': 'Pooja Patil',
        'photos': ['sample:2'],
        'doctorName': fresh.doctor,
      }),
    );
    place(4, 'usr_pooja', fresh.packs, rx: rx, note: demoOrderNotes[1]);
    place(
      1.5,
      'usr_rohan',
      const {'bandage-roll': 2, 'antiseptic-liquid-100': 1},
      pay: PayMethod.cash,
      payWith: 500,
    );
  }

  /// Somebody brought back a pack they did not need, a few days after they bought it. [run] runs a
  /// command as if it were so many minutes ago.
  void _broughtBack(
    Object? Function(num minutesAgo, String userId, String method, [Json args]) run,
  ) {
    final at = _ago(1, 17, 20);
    bool isSealed(OrderLine l) => !l.needsRx && !l.cold;
    final sale = db
        .all(Col.orders)
        .lastWhere(
          (o) =>
              o.isCounter &&
              o.lines.length > 1 &&
              o.lines.any(isSealed) &&
              at.difference(o.createdAt).inDays >= 2,
        );
    final items = [CartItem(productId: sale.lines.firstWhere(isSealed).productId, qty: 1)];
    run(now.difference(at).inSeconds / 60, demoShopkeeperId, 'refundOrder', {
      'id': sale.id,
      'amount': refundFor(sale, items, shop: shop).minor,
      'how': RefundWay.cash.name,
      'items': [for (final i in items) i.toJson()],
      'restock': true,
      'reason': 'Bought one too many, still sealed',
    });
  }

  /// Questions that people asked support and the pharmacist, some of them still open. [run] runs a
  /// command as if it were so many minutes ago.
  void _tickets(Object? Function(num minutesAgo, String userId, String method, [Json args]) run) {
    const day = 1440;
    // Counted back from now, but never at an hour when nobody would be answering.
    num eveningAgo(int days, int hour, int minute) =>
        now.difference(_ago(days, hour, minute)).inSeconds / 60;

    String open(
      num minutesAgo,
      String userId,
      String topic,
      String subject,
      String text, {
      String? orderId,
      String? productId,
    }) => asJson(
      run(minutesAgo, userId, 'openTicket', {
        'subject': subject,
        'topic': topic,
        'text': text,
        'orderId': ?orderId,
        'productId': ?productId,
      }),
    ).str('id');
    void say(num minutesAgo, String userId, String id, String text, {String? productId}) {
      run(minutesAgo, userId, 'readThread', {'id': id});
      run(minutesAgo, userId, 'sendMessage', {'id': id, 'text': text, 'productId': ?productId});
    }

    Order lastOf(String userId, bool Function(Order) test) =>
        db.all(Col.orders).lastWhere((o) => o.customer.id == userId && test(o));

    // The one the main customer sees: settled within the hour, with a refund to show for it.
    final short = lastOf(
      demoCustomerId,
      (o) =>
          o.status == OrderStatus.delivered && o.lines.any((l) => l.productId == 'vitamin-c-500'),
    );
    final strip = short.lineOf('vitamin-c-500')!;
    final items = [CartItem(productId: strip.productId, qty: 1)];
    final price = refundFor(short, items, shop: shop);
    final mine = open(
      eveningAgo(4, 18, 40),
      demoCustomerId,
      'Order',
      'One strip is missing',
      'I ordered two strips of ${strip.name} and got one. Everything else is fine.',
      orderId: short.id,
    );
    say(
      eveningAgo(4, 18, 46),
      demoSupportId,
      mine,
      'I am sorry about that. Let me check with the shop.',
    );
    run(eveningAgo(4, 18, 58), demoSupportId, 'refundOrder', {
      'id': short.id,
      'amount': price.minor,
      'items': [for (final i in items) i.toJson()],
      'reason': 'One strip of ${strip.name} was missing',
    });
    say(
      eveningAgo(4, 18, 59),
      demoSupportId,
      mine,
      'You are right, one strip was still on the counter. '
      'I have put $price in your wallet.',
    );
    say(eveningAgo(4, 19, 5), demoCustomerId, mine, 'I can see it. Thank you for the quick help.');
    run(eveningAgo(4, 19, 10), demoSupportId, 'updateTicket', {'id': mine, 'status': 'resolved'});

    // What the pharmacist answers: with a product, or with a call.
    final crocin = open(
      eveningAgo(6, 17, 20),
      demoCustomerId,
      pharmacistTopic,
      'crocin',
      'Do you have crocin?',
    );
    say(
      eveningAgo(6, 17, 24),
      demoShopkeeperId,
      crocin,
      'Yes. Crocin has paracetamol in it, and this is ours.',
      productId: 'paracetamol-650',
    );
    say(eveningAgo(6, 17, 25), demoCustomerId, crocin, 'Thank you, I will take that one.');
    final done = {'id': crocin, 'status': TicketStatus.resolved.name};
    run(eveningAgo(6, 17, 31), demoShopkeeperId, 'updateTicket', done);
    final tablets = db.get(Col.products, 'paracetamol-650');
    open(
      11,
      'usr_meenakshi',
      pharmacistTopic,
      tablets.name,
      'I have a question about ${tablets.name} (${tablets.maker}). My husband takes tablets for his '
          'blood pressure. Can he take this as well?',
      productId: tablets.id,
    );

    String ask(num minutesAgo, String userId, String subject) {
      final q = demoQuestions.firstWhere((q) => q.subject == subject);
      return open(minutesAgo, userId, q.topic, q.subject, q.text);
    }

    final invoice = ask(day + 200, 'usr_vikram', 'Bill with my shop name');
    say(
      day + 170,
      demoSupportId,
      invoice,
      'Yes. Please send me the exact name and I will ask the shop to print it on your next bill.',
    );

    final credit = ask(190, 'usr_sunita', 'Credit not showing');
    say(
      150,
      demoSupportId,
      credit,
      'I can see it on your account. Please open Wallet once and tell me what it shows.',
    );
    say(
      26,
      'usr_sunita',
      credit,
      demoQuestions.firstWhere((q) => q.subject == 'Credit not showing').then,
    );

    final wrong = open(
      48,
      'usr_harish',
      'Order',
      'Wrong item in my bag',
      'I ordered zinc tablets and got vitamin C instead. The bag is still sealed.',
      orderId: lastOf('usr_harish', (o) => o.status == OrderStatus.delivered).id,
    );
    run(46, demoSupportId, 'updateTicket', {'id': wrong, 'priority': 'high'});

    open(
      13,
      demoOtherRiders[0],
      'Delivery',
      'Gate closed on 80 Feet Road',
      'The main gate at Silver Oak Heights is shut after ten. Please note the side gate.',
    );
  }

  /// Marks old news as read, and adds what people would have heard about the history.
  void _notices() {
    // People have seen anything old, the shopkeeper has opened every order he accepted, and
    // the main rider has looked at the offers that went to somebody else.
    final old = now.subtract(const Duration(minutes: 90));
    final missed = now.subtract(const Duration(minutes: 16));
    final opened = {
      for (final o in db.all(Col.orders))
        if (o.status != OrderStatus.placed) Paths.shopOrder(o.id),
    };
    for (final n in db.all(Col.notices).toList()) {
      final seen =
          n.at.isBefore(old) ||
          opened.contains(n.route) ||
          (n.userId == demoRiderId && n.at.isBefore(missed));
      if (seen) db.put(Col.notices, n.copyWith(read: true));
    }

    for (final id in demoApplicants) {
      final u = db.get(Col.users, id);
      _notice(
        demoAdminId,
        NoticeKind.account,
        'New ${u.role.label.toLowerCase()} to approve',
        u.createdAt,
        body: u.name,
        route: Paths.adminPerson(id),
      );
    }

    final last = db
        .all(Col.orders)
        .lastWhere((o) => o.customer.id == demoCustomerId && o.status == OrderStatus.delivered);
    _notice(
      demoCustomerId,
      NoticeKind.order,
      '${last.number} was delivered',
      last.timeOf(OrderStatus.delivered)!,
      body: 'How did we do? Tap to rate it.',
      route: Paths.customerOrder(last.id),
    );
    final sugar = db.get(Col.reminders, 'rem_sugar');
    _notice(
      demoCustomerId,
      NoticeKind.reminder,
      '${sugar.medicine} is running out',
      _after(_ago(1, 20, 30), 1, 20),
      body: '${sugar.stockLeft} left at home. Order a refill now.',
      route: Paths.product(sugar.productId!),
    );

    final low = db.all(Col.products).where((p) => p.active && p.stockOn(now) <= p.lowAt).take(2);
    for (final (i, p) in low.indexed) {
      final stock = p.stockOn(now);
      _notice(
        demoShopkeeperId,
        NoticeKind.stock,
        '${p.name} is running low',
        _ago(1, 18 + i, 12),
        body: '$stock left on the shelf.',
        route: Paths.shopProduct(p.id),
      );
    }

    for (final e in db.all(Col.ledger).where((e) => e.userId == demoRiderId && e.orderId == null)) {
      if (e.at.isBefore(_ago(8))) continue;
      final amount = Money(-e.amount);
      _notice(
        demoRiderId,
        NoticeKind.wallet,
        e.kind == LedgerKind.cash ? '$amount cash received by the shop' : 'You were paid $amount',
        e.at,
        route: Paths.riderEarnings,
        read: true,
      );
    }
  }
}
