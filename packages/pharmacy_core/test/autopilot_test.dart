import 'dart:async';
import 'dart:math';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_core/src/seed/demo_people.dart';
import 'package:test/test.dart';

/// The demo shop on a clock the test turns by hand, one second for every step.
final class Stage {
  Stage(this.role, {int seed = 1, DateTime? at}) : start = at ?? DateTime(2026, 12, 24, 18, 45) {
    time = start;
    final world = buildDemoWorld(start);
    db = world.db;
    engine = Engine(
      db: db,
      vault: world.vault,
      clock: () => time,
      random: Random(seed),
      passwords: const Passwords(rounds: 1),
      planner: demoPlanner,
    );
    pilot = _everybody(seed);
  }

  Role? role;
  final DateTime start;
  late DateTime time;
  late final Db db;
  late final Engine engine;
  late DemoAutopilot pilot;

  /// Who is writing in which conversation.
  var writers = const <String, Writer>{};

  DemoAutopilot _everybody(int seed) => DemoAutopilot(
    engine,
    playing: () => role,
    onWriting: (now) => writers = now,
    random: Random(seed),
  );

  /// Closes the app and opens it again after [time].
  void reopenAfter(Duration time, {int seed = 1}) {
    pilot.stop();
    this.time = this.time.add(time);
    pilot = _everybody(seed);
  }

  void play(int seconds, {void Function()? each}) {
    for (var i = 0; i < seconds; i++) {
      time = time.add(const Duration(seconds: 1));
      pilot.step();
      each?.call();
    }
  }

  /// Plays until [done] and returns the seconds that took.
  int until(String what, bool Function() done, {int within = 300, void Function()? each}) {
    for (var i = 0; i <= within; i++) {
      if (done()) return i;
      play(1, each: each);
    }
    return fail('Waited $within seconds and still not: $what');
  }

  Object? run(String userId, String method, [Json args = const {}]) =>
      engine.run(userId, method, args);

  String idOf(Object? reply) => asJson(reply).str('id');

  Order order(String id) => db.get(Col.orders, id);
  Iterable<Order> get open => db.all(Col.orders).where((o) => o.status.isOpen);
  Iterable<Order> get placed => open.where((o) => o.status == OrderStatus.placed);
  Order liveOrderOf(String userId) => open.firstWhere((o) => o.customer.id == userId);
  List<ChatMessage> messages(String threadId) => db.get(Col.threads, threadId).messages;

  String place(
    Map<String, int> packs, {
    String by = demoCustomerId,
    String? address,
    String? rx,
    DeliverySlot? slot,
    Money? payWith,
  }) {
    final home = db.all(Col.addresses).firstWhere((a) => a.userId == by && a.isDefault);
    final draft = OrderDraft(
      items: [for (final e in packs.entries) CartItem(productId: e.key, qty: e.value)],
      addressId: address ?? home.id,
      slot: slot ?? DeliverySlot(kind: SlotKind.express, start: time, end: time),
      payMethod: payWith == null ? PayMethod.upi : PayMethod.cash,
      payWith: payWith,
      prescriptionId: rx,
    );
    return idOf(run(by, 'placeOrder', draft.toJson()));
  }

  /// The paper has the two medicines on it that are ordered here, unless there is another [photo].
  String addPrescription({String by = demoCustomerId, String? photo}) => idOf(
    run(by, 'addPrescription', {
      'patientName': 'Ananya Rao',
      'photos': [
        photo ??
            demoPaper('Dr. S. Hegde', '10 days', [
              ('Tab Azithromycin 500', '1-0-0'),
              ('Tab Cetirizine 10', '0-0-1'),
            ]),
      ],
    }),
  );

  Prescription rx(String id) => db.get(Col.prescriptions, id);

  /// What has to happen with the prescription of [o].
  RxNeed rxNeed(Order o) =>
      rxNeedOf(o, db.find(Col.prescriptions, o.prescriptionId), (id) => db.find(Col.products, id));

  /// Accepts [orderId], ticks everything off and closes the bag, as the shopkeeper.
  void pack(String orderId) {
    if (rxNeed(order(orderId)) == RxNeed.check) {
      final rx = order(orderId).prescriptionId;
      run(demoShopkeeperId, 'reviewPrescription', {'id': rx, 'approve': true});
    }
    run(demoShopkeeperId, 'acceptOrder', {'id': orderId});
    for (final l in order(orderId).lines) {
      final tick = {'id': orderId, 'productId': l.productId, 'packed': true};
      run(demoShopkeeperId, 'setLinePacked', tick);
    }
    run(demoShopkeeperId, 'packOrder', {'id': orderId});
  }

  /// Writes [text] into the chat of [orderId] and returns the chat's id.
  String say(String userId, String orderId, String text) {
    final chat = idOf(run(userId, 'orderChat', {'id': orderId}));
    run(userId, 'sendMessage', {'id': chat, 'text': text});
    return chat;
  }

  /// The next message somebody else writes in [threadId].
  ChatMessage answerIn(String threadId, {int within = 25}) {
    final before = messages(threadId).length;
    until('an answer', () => messages(threadId).length > before, within: within);
    return messages(threadId).last;
  }

  /// Watches the next answer in [threadId] from the first second to the last: how long somebody
  /// reads, how long they type, and what they say in the end. Whoever types has to be the one who
  /// answers, without a break before it and without a trace afterwards.
  ({int reads, int types, ChatMessage message}) watchAnswer(String threadId, {int within = 7}) {
    final before = messages(threadId).length;
    var reads = 0, types = 0;
    Role? typing;
    for (var i = 0; i < within; i++) {
      play(1);
      final writer = writers[threadId], all = messages(threadId);
      if (all.length > before) {
        expect(all, hasLength(before + 1));
        expect(writer, isNull, reason: 'nobody types any more once the answer is there');
        expect(typing, all.last.senderRole);
        return (reads: reads, types: types, message: all.last);
      }
      if (writer == null) {
        expect(types, 0, reason: 'whoever has begun goes on until the answer is there');
        reads++;
      } else {
        expect(writer.after, all.last.id);
        typing = writer.role;
        types++;
      }
    }
    return fail('No answer to "${messages(threadId).last.text}" within $within seconds');
  }

  /// Everything on record since the start that anybody with [role] did.
  List<String> deedsOf(Role role) {
    final ids = {
      for (final u in db.all(Col.users))
        if (u.role == role) u.id,
    };
    bool since(DateTime? t) => t != null && t.isAfter(start);
    return [
      for (final o in db.all(Col.orders)) ...[
        for (final e in o.events)
          if (since(e.at) && ids.contains(e.byUserId)) '${o.number} ${e.status.name}',
        if (role == Role.customer && since(o.rating?.at)) '${o.number} rated',
      ],
      for (final t in db.all(Col.threads)) ...[
        for (final m in t.messages)
          if (since(m.at) && ids.contains(m.senderId)) 'said "${m.text}"',
      ],
      for (final a in db.all(Col.audit))
        if (since(a.at) && ids.contains(a.actorId)) a.action,
      for (final p in db.all(Col.prescriptions)) ...[
        if (role == Role.customer && since(p.createdAt)) 'added a prescription',
        if (role == Role.shopkeeper && since(p.reviewedAt)) 'checked a prescription',
      ],
    ];
  }

  /// Where every rider is and whether he works.
  Map<String, String> get riders => {
    for (final u in db.all(Col.users))
      if (u.role == Role.rider) u.id: '${u.rider!.online} ${u.rider!.at}',
  };
}

/// How far [p] is from [road], in kilometres.
double _offRoad(GeoPoint p, List<GeoPoint> road) {
  var best = double.infinity;
  for (var i = 1; i < road.length; i++) {
    final a = road[i - 1], b = road[i];
    final dx = b.lng - a.lng, dy = b.lat - a.lat, len = dx * dx + dy * dy;
    final t = len == 0 ? 0.0 : ((p.lng - a.lng) * dx + (p.lat - a.lat) * dy) / len;
    best = min(best, p.kmTo(a.lerp(b, t.clamp(0.0, 1.0))));
  }
  return best;
}

double _turn(double a, double b) => ((a - b + 540) % 360 - 180).abs();

void main() {
  group('signed in as a customer', () {
    test('an order goes from prescription to doorstep by itself', () {
      final s = Stage(Role.customer)..play(3);
      final rx = s.addPrescription();
      final id = s.place({'azithromycin-500': 1, 'ors-orange': 3, 'cetirizine-10': 1}, rx: rx);
      Order o() => s.order(id);

      final checked = s.until(
        'prescription approved',
        () => s.db.get(Col.prescriptions, rx).status == RxStatus.approved,
      );
      expect(checked, inInclusiveRange(3, 7));
      expect(o().status, OrderStatus.placed, reason: 'the shop looks at the prescription first');

      final accepted = s.until('accepted', () => o().status == OrderStatus.accepted);
      expect(accepted, inInclusiveRange(2, 6));

      final ticks = <int>[];
      final packing = s.until(
        'packed',
        () => o().status == OrderStatus.packed,
        each: () => ticks.add(o().packedCount),
      );
      expect(packing, inInclusiveRange(4, 14));
      expect(ticks.toSet(), {0, 1, 2, 3}, reason: 'items go in one at a time');

      s.until('a rider', () => o().rider != null, within: 5);
      expect(o().rider!.id, demoOtherRiders.first, reason: 'the main rider is for the person');
      s.until('collected', () => o().status == OrderStatus.pickedUp, within: 9);

      final ride = s.until('at the door', () => o().status == OrderStatus.arrived);
      expect(ride, inInclusiveRange(59, 92));
      final wait = s.until('delivered', () => o().status == OrderStatus.delivered);
      expect(wait, inInclusiveRange(25, 37));

      expect(o().payStatus, PayStatus.paid);
      expect(o().events.map((e) => e.byUserId).toSet(), {
        demoCustomerId,
        demoShopkeeperId,
        demoOtherRiders.first,
      });
      expect(s.deedsOf(Role.customer), hasLength(2), reason: 'only what the test did');
    });

    test('the order that is already on its way arrives first', () {
      final s = Stage(Role.customer);
      final id = s.liveOrderOf(demoCustomerId).id;
      final ride = s.until('at the door', () => s.order(id).status == OrderStatus.arrived);
      expect(ride, inInclusiveRange(40, 75), reason: 'a quarter of the way is behind him');
      s.until('delivered', () => s.order(id).status == OrderStatus.delivered, within: 37);
    });

    for (final (i, address) in const ['adr_home', 'adr_work', 'adr_amma'].indexed) {
      test('the rider follows the road to $address and looks where he goes', () {
        final s = Stage(Role.customer, seed: i + 1)..play(1);
        final id = s.place({'ors-orange': 2}, address: address);
        s.until('on the way', () => s.order(id).status == OrderStatus.pickedUp);
        final road = s.order(id).path;
        expect(road.length, greaterThan(10));

        final spots = [s.order(id).riderAt!], looks = <double>[0];
        final seconds = s.until(
          'at the door',
          () => s.order(id).status == OrderStatus.arrived,
          each: () {
            final o = s.order(id);
            spots.add(o.riderAt!);
            looks.add(o.riderHeading);
            expect(_offRoad(o.riderAt!, road), lessThan(0.003), reason: 'second ${spots.length}');
          },
        );
        expect(seconds, inInclusiveRange(59, 92), reason: 'however far it is');
        final steps = [for (var i = 1; i < spots.length; i++) spots[i - 1].kmTo(spots[i])];
        final usual = pathKm(road) / seconds;
        expect(steps.reduce(max), lessThan(usual * 1.6), reason: 'no jumps');
        expect(steps.fold(0.0, (t, k) => t + k), closeTo(pathKm(road), pathKm(road) * 0.06));
        expect(spots.last.kmTo(s.order(id).address!.at), lessThan(0.001));

        var straight = 0;
        for (var i = 1; i < spots.length - 2; i++) {
          final before = spots[i - 1], after = spots[i + 1];
          if (before.kmTo(after) < usual * 1.99) continue;
          straight++;
          expect(_turn(looks[i], before.bearingTo(after)), lessThan(12), reason: 'second $i');
        }
        expect(straight, greaterThan(20));
      });
    }

    test('reading the code out in the chat ends the wait at the door', () {
      final s = Stage(Role.customer);
      final id = s.liveOrderOf(demoCustomerId).id;
      s.until('at the door', () => s.order(id).status == OrderStatus.arrived);

      final wrong = s.order(id).deliveryCode == '4821' ? '4822' : '4821';
      final chat = s.say(demoCustomerId, id, 'It is $wrong');
      final answer = s.answerIn(chat);
      expect(answer.senderRole, Role.rider);
      expect(answer.text, startsWith('That does not match.'));
      expect(s.order(id).status, OrderStatus.arrived);

      s.say(demoCustomerId, id, 'Sorry, ${s.order(id).deliveryCode}');
      expect(
        s.until('delivered', () => s.order(id).status == OrderStatus.delivered),
        lessThanOrEqualTo(4),
      );
      expect(s.messages(chat).last.text, 'Thank you. Here is your bag.');
    });

    test('what turned out to be for the shop only is taken off, or the order called off', () {
      final s = Stage(Role.customer)..play(3);
      final rx = s.addPrescription();
      final alone = s.place({'azithromycin-500': 1}, rx: rx);
      final both = s.place({'azithromycin-500': 1, 'ors-orange': 3}, rx: rx);
      final p = s.db.get(Col.products, 'azithromycin-500').copyWith(schedule: Schedule.h1);
      s.run(demoShopkeeperId, 'saveProduct', {...p.toJson(), 'schedule': 'h1'});
      s.until('cancelled', () => s.order(alone).status == OrderStatus.cancelled, within: 20);
      expect(s.order(alone).cancelReason, contains('only handed over in the shop'));
      s.until('delivered', () => s.order(both).status == OrderStatus.delivered);
      expect([for (final l in s.order(both).lines) l.productId], ['ors-orange']);
    });

    test('a prescription on its own is checked too', () {
      final s = Stage(Role.customer)..play(1);
      final known = s.addPrescription(photo: 'sample:2'), own = s.addPrescription();
      final real = s.addPrescription(photo: 'pic_1');
      Prescription rx(String id) => s.db.get(Col.prescriptions, id);
      final took = s.until(
        'all three read',
        () => [known, own, real].every((id) => rx(id).status != RxStatus.pending),
      );
      expect(took, inInclusiveRange(12, 21));
      expect((rx(known).status, rx(own).status), (RxStatus.approved, RxStatus.approved));
      expect({
        for (final i in rx(known).suggested) i.productId: i.qty,
      }, samplePrescriptions['sample:2']!.packs);
      expect(rx(own).suggested, isEmpty, reason: 'only the samples fill a basket');
      expect((rx(known).onceOnly, rx(own).onceOnly), (true, false));
      expect(rx(real).status, RxStatus.rejected, reason: 'nobody can read a real photo');
      expect(rx(real).reviewNote, contains('Please use one of the samples'));

      // A course of antibiotics is bought once.
      final id = s.place(samplePrescriptions['sample:2']!.packs, rx: known);
      s.until('accepted', () => s.order(id).status == OrderStatus.accepted, within: 6);
      expect(rx(known).usedOn, s.order(id).number);
    });

    test('a medicine that is not on the prescription is not sold on it', () {
      final s = Stage(Role.customer)..play(1);
      final rx = s.db
          .all(Col.prescriptions)
          .firstWhere((p) => p.userId == demoCustomerId && p.status == RxStatus.approved)
          .id;
      bool needsAnother(String id) => s.rxNeed(s.order(id)) == RxNeed.another;
      OrderStatus of(String id) => s.order(id).status;

      // They can choose another prescription that has it.
      final swapped = s.place({'cetirizine-10': 1}, rx: rx);
      expect(s.until('a no', () => needsAnother(swapped)), inInclusiveRange(3, 7));
      expect(s.rx(rx).status, RxStatus.approved, reason: 'it is still good for the others');
      final other = s.addPrescription(photo: 'sample:2');
      final swap = {'id': swapped, 'prescriptionId': other};
      s.run(demoCustomerId, 'swapPrescription', swap);
      s.until('accepted', () => of(swapped) == OrderStatus.accepted, within: 12);

      // If they do nothing, the rest comes without it, or nothing at all.
      final mixed = s.place({'pantoprazole-40': 1, 'metformin-500': 1}, rx: rx);
      final alone = s.place({'pantoprazole-40': 1}, rx: s.addPrescription(photo: 'sample:3'));
      s.until('a no', () => needsAnother(mixed) && needsAnother(alone), within: 7);
      final waited = s.until('an end', () => !needsAnother(mixed) && !needsAnother(alone));
      expect(waited, inInclusiveRange(54, 82));
      expect(s.order(mixed).lines.single.productId, 'metformin-500');
      s.until('accepted', () => of(mixed) != OrderStatus.placed, within: 20);
      expect(of(alone), OrderStatus.cancelled);
    });

    test('the first order comes as it is, and with the next the shop has a question', () {
      final s = Stage(Role.customer);
      bool isDone(String id) => !s.order(id).status.isOpen || s.order(id).allPacked;
      final first = s.place({'ors-orange': 2, 'paracetamol-650': 1});
      s.until(
        'the first bag',
        () => isDone(first),
        within: 60,
        each: () {
          expect(s.order(first).offer, isNull);
        },
      );
      final second = s.place({'ors-orange': 2, 'bandage-roll': 1});
      s.until('a question', () => s.order(second).offer != null, within: 60);
      final asked = s.order(second).offer!;
      expect((asked.productId, asked.qty), ('ors-orange', 2));
      s.play(30);
      expect(s.order(second).status, OrderStatus.accepted, reason: 'the bag waits');
      expect(s.order(second).lineOf('bandage-roll')!.packed, isTrue);
      s
        ..run(demoCustomerId, 'answerOffer', {'id': second, 'yes': true})
        ..until('the bag', () => s.order(second).status.index >= OrderStatus.packed.index);
      expect(s.order(second).lineOf(asked.insteadId), isNotNull);
      final third = s.place({'paracetamol-650': 1});
      s.until('the third bag', () => isDone(third), within: 60);
    });

    test('the neighbours leave the shopkeeper something to do', () {
      final s = Stage(Role.customer);
      Map<String, OrderStatus> neighbours() => {
        for (final o in s.db.all(Col.orders))
          if (o.customer.id != demoCustomerId && o.status.index < OrderStatus.pickedUp.index)
            o.number: o.status,
      };
      final before = neighbours();
      expect(before, hasLength(4));
      s.play(600);
      expect(neighbours(), before);
      expect(s.db.all(Col.orders).where((o) => o.createdAt.isAfter(s.start)), isEmpty);
    });

    test('bags left over from another day do not lie around', () {
      final s = Stage(Role.customer)..play(1);
      s.time = s.time.add(const Duration(days: 1));
      final mine = s.place({'ors-orange': 1});
      s.until('mine packed', () => s.order(mine).status == OrderStatus.packed, within: 20);
      s.until('all done', () => s.open.isEmpty, within: 900);
    });

    test('a scheduled order waits for its window', () {
      final s = Stage(Role.customer)..play(1);
      final slot = slotsFrom(s.db.shop, s.time).first;
      final id = s.place({'ors-orange': 1}, slot: slot);
      s.until('accepted', () => s.order(id).status == OrderStatus.accepted, within: 6);
      s.play(60);
      expect(s.order(id).packedCount, 0);
      final chat = s.say(demoCustomerId, id, 'When will it come?');
      expect(s.answerIn(chat).text, contains('is planned for today, 8:00 pm to 10:00 pm'));

      s.time = slot.start.subtract(const Duration(minutes: 59));
      s.until('packed', () => s.order(id).status == OrderStatus.packed, within: 20);
      s.play(60);
      expect(s.order(id).rider, isNull);

      s.time = slot.start.subtract(const Duration(minutes: 2));
      s.until('delivered', () => s.order(id).status == OrderStatus.delivered);
      final arrived = s.order(id).timeOf(OrderStatus.arrived)!;
      expect(arrived.isBefore(slot.start.subtract(const Duration(minutes: 1))), isFalse);
      expect(arrived.isBefore(slot.end), isTrue);
    });

    test('cancelling half-way stops everybody', () {
      final s = Stage(Role.customer)..play(1);
      final id = s.place({'ors-orange': 1, 'zinc-20': 1});
      s.until('packing', () => s.order(id).packedCount == 1);
      s.run(demoCustomerId, 'cancelOrder', {'id': id, 'reason': 'Ordered by mistake'});
      s.play(120);
      expect(s.order(id).status, OrderStatus.cancelled);
    });
  });

  group('signed in as the shopkeeper', () {
    test('customers order now and then, but never flood the counter', () {
      final s = Stage(Role.shopkeeper);
      final first = s.db.counters['order']!;
      final placed = <String>{for (final o in s.db.all(Col.orders)) o.id};
      final came = <int>[];
      var second = 0;
      void look() {
        second++;
        for (final o in s.db.all(Col.orders)) {
          if (placed.add(o.id)) came.add(second);
        }
        expect(s.placed.length, lessThanOrEqualTo(4));
      }

      s.play(400, each: look);
      expect(came, hasLength(2), reason: 'two were waiting already and four are enough');
      expect(came.first, inInclusiveRange(5, 10));
      expect(came.last - came.first, inInclusiveRange(40, 91));
      expect(s.db.counters['order'], first + 2);

      for (var i = 0; i < 600; i++) {
        final next = s.placed.firstOrNull;
        if (next != null && i % 5 == 0) s.pack(next.id);
        s.play(1, each: look);
      }
      final gaps = [for (var i = 3; i < came.length; i++) came[i] - came[i - 1]];
      expect(gaps.length, greaterThan(5));
      expect(gaps, everyElement(inInclusiveRange(40, 91)));
    });

    test('some order what nobody has looked for on their prescription yet', () {
      // Somebody who wants to play the pharmacist should not wait for this all evening.
      final found = <String>{};
      for (var seed = 1; seed <= 40 && found.length < 2; seed++) {
        final s = Stage(Role.shopkeeper, seed: seed);
        s.play(
          1500,
          each: () {
            for (final o in s.placed.toList()) {
              final rx = s.db.find(Col.prescriptions, o.prescriptionId);
              if (rx?.status == RxStatus.approved && s.rxNeed(o) == RxNeed.check) {
                final news = uncovered(o, rx, (id) => s.db.find(Col.products, id)).single;
                found.add(rx!.photos.single.contains(news.name) ? 'on it' : 'not on it');
              }
              s.pack(o.id);
            }
          },
        );
      }
      expect(found, {'on it', 'not on it'});
    });

    test('customers say whether something else will do', () {
      final s = Stage(Role.shopkeeper);
      final waiting = s.open.firstWhere((o) => o.status == OrderStatus.accepted);
      final line = waiting.lines.firstWhere((l) => !l.needsRx);
      s.run(demoShopkeeperId, 'offerInstead', {
        'id': waiting.id,
        'productId': line.productId,
        'insteadId': 'ors-orange',
        'qty': 1,
      });
      s.until('an answer', () => s.order(waiting.id).offer == null, within: 25);
      expect(s.order(waiting.id).lineOf(line.productId), isNull);
    });

    test('a packed order is collected, delivered and often rated', () {
      final s = Stage(Role.shopkeeper);
      final id = s.placed.firstWhere((o) => !o.needsRx).id;
      s
        ..play(2)
        ..pack(id);
      Order o() => s.order(id);
      s.until('a rider', () => o().rider != null, within: 10);
      expect(o().rider!.id, isNot(demoRiderId), reason: 'he stays free for the person');
      // Both others are out with a bag at first, so this one waits until one is back.
      s.until('collected', () => o().status == OrderStatus.pickedUp, within: 150);
      final ride = s.until('at the door', () => o().status == OrderStatus.arrived);
      expect(ride, inInclusiveRange(59, 92));
      s.until('delivered', () => o().status == OrderStatus.delivered, within: 12);

      s.play(1200);
      final done = s.db.all(Col.orders).where((o) {
        final at = o.timeOf(OrderStatus.delivered);
        return at != null && at.isAfter(s.start);
      });
      expect(done.where((o) => o.rating != null), isNotEmpty);
      expect(s.deedsOf(Role.shopkeeper), hasLength(2), reason: 'accepting and packing one order');
    });

    test('a rider says when he is at the counter, and takes along whatever is ready', () {
      final s = Stage(Role.shopkeeper);
      final homes = [
        for (final a in s.db.all(Col.addresses))
          if (a.isDefault && a.userId != demoCustomerId) a.userId,
      ];
      final busy = {for (final o in s.open) o.customer.id};
      final two = homes.where((id) => !busy.contains(id)).take(2).toList();
      final ids = [
        for (final id in two) s.place({'ors-orange': 1}, by: id),
      ];
      for (final id in ids) {
        s
          ..run(demoShopkeeperId, 'acceptOrder', {'id': id})
          ..run(demoShopkeeperId, 'assignRider', {'id': id, 'riderId': demoRiderId});
      }
      Iterable<Notice> here() => s.db
          .all(Col.notices)
          .where((n) => n.userId == demoShopkeeperId && n.title == 'Santhosh is here');
      s.until('a word from the rider', () => here().isNotEmpty, within: 5);
      expect(here().single.body, contains('not packed yet'));

      for (final id in ids) {
        s
          ..run(demoShopkeeperId, 'setLinePacked', {
            'id': id,
            'productId': 'ors-orange',
            'packed': true,
          })
          ..run(demoShopkeeperId, 'packOrder', {'id': id});
      }
      s.until('both collected', () => ids.every((id) => s.order(id).isOut), within: 25);
      expect(here(), isEmpty);
      final [first, second] = stopsOf(ids.map(s.order));
      expect((first.stopsBefore, second.stopsBefore), (0, 1));
      expect(second.eta!.isAfter(first.eta!), isTrue);
      s.until('at the first door', () => s.order(first.id).status == OrderStatus.arrived);
      expect(s.order(second.id).status, OrderStatus.pickedUp);
      s.until('both delivered', () => ids.every((id) => s.order(id).status.isDone));
    });

    test('the seeded bags all find their way', () {
      final s = Stage(Role.shopkeeper);
      final ready = [
        for (final o in s.open)
          if (o.status.index >= OrderStatus.packed.index) o.id,
      ];
      expect(ready, hasLength(3));
      s.until('all handed over', () => ready.every((id) => !s.order(id).status.isOpen));
      expect(ready.map((id) => s.order(id).status), everyElement(OrderStatus.delivered));
    });

    test('a refused prescription makes the customer cancel', () {
      final s = Stage(Role.shopkeeper);
      final order = s.placed.firstWhere((o) => o.needsRx);
      s.play(1);
      s.run(demoShopkeeperId, 'reviewPrescription', {
        'id': order.prescriptionId,
        'approve': false,
        'note': 'The date is missing.',
      });
      final took = s.until(
        'cancelled',
        () => s.order(order.id).status == OrderStatus.cancelled,
        within: 27,
      );
      expect(took, greaterThanOrEqualTo(15));
      expect(s.order(order.id).cancelReason, startsWith('I will ask the doctor'));
    });

    test('customers answer the shop and support stays out of it', () {
      final s = Stage(Role.shopkeeper)..play(1);
      final order = s.placed.first;
      final chat = s.say(demoShopkeeperId, order.id, 'The gel is out of stock. Is that okay?');
      final answer = s.answerIn(chat);
      expect(answer.senderId, order.customer.id);
      expect(answer.text, contains('leave it out'));
      s.play(60);
      expect(s.messages(chat).last.at, answer.at, reason: 'one answer is enough');
    });
  });

  group('money and bags that come back', () {
    test('a rider without change puts it into the wallet', () {
      final s = Stage(Role.customer);
      final wallet = balanceOf(s.db, demoCustomerId, LedgerKind.wallet);
      final id = s.place({'ors-orange': 1}, payWith: Money.of(200));
      final change = s.order(id).changeToBring;
      expect(change.isPositive, isTrue);
      s.until('delivered', () => s.order(id).status == OrderStatus.delivered);
      expect(balanceOf(s.db, demoCustomerId, LedgerKind.wallet) - wallet, change.minor);
    });

    test('some neighbours say what they will pay with', () {
      final s = Stage(Role.admin)..play(1200);
      final paid = [
        for (final o in s.db.all(Col.orders))
          if (o.createdAt.isAfter(s.start) && o.payMethod == PayMethod.cash && !o.isCounter) o,
      ];
      expect(paid.where((o) => o.payWith != null), isNotEmpty);
      for (final o in paid) {
        if (o.payWith case final note?) expect(cashProblem(note, o.bill.payable), null);
      }
    });

    String waiting(Stage s) => s.db.all(Col.orders).singleWhere((o) => o.comingBack).id;

    test('the shop unpacks what the person brought back', () {
      final s = Stage(Role.rider)..play(1);
      final id = s.open.firstWhere((o) => o.isOpenJob && o.status == OrderStatus.packed).id;
      Order o() => s.order(id);
      s
        ..run(demoRiderId, 'takeJob', {'id': id})
        ..run(demoRiderId, 'pickUp', {'id': id, 'code': o().pickupCode})
        ..run(demoRiderId, 'arrive', {'id': id})
        ..run(demoRiderId, 'failDelivery', {'id': id, 'reason': 'Nobody was home'});
      final product = o().lines.first.productId;
      int left() => s.db.get(Col.products, product).stockOn(s.time);
      final before = left();
      s.until('unpacked', () => o().backAt != null, within: 16);
      expect(left(), before + o().lines.first.qty);
      expect(o().comingBack, isFalse);
    });

    test('a bag from before waits for the person who works in the shop', () {
      for (final role in [Role.customer, Role.shopkeeper]) {
        final s = Stage(role), id = waiting(s);
        s.play(120);
        expect(s.order(id).comingBack, isTrue, reason: role.name);
      }
      final s = Stage(Role.admin), id = waiting(s);
      final cold = s.order(id).lines.firstWhere((l) => l.cold);
      int left() => s.db.get(Col.products, cold.productId).stockOn(s.time);
      final before = left();
      s.until('unpacked', () => !s.order(id).comingBack, within: 100);
      expect(left(), before, reason: 'it was out of the fridge for too long');
    });
  });

  group('signed in as a rider', () {
    Iterable<Order> offers(Stage s) => s.open.where((o) => o.isOpenJob);

    test('one or two jobs are always waiting and nobody else takes them', () {
      final s = Stage(Role.rider);
      expect(offers(s), isNotEmpty, reason: 'there is one at first sign-in');
      final seen = <String, int>{};
      final riders = s.riders;
      s.play(
        600,
        each: () {
          expect(offers(s).length, inInclusiveRange(1, 2));
          for (final o in offers(s)) {
            seen.update(o.id, (n) => n + 1, ifAbsent: () => 1);
          }
        },
      );
      expect(seen, hasLength(2));
      expect(seen.values.reduce(min), greaterThan(500), reason: 'they stay on offer');
      expect(s.riders, riders, reason: 'no rider moves by himself');
      expect(s.deedsOf(Role.rider), isEmpty);
    });

    test('the shop packs what the person takes and both codes arrive in the chat', () {
      final s = Stage(Role.rider)..play(45);
      expect(offers(s), hasLength(2));
      final id = offers(s).firstWhere((o) => o.status == OrderStatus.accepted).id;
      Order o() => s.order(id);
      final inTheBag = o().packedCount;
      s.play(60);
      expect(o().packedCount, inTheBag, reason: 'packing goes on once somebody takes the job');

      s.run(demoRiderId, 'takeJob', {'id': id});
      s.until('packed', () => o().status == OrderStatus.packed, within: 20);
      ChatThread? chat() => s.db.all(Col.threads).where((t) => t.orderId == id).firstOrNull;
      s.until('the pickup code', () => chat() != null, within: 8);
      expect(chat()!.last!.senderId, demoShopkeeperId);
      expect(
        chat()!.last!.text,
        'It is ready at the counter. The pickup code is ${o().pickupCode}.',
      );

      s.run(demoRiderId, 'pickUp', {'id': id, 'code': o().pickupCode});
      s.play(90);
      expect(o().status, OrderStatus.pickedUp);
      expect(o().riderAt, s.db.shop.at, reason: 'the person does the riding');
      s.run(demoRiderId, 'moveRider', {'at': o().address!.at.toJson(), 'heading': 10});
      s.run(demoRiderId, 'arrive', {'id': id});
      final before = chat()!.messages.length;
      s.until('the door code', () => chat()!.messages.length > before, within: 8);
      expect(chat()!.last!.text, 'Coming to the door. My code is ${o().deliveryCode}.');
      expect(chat()!.last!.senderId, o().customer.id);
      s.run(demoRiderId, 'deliver', {'id': id, 'code': o().deliveryCode});
      s.play(30);
      expect(chat()!.messages, hasLength(before + 1), reason: 'each code is told once');
      expect(offers(s).length, inInclusiveRange(1, 2), reason: 'the next job is there');
    });

    test('passing on a job brings another one', () {
      final s = Stage(Role.rider)..play(45);
      final passed = offers(s).map((o) => o.id).toList();
      for (final id in passed) {
        s.run(demoRiderId, 'passJob', {'id': id});
      }
      List<Order> fresh() => [
        for (final o in offers(s))
          if (o.declinedBy.isEmpty) o,
      ];
      expect(fresh(), isEmpty);
      s.until('a new job', () => fresh().length == 1, within: 6);
      s.until('and another', () => fresh().length == 2, within: 42);
      s.until(
        'the passed ones are gone',
        () => passed.every((id) => s.order(id).status == OrderStatus.cancelled),
        within: 100,
      );
    });

    test('the other rider cannot be played either', () {
      final s = Stage(Role.rider);
      final onTheRoad = [
        for (final o in s.open)
          if (o.status == OrderStatus.pickedUp) o.id,
      ];
      expect(onTheRoad, hasLength(2));
      s.play(300);
      for (final id in onTheRoad) {
        expect(s.order(id).status, OrderStatus.pickedUp);
      }
    });
  });

  group('signed in as an admin', () {
    test('the whole shop goes about its day', () {
      final s = Stage(Role.admin, seed: 4);
      final before = s.db.all(Col.orders).length;
      var most = 0;
      s.play(1800, each: () => most = max(most, s.open.length));
      final since = [
        for (final o in s.db.all(Col.orders))
          if (o.createdAt.isAfter(s.start)) o,
      ];
      expect(s.db.all(Col.orders).length, before + since.length);
      expect(since.length, inInclusiveRange(15, 40));
      expect(since.where((o) => o.isCounter).length, inInclusiveRange(4, 13));
      expect(since.where((o) => o.status == OrderStatus.delivered && !o.isCounter), isNotEmpty);
      expect(most, lessThanOrEqualTo(7), reason: 'work does not pile up');

      expect(s.deedsOf(Role.admin), isEmpty);
      for (final id in demoApplicants) {
        expect(s.db.get(Col.users, id).status, UserStatus.pending);
      }
      final notices = <String, int>{};
      for (final n in s.db.all(Col.notices)) {
        notices.update(n.userId, (c) => c + 1, ifAbsent: () => 1);
      }
      for (final id in [...demoNeighbours, ...demoOtherRiders]) {
        expect(notices[id] ?? 0, lessThan(45), reason: 'nobody reads the notices of $id');
      }
    });
  });

  group('signed in as support', () {
    test('questions come in and people answer back', () {
      final s = Stage(Role.support, seed: 2);
      final known = {for (final t in s.db.all(Col.threads)) t.id};
      ChatThread? fresh() => s.db.all(Col.threads).where((t) => !known.contains(t.id)).firstOrNull;
      final first = s.until('a question', () => fresh() != null, within: 92);
      expect(first, greaterThanOrEqualTo(45));
      final id = fresh()!.id;
      final question = demoQuestions.firstWhere((q) => q.text == fresh()!.last!.text);

      s.run(demoSupportId, 'sendMessage', {'id': id, 'text': 'I have looked into it for you.'});
      expect(s.db.get(Col.threads, id).status, TicketStatus.waiting);
      final answer = s.answerIn(id);
      expect(answer.senderId, s.db.get(Col.threads, id).customerId);
      expect(answer.text, question.then);

      s.play(1200);
      final waiting = s.db
          .all(Col.threads)
          .where((t) => t.kind == ThreadKind.support && !t.isForPharmacist)
          .where((t) => t.status != TicketStatus.resolved);
      expect(waiting.length, inInclusiveRange(3, 5));
      expect(s.deedsOf(Role.support), hasLength(1));
    });

    test('someone the agent answered before this comes back too', () {
      final s = Stage(Role.support);
      final ticket = s.db.all(Col.threads).firstWhere((t) => t.status == TicketStatus.waiting);
      final before = ticket.messages.length;
      final took = s.until('a reply', () => s.messages(ticket.id).length > before, within: 152);
      expect(took, greaterThanOrEqualTo(60));
      expect(s.db.get(Col.threads, ticket.id).status, TicketStatus.open);
    });

    test('a refund is noticed', () {
      final s = Stage(Role.support)..play(1);
      final done = s.db
          .all(Col.orders)
          .lastWhere((o) => o.status == OrderStatus.delivered && !o.isCounter);
      final asked = s.run(done.customer.id, 'openTicket', {
        'subject': 'One pack is missing',
        'topic': 'Order',
        'text': 'One pack is missing from the bag.',
        'orderId': done.id,
      });
      final ticket = s.idOf(asked);
      s.play(5);
      s.run(demoSupportId, 'refundOrder', {
        'id': done.id,
        'amount': 1000,
        'reason': 'One pack was missing',
      });
      s.run(demoSupportId, 'sendMessage', {'id': ticket, 'text': 'I have refunded it.'});
      expect(s.answerIn(ticket).text, 'I can see it in my wallet. Thank you.');
    });
  });

  group('conversations', () {
    /// Asks [text] in an order chat with the shop, one with a rider, and a support ticket.
    Map<String, ChatMessage> askEverywhere(String text, {int seed = 1}) {
      final s = Stage(Role.customer, seed: seed)..play(1);
      // A long list, so that the shop is still packing when the answer comes.
      final list = {
        for (final p in s.db.all(Col.products))
          if (!p.needsRx && p.stockOn(s.time) > 2) p.name: p.id,
      };
      final packing = s.place({for (final id in list.values.take(16)) id: 1});
      s.until('accepted', () => s.order(packing).status == OrderStatus.accepted);
      final riding = s.liveOrderOf(demoCustomerId).id;
      expect(s.order(riding).status, OrderStatus.pickedUp);
      final ticket = s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': 'A question',
          'topic': 'Order',
          'text': text,
        }),
      );
      final chats = {
        'shop': s.say(demoCustomerId, packing, text),
        'rider': s.say(demoCustomerId, riding, text),
        'support': ticket,
      };
      final before = {for (final c in chats.values) c: s.messages(c).length};
      s.until(
        'three answers to "$text"',
        () => before.entries.every((e) => s.messages(e.key).length > e.value),
        within: 12,
      );
      return chats.map((who, chat) => MapEntry(who, s.messages(chat)[before[chat]!]));
    }

    const pharmacist = 'I will ask the pharmacist to call you.';

    for (final question in const [
      'Can I take this after food?',
      'how many tablets a day',
      'Is it safe during pregnancy?',
      'My son has a fever, what should I give him',
      'Can I take paracetamol and ibuprofen together?',
      'What is the dose for a 5 year old?',
      'Any side effects?',
      'Is there a generic for this one?',
      'I missed my morning tablet',
      'Does cetirizine make you sleepy?',
      'My sugar is 240 since yesterday',
      'should i stop taking amlodipine',
      'which is stronger, the 500 or the 650 tablet?',
      'Can I give it to my daughter? She is 4',
      'Is Dolo the same as paracetamol?',
      'The strip is expired. Can I still use it?',
    ]) {
      test('nobody gives medical advice: $question', () {
        final answers = askEverywhere(question);
        expect(answers.values.map((m) => m.text), everyElement(pharmacist));
        expect(answers['rider']!.senderRole, Role.shopkeeper, reason: 'the shop steps in');
        expect(answers['support']!.senderRole, Role.support);
      });
    }

    for (final cry in const [
      'My baby swallowed the whole bottle',
      'he took too many tablets',
      'She has chest pain',
      'my father cannot breathe properly',
    ]) {
      test('an emergency is sent to 112: $cry', () {
        final answers = askEverywhere(cry);
        expect(
          answers.values.map((m) => m.text),
          everyElement('If this is an emergency, please call 112 now. $pharmacist'),
        );
      });
    }

    for (final (text, shop, rider, support) in const [
      ('Where is my order?', 'items are in the bag', 'km away', 'P-1'),
      ('How much do I have to pay?', 'at the door', 'at the door', '₹'),
      ('Please ring the bell twice', '.', '.', 'landmark'),
      ('Can I cancel it?', 'cancel', 'can no longer be cancelled', 'cancel'),
      ('One strip is damaged', 'write to them from Help', 'write to them from Help', 'sorry'),
      ('Are you a real person?', 'This is the demo', 'This is the demo', 'This is the demo'),
      ('Do you have any coupon codes?', 'FREERIDE', 'FREERIDE', 'FREERIDE'),
      ('Can you send me the invoice', 'after delivery', 'after delivery', 'after delivery'),
      ('What are your timings?', 'day and night', 'day and night', 'day and night'),
      ('Do you have a wheelchair?', 'do not have that', 'do not have that', 'pass your question'),
      ('I gave the wrong address', 'cannot change', 'Please call me', 'keeps the one it has'),
      ('I forgot my password', 'An admin can', 'An admin can', 'An admin can'),
    ]) {
      test('the answer fits: $text', () {
        for (var seed = 1; seed <= 3; seed++) {
          final answers = askEverywhere(text, seed: seed);
          expect(answers['shop']!.text, contains(shop));
          expect(answers['rider']!.text, contains(rider));
          expect(answers['support']!.text, contains(support));
        }
      });
    }

    /// What the shop answers when somebody asks the pharmacist, about [product] if there is one.
    ChatMessage ask(String text, {String? product}) {
      final s = Stage(Role.customer)..play(1);
      final p = s.db.find(Col.products, product);
      final thread = s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': p?.name ?? 'A question',
          'topic': pharmacistTopic,
          'productId': ?product,
          'text': p == null ? text : 'I have a question about ${p.name} (${p.maker}). $text',
        }),
      );
      final answer = s.answerIn(thread);
      expect(answer.senderRole, Role.shopkeeper);
      return answer;
    }

    for (final question in const [
      'How much for my son, 4 years old, 15 kg?',
      'How much can a 4 year old have?',
      'What is the right amount for 15 kg?',
    ]) {
      test('the pharmacist calls: $question', () {
        const words =
            'Ravi Shenoy, our pharmacist, calls you in a few minutes. If your child seems very '
            'unwell, call 112.';
        expect(ask(question, product: 'paracetamol-syrup-60').text, words);
        expect(ask(question).text, words);
      });
    }

    test('the pharmacist also calls about what sounds like money, hours or stock', () {
      for (final question in const [
        'How much is too much?',
        'Is it still good when it was open for a month?',
        'Which other brand is the same?',
        'My mother is 74 years old. Can she have it?',
        'Do you have something for a cough?',
      ]) {
        expect(ask(question, product: 'paracetamol-650').text, contains('If you feel very unwell'));
      }
      expect(ask('She took the whole strip', product: 'paracetamol-650').text, contains('112 now'));
    });

    test('the pharmacist looks on the shelf for what somebody names', () {
      for (final (question, answer, product) in const [
        (
          'Do you have crocin?',
          'Yes. Crocin has paracetamol in it, and this is ours.',
          'paracetamol-650',
        ),
        (
          'Do you have dolo 650?',
          'Yes. Dolo has paracetamol in it, and this is ours.',
          'paracetamol-650',
        ),
        (
          'Do you have thyronorm 50?',
          'Yes. Thyronorm has levothyroxine in it, and this is ours. It needs a prescription.',
          'levothyroxine-50',
        ),
        ('Do you have a thermometer?', 'Yes, we have it.', 'digital-thermometer'),
        ('Do you have a wheelchair?', 'We do not have that, sorry.', null),
      ]) {
        final said = ask(question);
        expect((said.text, said.productId), (answer, product), reason: question);
      }
      final it = ask('Do you have it in stock?', product: 'paracetamol-syrup-60');
      expect((it.text, it.productId), ('Yes, we have it.', 'paracetamol-syrup-60'));

      final soldOut = Stage(
        Role.customer,
      ).db.all(Col.products).firstWhere((p) => p.active && p.batches.every((b) => b.qty == 0));
      final none = ask('Do you have it in stock?', product: soldOut.id);
      expect(none.text, startsWith('Not at the moment, sorry. Tap the heart beside it'));
      expect(none.productId, isNull);
    });

    test('support passes on what only the pharmacist can say', () {
      final s = Stage(Role.customer)..play(1);
      String open(String text) => s.idOf(
        s.run(demoCustomerId, 'openTicket', {'subject': 'Hi', 'topic': 'Order', 'text': text}),
      );
      final shelf = open('Do you have crocin?');
      expect(s.answerIn(shelf).senderRole, Role.support);
      final said = s.answerIn(shelf);
      expect((said.senderRole, said.productId), (Role.shopkeeper, 'paracetamol-650'));

      final dose = open('What is the dose for a 5 year old?');
      expect(s.answerIn(dose).text, pharmacist);
      expect(s.answerIn(dose).text, startsWith('Ravi Shenoy, our pharmacist, calls you'));

      // The person is the one in support.
      final t = Stage(Role.support)..play(1);
      final ticket = t.idOf(
        t.run('usr_harish', 'openTicket', {
          'subject': 'Hi',
          'topic': 'Order',
          'text': 'Do you have dolo 650?',
        }),
      );
      t.play(30);
      expect(t.messages(ticket), hasLength(1), reason: 'that is up to support');
      t.run(demoSupportId, 'updateTicket', {'id': ticket, 'topic': pharmacistTopic});
      expect(t.answerIn(ticket).productId, 'paracetamol-650');
    });

    test('customers ask a shopkeeper, one after the other', () {
      final s = Stage(Role.shopkeeper);
      Iterable<ChatThread> questions() =>
          s.db.all(Col.threads).where((t) => t.isForPharmacist && t.createdAt.isAfter(s.start));
      s.until('a question', () => questions().isNotEmpty, within: 152);
      final t = questions().first;
      s.play(60);
      expect(s.messages(t.id), hasLength(1), reason: 'the answer is up to the person');
      s.run(demoShopkeeperId, 'sendMessage', {'id': t.id, 'text': 'May I call you?'});
      expect(s.answerIn(t.id, within: 152).senderId, t.customerId);
    });

    test('the pharmacist copies how to take it from a sample, ready to be reminded of', () {
      final s = Stage(Role.customer)..play(1);
      final rx = s.addPrescription(photo: 'sample:2');
      s.until('checked', () => s.rx(rx).status == RxStatus.approved);
      expect(
        {for (final e in s.rx(rx).directions.entries) e.key: e.value.short},
        {'azithromycin-500': '1-0-0, 5 days', 'cetirizine-10': '0-0-1, 10 days'},
      );
      final made = s.run(demoCustomerId, 'startReminders', {'prescriptionId': rx});
      expect(asJson(made).strings('ids'), hasLength(2));
    });

    test('thanking support closes the ticket', () {
      final s = Stage(Role.customer)..play(1);
      final ticket = s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': 'Hello',
          'topic': 'Account',
          'text': 'How do I change my password?',
        }),
      );
      expect(s.answerIn(ticket).text, contains('from your account page'));
      expect(s.db.get(Col.threads, ticket).agentId, demoSupportId);
      s.run(demoCustomerId, 'sendMessage', {'id': ticket, 'text': 'That worked, thank you'});
      expect(s.answerIn(ticket).text, endsWith('I will mark this as solved.'));
      s.play(1);
      expect(s.db.get(Col.threads, ticket).status, TicketStatus.resolved);
    });

    test('the owner answers a report, and leaves it to the person what becomes of it', () {
      final s = Stage(Role.customer)..play(1);
      final review = s.db.all(Col.reviews).firstWhere((r) => r.userId != demoCustomerId);
      s.run(demoCustomerId, 'report', {'id': review.id, 'reason': 'rude'});
      final report = s.db.all(Col.threads).last;
      final answers = [s.answerIn(report.id)];
      s.run(demoCustomerId, 'sendMessage', {'id': report.id, 'text': 'They wrote it twice'});
      answers.add(s.answerIn(report.id));
      expect(
        {for (final m in answers) (m.senderId, m.text)},
        {
          (demoAdminId, 'Thank you for telling us. I will look at it today.'),
          (demoAdminId, 'Thank you. That helps me to decide what to do.'),
        },
      );
      s.run(demoCustomerId, 'sendMessage', {'id': report.id, 'text': 'Thanks'});
      expect(s.answerIn(report.id).senderId, demoAdminId);
      s.play(60);
      expect(s.db.get(Col.threads, report.id).status, isNot(TicketStatus.resolved));
      expect(s.db.get(Col.reviews, review.id).hidden, isFalse);
      expect(s.db.get(Col.users, review.userId).status, UserStatus.active);
    });

    test('a report waits for the person who is the owner', () {
      final s = Stage(Role.admin)..play(1);
      final review = s.db.all(Col.reviews).firstWhere((r) => r.userId == demoCustomerId);
      s.run('usr_harish', 'report', {'id': review.id, 'reason': 'rude'});
      final report = s.db.all(Col.threads).last;
      s.play(120);
      expect(s.messages(report.id), hasLength(1));
      s
        ..run(demoAdminId, 'setReviewHidden', {'id': review.id, 'hidden': true})
        ..run(demoAdminId, 'sendMessage', {'id': report.id, 'text': 'It is hidden now.'});
      expect(s.answerIn(report.id).senderId, 'usr_harish');
    });

    test('nobody in support is shown a report, or waits for its answer', () {
      final s = Stage(Role.support)..play(1);
      final chat = s.db.all(Col.threads).firstWhere((t) => t.last?.senderRole == Role.customer);
      s.run(demoSupportId, 'report', {'id': chat.last!.id, 'threadId': chat.id, 'reason': 'rude'});
      final report = s.db.all(Col.threads).last;
      expect(s.answerIn(report.id).senderId, demoAdminId);
      s.play(400);
      expect(s.messages(report.id), hasLength(2), reason: 'they do not talk to themselves');
    });

    /// Writes [text] in a ticket as [me], and gives back what the other side says to it.
    String says(Stage s, String ticket, String me, String text) {
      s.run(me, 'sendMessage', {'id': ticket, 'text': text});
      return s.answerIn(ticket).text;
    }

    test('support knows what somebody wants who has told what was wrong', () {
      final s = Stage(Role.customer)..play(1);
      final order = s.db
          .all(Col.orders)
          .lastWhere(
            (o) =>
                o.customer.id == demoCustomerId &&
                o.status == OrderStatus.delivered &&
                o.refunds.isEmpty,
          );
      String ask(String text) => s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': 'Wrong or damaged item',
          'topic': 'Order',
          'text': text,
          'orderId': order.id,
        }),
      );
      final told = ask('One of the strips in the bag is torn open.');
      expect(s.answerIn(told).text, contains('sorry'));
      expect(says(s, told, demoCustomerId, 'I want a refund'), contains('checking the refund'));
      expect(
        says(s, told, demoCustomerId, 'Please send the right one'),
        contains('checking what we can send you'),
      );
      // Nobody can check what they have not been told.
      expect(s.answerIn(ask('I want a refund')).text, contains('what happened'));
    });

    test('support asks what else there is, and goes on when it is not solved after all', () {
      final s = Stage(Role.customer)..play(1);
      final ticket = s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': 'App or account',
          'topic': 'Account',
          'text': 'The page with my orders stays empty.',
        }),
      );
      s.answerIn(ticket);
      const anythingElse = 'Is there anything else I can help with?';
      expect(says(s, ticket, demoCustomerId, 'It works now'), anythingElse);
      expect(says(s, ticket, demoCustomerId, 'No'), 'Alright. I will mark this as solved.');
      s.play(1);
      expect(s.db.get(Col.threads, ticket).status, TicketStatus.resolved);
      expect(says(s, ticket, demoCustomerId, 'I still need help'), contains('not solved yet'));
      expect(s.db.get(Col.threads, ticket).status, isNot(TicketStatus.resolved));
    });

    test('whoever asked has an answer to every ready reply of support', () {
      final s = Stage(Role.support)..play(1);
      final ticket = s.db
          .all(Col.threads)
          .firstWhere((t) => t.subject == 'Wrong item in my bag' && t.orderId != null);
      final item = s.db.get(Col.orders, ticket.orderId!).lines.first.name;
      final answers = {
        'Hello Harish, let me check that.': 'I will wait',
        'Sorry about that.': 'No problem',
        'Which item was it?': 'It was the $item.',
        'Could you send a photo?': 'I do not have a photo',
        'Could you tell me more?': 'what I wrote above',
        'Would a refund be fine?': 'a refund would be fine',
        'One moment, let me check.': 'I will wait',
        'Anything else I can help with?': 'that is all',
        'Have a good day.': 'You too',
      };
      for (final MapEntry(key: reply, value: words) in answers.entries) {
        expect(says(s, ticket.id, demoSupportId, reply), contains(words), reason: reply);
      }
    });

    test('two quick messages get one answer, and nobody repeats himself', () {
      final s = Stage(Role.customer)..play(1);
      final id = s.place({'ors-orange': 1, 'zinc-20': 1});
      final chat = s.say(demoCustomerId, id, 'Hello');
      s
        ..play(2)
        ..say(demoCustomerId, id, 'Please leave it with the guard')
        ..play(30);
      expect(s.messages(chat), hasLength(3));

      final said = <String>{s.messages(chat).last.text};
      s.say(demoCustomerId, id, 'The guard sits next to the gate');
      expect(said.add(s.answerIn(chat).text), isTrue);
    });
  });

  group('somebody is writing', () {
    /// Signs in as [role] with a conversation at hand: its id, and who the person is.
    (Stage, {String me, String chat}) begin(Role role, String kind, {int seed = 1}) {
      final s = Stage(role, seed: seed)..play(1);
      String ticket(String userId, String topic) => s.idOf(
        s.run(userId, 'openTicket', {'subject': 'Hi', 'topic': topic, 'text': 'A question'}),
      );
      final live = s.liveOrderOf(demoCustomerId).id;
      switch ((role, kind)) {
        case (Role.customer, 'support'):
          return (s, me: demoCustomerId, chat: ticket(demoCustomerId, 'Order'));
        case (Role.customer, 'pharmacist'):
          return (s, me: demoCustomerId, chat: ticket(demoCustomerId, pharmacistTopic));
        case (Role.customer, 'shop'):
          final id = s.place({'ors-orange': 1});
          return (s, me: demoCustomerId, chat: s.say(demoCustomerId, id, 'A question'));
        case (Role.customer, 'rider'):
          return (s, me: demoCustomerId, chat: s.say(demoCustomerId, live, 'A question'));
        case (Role.rider, 'support'):
          return (s, me: demoRiderId, chat: ticket(demoRiderId, 'Delivery'));
        case (Role.rider, _):
          final id = s.place({'ors-orange': 1}, by: 'usr_harish');
          if (kind == 'customer') {
            s
              ..pack(id)
              ..run(demoRiderId, 'takeJob', {'id': id})
              ..run(demoRiderId, 'pickUp', {'id': id, 'code': s.order(id).pickupCode});
          } else {
            s
              ..run(demoShopkeeperId, 'acceptOrder', {'id': id})
              ..run(demoRiderId, 'takeJob', {'id': id})
              // Or the shop would write once more by itself.
              ..say(demoShopkeeperId, id, 'The code will be ${s.order(id).pickupCode}');
          }
          return (s, me: demoRiderId, chat: s.say(demoRiderId, id, 'I am the rider'));
        case (Role.shopkeeper, 'customer'):
          final id = s.placed.first.id;
          return (s, me: demoShopkeeperId, chat: s.say(demoShopkeeperId, id, 'Hello'));
        case (final helper, _):
          final topic = helper == Role.shopkeeper ? pharmacistTopic : 'Order';
          final asked = ticket('usr_harish', topic), me = _Person._accounts[helper]!;
          s.run(me, 'sendMessage', {'id': asked, 'text': 'Hello'});
          return (s, me: me, chat: asked);
      }
    }

    /// Every conversation that the person can have, and who answers there.
    const chats = [
      (Role.customer, 'support', Role.support),
      (Role.customer, 'pharmacist', Role.shopkeeper),
      (Role.customer, 'shop', Role.shopkeeper),
      (Role.customer, 'rider', Role.rider),
      (Role.rider, 'support', Role.support),
      (Role.rider, 'shop', Role.shopkeeper),
      (Role.rider, 'customer', Role.customer),
      (Role.shopkeeper, 'customer', Role.customer),
      (Role.shopkeeper, 'asker', Role.customer),
      (Role.support, 'asker', Role.customer),
      (Role.admin, 'asker', Role.customer),
    ];

    for (final (role, kind, other) in chats) {
      test('the ${role.name} and the $kind: read, type, answer, and nothing after it', () {
        for (var seed = 1; seed <= 8; seed++) {
          final (s, :me, :chat) = begin(role, kind, seed: seed);
          final seen = s.watchAnswer(chat);
          expect(seen.message.senderRole, other);
          // The first of these seconds is the one in which the message is sent.
          expect(seen.reads, inInclusiveRange(1, 2));
          expect(seen.types, seen.message.text.length > 40 ? 3 : 2);
          expect(s.db.get(Col.threads, chat).unreadFor(seen.message.senderId), 0);
          s.play(40, each: () => expect(s.writers, isNot(contains(chat))));
        }
      });

      test('the ${role.name} and the $kind: whatever the words, there is an answer', () {
        for (final some in const [
          ['?', '...', 'asdf', '7', 'Hmm'],
          ['Namaste', 'kitna time lagega bhaiya', '👍', 'OK', 'No'],
          ['I need help', 'Please call me', 'This is the third time today!', 'Why?'],
          ['Can you help me with something else?', 'It is urgent', 'नमस्ते', ''],
        ]) {
          final (s, :me, :chat) = begin(role, kind);
          s.watchAnswer(chat);
          for (final words in some) {
            // Without any words it is a photo.
            s.run(me, 'sendMessage', {
              'id': chat,
              'text': words,
              'photo': ?words.isEmpty ? 'pic_1' : null,
            });
            s.watchAnswer(chat);
          }
        }
      });

      test('the ${role.name} and the $kind: one more message makes them start over', () {
        final (s, :me, :chat) = begin(role, kind);
        s.until('somebody types', () => s.writers.containsKey(chat), within: 4);
        final before = s.messages(chat).length;
        s
          ..run(me, 'sendMessage', {'id': chat, 'text': 'One more thing'})
          ..play(1);
        expect(s.writers, isNot(contains(chat)), reason: 'there is something new to read');
        expect(s.messages(chat), hasLength(before + 1));
        s.watchAnswer(chat);
        s.play(40);
        expect(s.messages(chat), hasLength(before + 2), reason: 'both got one answer');
      });

      test('the ${role.name} and the $kind: nobody goes on typing when the app is away', () {
        final (s, :me, :chat) = begin(role, kind);
        s.until('somebody types', () => s.writers.containsKey(chat), within: 4);
        final before = s.messages(chat).length;

        s.pilot.stop();
        expect(s.writers, isEmpty);
        s.watchAnswer(chat);
        expect(s.messages(chat), hasLength(before + 1));
      });
    }

    test('closing the app for a day leaves nobody typing, and no question without an answer', () {
      for (final (role, kind, other) in chats) {
        final (s, :me, :chat) = begin(role, kind);
        s.until('somebody types', () => s.writers.containsKey(chat), within: 4);
        final helps = !s.db.get(Col.threads, chat).members.contains(me);
        s.reopenAfter(helps ? const Duration(minutes: 4) : const Duration(days: 1));
        expect(s.writers, isEmpty);
        expect(s.watchAnswer(chat).message.senderRole, other, reason: '${role.name} and $kind');
      }
    });

    test('nobody types for somebody who has signed out or changed sides', () {
      for (final next in [null, Role.support, Role.admin]) {
        final (s, :me, :chat) = begin(Role.customer, 'support');
        s.until('somebody types', () => s.writers.containsKey(chat), within: 4);
        final before = s.messages(chat).length;
        s.role = next;
        s.play(30, each: () => expect(s.writers, isNot(contains(chat))));
        expect(s.messages(chat), hasLength(before), reason: 'it is up to the person now');
      }
    });

    test('pausing hides who types, and they finish it afterwards', () {
      final (s, :me, :chat) = begin(Role.customer, 'support');
      s.until('somebody types', () => s.writers.containsKey(chat), within: 4);
      s.pilot.paused = true;
      s.play(20, each: () => expect(s.writers, isEmpty));
      s.pilot.paused = false;
      s.answerIn(chat, within: 3);
      expect(s.writers, isEmpty);
    });

    test('somebody who cannot answer never types', () {
      final (s, :me, :chat) = begin(Role.shopkeeper, 'customer');
      s
        ..watchAnswer(chat)
        ..run(demoAdminId, 'setUserStatus', {
          'id': s.db.get(Col.threads, chat).customerId,
          'status': UserStatus.blocked.name,
        })
        ..run(me, 'sendMessage', {'id': chat, 'text': 'Are you there?'});
      final before = s.messages(chat).length;
      s.play(60, each: () => expect(s.writers, isNot(contains(chat))));
      expect(s.messages(chat), hasLength(before));
    });

    test('a rider who was blocked on the way does not answer, the shop does', () {
      final (s, :me, :chat) = begin(Role.customer, 'rider');
      final rider = s.watchAnswer(chat).message.senderId;
      s
        ..run(demoAdminId, 'setUserStatus', {'id': rider, 'status': UserStatus.blocked.name})
        ..run(me, 'sendMessage', {'id': chat, 'text': 'Where are you?'});
      expect(s.watchAnswer(chat).message.senderRole, Role.shopkeeper);
    });

    test('the last word on a solved ticket needs no answer', () {
      final (s, :me, :chat) = begin(Role.support, 'asker');
      s
        ..watchAnswer(chat)
        ..run(me, 'updateTicket', {'id': chat, 'status': TicketStatus.resolved.name})
        ..run(me, 'sendMessage', {'id': chat, 'text': 'You are welcome'});
      final before = s.messages(chat).length;
      s.play(60, each: () => expect(s.writers, isNot(contains(chat))));
      expect(s.messages(chat), hasLength(before));
    });

    test('whoever is typing when the bag is handed over stops in the middle of it', () {
      final (s, :me, :chat) = begin(Role.rider, 'customer');
      final id = s.db.get(Col.threads, chat).orderId!;
      s
        ..watchAnswer(chat)
        ..run(me, 'arrive', {'id': id})
        ..run(me, 'sendMessage', {'id': chat, 'text': 'I am outside'})
        ..until('somebody types', () => s.writers.containsKey(chat), within: 4);
      final before = s.messages(chat).length;
      s
        ..run(me, 'deliver', {'id': id, 'code': s.order(id).deliveryCode})
        ..play(60, each: () => expect(s.writers, isNot(contains(chat))));
      expect(s.messages(chat), hasLength(before), reason: 'the rider has left this chat');
    });

    test('codes and thanks are typed too', () {
      final (s, :me, :chat) = begin(Role.rider, 'customer');
      final id = s.db.get(Col.threads, chat).orderId!;
      s
        ..watchAnswer(chat)
        ..run(me, 'arrive', {'id': id});
      final code = s.watchAnswer(chat, within: 9).message;
      expect(code.text, 'Coming to the door. My code is ${s.order(id).deliveryCode}.');

      final (t, me: _, chat: own) = begin(Role.customer, 'rider');
      t.watchAnswer(own);
      final live = t.db.get(Col.threads, own).orderId!;
      t.until('at the door', () => t.order(live).status == OrderStatus.arrived);
      t.say(demoCustomerId, live, 'It is ${t.order(live).deliveryCode}');
      expect(t.watchAnswer(own).message.text, 'Thank you. Here is your bag.');
      expect(t.order(live).status, OrderStatus.delivered);
    });

    test('a question that support passes on is typed about twice', () {
      final s = Stage(Role.customer)..play(1);
      final ticket = s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': 'Hi',
          'topic': 'Order',
          'text': 'Do you have crocin?',
        }),
      );
      expect(s.watchAnswer(ticket).message.senderRole, Role.support);
      expect(s.watchAnswer(ticket).message.senderRole, Role.shopkeeper);

      // Closed right in between, for longer than anybody remembers.
      s.run(demoCustomerId, 'sendMessage', {'id': ticket, 'text': 'Thank you'});
      s.watchAnswer(ticket);
      final other = s.idOf(
        s.run(demoCustomerId, 'openTicket', {
          'subject': 'Hi',
          'topic': 'Order',
          'text': 'What is the dose for a 5 year old?',
        }),
      );
      expect(s.watchAnswer(other).message.senderRole, Role.support);
      s.reopenAfter(const Duration(days: 2));
      expect(s.watchAnswer(other).message.senderRole, Role.shopkeeper);
    });

    test('a rider who is asked to call says how to reach him', () {
      final (s, :me, :chat) = begin(Role.customer, 'rider');
      s
        ..watchAnswer(chat)
        ..run(me, 'sendMessage', {'id': chat, 'text': 'Please call me'});
      final answer = s.watchAnswer(chat).message;
      expect(answer.senderRole, Role.rider);
      expect(answer.text, 'I cannot call while I ride. My number is on your order page.');
    });

    for (final role in Role.values) {
      test('nobody types for longer than they need, whatever the ${role.name} does', () {
        final s = Stage(role), person = _Person(s, Random(20));
        var typing = <String, int>{};
        s.play(
          900,
          each: () {
            for (final MapEntry(key: chat, value: writer) in s.writers.entries) {
              expect(writer.after, s.messages(chat).lastOrNull?.id);
              expect(writer.role, isNot(role));
            }
            typing = {for (final chat in s.writers.keys) chat: (typing[chat] ?? 0) + 1};
            expect(typing.values, everyElement(lessThanOrEqualTo(3)));
            person.act();
          },
        );
      });
    }

    test('two conversations are answered side by side', () {
      final (s, :me, :chat) = begin(Role.customer, 'support');
      final other = s.say(me, s.liveOrderOf(me).id, 'Where are you?');
      final together = <Role>{};
      s.play(
        7,
        each: () {
          if (s.writers.length == 2) together.addAll(s.writers.values.map((w) => w.role));
        },
      );
      expect(together, {Role.support, Role.rider});
      expect(s.writers, isEmpty);
      expect((s.messages(chat).length, s.messages(other).last.senderRole), (2, Role.rider));
    });
  });

  group('behind the scenes', () {
    test('nothing moves while nobody is signed in', () {
      final s = Stage(null);
      final before = s.db.toJson().toString();
      s.play(300);
      expect(s.db.toJson().toString(), before);
    });

    test('pausing freezes a ride and nobody jumps afterwards', () {
      final s = Stage(Role.customer);
      final id = s.liveOrderOf(demoCustomerId).id;
      s.play(20);
      final usual = s.order(id).riderAt!;
      s.play(1);
      final step = usual.kmTo(s.order(id).riderAt!);

      s.pilot.paused = true;
      final frozen = s.db.toJson().toString();
      s.play(60);
      expect(s.db.toJson().toString(), frozen);

      final at = s.order(id).riderAt!;
      s.pilot.paused = false;
      s.play(1);
      expect(at.kmTo(s.order(id).riderAt!), lessThan(step * 2.5));

      // The same when the phone was in a pocket for an hour.
      final there = s.order(id).riderAt!;
      s.time = s.time.add(const Duration(hours: 1));
      s.play(1);
      expect(there.kmTo(s.order(id).riderAt!), lessThan(step * 2.5));
      expect(s.order(id).status, OrderStatus.pickedUp);
    });

    test('changing roles half-way carries on from there', () {
      final s = Stage(Role.customer)..play(1);
      final id = s.place({'ors-orange': 1});
      s
        ..until('on the way', () => s.order(id).status == OrderStatus.pickedUp)
        ..play(20);
      final at = s.order(id).riderAt!;

      s.role = Role.rider;
      s.play(60);
      expect(s.order(id).riderAt, at, reason: 'riders are up to the person now');

      s.role = Role.shopkeeper;
      s.play(1);
      expect(s.order(id).riderAt!.kmTo(at), lessThan(0.1));
      final rest = s.until('delivered', () => s.order(id).status == OrderStatus.delivered);
      expect(rest, inInclusiveRange(30, 85));
    });

    test('someone signed in as a neighbour is served like the main customer', () {
      final s = Stage(Role.customer)..play(1);
      final id = s.place({'ors-orange': 1}, by: 'usr_meenakshi');
      s.until('delivered', () => s.order(id).status == OrderStatus.delivered);
    });

    test('new shopkeepers and riders are let in, the applicants wait for the admin', () {
      final s = Stage(Role.rider)..play(1);
      final id = s.engine
          .signUp(
            const SignUp(
              name: 'Test Rider',
              phone: '98765 43210',
              password: 'secret12',
              role: Role.rider,
            ),
          )
          .id;
      UserStatus status(String id) => s.db.get(Col.users, id).status;
      expect(status(id), UserStatus.pending);
      final wait = s.until('approved', () => status(id) == UserStatus.active);
      expect(wait, inInclusiveRange(10, 17));
      for (final id in demoApplicants) {
        expect(status(id), UserStatus.pending);
      }
    });

    test('people who cannot help are left out, and the owner answers for them', () {
      final s = Stage(Role.customer)..play(1);
      final id = s.place({'ors-orange': 1});
      for (final who in [demoShopkeeperId, demoSupportId]) {
        s.run(demoAdminId, 'setUserStatus', {'id': who, 'status': UserStatus.blocked.name});
      }
      final ticket = s.idOf(
        s.run(demoCustomerId, 'openTicket', {'subject': 'Hi', 'topic': 'Order', 'text': 'Hello'}),
      );
      expect(s.answerIn(ticket).senderId, demoAdminId);
      s.play(120);
      expect(s.order(id).status, OrderStatus.placed);

      s.run(demoAdminId, 'setUserStatus', {
        'id': demoShopkeeperId,
        'status': UserStatus.active.name,
      });
      s.until('delivered', () => s.order(id).status == OrderStatus.delivered);
    });

    test('a closed shop gets no orders', () {
      final s = Stage(Role.admin);
      s.run(demoShopkeeperId, 'setShopOpen', {'open': false});
      s.play(400);
      final since = s.db.all(Col.orders).where((o) => o.createdAt.isAfter(s.start));
      expect(since.where((o) => !o.isCounter), isEmpty);
    });

    test('an empty database is no problem', () {
      var time = DateTime(2026);
      final pilot = DemoAutopilot(
        Engine(db: Db(), vault: {}, clock: () => time),
        playing: () => Role.customer,
      );
      for (var i = 0; i < 10; i++) {
        time = time.add(const Duration(seconds: 1));
        pilot.step();
      }
    });

    test('runs on one timer', () {
      final timers = <_FakeTimer>[];
      runZoned(
        () {
          final s = Stage(Role.customer);
          expect(s.pilot.running, isFalse);
          s.pilot
            ..start()
            ..start();
          expect(s.pilot.running, isTrue);
          expect(timers, hasLength(1));

          final id = s.liveOrderOf(demoCustomerId).id;
          final from = s.order(id).riderAt!;
          for (var i = 0; i < 5; i++) {
            s.time = s.time.add(timers.single.every);
            timers.single.fire();
          }
          expect(from.kmTo(s.order(id).riderAt!), greaterThan(0.05));

          s.pilot
            ..stop()
            ..stop();
          expect(s.pilot.running, isFalse);
          expect(timers.single.isActive, isFalse);
          s.pilot.start();
          expect(timers, hasLength(2));
          s.pilot.stop();
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, every, tick) {
            final timer = _FakeTimer(every, tick);
            timers.add(timer);
            return timer;
          },
        ),
      );
    });

    test('a second of nothing to do costs nearly nothing', () {
      for (final role in Role.values) {
        final s = Stage(role)..play(600);
        final watch = Stopwatch()..start();
        s.play(200);
        final each = watch.elapsedMicroseconds / 200;
        expect(each, lessThan(4000), reason: 'microseconds a second as the ${role.name}');
      }
    });

    for (final role in Role.values) {
      test('never does anything as the ${role.name} and never throws', () {
        for (var seed = 1; seed <= 2; seed++) {
          final s = Stage(role, seed: seed), person = _Person(s, Random(seed + 10));
          s.play(900, each: person.act);
          expect(s.deedsOf(role).length, person.deeds, reason: 'only what the person did');
        }
      });
    }
  });
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.every, this._tick);

  final Duration every;
  final void Function(Timer) _tick;

  void fire() {
    tick++;
    _tick(this);
  }

  @override
  int tick = 0;
  @override
  bool isActive = true;
  @override
  void cancel() => isActive = false;
}

/// Somebody who taps on anything, in no sensible order.
final class _Person {
  _Person(this.s, this.random) : id = _accounts[s.role]!;

  static const _accounts = {
    Role.customer: demoCustomerId,
    Role.shopkeeper: demoShopkeeperId,
    Role.rider: demoRiderId,
    Role.admin: demoAdminId,
    Role.support: demoSupportId,
  };

  final Stage s;
  final Random random;
  final String id;
  int deeds = 0;

  T? any<T>(Iterable<T> from) => from.isEmpty ? null : from.elementAt(random.nextInt(from.length));

  /// Tries something and remembers whether it left a trace that [Stage.deedsOf] counts.
  void act() {
    if (random.nextInt(6) != 0) return;
    final before = s.deedsOf(s.role!).length;
    try {
      _tap();
    } on AppFault {
      // Not every button does something.
    }
    deeds += s.deedsOf(s.role!).length - before;
  }

  void _tap() {
    final o = any(s.open);
    if (o == null) return;
    final target = {'id': o.id};
    if (random.nextInt(8) == 0) {
      const lines = ['Hello', 'Where is it?', 'Can I take it after food?', 'Okay', 'Thank you'];
      s.say(id, o.id, any(lines)!);
      return;
    }
    switch (s.role!) {
      case Role.customer:
        random.nextInt(4) == 0
            ? s.run(id, 'cancelOrder', {...target, 'reason': 'Changed my mind'})
            : s.place({any(demoBaskets)!.keys.first: 1});
      case Role.shopkeeper:
        final method = any(const ['acceptOrder', 'packOrder', 'setLinePacked', 'cancelOrder'])!;
        s.run(id, method, {
          ...target,
          'productId': any(o.lines)!.productId,
          'packed': true,
          'reason': 'Out of stock',
        });
      case Role.rider:
        final method = any(const [
          'takeJob', 'passJob', 'pickUp', 'arrive', 'deliver', 'failDelivery', //
        ])!;
        final code = method == 'pickUp' ? o.pickupCode : o.deliveryCode;
        s.run(id, method, {...target, 'code': code, 'reason': 'Nobody is at home'});
      case Role.admin:
        final (method, args) = any([
          ('cancelOrder', {'reason': 'Duplicate order'}),
          ('assignRider', {'riderId': any(demoOtherRiders)}),
          ('setShopNote', {'note': 'Handle with care'}),
        ])!;
        s.run(id, method, {...target, ...args});
      case Role.support:
        final ticket = any(s.db.all(Col.threads).where((t) => t.kind == ThreadKind.support))!;
        random.nextBool()
            ? s.run(id, 'sendMessage', {'id': ticket.id, 'text': 'Let me look into that.'})
            : s.run(id, 'updateTicket', {'id': ticket.id, 'status': TicketStatus.resolved.name});
    }
  }
}
