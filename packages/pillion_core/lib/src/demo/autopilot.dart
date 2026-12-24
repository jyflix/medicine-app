import 'dart:async';
import 'dart:math';

import '../api.dart';
import '../db.dart';
import '../engine/engine.dart';
import '../enums.dart';
import '../fault.dart';
import '../geo.dart';
import '../json.dart';
import '../models/orders.dart';
import '../models/people.dart';
import '../models/talk.dart';
import '../money.dart';
import '../rules.dart';
import '../seed/demo_people.dart';

/// Plays everybody except the person holding the phone, so one phone shows the whole flow.
///
/// Signed in as a customer, the shop packs your order and a rider brings it. Signed in as
/// the shopkeeper, customers order and riders collect. Everyone it plays acts through
/// [Engine.run], under the same rules as a real person.
final class DemoAutopilot {
  DemoAutopilot(this._engine, {required this._playing, Random? random})
    : _random = random ?? Random();

  final Engine _engine;
  final Role? Function() _playing;
  final Random _random;
  Timer? _timer;

  /// Freezes everyone where they are. They carry on from there afterwards.
  bool paused = false;

  bool get running => _timer != null;

  void start() => _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => step());

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// The role the person has now, and since when.
  Role? _role;
  late DateTime _since;
  DateTime? _last;

  /// Seconds of play so far. Time spent paused or in the background is left out, so riders
  /// do not jump and work does not pile up.
  double _t = 0;
  double _passed = 0;

  /// When each thing that is about to happen is due, and when it last still made sense.
  final _waits = <String, ({double due, double asked})>{};
  final _trips = <String, _Trip>{};

  /// Whether the first order or question since the role changed has come in yet.
  final _started = <String>{};

  /// Delivered orders whose customer has decided whether to rate them.
  final _ratedOrNot = <String>{};

  /// People nobody signs in as from the welcome screen.
  static final _extras = {...demoNeighbours, ...demoOtherRiders};

  Db get _db => _engine.db;

  /// One second of everybody's work. The timer calls this. Tests call it themselves after
  /// moving the engine's clock on.
  void step() {
    if (paused) return;
    final role = _playing();
    final now = _engine.now;
    if (role != _role) _handOverTo(role, now);
    if (role == null || !_db.hasShop) return;

    _passed = (now.difference(_last ?? now).inMilliseconds / 1000).clamp(0.0, 2.0);
    _last = now;
    _t += _passed;
    _waits.removeWhere((_, w) => w.asked < _t - 5);

    final open = <Order>[], unrated = <Order>[];
    for (final o in _db.all(Col.orders)) {
      if (o.isCounter) continue;
      if (o.status.isOpen) {
        open.add(o);
      } else if (o.status == OrderStatus.delivered &&
          o.rating == null &&
          !o.updatedAt.isBefore(_since)) {
        unrated.add(o);
      }
    }
    if (role != Role.shopkeeper) _runShop(open);
    if (role != Role.rider) _runRiders(open);
    if (role != Role.customer) _runCustomers(open, unrated);
    if (role != Role.admin) _letInNewcomers();
    if (role == Role.support) _bringQuestions();
    _answerPerson();
    if (_after('tidy', 60, 60)) _tidyUp();
  }

  void _handOverTo(Role? role, DateTime now) {
    _role = role;
    _since = now;
    _last = null;
    _waits.clear();
    _trips.clear();
    _started.clear();
    _ratedOrNot.clear();
  }

  // ── Small tools ───────────────────────────────────────────────────────────

  /// True once, a random time between [from] and [to] seconds after it was first asked.
  /// A wait that nobody asks about for a while is forgotten.
  bool _after(String what, num from, num to) {
    final due = _waits[what]?.due ?? _t + from + _random.nextDouble() * (to - from);
    if (_t >= due) {
      _waits.remove(what);
      return true;
    }
    _waits[what] = (due: due, asked: _t);
    return false;
  }

  /// Runs a command as [userId] and returns the reply, or null when the answer was no:
  /// somebody else may have acted first. Never acts for the role the person is playing.
  Object? _do(String? userId, String method, Json args) {
    final user = _db.find(Col.users, userId);
    if (user == null || user.role == _role) return null;
    try {
      return _engine.run(user.id, method, args) ?? true;
    } on AppFault {
      return null;
    }
  }

  T? _any<T>(List<T> from) => from.isEmpty ? null : from[_random.nextInt(from.length)];

  /// Someone who can work as [role], preferably the demo account.
  String? _someone(Role role, String first) {
    final staff = _db.all(Col.users).where((u) => u.role == role && u.isActive);
    return (staff.where((u) => u.id == first).firstOrNull ?? staff.firstOrNull)?.id;
  }

  /// Whether the person did something, rather than somebody played for them. They may have
  /// signed in as one of the extras, so whatever happens in their own role counts too.
  bool _byPerson(String userId, DateTime at) => !_extras.contains(userId) || !at.isBefore(_since);

  /// While the person shops, the neighbours' bags wait at the counter, so that there is
  /// something left to do when they sign in as the shopkeeper next.
  bool _isOnHold(Order o) => _role == Role.customer && !_byPerson(o.customer.id, o.createdAt);

  /// Whether a scheduled order is still more than [minutes] away from its time slot.
  bool _isTooEarly(Order o, int minutes) =>
      o.isScheduled && _engine.now.isBefore(o.slot!.start.subtract(Duration(minutes: minutes)));

  /// What the shop can sell of [packs] right now.
  Map<String, int> _sellable(Map<String, int> packs, {bool onPrescription = false}) => {
    for (final MapEntry(key: id, value: qty) in packs.entries)
      if (_db.find(Col.products, id) case final p?
          when p.active && (onPrescription || !p.needsRx) && p.stockOn(_engine.now) >= qty)
        id: min(qty, p.maxPerOrder),
  };

  static List<Json> _basket(Map<String, int> packs) => [
    for (final e in packs.entries) CartItem(productId: e.key, qty: e.value).toJson(),
  ];

  // ── The shop ──────────────────────────────────────────────────────────────

  void _runShop(List<Order> open) {
    final shop = _someone(Role.shopkeeper, demoShopkeeperId);
    if (shop == null) return;
    if (_role == Role.rider) {
      _keepJobsOnOffer(shop, open);
    } else {
      for (final o in open) {
        if (o.status == OrderStatus.placed && !_isOnHold(o)) _accept(shop, o);
      }
    }
    for (final o in open) {
      if (o.status != OrderStatus.accepted || _isOnHold(o) || _isTooEarly(o, 60)) continue;
      // With the person riding, bags are only packed once they have taken the job.
      if (_role == Role.rider && o.rider == null) continue;
      _pack(shop, o);
      break; // One bag at a time.
    }
    if (_role == Role.customer) {
      final waiting = _db.all(Col.prescriptions).where((p) => p.status == RxStatus.pending);
      final needed = {for (final o in open) o.prescriptionId};
      for (final rx in waiting.toList()) {
        if (needed.contains(rx.id) || !_byPerson(rx.userId, rx.createdAt)) continue;
        if (_after('read ${rx.id}', 12, 20)) _approve(shop, rx);
      }
    }
  }

  /// Slower when the person only looks on.
  bool _afterWork(String what, num from, num to) {
    final pace = _role == Role.admin || _role == Role.support ? 2.5 : 1;
    return _after(what, from * pace, to * pace);
  }

  void _accept(String shop, Order o) {
    final rx = _db.find(Col.prescriptions, o.prescriptionId);
    if (!o.needsRx || rx?.status == RxStatus.approved) {
      if (_afterWork('accept ${o.id}', 2, 5)) _do(shop, 'acceptOrder', {'id': o.id});
    } else if (rx?.status == RxStatus.pending) {
      if (_afterWork('check ${o.id}', 3, 6)) _approve(shop, rx!);
    } else if (_afterWork('refuse ${o.id}', 8, 14)) {
      _do(shop, 'cancelOrder', {
        'id': o.id,
        'reason': 'We could not accept the prescription. Please add a new one and order again.',
      });
    }
  }

  void _approve(String shop, Prescription rx) {
    final sample = samplePrescriptions[rx.photos.firstOrNull];
    _do(shop, 'reviewPrescription', {
      'id': rx.id,
      'approve': true,
      'note': sample == null
          ? 'Accepted. The demo pharmacist accepts every photo.'
          : 'Checked. Everything on it is clear.',
      'suggested': _basket(_sellable(sample?.packs ?? const {}, onPrescription: true)),
    });
  }

  /// Ticks off one item at a time, then seals the bag.
  void _pack(String shop, Order o) {
    final next = o.lines.where((l) => !l.packed).firstOrNull;
    if (next == null) {
      if (_afterWork('seal ${o.id}', 1, 3)) _do(shop, 'packOrder', {'id': o.id});
    } else if (_afterWork('tick ${o.id}', 0.5, 2)) {
      _do(shop, 'setLinePacked', {'id': o.id, 'productId': next.productId, 'packed': true});
    }
  }

  /// Gives a rider one or two jobs to choose from. Passing on one brings another.
  void _keepJobsOnOffer(String shop, List<Order> open) {
    for (final o in open) {
      if (o.status == OrderStatus.packed && o.rider != null) {
        final code = o.pickupCode ?? '';
        _tell(shop, o, 'It is ready at the counter. The pickup code is $code.', code);
      }
      final unwanted = o.isOpenJob && o.declinedBy.isNotEmpty;
      if (unwanted && demoNeighbours.contains(o.customer.id) && _after('drop ${o.id}', 90, 120)) {
        _do(shop, 'cancelOrder', {
          'id': o.id,
          'reason': 'The customer will collect it from the shop instead.',
        });
      }
    }

    final offers = open.where((o) => o.isOpenJob && o.declinedBy.isEmpty).length;
    final timeForMore = switch (offers) {
      0 => _after('first job', 2, 5),
      1 => _after('second job', 20, 40),
      _ => false,
    };
    if (!timeForMore) return;
    RxStatus? rxOf(Order o) => _db.find(Col.prescriptions, o.prescriptionId)?.status;
    bool canAccept(Order o) =>
        !o.needsRx || rxOf(o) == RxStatus.approved || rxOf(o) == RxStatus.pending;
    final next =
        open
            .where((o) => o.status == OrderStatus.placed && canAccept(o) && !_isTooEarly(o, 60))
            .firstOrNull ??
        _placeNeighbourOrder(open);
    if (next == null) return;
    if (rxOf(next) == RxStatus.pending) {
      _approve(shop, _db.get(Col.prescriptions, next.prescriptionId!));
    }
    _do(shop, 'acceptOrder', {'id': next.id});
  }

  // ── Riders ────────────────────────────────────────────────────────────────

  void _runRiders(List<Order> open) {
    final riders = [
      for (final u in _db.all(Col.users))
        if (u.role == Role.rider && u.isActive) u,
    ];
    final (soon, late) = _role == Role.customer ? (2, 4) : (5, 9);
    for (final o in open) {
      if (o.status != OrderStatus.packed || o.rider != null) continue;
      if (_isOnHold(o) || _isTooEarly(o, 2) || !_after('take ${o.id}', soon, late)) continue;
      _do(_freeRider(riders, open), 'takeJob', {'id': o.id});
    }
    for (final r in riders) {
      final jobs = [
        for (final o in open)
          if (o.rider?.id == r.id) o,
      ];
      if (jobs.isNotEmpty || (r.rider?.online ?? false)) {
        _drive(r, jobs);
      } else if (demoOtherRiders.contains(r.id) && _after('online ${r.id}', 4, 8)) {
        _do(r.id, 'setOnline', {'online': true});
      }
    }
  }

  /// Who takes the next job: the second rider if possible. The main rider is kept free for
  /// the person to play, unless a customer would be left waiting.
  String? _freeRider(List<AppUser> riders, List<Order> open) {
    final online = {
      for (final r in riders)
        if (r.rider?.online ?? false) r.id,
    };
    bool can(String id, int atMost) =>
        online.contains(id) &&
        open.where((o) => o.rider?.id == id && !_isOnHold(o)).length <= atMost;
    final others = {...demoOtherRiders, ...online}..remove(demoRiderId);
    final main = can(demoRiderId, 0) ? demoRiderId : null;
    return others.where((id) => can(id, 0)).firstOrNull ??
        (_role == Role.customer ? main : null) ??
        others.where((id) => can(id, 1)).firstOrNull ??
        main;
  }

  /// Moves one rider on: to the door, through the handover, and back for the next bag.
  void _drive(AppUser r, List<Order> jobs) {
    final bag = jobs.where((o) => o.status.index >= OrderStatus.pickedUp.index).firstOrNull;
    if (bag != null) {
      bag.status == OrderStatus.arrived ? _atTheDoor(r, bag) : _onTheRoad(r, bag);
      return;
    }
    final shop = _db.shop.at;
    if (r.rider?.at case final at? when at.kmTo(shop) > 0.15) {
      if (_role == Role.customer) {
        // Customers cannot see a rider without a bag, so there is no ride to show.
        _do(r.id, 'moveRider', {'at': shop.toJson()});
      } else {
        _move(r, 'back ${r.id}', () => demoPlanner(shop, at).reversed.toList(), 20, 30);
      }
      return;
    }
    final next = jobs
        .where((o) => o.status == OrderStatus.packed && !_isOnHold(o) && !_isTooEarly(o, 2))
        .firstOrNull;
    if (next == null) return;
    final (soon, late) = _role == Role.customer ? (4, 7) : (6, 10);
    if (_after('collect ${next.id}', soon, late)) {
      _do(r.id, 'pickUp', {'id': next.id, 'code': next.pickupCode});
    }
  }

  void _onTheRoad(AppUser r, Order o) {
    if (_isOnHold(o)) {
      // A neighbour's bag that was already on the road frees its rider out of sight.
      if (_after('hurry ${o.id}', 2, 4)) _do(r.id, 'arrive', {'id': o.id});
      return;
    }
    final road = _roadOf(o);
    final rest = _restOf(road, o.riderAt ?? road.first);
    final share = (pathKm(rest) / max(pathKm(road), 0.01)).clamp(0.1, 1.5);
    if (_move(r, o.id, () => rest, 60 * share, 90 * share)) _do(r.id, 'arrive', {'id': o.id});
  }

  /// Rides on for one step and says whether that was the last. The whole [road] takes
  /// between [from] and [to] seconds, however long it is.
  bool _move(AppUser r, String trip, List<GeoPoint> Function() road, num from, num to) {
    final t = _trips[trip] ??= _Trip(road(), from + _random.nextDouble() * (to - from));
    t.done = min(1, t.done + _passed / t.seconds);
    final spot = pointAlong(t.road, t.done);
    _do(r.id, 'moveRider', {'at': spot.at.toJson(), 'heading': spot.heading});
    if (t.done < 1) return false;
    _trips.remove(trip);
    return true;
  }

  /// The customer has the code and the rider has to ask for it, so the rider waits until
  /// the customer has had time to find it. Reading it out in the chat works too.
  void _atTheDoor(AppUser r, Order o) {
    final code = o.deliveryCode ?? '';
    final since = o.timeOf(OrderStatus.arrived) ?? o.updatedAt;
    final chat = _chatOf(o);
    final told =
        chat?.messages.any(
          (m) => m.senderId == o.customer.id && !m.at.isBefore(since) && m.text.contains(code),
        ) ??
        false;
    if (told) {
      if (!_after('told ${o.id}', 1, 3)) return;
      _do(r.id, 'sendMessage', {'id': chat!.id, 'text': 'Thank you. Here is your bag.'});
    } else {
      final (soon, late) = _isOnHold(o)
          ? (1, 2)
          : _role == Role.customer
          ? (25, 35)
          : (5, 10);
      if (!_after('door ${o.id}', soon, late)) return;
    }
    _do(r.id, 'deliver', {'id': o.id, 'code': code});
  }

  List<GeoPoint> _roadOf(Order o) =>
      o.path.length > 1 ? o.path : [_db.shop.at, o.address?.at ?? _db.shop.at];

  /// What is left of [road] for someone who is at [at], on or near it.
  static List<GeoPoint> _restOf(List<GeoPoint> road, GeoPoint at) {
    var next = 1, best = double.infinity;
    for (var i = 1; i < road.length; i++) {
      final a = road[i - 1], b = road[i];
      final detour = a.kmTo(at) + at.kmTo(b) - a.kmTo(b);
      if (detour < best - 1e-6) (next, best) = (i, detour);
    }
    return [at, ...road.skip(next)];
  }

  // ── Customers ─────────────────────────────────────────────────────────────

  void _runCustomers(List<Order> open, List<Order> unrated) {
    final waiting = open.where((o) => o.status == OrderStatus.placed).length;
    final timeToOrder = switch (_role) {
      Role.shopkeeper => waiting < 4 && _firstThen('order', (5, 9), (40, 90)),
      // Riders get theirs through [_keepJobsOnOffer].
      Role.rider => false,
      _ => open.length < 6 && _firstThen('order', (8, 15), (60, 120)),
    };
    if (timeToOrder) _placeNeighbourOrder(open);
    if (_role == Role.admin && _after('walk in', 150, 300)) _sellAtCounter();

    for (final o in open) {
      if (o.status == OrderStatus.arrived && _role == Role.rider) {
        final code = o.deliveryCode ?? '';
        _tell(o.customer.id, o, 'Coming to the door. My code is $code.', code);
      }
      final refused =
          o.status == OrderStatus.placed &&
          _db.find(Col.prescriptions, o.prescriptionId)?.status == RxStatus.rejected;
      if (refused && demoNeighbours.contains(o.customer.id) && _after('sorry ${o.id}', 15, 25)) {
        _do(o.customer.id, 'cancelOrder', {
          'id': o.id,
          'reason': 'I will ask the doctor for a new prescription first.',
        });
      }
    }
    for (final o in unrated) {
      if (!demoNeighbours.contains(o.customer.id) || _ratedOrNot.contains(o.id)) continue;
      if (!_after('rate ${o.id}', 8, 20)) continue;
      _ratedOrNot.add(o.id);
      if (_random.nextInt(4) == 0) continue;
      final stars = _any(const [5, 5, 5, 4, 4, 3])!;
      _do(o.customer.id, 'rateOrder', {
        'id': o.id,
        'shopStars': stars,
        'riderStars': min(5, stars + _random.nextInt(2)),
        'comment': _random.nextBool() ? _any(demoComments[stars]!) : '',
      });
    }
  }

  /// Like [_after], with a different wait the first time since the role changed.
  bool _firstThen(String what, (num, num) first, (num, num) then) {
    final (from, to) = _started.contains(what) ? then : first;
    if (!_after(what, from, to)) return false;
    _started.add(what);
    return true;
  }

  /// Has a neighbour with nothing on the way buy something. Some have a prescription, and
  /// some of those still need it checked.
  Order? _placeNeighbourOrder(List<Order> open) {
    final now = _engine.now;
    if (!_db.shop.openOn(now)) return null;
    final busy = {for (final o in open) o.customer.id};
    final home = _any([
      for (final a in _db.all(Col.addresses))
        if (a.isDefault && demoNeighbours.contains(a.userId) && !busy.contains(a.userId)) a,
    ]);
    if (home == null) return null;

    var packs = const <String, int>{};
    String? rxId;
    final luck = _random.nextInt(100);
    if (luck < 25) {
      final rx = _any([
        for (final p in _db.all(Col.prescriptions))
          if (p.userId == home.userId && p.status == RxStatus.approved && p.usableOn(now)) p,
      ]);
      rxId = rx?.id;
      packs = _sellable({
        for (final i in rx?.suggested ?? const <CartItem>[]) i.productId: i.qty,
      }, onPrescription: true);
    } else if (luck < 42) {
      final sample = _any(samplePrescriptions.entries.toList())!;
      packs = _sellable(sample.value.packs, onPrescription: true);
      final added = packs.isEmpty
          ? null
          : _do(home.userId, 'addPrescription', {
              'patientName': home.recipient,
              'doctorName': sample.value.doctor,
              'photos': [sample.key],
            });
      if (added == null) return null;
      rxId = asJson(added).str('id');
    }
    if (packs.isEmpty) {
      packs =
          _any([
            for (final b in demoBaskets)
              if (_sellable(b) case final all when all.length == b.length) all,
          ]) ??
          const {};
    }
    final reply = _do(home.userId, 'placeOrder', {
      ...OrderDraft(
        items: const [],
        addressId: home.id,
        slot: DeliverySlot(
          kind: SlotKind.express,
          start: now,
          end: now.add(const Duration(minutes: 40)),
        ),
        payMethod: _any(_doorPay)!,
        prescriptionId: rxId,
        note: _random.nextInt(4) == 0 ? _any(demoOrderNotes)! : '',
        tip: Money.of(_random.nextInt(5) == 0 ? 20 : 0),
      ).toJson(),
      'items': _basket(packs),
    });
    return reply == null ? null : Order.fromJson(asJson(reply));
  }

  static const _doorPay = [
    PayMethod.upi,
    PayMethod.upi,
    PayMethod.cash,
    PayMethod.cash,
    PayMethod.card,
  ];

  void _sellAtCounter() {
    final packs = _sellable(_any(demoBaskets)!);
    if (packs.isEmpty) return;
    _do(_someone(Role.shopkeeper, demoShopkeeperId), 'counterSale', {
      'items': _basket(packs),
      'method': _any(_doorPay)!.name,
    });
  }

  // ── Accounts ──────────────────────────────────────────────────────────────

  /// Approves people who signed up on this phone. The applicants in the sample data are left
  /// for the person to look at as an admin.
  void _letInNewcomers() {
    for (final u in _db.all(Col.users).toList()) {
      if (u.status != UserStatus.pending || demoApplicants.contains(u.id)) continue;
      if (!_after('approve ${u.id}', 10, 16)) continue;
      _do(_someone(Role.admin, demoAdminId), 'setUserStatus', {
        'id': u.id,
        'status': UserStatus.active.name,
      });
    }
  }

  /// Nobody reads the extras' notices, so they must not grow for ever.
  void _tidyUp() {
    final count = <String, int>{};
    for (final n in _db.all(Col.notices)) {
      if (_extras.contains(n.userId)) count.update(n.userId, (c) => c + 1, ifAbsent: () => 1);
    }
    count.forEach((userId, n) {
      if (n > 30) _do(userId, 'clearNotices', const {});
    });
  }

  // ── Conversations ─────────────────────────────────────────────────────────

  ChatThread? _chatOf(Order o) => _db
      .all(Col.threads)
      .where((t) => t.kind == ThreadKind.order && t.orderId == o.id)
      .firstOrNull;

  /// Tells the rider a [code] in the order's chat, once.
  void _tell(String userId, Order o, String text, String code) {
    final known = _chatOf(o)?.messages.any((m) => m.text.contains(code)) ?? false;
    if (known || !_after('tell ${o.id} $code', 2, 5)) return;
    final chat = _do(userId, 'orderChat', {'id': o.id});
    if (chat == null) return;
    _do(userId, 'sendMessage', {'id': asJson(chat).str('id'), 'text': text});
  }

  /// Keeps a support agent busy: people they answered come back, and new questions arrive.
  void _bringQuestions() {
    final tickets = [
      for (final t in _db.all(Col.threads))
        if (t.kind == ThreadKind.support && t.status != TicketStatus.resolved) t,
    ];
    final answered = tickets
        .where((t) => t.status == TicketStatus.waiting && t.last?.senderId != t.customerId)
        .firstOrNull;
    if (answered != null && _after('come back', 60, 150)) {
      _reply(_db.find(Col.users, answered.customerId), answered);
    }
    if (tickets.length >= 5 || !_firstThen('question', (45, 90), (120, 240))) return;
    final q = _any([
      for (final q in demoQuestions)
        if (!_db.all(Col.threads).any((t) => t.subject == q.subject)) q,
    ]);
    final asking = _any([
      for (final id in demoNeighbours)
        if (!tickets.any((t) => t.customerId == id)) id,
    ]);
    if (q == null) return;
    _do(asking, 'openTicket', {'subject': q.subject, 'topic': q.topic, 'text': q.text});
  }

  /// Answers whatever the person wrote, as whoever they were writing to.
  void _answerPerson() {
    // Long enough to pick up a message that was sent just before the app was closed.
    final recent = _since.subtract(const Duration(minutes: 5));
    for (final t in _db.all(Col.threads).toList()) {
      final last = t.last;
      if (last == null || last.senderRole != _role || last.at.isBefore(recent)) continue;
      if (!_byPerson(last.senderId, last.at)) continue;
      // The last word on a solved ticket needs no answer.
      if (t.status == TicketStatus.resolved && last.senderId != t.customerId) continue;
      final who = _listenerIn(t, last);
      if (who == null || !who.isActive || who.role == _role) continue;
      final (soon, late) = _role == Role.support ? (8, 20) : (4, 9);
      if (_after('answer ${last.id}', soon, late)) _reply(who, t);
    }
  }

  AppUser? _listenerIn(ChatThread t, ChatMessage last) {
    AppUser? user(String? id) => _db.find(Col.users, id);
    if (t.kind == ThreadKind.support) {
      if (last.senderId != t.customerId) return user(t.customerId);
      final agent = user(t.agentId);
      return agent?.isActive ?? false ? agent : user(_someone(Role.support, demoSupportId));
    }
    final o = _db.find(Col.orders, t.orderId);
    if (o == null) return null;
    final onTheRoad = o.status == OrderStatus.pickedUp || o.status == OrderStatus.arrived;
    final shop = user(_someone(Role.shopkeeper, demoShopkeeperId));
    return switch (last.senderRole) {
      Role.customer => onTheRoad ? user(o.rider?.id) : shop,
      Role.rider => onTheRoad ? user(o.customer.id) : shop,
      _ => user(o.customer.id),
    };
  }

  void _reply(AppUser? who, ChatThread t) {
    final last = t.last;
    if (who == null || last == null) return;
    // Everything said since somebody else spoke, so two quick messages get one answer.
    final asked = [
      for (final m in t.messages.reversed.takeWhile((m) => m.senderRole == last.senderRole)) m.text,
    ].reversed.join(' ').trim();
    final o = _db.find(Col.orders, t.orderId);
    final talk = _Talk(_db, _engine.now, t, o, asked);
    final List<String> options;
    if (o == null || t.kind == ThreadKind.support) {
      options = who.id == t.customerId ? talk.asAsker() : talk.asSupport();
    } else {
      options = switch (who.role) {
        Role.customer => talk.asCustomer(o),
        Role.rider => talk.asRider(o, pathKm(_restOf(_roadOf(o), o.riderAt ?? _db.shop.at))),
        _ => talk.asShop(o),
      };
    }
    final said = {
      for (final m in t.messages)
        if (m.senderId == who.id) m.text,
    };
    final fresh = [
      for (final s in options)
        if (!said.contains(s)) s,
    ];
    _do(who.id, 'readThread', {'id': t.id});
    _do(who.id, 'sendMessage', {'id': t.id, 'text': _any(fresh.isEmpty ? options : fresh)});
    if (talk.about == _About.thanks && t.kind == ThreadKind.support && who.id != t.customerId) {
      _do(who.id, 'updateTicket', {'id': t.id, 'status': TicketStatus.resolved.name});
    }
  }
}

final class _Trip {
  _Trip(this.road, this.seconds);
  final List<GeoPoint> road;
  final double seconds;

  /// From 0 at the start to 1 at the end.
  double done = 0;
}

/// What a message is about, as far as a few telling words can say.
enum _About {
  emergency,
  offers,
  medicine,
  code,
  cancel,
  trouble,
  hours,
  money,
  where,
  door,
  account,
  hello,
  thanks,
  photo,
  other,
}

RegExp _words(String any) => RegExp('(?<![a-z])(?:$any)(?![a-z])', caseSensitive: false);

/// Checked in this order. Anything that could be a medicine question counts as one, unless
/// it is clearly about something else.
final _cues = <(_About, RegExp)>[
  (
    _About.emergency,
    _words(
      r'emergency|ambulance|overdos\w*|unconscious|faint(?:ed|ing)|poison\w*|chest pain|'
      r"(?:can't|cant|cannot|can not) breathe|bleeding",
    ),
  ),
  (_About.offers, _words('coupons?|promo|discounts?|offers?')),
  (
    _About.medicine,
    _words(
      r'dos(?:e|es|age)|how many (?:tablets?|times|pills?|spoons?|ml)|side effects?|allerg\w*|'
      r'pregnan\w*|breast ?feeding|interact\w*|symptoms?|fever|pain|headache|rash|vomit\w*|'
      r'dizz\w*|infection|blood pressure|sugar levels?|expir\w+|empty stomach|strength|'
      r'substitut\w*|alternatives?|instead of|(?:before|after|with) (?:food|meals?|milk|alcohol)|'
      r'safe (?:to take|for (?:my|a|the)|with|during)|i (?:took|take|missed)|'
      r'(?:can|should|may|could|must|do|did) (?:i|he|she|we|they|my \w+) (?:\w+ )?'
      r'(?:take|took|eat|swallow|mix|stop taking)',
    ),
  ),
  (_About.code, _words('codes?|otp')),
  (_About.cancel, _words(r"cancel\w*|changed my mind|(?:don't|dont|do not) (?:want|need)")),
  (
    _About.trouble,
    _words(
      r'wrong|missing|broken|damaged?|leak\w*|torn|crushed|incorrect|refund\w*|return\w*|'
      r'replac\w*|exchange|complain\w*|problem|issue|mistake|never (?:came|arrived)|'
      r"(?:didn't|didnt|did not) (?:get|receive|come)",
    ),
  ),
  (
    _About.hours,
    _words(
      r'opening|closing|hours|timings?|are you open|do you deliver|clos(?:e|ed)|open (?:now|at)',
    ),
  ),
  (
    _About.money,
    _words(
      r'pay\w*|paid|cash|upi|cards?|change for|bill|invoice|receipt|gst|price|cost|total|'
      r'charg\w*|fees?|wallet|points?|top.?up|money|balance|earn\w*',
    ),
  ),
  (
    _About.where,
    _words(
      r'where|when|how (?:long|far|soon|much time)|eta|late|delay\w*|status|track\w*|coming|'
      r'arriv\w*|waiting|still|yet|soon|minutes?|mins?|ready|packed|hurry|urgent\w*|quick\w*|'
      r'traffic|on (?:the|my|your) way',
    ),
  ),
  (
    _About.door,
    _words(
      r'gate|door|floor|lift|stairs?|bell|ring|guard|security|leave|address|landmark|lane|'
      r'street|building|block|flat|house|parking|call|knock|dog|map|location|directions?|'
      r'outside|downstairs|here|reached|find',
    ),
  ),
  (
    _About.account,
    _words('password|phone|number|email|name|account|log ?in|sign ?in|delete|profile'),
  ),
  (_About.hello, _words('hi|hello|hey|namaste|good (?:morning|afternoon|evening)')),
  (
    _About.thanks,
    _words('thanks?|thank you|thx|great|perfect|okay|ok|fine|cool|got it|super|nice|alright|done'),
  ),
];

/// Answers that somebody could honestly give to [asked]. They say what the records say, or
/// point to whoever can help. Nobody here gives medical advice: the pharmacist calls.
final class _Talk {
  _Talk(this.db, this.now, this.thread, this.order, this.asked);

  final Db db;
  final DateTime now;
  final ChatThread thread;
  final Order? order;
  final String asked;

  late final _About about = asked.isEmpty
      ? _About.photo
      : _cues.where((c) => c.$2.hasMatch(asked)).firstOrNull?.$1 ?? _About.other;

  bool get _isQuestion => asked.contains('?');
  bool _says(String words) => _words(words).hasMatch(asked);

  static const _pharmacist = 'I will ask the pharmacist to call you.';
  static const _emergency = 'If this is an emergency, please call 112 now. $_pharmacist';
  static const _photo = ['Thank you for the photo.'];

  /// The shopkeeper, to a customer or to the rider who collects the bag.
  List<String> asShop(Order o) {
    final toRider = thread.last?.senderRole == Role.rider;
    return switch (about) {
      _About.emergency => const [_emergency],
      _About.medicine => const [_pharmacist],
      _About.photo => _photo,
      _About.where when toRider => [_collecting(o)],
      _About.where => [_progress(o)],
      _About.code when toRider => [_collecting(o)],
      _About.code => const [
        'Keep that code for the delivery partner, who asks for it at the door.',
      ],
      _About.money when toRider => [
        o.payStatus == PayStatus.due
            ? 'Please collect ${o.bill.payable} at the door.'
            : 'It is already paid. There is nothing to collect.',
      ],
      _About.money => [_bill(o)],
      _About.door when toRider => ['It goes to ${o.address?.oneLine}.'],
      _About.door => const [
        'Thank you. The delivery partner can read that here too.',
        'Noted, thank you.',
      ],
      _About.cancel || _About.trouble when toRider => const [
        'If you cannot take it, pass on the job and it goes back on offer.',
      ],
      _About.cancel => [_cancelling(o)],
      _About.trouble => const [
        'I am sorry about that. Support can check it and refund you. Please write to them from Help.',
      ],
      _About.offers => [_codes()],
      _About.hours => [_hours()],
      _About.account => const ['You can change that from your account page.'],
      _About.hello => const [
        'Hello. How can I help?',
        'Hello, this is the pharmacy. What do you need?',
      ],
      _About.thanks => const ['You are welcome.', 'Happy to help.', 'Any time.'],
      _About.other when _isQuestion && !toRider => const [
        'I am not sure about that. Support can look it up for you, please ask them from Help.',
      ],
      _About.other => const ['Noted, thank you.', 'Okay, thank you for telling me.'],
    };
  }

  /// The rider, on the way with the bag or at the door.
  List<String> asRider(Order o, double kmLeft) {
    final atDoor = o.status == OrderStatus.arrived;
    return switch (about) {
      _About.emergency => const [_emergency],
      _About.medicine => const [_pharmacist],
      _About.photo => _photo,
      _About.where when atDoor => const ['I am at your door now.'],
      _About.where when kmLeft < 0.3 => const ['I am almost there. You can come to the door.'],
      _About.where => ['I am about ${kmLeft.toStringAsFixed(1)} km away and on my way to you.'],
      _About.money => [_bill(o)],
      _About.code when atDoor => const [
        'I need the 4-digit code from your order page, please.',
        'That does not match. Please read the 4 digits on your order page again.',
      ],
      _About.code => const ['Please keep the code until I am at your door.'],
      _About.door => const [
        'Got it, thank you.',
        'Thank you, that helps.',
        'Okay, I will look for it.',
      ],
      _About.cancel ||
      _About.trouble => const ['The shop can help with that. They read this chat too.'],
      _About.hello => const ['Hello. I have your bag with me.'],
      _About.thanks => const ['You are welcome.', 'No problem.', 'Happy to help.'],
      _About.other when !_isQuestion => const ['Okay.', 'Alright, thank you.', 'Got it.'],
      _ => const [
        'I am on the road right now. The shop knows better, and they read this chat too.',
      ],
    };
  }

  /// The customer, to the shop or to the rider.
  List<String> asCustomer(Order o) {
    final toRider = thread.last?.senderRole == Role.rider;
    final a = o.address;
    final place = [a?.line1 ?? '', a?.landmark ?? ''].where((s) => s.isNotEmpty).join('. ');
    final code = 'My code is ${o.deliveryCode}.';
    if (!toRider) {
      if (_says(
        r"out of stock|unavailable|(?:not|n't) (?:available|have)|only have|substitut\w*|other brand|another brand",
      )) {
        return const ['Please leave it out and send the rest.', 'That is fine, just leave it out.'];
      }
      if (_says('prescription|doctor')) return const ['I will ask my doctor for a clear copy.'];
    } else if (o.status == OrderStatus.arrived && about != _About.money) {
      return ['Coming to the door. $code', code];
    } else if (_says('outside|downstairs|here|reached|arrived')) {
      return const ['I am coming to the door.'];
    }
    return switch (about) {
      _About.emergency ||
      _About.medicine => const ['Please call me about that. My number is on the order.'],
      _About.code => const ['I will tell you the code at the door.'],
      _About.door || _About.account => ['$place.'],
      _About.where => [
        toRider ? 'No problem. Please ride safely.' : 'No problem, I am at home.',
        'That is fine. Thank you for telling me.',
      ],
      _About.money => [
        o.payStatus == PayStatus.due
            ? 'I will pay ${o.bill.payable} ${_by(o.payMethod)}.'
            : 'It is already paid.',
      ],
      _About.hello => const ['Hello.', 'Hello, yes?'],
      _About.photo => _photo,
      _ when _isQuestion => const ['Yes, that is fine with me.', 'Yes, please.'],
      _ => const ['Okay, thank you.', 'Alright, thank you.', 'Thank you for telling me.'],
    };
  }

  /// Support, to whoever opened the ticket.
  List<String> asSupport() {
    final o = order ?? _latestOrder();
    final user = db.find(Col.users, thread.customerId);
    final isFirst = !thread.messages.any((m) => m.senderId != thread.customerId);
    const which = ['Which order is it? The number starts with P.'];
    return switch (about) {
      _About.emergency => const [_emergency],
      _About.medicine => const [_pharmacist],
      _About.photo => _photo,
      _About.offers => [_codes()],
      _About.hours => [_hours()],
      _About.money when user?.role == Role.customer => [
        if (order case final o? when o.status.isOpen) _bill(o) else ..._wallet(),
      ],
      _About.money when user?.role == Role.rider => [
        'The shop owes you ${_balance(LedgerKind.earning)} right now, and you are holding '
            '${_balance(LedgerKind.cash)} in cash.',
      ],
      _About.where => o == null ? which : [_progress(o)],
      _About.cancel => o == null ? which : [_cancelling(o)],
      _About.trouble when o != null && o.refunded.isPositive => [_bill(o)],
      _About.trouble when asked.length < 40 => const [
        'I am sorry about that. Which item was it, and what was wrong with it?',
        'I am sorry to hear that. Could you tell me what happened?',
      ],
      _About.trouble => const [
        'I am sorry about that. Thank you for the details.',
        'Thank you for explaining, and I am sorry for the trouble.',
      ],
      _About.code => const [
        'That code is for the delivery partner. Please share it only when they are at your door.',
      ],
      _About.door when user?.role == Role.customer => const [
        'Thank you. You can also save it as a landmark with your address.',
      ],
      _About.door => const ['Thank you for telling us. That will help the next rider too.'],
      _About.account => const [
        'You can change your name, phone number, email and password from your account page.',
      ],
      _About.hello => ['Hello ${user?.firstName ?? thread.customerName}. What can I do for you?'],
      _About.thanks => const [
        'You are welcome. I will mark this as solved.',
        'Happy to help. I will mark this as solved.',
      ],
      _ when isFirst => const [
        'Thank you for writing. Could you tell me a little more?',
        'Hello, this is support. Could you tell me a little more about it?',
      ],
      _ => const [
        'Thank you. I have added that to your request.',
        'I see. Is there anything else I should know?',
        'Understood, thank you.',
      ],
    };
  }

  /// Whoever opened the ticket, to support.
  List<String> asAsker() {
    final me = thread.customerId;
    final question = demoQuestions.where((q) => q.subject == thread.subject).firstOrNull;
    final spoken = thread.messages.where((m) => m.senderId == me);
    if (question != null && !spoken.any((m) => m.text == question.then)) return [question.then];
    final since = spoken.lastOrNull?.at ?? thread.createdAt;
    final paidBack = db
        .all(Col.ledger)
        .any(
          (e) =>
              e.userId == me && e.kind == LedgerKind.wallet && e.amount > 0 && e.at.isAfter(since),
        );
    if (paidBack) return const ['I can see it in my wallet. Thank you.'];
    if (_says(r'which|what item')) {
      if (order case final o?) return ['It was the ${o.lines.first.name}.'];
    }
    if (_says('photos?|pictures?')) return const ['I do not have a photo, sorry.'];
    if (_says('sorry')) return const ['No problem. Thank you for looking into it.'];
    return _isQuestion
        ? const ['Yes, that is right.', 'Yes, please.']
        : const [
            'That helps, thank you.',
            'Okay, thank you.',
            'Alright. Thank you for the answer.',
          ];
  }

  // ── Facts ─────────────────────────────────────────────────────────────────

  Order? _latestOrder() {
    Order? latest;
    for (final o in db.all(Col.orders)) {
      if (o.customer.id != thread.customerId) continue;
      if (latest == null || o.createdAt.isAfter(latest.createdAt)) latest = o;
    }
    return latest;
  }

  String _progress(Order o) {
    final rx = db.find(Col.prescriptions, o.prescriptionId);
    final rider = o.rider?.name.split(' ').first ?? 'The delivery partner';
    return switch (o.status) {
      OrderStatus.placed when rx?.status == RxStatus.pending =>
        'The prescription for ${o.number} is being checked. Packing starts right after that.',
      OrderStatus.placed => 'The shop has ${o.number}. Packing has not started yet.',
      OrderStatus.accepted when o.isScheduled && now.isBefore(o.slot!.start) =>
        '${o.number} is planned for ${_day(o.slot!.start)}, '
            '${_clock(o.slot!.start)} to ${_clock(o.slot!.end)}.',
      OrderStatus.accepted =>
        '${o.number} is being packed. ${o.packedCount} of ${o.lines.length} items are in the bag.',
      OrderStatus.packed when o.rider != null => '${o.number} is packed. $rider is collecting it.',
      OrderStatus.packed => '${o.number} is packed and waiting for a delivery partner.',
      OrderStatus.pickedUp => '$rider is on the way with ${o.number}.',
      OrderStatus.arrived => '$rider is at the door with ${o.number}.',
      OrderStatus.delivered =>
        '${o.number} was delivered ${_day(o.timeOf(o.status) ?? o.updatedAt)} '
            'at ${_clock(o.timeOf(o.status) ?? o.updatedAt)}.',
      OrderStatus.cancelled => '${o.number} was cancelled, so nothing is on the way.',
      OrderStatus.returned => '${o.number} could not be handed over and went back to the shop.',
    };
  }

  /// What a rider who comes to collect [o] needs to know.
  String _collecting(Order o) => o.status == OrderStatus.packed
      ? 'It is ready at the counter. The pickup code is ${o.pickupCode}.'
      : 'Not yet. ${o.packedCount} of ${o.lines.length} items are in the bag.';

  String _bill(Order o) => switch (o.payStatus) {
    PayStatus.due when o.status.isOpen =>
      '${o.bill.payable} is due at the door. Cash, UPI and card are all fine.',
    _ when o.refunded.isPositive => '${o.refunded} went back to your wallet for ${o.number}.',
    PayStatus.paid when o.status.isOpen =>
      '${o.number} is already paid. There is nothing to pay at the door.',
    PayStatus.paid => 'The total for ${o.number} was ${o.bill.total}, paid ${_by(o.payMethod)}.',
    _ => 'Nothing was charged for ${o.number}.',
  };

  static String _by(PayMethod method) => switch (method) {
    PayMethod.cash => 'in cash',
    PayMethod.upi => 'by UPI',
    PayMethod.card => 'by card',
    PayMethod.wallet => 'from the wallet',
  };

  String _cancelling(Order o) => o.customerCanCancel
      ? 'You can still cancel ${o.number} yourself from the order page.'
      : o.status.isOpen
      ? '${o.number} is already packed, so it can no longer be cancelled.'
      : '${o.number} is already closed. ${_progress(o)}';

  Money _balance(LedgerKind kind) => Money(balanceOf(db, thread.customerId, kind));

  List<String> _wallet() => [
    'Your wallet has ${_balance(LedgerKind.wallet)} right now, and you have '
        '${balanceOf(db, thread.customerId, LedgerKind.points)} points.',
    'Your wallet can cover part of an order. You pay the rest at the door.',
  ];

  String _codes() {
    final live = [
      for (final c in db.all(Col.coupons))
        if (c.liveOn(now) && !c.firstOrderOnly) '${c.code} for ${c.headline.toLowerCase()}',
    ];
    return live.isEmpty
        ? 'There is no code running right now.'
        : 'You can use ${live.take(3).join(' or ')}.';
  }

  String _hours() {
    final shop = db.shop;
    final area = 'deliver up to ${shop.radiusKm.toStringAsFixed(0)} km from the shop.';
    if (!shop.open) return 'The shop is closed right now. When it is open, we $area';
    final allDay = shop.opensAt == 0 && shop.closesAt == 1440;
    DateTime at(int minutes) => DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
    return allDay
        ? 'We are open day and night, and $area'
        : 'We are open from ${_clock(at(shop.opensAt))} to ${_clock(at(shop.closesAt))}, and $area';
  }

  static String _clock(DateTime t) =>
      '${(t.hour + 11) % 12 + 1}:${'${t.minute}'.padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';

  String _day(DateTime t) {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June', //
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    DateTime day(int from) => DateTime(now.year, now.month, now.day + from);
    return switch (dayOf(t)) {
      final d when d == day(0) => 'today',
      final d when d == day(1) => 'tomorrow',
      final d when d == day(-1) => 'yesterday',
      _ => 'on ${t.day} ${months[t.month - 1]}',
    };
  }
}
