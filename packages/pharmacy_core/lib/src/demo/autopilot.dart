import 'dart:async';
import 'dart:math';

import '../api.dart';
import '../db.dart';
import '../engine/engine.dart';
import '../enums.dart';
import '../fault.dart';
import '../geo.dart';
import '../json.dart';
import '../models/catalog.dart';
import '../models/orders.dart';
import '../models/people.dart';
import '../models/talk.dart';
import '../money.dart';
import '../pricing.dart';
import '../rules.dart';
import '../search.dart';
import '../seed/demo_people.dart';

/// Somebody who is writing in a conversation: what they do at work, and the last message there was
/// when they began. With the next one they are done, or start over.
typedef Writer = ({Role role, String? after});

/// Plays everybody except the person holding the phone, so one phone shows the whole flow.
///
/// Signed in as a customer, the shop packs your order and a rider brings it. Signed in as
/// the shopkeeper, customers order and riders collect. Everyone it plays acts through
/// [Engine.run], under the same rules as a real person.
final class DemoAutopilot {
  DemoAutopilot(this._engine, {required this._playing, this._onWriting, Random? random})
    : _random = random ?? Random();

  final Engine _engine;
  final Role? Function() _playing;

  /// Hears who is writing in which conversation, whenever that changes. Everybody it names sends
  /// something a moment later, and is gone from it in the same step.
  final void Function(Map<String, Writer> writers)? _onWriting;
  final Random _random;
  Timer? _timer;

  /// Freezes everyone where they are. They carry on from there afterwards.
  bool paused = false;

  bool get running => _timer != null;

  void start() => _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => step());

  /// Sends everybody home. Nobody is writing then, and whoever owes an answer begins again after
  /// the next [start].
  void stop() {
    _timer?.cancel();
    _timer = null;
    _drafts.clear();
    _showWriters();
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

  /// What somebody is typing right now, by the conversation.
  final _drafts = <String, _Draft>{};
  var _writers = const <String, Writer>{};
  final _trips = <String, _Trip>{};

  /// Whether the first order or question since the role changed has come in yet.
  final _started = <String>{};

  /// Delivered orders whose customer has decided whether to rate them.
  final _ratedOrNot = <String>{};

  /// Orders for which the shop has looked whether everything is there.
  final _looked = <String>{};

  /// People nobody signs in as from the welcome screen.
  static final _extras = {...demoNeighbours, ...demoOtherRiders};

  Db get _db => _engine.db;

  /// One second of everybody's work. The timer calls this. Tests call it themselves after
  /// moving the engine's clock on.
  void step() {
    if (!paused) _play();
    _showWriters();
  }

  void _play() {
    final role = _playing();
    final now = _engine.now;
    if (role != _role) _handOverTo(role, now);
    if (role == null || !_db.hasShop) return;

    _passed = (now.difference(_last ?? now).inMilliseconds / 1000).clamp(0.0, 2.0);
    _last = now;
    _t += _passed;
    _waits.removeWhere((_, w) => w.asked < _t - 5);

    final open = <Order>[], back = <Order>[], unrated = <Order>[];
    for (final o in _db.all(Col.orders)) {
      if (o.isCounter) continue;
      if (o.status.isOpen) {
        open.add(o);
      } else if (o.comingBack) {
        back.add(o);
      } else if (o.status == OrderStatus.delivered &&
          o.rating == null &&
          !o.updatedAt.isBefore(_since)) {
        unrated.add(o);
      }
    }
    if (role != Role.shopkeeper) _runShop(open, back);
    if (role != Role.rider) _runRiders(open);
    if (role != Role.customer) _runCustomers(open, unrated);
    if (role != Role.admin) _letInNewcomers();
    if (role == Role.support || role == Role.shopkeeper) _bringQuestions();
    _answerPerson();
    if (_after('tidy', 60, 60)) _tidyUp();
    // Nobody goes on with words that have become pointless, on an order that is over for example.
    _drafts.removeWhere((_, draft) => draft.asked < _t);
  }

  void _handOverTo(Role? role, DateTime now) {
    _role = role;
    _since = now;
    _last = null;
    _waits.clear();
    _drafts.clear();
    _trips.clear();
    _started.clear();
    _ratedOrNot.clear();
    _looked.clear();
  }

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
  /// something left to do when they sign in as the shopkeeper next. Bags left over from
  /// another day are cleared.
  bool _isOnHold(Order o) =>
      _role == Role.customer &&
      !_byPerson(o.customer.id, o.createdAt) &&
      _engine.now.difference(o.createdAt).inHours < 6;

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

  static List<CartItem> _basket(Map<String, int> packs) => [
    for (final e in packs.entries) CartItem(productId: e.key, qty: e.value),
  ];

  void _runShop(List<Order> open, List<Order> back) {
    final shop = _someone(Role.shopkeeper, demoShopkeeperId);
    if (shop == null) return;
    for (final o in back.where((o) => !_isOnHold(o))) {
      // The one that the person has just brought first.
      final (soon, late) = o.updatedAt.isBefore(_since) ? (25, 40) : (8, 14);
      if (!_afterWork('unpack ${o.id}', soon, late)) continue;
      _do(shop, 'bagIsBack', {'id': o.id, 'waste': notForShelf(o, _engine.now)});
    }
    if (_role == Role.rider) {
      _keepJobsOnOffer(shop, open);
    } else {
      for (final o in open) {
        if (o.status == OrderStatus.placed && !_isOnHold(o)) _accept(shop, o);
      }
    }
    final bags = [
      for (final o in open)
        if (o.status == OrderStatus.accepted && !_isOnHold(o) && !_isTooEarly(o, 60))
          // With the person riding, bags are only packed once they have taken the job. An
          // order for a later slot is only offered to them once it is packed.
          if (_role != Role.rider || o.rider != null || o.isScheduled) o,
    ];
    // One bag at a time, the person's own before anything left over from another day.
    final own = _role == Role.customer
        ? bags.where((o) => _byPerson(o.customer.id, o.createdAt)).firstOrNull
        : null;
    if (own ?? bags.firstOrNull case final next?) _pack(shop, next);
    if (_role == Role.customer) {
      final waiting = _db.all(Col.prescriptions).where((p) => p.status == RxStatus.pending);
      final needed = {for (final o in open) o.prescriptionId};
      for (final rx in waiting.toList()) {
        if (needed.contains(rx.id) || !_byPerson(rx.userId, rx.createdAt)) continue;
        if (_after('read ${rx.id}', 12, 20)) _check(shop, rx);
      }
    }
  }

  /// Slower when the person only looks on.
  bool _afterWork(String what, num from, num to) {
    final pace = _role == Role.admin || _role == Role.support ? 2.5 : 1;
    return _after(what, from * pace, to * pace);
  }

  /// Takes out what must not leave with a rider. The person may have put it on that list while
  /// [o] was waiting.
  bool _keepInShop(String shop, Order o) {
    final own = counterOnlyIn(o, _product);
    if (own == null) return false;
    if (_afterWork('keep ${o.id}', 3, 6)) {
      final reason = '${own.name} is only handed over in the shop. Come by with the prescription.';
      o.lines.length > 1
          ? _do(shop, 'dropLine', {'id': o.id, 'productId': own.productId})
          : _do(shop, 'cancelOrder', {'id': o.id, 'reason': reason});
    }
    return true;
  }

  void _accept(String shop, Order o) {
    if (_keepInShop(shop, o)) return;
    final rx = _rxOf(o);
    switch (_rxNeedOf(o)) {
      case RxNeed.nothing:
        if (_afterWork('accept ${o.id}', 2, 5)) _do(shop, 'acceptOrder', {'id': o.id});
      case RxNeed.check:
        if (_afterWork('check ${o.id}', 3, 6)) _check(shop, rx!, o);
      case RxNeed.another:
        // The customer has a minute to choose another one.
        if (!_afterWork('refuse ${o.id}', 60, 80)) return;
        final missing = [
          for (final l in o.lines)
            if (l.needsRx && (rx?.misses(l.productId, _product) ?? true)) l.productId,
        ];
        if (missing.isNotEmpty && missing.length < o.lines.length) {
          for (final id in missing) {
            _do(shop, 'dropLine', {'id': o.id, 'productId': id});
          }
        } else {
          _do(shop, 'cancelOrder', {
            'id': o.id,
            'reason': 'We could not accept the prescription. Please add a new one and order again.',
          });
        }
    }
  }

  Product? _product(String id) => _db.find(Col.products, id);
  Prescription? _rxOf(Order o) => _db.find(Col.prescriptions, o.prescriptionId);
  RxNeed _rxNeedOf(Order o) => rxNeedOf(o, _rxOf(o), _product);

  /// Reads [rx], and looks on it for what is new on the [order] that waits for it.
  void _check(String shop, Prescription rx, [Order? order]) {
    // Nobody is there to read a real paper, and a picture of something else must not open the
    // shelf either.
    if (rx.status != RxStatus.approved && !rx.photos.any(_isSample)) {
      _do(shop, 'reviewPrescription', {
        'id': rx.id,
        'approve': false,
        'note':
            'This is only a demo, so nobody can read your photo. Please use one of the samples.',
      });
      return;
    }
    final doctor = demoDoctorOn(rx);
    final found = {
      if (order != null)
        for (final l in uncovered(order, rx, _product)) l.productId: _isOn(rx, l),
    };
    final read = {
      'id': rx.id,
      'found': found,
      'doctorName': doctor.name,
      'doctorAddress': doctor.address,
    };
    if (rx.status == RxStatus.approved) {
      final approve = found.isEmpty || found.containsValue(true);
      _do(shop, 'reviewPrescription', {...read, 'approve': approve});
      return;
    }
    final sample = samplePrescriptions[rx.photos.firstOrNull];
    _do(shop, 'reviewPrescription', {
      ...read,
      'approve': true,
      'note': 'Checked. Everything on it is clear.',
      'onceOnly': sample?.once ?? false,
      'directions': {for (final e in (sample?.how ?? const {}).entries) e.key: e.value.toJson()},
      'suggested': [
        for (final i in _basket(_sellable(sample?.packs ?? const {}, onPrescription: true)))
          i.toJson(),
      ],
    });
  }

  static bool _isSample(String photo) => photo.startsWith('sample:');

  /// Whether the doctor wrote [line] on [rx]. Only the samples can be read.
  bool _isOn(Prescription rx, OrderLine line) {
    final wanted = _product(line.productId);
    return rx.photos.any((photo) {
      if (!_isSample(photo)) return false;
      final sample = samplePrescriptions[photo];
      if (sample == null) return photo.split('|').any((words) => words.endsWith(' ${line.name}'));
      return wanted != null &&
          sample.packs.keys.any((id) => _product(id)?.isSameMedicine(wanted) ?? false);
    });
  }

  /// Ticks off one item at a time, then seals the bag.
  void _pack(String shop, Order o) {
    if (_keepInShop(shop, o) || _offerOther(shop, o)) return;
    final asked = o.offer?.productId;
    final next = o.lines.where((l) => !l.packed && l.productId != asked).firstOrNull;
    if (next == null) {
      // The bag stays open until the customer has said what goes into it.
      if (asked != null) return;
      if (_afterWork('seal ${o.id}', 1, 3)) _do(shop, 'packOrder', {'id': o.id});
    } else if (_afterWork('tick ${o.id}', 0.5, 2)) {
      _do(shop, 'setLinePacked', {'id': o.id, 'productId': next.productId, 'packed': true});
    }
  }

  /// Now and then something is missing, and the shop offers the same from another maker. The
  /// first order of the person goes through without that. One of the next has the question once.
  bool _offerOther(String shop, Order o) {
    final isOwn = _role == Role.customer;
    if (isOwn && !_byPerson(o.customer.id, o.createdAt) || !_looked.add(o.id)) return false;
    final isTime = isOwn
        ? _looked.length > 1 && !_started.contains('offer')
        : _random.nextInt(4) == 0;
    if (!isTime) return false;
    for (final line in o.lines) {
      final wanted = _product(line.productId);
      if (wanted == null) continue;
      final other = _db.all(Col.products).where((p) {
        return p.isSubstituteFor(wanted) &&
            p.stockOn(_engine.now) >= line.qty &&
            offerProblem(o, line, p, line.qty, shop: _db.shop) == null;
      }).firstOrNull;
      if (other == null) continue;
      _started.add('offer');
      _do(shop, 'offerInstead', {
        'id': o.id,
        'productId': line.productId,
        'insteadId': other.id,
        'qty': line.qty,
      });
      return true;
    }
    return false;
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
    bool canAccept(Order o) =>
        o.status == OrderStatus.placed && _rxNeedOf(o) != RxNeed.another && !_isTooEarly(o, 60);
    final next = open.where(canAccept).firstOrNull ?? _placeNeighbourOrder(open);
    if (next == null) return;
    if (_rxNeedOf(next) == RxNeed.check) _check(shop, _rxOf(next)!, next);
    _do(shop, 'acceptOrder', {'id': next.id});
  }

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
    final shop = _db.shop.at, bags = stopsOf(jobs);
    final due = [
      for (final o in jobs)
        if (!o.isOut && !_isOnHold(o) && !_isTooEarly(o, 2)) o,
    ];
    final next = due.where((o) => o.status == OrderStatus.packed).firstOrNull;
    // A second bag that is ready goes along, unless they have left with the first.
    if (bags.firstOrNull case final bag? when next == null || bag.riderAt != shop) {
      bag.status == OrderStatus.arrived ? _atTheDoor(r, bag) : _onTheRoad(r, bag);
      return;
    }
    if (r.rider?.at case final at? when bags.isEmpty && at.kmTo(shop) > 0.15) {
      if (_role == Role.customer) {
        // Customers cannot see a rider without a bag, so there is no ride to show.
        _do(r.id, 'moveRider', {'at': shop.toJson()});
      } else {
        _move(r, 'back ${r.id}', () => demoPlanner(shop, at).reversed.toList(), 20, 30);
      }
      return;
    }
    final isNews = due.any((o) => o.riderHereAt == null);
    if (isNews && _after('here ${r.id}', 1, 3)) _do(r.id, 'atCounter', const {});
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
    // Real roads have kinks a few metres long. Looking a little way back and ahead turns the
    // scooter smoothly instead of spinning it on the spot.
    final near = 0.6 / t.seconds;
    final back = pointAlong(t.road, t.done - near).at, ahead = pointAlong(t.road, t.done + near).at;
    final heading = back.kmTo(ahead) < 0.003 ? spot.heading : back.bearingTo(ahead);
    _do(r.id, 'moveRider', {'at': spot.at.toJson(), 'heading': heading});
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
      final thanks = (by: r, text: 'Thank you. Here is your bag.', productId: null);
      if (!_write('told ${o.id}', chat!, 0, 1, () => thanks)) return;
    } else {
      final (soon, late) = _isOnHold(o)
          ? (1, 2)
          : _role == Role.customer
          ? (25, 35)
          : (5, 10);
      if (!_after('door ${o.id}', soon, late)) return;
    }
    // Now and then they have no change. The person sees it go into their wallet.
    final hasNone =
        o.changeToBring.isPositive && (_role == Role.customer || _random.nextInt(3) == 0);
    _do(r.id, 'deliver', {'id': o.id, 'code': code, 'given': ?hasNone ? o.payWith!.minor : null});
  }

  List<GeoPoint> _roadOf(Order o) =>
      o.path.length > 1 ? o.path : [_db.shop.at, o.address?.at ?? _db.shop.at];

  /// What is left of [road] for someone who is at [at]. Whoever comes from another door finds
  /// their own way.
  static List<GeoPoint> _restOf(List<GeoPoint> road, GeoPoint at) {
    var next = 1, best = double.infinity;
    for (var i = 1; i < road.length; i++) {
      final a = road[i - 1], b = road[i];
      final detour = a.kmTo(at) + at.kmTo(b) - a.kmTo(b);
      if (detour < best - 1e-6) (next, best) = (i, detour);
    }
    return best > 0.2 ? demoPlanner(at, road.last) : [at, ...road.skip(next)];
  }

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
      if (o.offer != null && _after('answer ${o.id}', 8, 20)) {
        _do(o.customer.id, 'answerOffer', {'id': o.id, 'yes': _random.nextInt(6) > 0});
      }
      final refused = o.status == OrderStatus.placed && _rxNeedOf(o) == RxNeed.another;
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
        // Something new on the paper for the pharmacist to find, or not to find.
        if (luck < 10)
          ?_any([
            for (final id in demoExtras)
              if (!(rx?.lists(id, _product) ?? true)) id,
          ]): 1,
      }, onPrescription: true);
    } else if (luck < 42) {
      final sample = _any(samplePrescriptions.entries.toList())!;
      packs = _sellable(sample.value.packs, onPrescription: true);
      if (packs.isNotEmpty) {
        final added = _do(home.userId, 'addPrescription', {
          'patientName': home.recipient,
          'doctorName': sample.value.doctor,
          'photos': [sample.key],
        });
        if (added == null) return null;
        rxId = asJson(added).str('id');
      }
    }
    if (packs.isEmpty) {
      final baskets = [
        for (final b in demoBaskets)
          if (_sellable(b) case final all when all.length == b.length) all,
      ];
      if (baskets.isEmpty) return null;
      packs = _any(baskets)!;
    }
    final pay = _any(_doorPay)!, tip = Money.of(_random.nextInt(5) == 0 ? 20 : 0);
    final items = [
      for (final e in packs.entries) (product: _db.get(Col.products, e.key), qty: e.value),
    ];
    final due = quote(shop: _db.shop, items: items, now: now, tip: tip).bill.payable;
    final draft = OrderDraft(
      items: _basket(packs),
      addressId: home.id,
      slot: DeliverySlot(
        kind: SlotKind.express,
        start: now,
        end: now.add(const Duration(minutes: 40)),
      ),
      payMethod: pay,
      payWith: _random.nextInt(4) == 0 ? null : _any(notesFor(due)),
      prescriptionId: rxId,
      note: _random.nextInt(4) == 0 ? _any(demoOrderNotes)! : '',
      tip: tip,
    );
    // Some of them would rather ring the shop. At the counter the person takes the calls.
    final rings =
        rxId == null &&
        _role != Role.shopkeeper &&
        _random.nextInt(5) == 0 &&
        _db.get(Col.users, home.userId).isConfirmed;
    final reply = rings
        ? _do(_someone(Role.shopkeeper, demoShopkeeperId), 'phoneOrder', {
            ...draft.toJson(),
            'customerId': home.userId,
          })
        : _do(home.userId, 'placeOrder', draft.toJson());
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
      'items': [for (final i in _basket(packs)) i.toJson()],
      'method': _any(_doorPay)!.name,
    });
  }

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

  ChatThread? _chatOf(Order o) => _db
      .all(Col.threads)
      .where((t) => t.kind == ThreadKind.order && t.orderId == o.id)
      .firstOrNull;

  /// Tells the rider a [code] in the order's chat, once.
  void _tell(String userId, Order o, String text, String code) {
    final chat = _chatOf(o), by = _db.find(Col.users, userId);
    if (by == null || (chat?.messages.any((m) => m.text.contains(code)) ?? false)) return;
    final what = 'tell ${o.id} $code', words = (by: by, text: text, productId: null);
    if (chat != null) {
      _write(what, chat, 2, 5, () => words);
    } else if (_after(what, 2, 5)) {
      // The chat begins with these words, so nobody can watch them being written.
      final begun = _do(userId, 'orderChat', {'id': o.id});
      if (begun != null) _send(asJson(begun).str('id'), words);
    }
  }

  /// Keeps support busy, and now and then the pharmacist: people they answered come back, and new
  /// questions arrive.
  void _bringQuestions() {
    final forShop = _role == Role.shopkeeper;
    final tickets = [
      for (final t in _db.all(Col.threads))
        if (t.kind == ThreadKind.support &&
            !t.isReport &&
            t.isForPharmacist == forShop &&
            t.status != TicketStatus.resolved)
          t,
    ];
    final answered = tickets
        .where((t) => t.status == TicketStatus.waiting && t.last?.senderId != t.customerId)
        .firstOrNull;
    if (answered != null) _write('come back', answered, 60, 150, () => _answerTo(answered));
    final (most, first, then) = forShop ? (2, (90, 150), (300, 500)) : (5, (45, 90), (120, 240));
    if (tickets.length >= most || !_firstThen('question', first, then)) return;
    final q = _any([
      for (final q in demoQuestions)
        if ((q.topic == pharmacistTopic) == forShop &&
            !_db.all(Col.threads).any((t) => t.subject == q.subject))
          q,
    ]);
    final asking = _any([
      for (final id in demoNeighbours)
        if (!tickets.any((t) => t.customerId == id)) id,
    ]);
    if (q == null) return;
    _do(asking, 'openTicket', {
      'subject': q.subject,
      'topic': q.topic,
      'text': q.text,
      'productId': ?_db.all(Col.products).where((p) => p.name == q.subject).firstOrNull?.id,
    });
  }

  /// Answers whatever the person wrote, as whoever they were writing to. They read it, and then
  /// they type.
  void _answerPerson() {
    for (final t in _db.all(Col.threads).toList()) {
      if (_isOwed(t)) _write('answer', t, 0, 2, () => _answerTo(t));
    }
  }

  /// Whether somebody still has to say something in [t]. A question waits for its answer, however
  /// long the app was closed in between. What the team wrote only gets one right away: people come
  /// back to a ticket by themselves, see [_bringQuestions].
  bool _isOwed(ChatThread t) {
    final last = t.last;
    if (last == null || t.status == TicketStatus.resolved) return false;
    // Long enough to pick up what was done just before the app was closed.
    final recent = _since.subtract(const Duration(minutes: 5));
    if (t.isPassedOn && _role != Role.shopkeeper) {
      if (last.senderRole == Role.support || !t.updatedAt.isBefore(recent)) return true;
    }
    if (last.senderRole != _role || !_byPerson(last.senderId, last.at)) return false;
    // A rider leaves the chat of an order with the bag.
    final isInIt = t.members.contains(last.senderId);
    return isInIt || last.senderRole != Role.rider && !last.at.isBefore(recent);
  }

  /// Has somebody write in [t]. They begin between [from] and [to] seconds after this was first
  /// asked for, type for as long as that takes, and send it. True once, as soon as it is sent. When
  /// something new is said in between they start over. Whoever has nothing to say, or may not write
  /// there, never begins.
  bool _write(String why, ChatThread t, num from, num to, _Words? Function() words) {
    final after = t.last?.id, draft = _drafts[t.id];
    if (draft != null && draft.after == after) {
      if (draft.why != why) return false;
      draft.asked = _t;
      if (_t < draft.due) return false;
      _drafts.remove(t.id);
      return _send(t.id, draft.words);
    }
    _drafts.remove(t.id);
    if (!_after('$why, ${t.id} after $after', from, to)) return false;
    final found = words();
    if (found == null || _do(found.by.id, 'readThread', {'id': t.id}) == null) return false;
    _drafts[t.id] = _Draft(why, found, after: after, now: _t);
    return false;
  }

  /// Sends [words], and does what they say. False when that is not allowed any more.
  bool _send(String threadId, _Words words) {
    final (:by, :text, :productId) = words;
    final message = {'id': threadId, 'text': text, 'productId': ?productId};
    if (_do(by.id, 'sendMessage', message) == null) return false;
    if (text.endsWith(_Talk.solved)) {
      _do(by.id, 'updateTicket', {'id': threadId, 'status': TicketStatus.resolved.name});
    }
    if (by.role != Role.shopkeeper && _Talk.passesOn.contains(text)) {
      _do(by.id, 'updateTicket', {'id': threadId, 'topic': pharmacistTopic});
    }
    return true;
  }

  void _showWriters() {
    final now = <String, Writer>{
      if (!paused)
        for (final MapEntry(key: id, value: draft) in _drafts.entries)
          id: (role: draft.words.by.role, after: draft.after),
    };
    if (now.length == _writers.length && now.entries.every((e) => _writers[e.key] == e.value)) {
      return;
    }
    _writers = now;
    _onWriting?.call(now);
  }

  /// Somebody who answers for the [team]. In a small shop that can be the owner.
  AppUser? _of(Role team, String first) =>
      _db.find(Col.users, _someone(team, first) ?? _someone(Role.admin, demoAdminId));

  /// The answer to the last message in [t], by whoever it was meant for.
  _Words? _answerTo(ChatThread t) {
    final last = t.last;
    if (last == null) return null;
    final talk = _Talk(_db, _engine.now, t);
    final o = talk.order;
    AppUser? who;
    var options = const <String>[];
    if (t.isForPharmacist && (last.senderId == t.customerId || t.isPassedOn)) {
      who = _of(Role.shopkeeper, demoShopkeeperId);
      options = talk.asPharmacist(who?.name ?? '');
    } else if (t.kind == ThreadKind.support) {
      final helping = last.senderId != t.customerId;
      final agent = _db.find(Col.users, t.agentId);
      final desk = t.isReport ? _of(Role.admin, demoAdminId) : _of(Role.support, demoSupportId);
      who = helping
          ? _db.find(Col.users, t.customerId)
          : agent?.isActive ?? false
          ? agent
          : desk;
      options = helping
          ? talk.asAsker()
          : t.isReport
          ? talk.asOwner()
          : talk.asSupport();
    } else if (o != null) {
      final onTheRoad = o.status == OrderStatus.pickedUp || o.status == OrderStatus.arrived;
      final forShop = talk.about.isForShop || talk.about == _About.other && talk.isQuestion;
      final shop = _of(Role.shopkeeper, demoShopkeeperId);
      final rider = _db.find(Col.users, o.rider?.id);
      final customer = _db.find(Col.users, o.customer.id);
      (who, options) = switch (last.senderRole) {
        Role.customer when onTheRoad && !forShop && rider != null && rider.isActive => (
          rider,
          talk.asRider(o, pathKm(_restOf(_roadOf(o), o.riderAt ?? _db.shop.at))),
        ),
        Role.customer => (shop, talk.asShop(o)),
        Role.rider when onTheRoad && !talk.about.isForShop && !talk.noAnswer => (
          customer,
          talk.asCustomerToRider(o),
        ),
        Role.rider => (shop, talk.asShopToRider(o)),
        _ => (customer, talk.asCustomer(o)),
      };
    }
    if (who == null || options.isEmpty) return null;

    final said = {
      for (final m in t.messages)
        if (m.senderId == who.id) m.text,
    };
    final text =
        _any([
          for (final s in options)
            if (!said.contains(s)) s,
        ]) ??
        _any(options)!;
    return (by: who, text: text, productId: text == talk.shelfAnswer ? talk.onTheShelf?.id : null);
  }
}

extension on ChatThread {
  /// Whether support handed this to the pharmacist, who has not said anything yet.
  bool get isPassedOn => isForPharmacist && status == TicketStatus.open && agentId == null;
}

/// What somebody is going to say, and the product they show with it.
typedef _Words = ({AppUser by, String text, String? productId});

/// Words that somebody is typing.
final class _Draft {
  _Draft(this.why, this.words, {required this.after, required double now})
    : due = now + (1.5 + words.text.length / 80).clamp(1.5, 2.5),
      asked = now;

  final String why;
  final _Words words;

  /// The last message there was when they began.
  final String? after;

  /// When it is sent. Everybody moves once a second, so short words take two of them and longer
  /// ones three.
  final double due;

  /// When it last still made sense.
  double asked;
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
  code,
  demo,
  medicine,
  offers,
  cancel,
  trouble,
  more,
  invoice,
  account,
  hours,
  money,
  stock,
  call,
  prescription,
  where,
  door,
  hello,
  thanks,
  okay,
  photo,
  other;

  /// The shop answers these even while a rider has the bag.
  bool get isForShop => switch (this) {
    emergency || medicine || offers || cancel || trouble || more => true,
    invoice || account || hours || stock || prescription => true,
    _ => false,
  };
}

RegExp _words(String any) => RegExp('(?<![a-z])(?:$any)(?![a-z])', caseSensitive: false);

/// Checked in this order. Medicine comes early and casts a wide net: sending the pharmacist
/// a question about the lift is a small mistake, brushing off a real one is not.
final _cues = <(_About, RegExp)>[
  (
    _About.emergency,
    _words(
      r'emergency|ambulance|overdos\w*|unconscious|unresponsive|faint(?:ed|ing)|poison\w*|'
      r'swallowed|chest pain|heart attack|seizures?|bleeding|suicid\w*|'
      r"(?:can't|cant|cannot|can not|not|trouble|difficulty) breath\w*|"
      r'(?:took|taken|ate|eaten|drank|gave|given) (?:\w+ ){0,3}too (?:many|much)(?! time)|'
      r'(?:took|taken|ate|eaten|drank) (?:\w+ ){0,3}(?:all of (?:it|them)|'
      r'(?:whole|entire) (?:strip|bottle|pack|box|course|thing))',
    ),
  ),
  (
    _About.code,
    _words(r'(?<!pin |coupon |promo |discount |gate |door |lift )codes?|otp|^\W*(?:\d\W*){4}$'),
  ),
  (
    _About.demo,
    _words('(?:chat)?bots?|robot|humans?|automated|ai|real person|are you (?:a )?real'),
  ),
  (
    _About.medicine,
    _words(
      r'dos(?:e|es|age|ages|ing)|side[ -]?effects?|allerg\w*|pregnan\w*|breast[ -]?feed\w*|'
      r'interact\w*|symptoms?|fever\w*|pain(?! relief)|painful|\w*ache|rash\w*|itch\w*|'
      r'swelling|swollen|vomit\w*|nausea|dizz\w*|drows\w*|sleepy|infect\w*|cough(?! syrup)|'
      r'coughing|(?:a|for|has|have|with) cold|flu|diarrh\w*|loose motions?|constipat\w*|'
      r'acidity|migraine|asthma\w*|diabet\w*|thyroid|cholesterol|wounds?|injur\w*|sick|unwell|'
      r'surgery|(?:blood pressure|bp)(?! monitor| machine)|sugar(?! strips?| free)|doctor\w*|'
      r'expir\w+|empty stomach|strength|substitut\w*|alternatives?|instead of|generic|alcohol|'
      r'(?:before|after|with|without) (?:food|meals?|eating|milk)|'
      r'safe (?:to|for|with|during)|is (?:it|this|that) safe|(?:good|used|taken) for|'
      r'(?:be|to|i|we) (?:cut|crush)(?:ed)?|(?:once|twice|times|one|two|three|\d+) (?:a|per) day|'
      r'every \w+ hours|how (?:many|much|often) (?:of )?(?:\w+ )?'
      r'(?:tablets?|pills?|capsules?|spoons?|drops?|times|ml|puffs?|units?)|'
      r'(?:i|he|she|we|they|to|my \w+|the (?:baby|child|kids?|patient)) (?:\w+ )?'
      r'(?:takes?|took|taken|stop taking|eats?|ate|drinks?|swallow|mix|missed|skip(?:ped)?)'
      // These are taken too, but not with water.
      r'(?! (?:cash|cards?|upi|payments?|money|long|time|care|part|(?:it|them|this) (?:back|to|up)|'
      r'(?:the|a|my|your|this|an) (?:lift|stairs|bag|order|parcel|money|calls?|rider|delivery|'
      r'address|number|road|look|while|minute|few|hour)|so|too|more|less|about|your|\d+ min))|'
      r'give (?:him|her|them|my \w+|(?:the|a) (?:baby|child|kids?))'
      r'(?! (?:the code|the cash|cash|money|a tip|a call))|'
      r'(?:can|could|should|shall|may) (?:i|we) give(?! (?:you|cash|money|a tip|the (?:code|cash|money)))',
    ),
  ),
  (_About.offers, _words(r'coupons?|promo\w*|discounts?|offers?|vouchers?')),
  // A bell that does not work is news for the rider, not a complaint.
  (
    _About.door,
    _words(
      'bell|intercom|lift|gate|wrong (?:address|flat|door|floor|building|house|pin|lane|street)',
    ),
  ),
  (
    _About.cancel,
    _words(
      r"cancel\w*|changed my mind|(?:don't|dont|do not) (?:want|need) (?:it|this|them|the order|"
      r'my order)',
    ),
  ),
  (
    _About.trouble,
    _words(
      r'wrong|missing|broken|damaged?|leak\w*|torn|crushed|spoil\w*|incorrect|refund\w*|'
      r'returns|return (?:it|this|the|these|them|my)|replac\w*|exchange|complain\w*|'
      r'(?<!no )(?:problems?|issues?)|mistake|short|overcharged|charged (?:twice|extra|more)|'
      r"(?:never|(?:did|have|has)(?:n't|nt| not)|not) (?:get|got|receive\w*|working)|"
      r'(?:does not|doesn.?t|stopped) work\w*|'
      r'faulty|defective|broke down|puncture|accident',
    ),
  ),
  (
    _About.more,
    _words(
      r'add (?:one|two|another|more|some|a|an|the|it|this|my|\d+)|(?:one|two|\d) more|extra|'
      r'also (?:send|need|want|add)|forgot to (?:add|order)|include',
    ),
  ),
  (_About.invoice, _words('bill|invoice|receipt|gst')),
  (
    _About.account,
    _words(
      r'password|log ?in|sign ?in|(?:my|delete) account|email|profile|'
      r'(?:change|update|new|wrong) (?:\w+ )?(?:phone|number|mobile|name)',
    ),
  ),
  (
    _About.hours,
    _words(
      r'opening|closing|hours|timings?|are you (?:still )?open|open (?:now|at|till|until|today)|'
      r'clos(?:e|ed)|do you deliver',
    ),
  ),
  (
    _About.money,
    _words(
      r'pay\w*|paid|cash|upi|cards?|change (?:for|of)|price|cost|total|how much|charg\w*|fees?|'
      r'wallet|points?|top.?up|money|balance|earn\w*|amount',
    ),
  ),
  (
    _About.stock,
    _words(
      r'(?:do|does) you (?:have|sell|stock|keep)(?! (?:my|the|our))|in stock|out of stock|'
      r'availab\w*|(?:which|other|another) brands?',
    ),
  ),
  (_About.call, _words('(?:call|ring|phone) (?:me|us|back)(?! when| once| before| if)|call back')),
  (_About.prescription, _words('prescriptions?')),
  (
    _About.where,
    _words(
      r"where(?:'s|s| is| are) (?:my|the|it|he|she|you) ?(?:order|bag|parcel|package|delivery|"
      r'rider|tablets?|medicines?|now)?(?! (?:door|building|entrance|house|flat|landmark))',
    ),
  ),
  (
    _About.door,
    _words(
      r'door|floor|stairs?|guard|security|address|landmark|lane|street|building|block|flat|'
      r'house|entrance|parking|knock|dog|map|location|directions?|leave|call|ring|come down|'
      r'come out|outside|downstairs|reached|(?:am|is|are) here|find|at home',
    ),
  ),
  (
    _About.where,
    _words(
      r'where|when|how (?:long|far|soon|much time)|eta|late|delay\w*|status|track\w*|coming|'
      r'come|came|arriv\w*|waiting|wait|still|yet|soon|minutes?|mins?|ready|packed|hurry|urgent\w*|'
      r'quick\w*|fast|traffic|collect|on (?:the|my|your) way|at the shop',
    ),
  ),
  (
    _About.hello,
    _words('hi+|hello|hey|namaste|good (?:morning|afternoon|evening)|(?:anyone|are you) there'),
  ),
  (_About.thanks, _words('thanks?|thank you|thx|ty|dhanyavaad?|shukriya')),
  (
    _About.okay,
    RegExp(
      r'^(?:\W*(?:ok|okay|k|fine|cool|great|good|perfect|super|nice|alright|all good|done|sure|'
      r"yes|yeah|yep|no|nope|got it|understood|that's all|that is all|no problem))*\W*$",
      caseSensitive: false,
    ),
  ),
];

final _question = RegExp(
  r'\?|^(?:(?:hi|hello|hey|please|ok|okay|and|so|but|also)[ ,.]+)*'
  r'(?:can|could|should|shall|may|is|are|does|do|did|will|would|what|which|how|why|when|where|'
  r'who|any) ',
  caseSensitive: false,
);

final _medicines = _words(
  'tablets?|pills?|capsules?|medicines?|medications?|meds|syrup|drops|ointments?|creams?|gel|'
  'inhalers?|injections?|insulin|antibiotics?|vitamins?|painkillers?|drugs?|sachets?|spray',
);

/// Answers that somebody could honestly give in [thread]. They say what the records say, or
/// point to whoever can help. Nobody here gives medical advice: the pharmacist calls.
final class _Talk {
  _Talk(this.db, this.now, this.thread);

  final Db db;
  final DateTime now;
  final ChatThread thread;

  late final Order? order = db.find(Col.orders, thread.orderId);

  /// Everything said since somebody else spoke, so two quick messages get one answer. What
  /// support says while it passes a question on is not part of the question.
  late final List<ChatMessage> _said = () {
    final all = thread.messages.reversed.skipWhile(
      (m) => thread.isPassedOn && m.senderId != thread.customerId,
    );
    final asker = all.firstOrNull?.senderRole;
    return all.takeWhile((m) => m.senderRole == asker).toList();
  }();

  late final String asked = [
    for (final m in _said.reversed) m.text,
  ].join(' ').replaceAll('’', "'").replaceAll(RegExp(r'\s+'), ' ').trim();

  late final _About about = _subject();

  _About _subject() {
    if (asked.isEmpty) return _About.photo;
    final cue = _cues.where((c) => c.$2.hasMatch(asked)).firstOrNull?.$1;
    if (_isMedical && cue != _About.emergency && cue != _About.demo) {
      final isPolite = const {_About.hello, _About.thanks, _About.okay}.contains(cue);
      if (isPolite && !isQuestion && asked.split(' ').length < 5) return cue!;
      return _wanted == null ? _About.medicine : _About.stock;
    }
    return switch (cue) {
      null ||
      _About.where ||
      _About.hello ||
      _About.thanks ||
      _About.okay when _readsCode => _About.code,
      null => isQuestion && _namesMedicine ? _About.medicine : _About.other,
      _ => cue,
    };
  }

  /// With the rider at the door, four digits in a message are the code.
  bool get _readsCode =>
      order?.status == OrderStatus.arrived &&
      RegExp(
        r'(?<![\d₹-])\d{4}(?!\d| ?(?:rs|rupees|notes?))',
        caseSensitive: false,
      ).hasMatch(asked);

  late final bool isQuestion = _question.hasMatch(asked);

  /// Whether this is about a medicine, whatever the words are. "How much for my son, 4 years
  /// old?" does not ask for the bill then.
  bool get _isMedical =>
      thread.isForPharmacist || thread.productId != null || _said.any((m) => m.productId != null);

  /// What somebody asks for by its name: "Do you have crocin?" Null when it takes more than a
  /// look at the shelf, as in "Do you have something for a cough?"
  late final String? _wanted = () {
    final name = _askedFor
        .map((r) => r.firstMatch(asked)?[1])
        .nonNulls
        .firstOrNull
        ?.replaceAll(RegExp(r' (?:in stock|available|there|now|today)$'), '');
    return name == null || _notAName.hasMatch(name) ? null : name;
  }();

  static final _askedFor = [
    RegExp(
      r'(?:do|does) (?:you|the shop) (?:have|sell|stock|keep) (?:any |some |an? |the )?([^?.!,]+)',
      caseSensitive: false,
    ),
    RegExp(
      r'(?<![a-z])(?:is|are) (?:the )?([^?.!,]+?) (?:in stock|available)',
      caseSensitive: false,
    ),
  ];
  static final _notAName = _words(
    'something|anything|for|that|which|what|who|when|time|minute|moment|idea|change|questions?',
  );

  /// What the shop has of it.
  late final Product? onTheShelf = _find((p) => p.stockOn(now) > 0);

  /// What somebody asks for, among the products that pass the [test].
  Product? _find(bool Function(Product) test) {
    final name = _wanted;
    if (about != _About.stock || name == null) return null;
    final ours = db.all(Col.products).where((p) => p.active && test(p));
    if (!RegExp(r'^(?:it|this|these|them)$', caseSensitive: false).hasMatch(name)) {
      return searchProducts(ours, name).firstOrNull;
    }
    final meant = _said.map((m) => m.productId).nonNulls.firstOrNull ?? thread.productId;
    return ours.where((p) => p.id == meant).firstOrNull;
  }

  late final String shelfAnswer = () {
    final name = _wanted, p = onTheShelf;
    if (name == null) return 'Which one is it? Write me its name, and I look on the shelf.';
    if (p == null) {
      return _find((_) => true) == null
          ? 'We do not have that, sorry.'
          : 'Not at the moment, sorry. Tap the heart beside it, and the app tells you when it is '
                'back.';
    }
    final why = whyThese(name, [p]);
    final has = RegExp('^.* in it(?=[.] )').stringMatch(why ?? '');
    final answer = has != null ? 'Yes. $has, and this is ours.' : why ?? 'Yes, we have it.';
    return p.needsRx ? '$answer It needs a prescription.' : answer;
  }();

  bool get _namesMedicine =>
      _medicines.hasMatch(asked) ||
      db.all(Col.products).any((p) {
        final salt = p.salt.split(RegExp(r'[ ,]')).first;
        final isMedicine = p.form != DosageForm.device && p.form != DosageForm.care;
        return isMedicine && salt.length > 3 && _says(RegExp.escape(salt));
      });

  bool _says(String words) => _words(words).hasMatch(asked);

  static const _pharmacist = 'I will ask the pharmacist to call you.';
  static const _emergency = 'If this is an emergency, please call 112 now. $_pharmacist';
  static const _demo = 'This is the demo, so the app answers for everyone except you.';
  static const _invoice = 'You can share or print the invoice from the order page after delivery.';
  static const _askShop = 'The pharmacist knows what is on the shelf. I pass your question on.';
  static const _tooLate =
      'We cannot add to an order that is already placed. Please order that separately.';
  static const _whenNeeded =
      'Some medicines need a prescription. The app tells you which ones, and the pharmacist '
      'checks it before we pack.';
  static const _newPassword =
      'An admin can set a new password for you. Please call the shop about that.';
  static const _myNumber = 'Please call me about that. My number is on the order.';

  /// Every answer that ends like this also closes the ticket.
  static const solved = 'I will mark this as solved.';

  /// With these support hands a ticket to the shop.
  static const passesOn = {_pharmacist, _askShop};

  static final _aChild = _words(
    r'sons?|daughters?|child(?:ren)?|kids?|bab(?:y|ies)|infants?|toddlers?|months? old|'
    r'(?<!\d)(?:[1-9]|1[0-7])[ -]?(?:years?|yrs?)[ -]old|(?<!\d)(?:[1-9]|[1-3]\d) ?kgs?',
  );

  /// The shopkeeper, to somebody who asks the pharmacist. What to take and how much of it is
  /// never said here, only that somebody calls who knows.
  List<String> asPharmacist(String name) => switch (about) {
    _About.emergency => const [_emergency],
    _About.demo => const [_demo],
    _About.stock => [shelfAnswer],
    _About.hello => const ['Hello. How can I help?'],
    _About.thanks => const ['You are welcome.', 'Happy to help.', 'Any time.'],
    _About.okay => const ['Write here any time if you need something else.'],
    _ => [
      '$name, our pharmacist, calls you in a few minutes. If '
          '${_aChild.hasMatch(asked) ? 'your child seems' : 'you feel'} very unwell, call 112.',
    ],
  };

  /// The shopkeeper, to a customer.
  List<String> asShop(Order o) => switch (about) {
    _About.emergency => const [_emergency],
    _About.medicine || _About.call => const [_pharmacist],
    _About.demo => const [_demo],
    _About.photo => const [
      'Thank you for the photo. If it is a prescription, please add it under Prescriptions so '
          'the pharmacist can check it.',
    ],
    _About.where => [_progress(o, ours: true)],
    _About.prescription => [_prescription(o)],
    _About.code => const ['Keep that code for the rider, who asks for it at the door.'],
    _About.money => [_bill(o)],
    _About.invoice => const [_invoice],
    _About.door when _wantsOtherAddress => [
      o.customerCanCancel
          ? 'The address on an order cannot change. Please cancel it and order again with the '
                'right one.'
          : 'Please call the rider about that. The number is on your order page.',
    ],
    _About.door => const ['Thank you. The rider can read that here too.', 'Noted, thank you.'],
    _About.cancel => [_cancelling(o)],
    _About.trouble => const [
      'I am sorry about that. Support can check it and refund you. Please write to them from Help.',
    ],
    _About.more => const [_tooLate],
    _About.stock => [shelfAnswer],
    _About.offers => [_codes()],
    _About.hours => [_hours()],
    _About.account => [_forgot ? _newPassword : 'You can change that from your account page.'],
    _About.hello => const [
      'Hello. How can I help?',
      'Hello, this is the pharmacy. What do you need?',
    ],
    _About.thanks => const ['You are welcome.', 'Happy to help.', 'Any time.'],
    _About.okay => const ['Write here any time if you need something else.'],
    _About.other when isQuestion => const [
      'I am not sure about that. Support can look it up for you, please ask them from Help.',
    ],
    _About.other => const ['Noted, thank you.', 'Okay, thank you for telling me.'],
  };

  /// The shopkeeper, to the rider who comes for the bag or has it.
  List<String> asShopToRider(Order o) {
    final hasBag = o.status.index >= OrderStatus.pickedUp.index;
    if (noAnswer) return const [_ringAgain];
    if (about == _About.where && _says(r'late|delay\w*|traffic|minutes?|mins?|on my way')) {
      return const ['No problem. Thank you for telling me.', 'That is fine. Please ride safely.'];
    }
    if (about == _About.code || about == _About.where || _says('here|outside|reached')) {
      return [_collecting(o)];
    }
    return switch (about) {
      _About.emergency => const [_emergency],
      _About.medicine || _About.call => const [_pharmacist],
      _About.demo => const [_demo],
      _About.photo => const ['Thank you for the photo.'],
      _About.door => ['It goes to ${o.address?.oneLine}.'],
      _About.money => [
        o.payStatus == PayStatus.due
            ? 'Please collect ${o.bill.payable} at the door.'
            : 'It is already paid. There is nothing to collect.',
      ],
      _About.cancel || _About.trouble when hasBag => const [
        'If you cannot hand it over, please bring the bag back to the shop.',
      ],
      _About.cancel || _About.trouble => const [
        'If you cannot take it, give the job back and another rider gets it.',
      ],
      _About.hello => const ['Hello. How can I help?'],
      _About.thanks || _About.okay => const ['Thank you. Please ride safely.', 'Any time.'],
      _ when isQuestion => const ['I will tell you at the counter.'],
      _ => const ['Noted, thank you.', 'Okay, thank you for telling me.'],
    };
  }

  /// The rider, on the way with the bag or at the door. The shop answers the rest.
  List<String> asRider(Order o, double kmLeft) {
    final atDoor = o.status == OrderStatus.arrived;
    return switch (about) {
      _About.where when atDoor => const ['I am at your door now.'],
      _About.where when kmLeft < 0.3 => const ['I am almost there. You can come to the door.'],
      _About.where => ['I am about ${kmLeft.toStringAsFixed(1)} km away and on my way to you.'],
      _About.money => [_bill(o)],
      _About.code when !atDoor => const ['Please keep the code until I am at your door.'],
      _About.code when RegExp(r'\d{4}').hasMatch(asked) => const [
        'That does not match. Please read the 4 digits on your order page again.',
      ],
      _About.code => const ['I need the 4 digits on your order page, please.'],
      _About.door when _wantsOtherAddress => const [
        'Please call me about that. My number is on your order page.',
      ],
      _About.door when _says('leave|guard|security') => [
        atDoor
            ? 'I can do that. Please send me the 4 digits on your order page.'
            : 'I can do that. Please send me the code here once I arrive.',
      ],
      _About.call => [
        atDoor
            ? 'I am at your door now. My number is on your order page.'
            : 'I cannot call while I ride. My number is on your order page.',
      ],
      _About.door when atDoor => const ['Thank you. I am waiting outside.'],
      _About.door => const ['Got it, thank you.', 'Thank you, that helps.', 'Okay, noted.'],
      _About.demo => const [_demo],
      _About.photo => const ['Thank you for the photo.'],
      _About.hello => const ['Hello. I have your bag with me.'],
      _About.thanks => const ['You are welcome.', 'No problem.', 'Happy to help.'],
      _About.okay when atDoor => const ['I am at your door now.'],
      _About.okay => const ['See you soon.'],
      _ => const ['Okay.', 'Alright, thank you.', 'Got it.'],
    };
  }

  /// The customer, to the shop.
  List<String> asCustomer(Order o) {
    if (_says(r"unavailable|(?:not|n't) (?:available|have)|only have")) {
      return const ['Please leave it out and send the rest.', 'That is fine, just leave it out.'];
    }
    if (_says('at home')) return const ['Yes, I am at home.'];
    return switch (about) {
      _About.stock => const ['Please leave it out and send the rest.'],
      _About.prescription when !_says('approved|accepted|checked|fine|okay|ok') => const [
        'I will ask my doctor for a clear copy.',
      ],
      _About.where when _says(r'late|delay\w*|sorry|longer|minutes?|mins?|hours?|traffic|wait') =>
        const ['No problem, I can wait.', 'That is fine. Thank you for telling me.'],
      _About.cancel when isQuestion => const ['No, please send it.'],
      _About.invoice => const ['Yes, please put the bill in the bag.'],
      _About.money => [_payment(o)],
      _About.call => const ['Yes, please call me. My number is on the order.'],
      _About.door when _says('call|ring') => const [
        'Yes, please call me. My number is on the order.',
      ],
      _About.door => ['${_place(o)}.'],
      _About.demo => const [_demo],
      _About.photo => const ['Thank you for the photo.'],
      _About.hello => const ['Hello.', 'Hello, yes?'],
      _About.thanks => const ['Thank you.'],
      _About.emergency || _About.medicine when isQuestion => const [_myNumber],
      _ when isQuestion && _says('how|what|which|who|why|when|or') => const [_myNumber],
      _ when isQuestion => const ['Yes, that is fine with me.', 'Yes, please.'],
      _ => const ['Okay, thank you.', 'Alright, thank you.', 'Thank you for telling me.'],
    };
  }

  /// The customer, to the rider who has the bag.
  List<String> asCustomerToRider(Order o) {
    final code = 'My code is ${o.deliveryCode}.';
    final atDoor = o.status == OrderStatus.arrived;
    return switch (about) {
      _About.money => [_payment(o)],
      _About.thanks || _About.okay => const ['Thank you.', 'Thank you. Ride safely.'],
      _About.demo => const [_demo],
      _ when atDoor => ['Coming to the door. $code', code],
      _About.code => const ['I will tell you the code at the door.'],
      _About.call => const ['Yes, please call me. My number is on the order.'],
      _About.door || _About.where when _says('come (?:down|out)|outside|downstairs|here|reached') =>
        const ['I am coming to the door.'],
      _About.door => ['${_place(o)}.'],
      _About.where when _says(r'where|find') => ['${_place(o)}.'],
      _About.where => const ['No problem. Please ride safely.', 'Thank you. I am at home.'],
      _About.photo => const ['Thank you for the photo.'],
      _About.hello => const ['Hello.', 'Hello, yes?'],
      _ when isQuestion => const [_myNumber],
      _ => const ['Okay, thank you.', 'Alright, thank you.', 'Thank you for telling me.'],
    };
  }

  /// Support, to whoever opened the ticket.
  List<String> asSupport() {
    final named = _namedOrder();
    final o = order ?? named ?? _latestOrder();
    final asker = db.find(Col.users, thread.customerId);
    final isCustomer = asker?.role == Role.customer;
    final before = thread.messages.where((m) => m.senderId != thread.customerId);
    const which = ['Which order is it? The number starts with P.'];
    const anythingElse = 'Is there anything else I can help with?';
    // Whoever has told what was wrong with their bag says next what they would like.
    final knowsWhat = order != null && thread.topic == 'Order' && before.isNotEmpty;
    if (!isCustomer && noAnswer) return const [_ringAgain];
    return switch (about) {
      _About.other || _About.code when named != null => [_progress(named)],
      _About.emergency => const [_emergency],
      _About.medicine || _About.call => const [_pharmacist],
      _About.demo => const [_demo],
      _About.photo => const ['Thank you for the photo.'],
      _About.offers => [_codes()],
      _About.hours => [_hours()],
      _About.invoice => const [_invoice],
      _About.stock => const [_askShop],
      _About.more => const [_tooLate],
      _About.account when _says('password') => [
        _forgot ? _newPassword : 'You can change your password from your account page.',
      ],
      _About.account => const [
        'You can change your name, phone number and email from your account page.',
      ],
      _About.money when asker?.role == Role.rider => [
        'The shop owes you ${_balance(LedgerKind.earning)} right now, and you are holding '
            '${_balance(LedgerKind.cash)} in cash.',
      ],
      _About.money when isCustomer && _says('use|part|half') => const [
        'Your wallet can cover part of an order. You pay the rest at the door.',
      ],
      _About.money when isCustomer && _says('wallet|points?|top.?up|balance') => [
        'Your wallet has ${_balance(LedgerKind.wallet)} right now, and you have '
            '${balanceOf(db, thread.customerId, LedgerKind.points)} points.',
      ],
      _About.money when o != null && o.status.isOpen => [_bill(o)],
      _About.money when isCustomer => const [
        'You can pay at the door in cash, by UPI or by card, or from your wallet.',
      ],
      _About.code when isCustomer => const [
        'That code is for the rider. Please share it only when they are at your door.',
      ],
      _About.code => const [
        'The shop reads out the pickup code at the counter, and the customer has the one for the '
            'door.',
      ],
      _About.where when _says('still need') => const [
        'I am sorry it is not solved yet. What can I do for you?',
      ],
      _About.where => o == null ? which : [_progress(o)],
      // Only the pharmacist sees prescriptions.
      _About.prescription when !_asksIfNeeded => const [
        'You can see under Prescriptions whether the pharmacist has checked it.',
      ],
      _About.prescription => const [_whenNeeded],
      _About.cancel => o == null ? which : [_cancelling(o)],
      _About.trouble when order != null && order!.refunded.isPositive => [_bill(order!)],
      _About.trouble || _About.other when knowsWhat && _says('refund|money back') => const [
        'I understand. I am checking the refund for your order.',
      ],
      _About.trouble || _About.other when knowsWhat && _says(r'send|right one|replac\w*') => const [
        'I understand. I am checking what we can send you.',
      ],
      _About.trouble when !isCustomer => const ['I am sorry about that. Thank you for telling us.'],
      _About.trouble when asked.length < 40 && _says(r'refund\w*|return\w*|problems?|issues?') =>
        const ['I am sorry to hear that. Could you tell me what happened?'],
      _About.trouble when asked.length < 40 => const [
        'I am sorry about that. Which item was it, and what was wrong?',
      ],
      _About.trouble => const [
        'I am sorry about that. Thank you for the details.',
        'Thank you for explaining, and I am sorry for the trouble.',
      ],
      _About.door when isCustomer && _wantsOtherAddress => const [
        'You can change your addresses from your account page. An order that is already placed '
            'keeps the one it has.',
      ],
      _About.door when isCustomer => const [
        'Thank you. If you save that as a landmark with your address, every rider sees it.',
      ],
      _About.door => const ['Thank you for telling us. That will help the next rider too.'],
      _About.hello => ['Hello ${asker?.firstName ?? thread.customerName}. What can I do for you?'],
      _About.thanks => const ['You are welcome. $solved', 'Happy to help. $solved'],
      _About.okay when before.lastOrNull?.text == anythingElse => const ['Alright. $solved'],
      _About.okay => const [anythingElse],
      _About.other when _says('works now|working now|fine now|solved|fixed') => const [
        anythingElse,
      ],
      _ when before.isEmpty => const [
        'Thank you for writing. Could you tell me a little more?',
        'Hello, this is support. Could you tell me a little more about it?',
      ],
      _ => const [
        'Thank you. I have added that to your request.',
        'Understood, thank you. It is all in your request now.',
      ],
    };
  }

  /// The owner, to somebody who reported what another person wrote. What to do about it is left to
  /// the person with the phone, who can sign in as the owner next.
  List<String> asOwner() => switch (about) {
    _About.emergency => const [_emergency],
    _About.demo => const [_demo],
    _About.thanks || _About.okay => const ['You are welcome.', 'Thank you for telling us.'],
    _ => const [
      'Thank you for telling us. I will look at it today.',
      'Thank you. That helps me to decide what to do.',
    ],
  };

  /// Whoever opened the ticket, to support.
  List<String> asAsker() {
    if (about == _About.demo) return const [_demo];
    final me = thread.customerId;
    final spoken = thread.messages.where((m) => m.senderId == me);
    final said = spoken.lastOrNull?.at ?? thread.createdAt;
    final paidBack = db
        .all(Col.ledger)
        .any(
          (e) =>
              e.userId == me && e.kind == LedgerKind.wallet && e.amount > 0 && e.at.isAfter(said),
        );
    if (paidBack) return const ['I can see it in my wallet. Thank you.'];
    if (_says(
      'how (?:can|may) (?:i|we)|what can (?:i|we)|what happened|(?:more|the) details?|'
      'tell me (?:a little )?more',
    )) {
      return const ['It is what I wrote above. Could you check it for me?'];
    }
    if (_says('anything else')) return const ['No, that is all. Thank you.'];
    if (_says('good day')) return const ['Thank you. You too.'];
    if (_says('photos?|pictures?')) return const ['I do not have a photo, sorry.'];
    if (_says('which|what item') && order != null) {
      return [
        _says('order') ? 'It is ${order!.number}.' : 'It was the ${order!.lines.first.name}.',
      ];
    }
    if (_says("let me|one moment|a (?:minute|moment)|please wait|(?:will|i'll) (?:ask|check)") &&
        !_says('send|tell')) {
      return const ['Okay, I will wait.', 'Thank you, I will wait.'];
    }
    final script = demoQuestions.where((q) => q.subject == thread.subject).firstOrNull?.then;
    if (script != null && !spoken.any((m) => m.text == script)) return [script];
    if (isQuestion && _says('refund')) return const ['Yes, a refund would be fine. Thank you.'];
    if (isQuestion && _says('working|solved|fixed|now')) {
      return const ['Yes, it is fine now. Thank you.'];
    }
    if (_says('sorry')) return const ['No problem. Thank you for looking into it.'];
    if (_says('call|ring|phone')) return const ['Yes, please call me. I am at home.'];
    return isQuestion
        ? const ['Yes, that is right.', 'Yes. Thank you for checking.']
        : const [
            'That helps, thank you.',
            'Okay, thank you.',
            'Alright. Thank you for the answer.',
          ];
  }

  bool get _forgot => _says('forgot|forgotten|lost|reset');

  bool get _wantsOtherAddress => _says(
    r'(?:wrong|other|another|different|new|change (?:the|my|this)) (?:delivery )?'
    r'(?:address|flat|house|building|location)',
  );

  static const _ringAgain =
      'Please ring once more and wait a few minutes. If nobody answers, bring the bag back to '
      'the shop.';

  /// A rider stands at a door that stays shut.
  bool get noAnswer => _says(
    "(?:not|n't) (?:picking|answering|opening|responding|at home)|no answer|nobody|no one|"
    'switched off',
  );

  /// The newest order of whoever opened the ticket, which is usually the one they mean.
  Order? _latestOrder() {
    Order? latest;
    for (final o in db.all(Col.orders)) {
      if (o.customer.id != thread.customerId) continue;
      if (latest == null || o.createdAt.isAfter(latest.createdAt)) latest = o;
    }
    return latest;
  }

  /// An order of theirs whose number they typed, with or without the P.
  Order? _namedOrder() {
    final numbers = {for (final m in RegExp(r'\d{4,}').allMatches(asked)) 'P-${m[0]}'};
    if (numbers.isEmpty) return null;
    final asker = thread.customerId;
    return db
        .all(Col.orders)
        .where((o) => numbers.contains(o.number))
        .where((o) => o.customer.id == asker || o.rider?.id == asker)
        .firstOrNull;
  }

  bool get _asksIfNeeded => _says('without|need|needed|required|must|compulsory');

  /// The rider reads the order chat too, so this names no patient and no medicine.
  String _prescription(Order o) {
    if (_asksIfNeeded) return _whenNeeded;
    final own = db.all(Col.prescriptions).where((p) => p.userId == o.customer.id).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final rx = db.find(Col.prescriptions, o.prescriptionId) ?? own.lastOrNull;
    final need = o.status == OrderStatus.placed ? _rxNeedOf(o) : null;
    return switch (rx?.status) {
      null => 'You can add one under Prescriptions. The pharmacist checks it there.',
      RxStatus.pending || RxStatus.approved when need == RxNeed.check => _isChecking,
      RxStatus.pending => _isChecking,
      RxStatus.approved when need == RxNeed.another => _needsAnother(o),
      RxStatus.approved => 'Your prescription is approved.',
      RxStatus.rejected => 'We could not accept it. The reason is under Prescriptions.',
    };
  }

  static const _isChecking =
      'The pharmacist is checking it. You get a notification when that is done.';

  static String _needsAnother(Order o) =>
      '${o.number} needs another prescription. You can add one on the order page.';

  RxNeed _rxNeedOf(Order o) =>
      rxNeedOf(o, db.find(Col.prescriptions, o.prescriptionId), (id) => db.find(Col.products, id));

  String _progress(Order o, {bool ours = false}) {
    final rider = o.rider?.name.split(' ').first ?? 'The rider';
    return switch (o.status) {
      OrderStatus.placed when _rxNeedOf(o) == RxNeed.check =>
        'The prescription for ${o.number} is being checked. Packing starts right after that.',
      OrderStatus.placed when _rxNeedOf(o) == RxNeed.another => _needsAnother(o),
      OrderStatus.placed when ours => 'We have ${o.number} and will start packing it soon.',
      OrderStatus.placed => 'The shop has ${o.number}. Packing has not started yet.',
      OrderStatus.accepted when o.isScheduled && now.isBefore(o.slot!.start) =>
        '${o.number} is planned for ${_day(o.slot!.start)}, '
            '${_clock(o.slot!.start)} to ${_clock(o.slot!.end)}.',
      OrderStatus.accepted =>
        '${o.number} is being packed. ${o.packedCount} of ${o.lines.length} items are in the bag.',
      OrderStatus.packed when o.rider != null => '${o.number} is packed. $rider is collecting it.',
      OrderStatus.packed => '${o.number} is packed and waiting for a rider.',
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
  String _collecting(Order o) => switch (o.status) {
    OrderStatus.packed => 'It is ready at the counter. The pickup code is ${o.pickupCode}.',
    OrderStatus.placed || OrderStatus.accepted when o.allPacked =>
      'Nearly. Everything is in the bag and I am closing it now.',
    OrderStatus.placed ||
    OrderStatus.accepted => 'Not yet. ${o.packedCount} of ${o.lines.length} items are in the bag.',
    _ => 'You already have the bag. It goes to ${o.address?.oneLine}.',
  };

  String _bill(Order o) => switch (o.payStatus) {
    PayStatus.due when o.status.isOpen =>
      '${o.bill.payable} is due at the door. Cash, UPI and card are all fine.',
    _ when o.refunded.isPositive => '${o.refunded} went back to your wallet for ${o.number}.',
    PayStatus.paid when o.status.isOpen =>
      '${o.number} is already paid. There is nothing to pay at the door.',
    PayStatus.paid => 'The total for ${o.number} was ${o.bill.total}, paid ${_by(o.payMethod)}.',
    _ => 'Nothing was charged for ${o.number}.',
  };

  static String _payment(Order o) => o.payStatus == PayStatus.due
      ? 'I will pay ${o.bill.payable} ${_by(o.payMethod)}.'
      : 'It is already paid.';

  static String _by(PayMethod method) => switch (method) {
    PayMethod.cash => 'in cash',
    PayMethod.upi => 'by UPI',
    PayMethod.card => 'by card',
    PayMethod.wallet => 'from the wallet',
  };

  static String _place(Order o) =>
      [?o.address?.line1, ?o.address?.landmark].where((s) => s.isNotEmpty).join('. ');

  String _cancelling(Order o) => o.customerCanCancel
      ? 'You can still cancel ${o.number} yourself from the order page.'
      : o.status.isOpen
      ? '${o.number} is already packed, so it can no longer be cancelled.'
      : '${o.number} is already closed. ${_progress(o)}';

  Money _balance(LedgerKind kind) => Money(balanceOf(db, thread.customerId, kind));

  String _codes() {
    final live = [
      for (final c in db.all(Col.coupons))
        if (c.liveOn(now) && !c.firstOrderOnly) '${c.code} for ${c.headline.toLowerCase()}',
    ];
    return switch (live) {
      [] => 'There is no code running right now.',
      [final only] => 'You can use $only.',
      _ => 'You can use ${live.take(2).join(' or ')}. All codes are under Offers.',
    };
  }

  String _hours() {
    final shop = db.shop;
    final area = 'deliver up to ${shop.radiusKm.toStringAsFixed(0)} km from the shop.';
    if (!shop.open) return 'The shop is closed right now. When it is open, we $area';
    if (shop.opensAt == 0 && shop.closesAt == 1440) return 'We are open day and night, and $area';
    DateTime at(int minutes) => DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
    return 'We are open from ${_clock(at(shop.opensAt))} to ${_clock(at(shop.closesAt))}, '
        'and $area';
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
