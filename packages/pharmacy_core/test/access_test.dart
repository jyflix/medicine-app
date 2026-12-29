import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Sends a change the way a server does, as text.
Delta _wire(Delta delta) => Delta.fromJson(asJson(jsonDecode(jsonEncode(delta.toJson()))));

/// Every text and number anywhere inside [value], without the names of the fields.
Iterable<String> _values(Object? value) => switch (value) {
  final Map<String, Object?> m => m.values.expand(_values),
  final List<Object?> l => l.expand(_values),
  _ => ['$value'],
};

void main() {
  late World w;
  setUp(() => w = World());

  Actor actor(String id) => (id: id, role: w.db.find(Col.users, id)?.role ?? Role.customer);
  Db device(String id) => Db()..apply(_wire(w.engine.snapshot(actor(id))));
  Order? seen(String id, Order o) => device(id).find(Col.orders, o.id);

  group('who sees which records', () {
    /// One or two of every kind of record, some of which should stay hidden from some.
    Future<void> fill() async {
      w
        ..addUser('newshop', Role.shopkeeper, '9100000001', status: UserStatus.pending)
        ..addUser('badride', Role.rider, '9100000002', status: UserStatus.blocked)
        ..addProduct('hidden', price: 10, mrp: 10, stock: 5)
        ..addCoupon('ON', CouponKind.flat, value: 100)
        ..addCoupon('OFF', CouponKind.flat, value: 100, active: false);
      w.db.put(Col.products, w.product('hidden').copyWith(active: false));
      for (final id in ['cust', 'other']) {
        w.db
          ..put(Col.addresses, w.db.get(Col.addresses, 'home').copyWith(id: 'home-$id', userId: id))
          ..put(
            Col.prescriptions,
            Prescription(
              id: 'rx-$id',
              userId: id,
              customerName: id,
              patientName: 'Asha',
              photos: const ['p'],
              createdAt: w.time,
            ),
          )
          ..put(
            Col.reminders,
            Reminder(
              id: 'rem-$id',
              userId: id,
              medicine: 'para',
              times: const [540],
              startsOn: w.time,
              createdAt: w.time,
            ),
          )
          ..put(
            Col.doses,
            DoseLog(
              id: 'dose-$id',
              userId: id,
              reminderId: 'rem-$id',
              dueAt: w.time,
              state: DoseState.taken,
              at: w.time,
            ),
          )
          ..put(
            Col.refills,
            RefillPlan(
              id: 'ref-$id',
              userId: id,
              title: 'Monthly',
              items: const [CartItem(productId: 'para', qty: 1)],
              nextOn: w.time,
              createdAt: w.time,
            ),
          )
          ..put(
            Col.reviews,
            Review(
              id: 'rev-$id',
              productId: 'para',
              userId: id,
              userName: 'Person',
              stars: 4,
              hidden: id == 'other',
              createdAt: w.time,
            ),
          );
      }
      w.db.remove(Col.addresses, 'home');
      for (final active in [true, false]) {
        final id = active ? 'promo-on' : 'promo-off';
        w.db.put(Col.promos, Promo(id: id, title: 'T', body: 'B', active: active));
      }
      for (final id in ['cust', 'shop1', 'ride1', 'boss', 'help', 'newshop']) {
        w.db.put(
          Col.notices,
          Notice(id: 'ntc-$id', userId: id, kind: NoticeKind.system, title: 'Hi', at: w.time),
        );
      }
      ChatThread thread(String id, ThreadKind kind, String customer, List<String> members) =>
          ChatThread(
            id: id,
            kind: kind,
            customerId: customer,
            customerName: customer,
            members: members,
            subject: 'S',
            createdAt: w.time,
            updatedAt: w.time,
          );
      w.db
        ..put(Col.threads, thread('chat', ThreadKind.order, 'cust', ['cust', 'ride1']))
        ..put(Col.threads, thread('ticket', ThreadKind.support, 'cust', ['cust']))
        ..put(Col.threads, thread('riders', ThreadKind.support, 'ride2', ['ride2']))
        ..put(
          Col.threads,
          thread('report', ThreadKind.support, 'ride2', [
            'ride2',
          ]).copyWith(reportedId: () => 'rev-cust', topic: pharmacistTopic),
        )
        ..put(
          Col.audit,
          AuditEntry(
            id: 'log',
            actorId: 'boss',
            actorName: 'Boss',
            actorRole: Role.admin,
            action: 'Did it',
            at: w.time,
          ),
        )
        ..put(
          Col.purchases,
          Purchase(id: 'awaited', number: 'S-101', lines: const [], createdAt: w.time),
        )
        ..put(
          Col.dayCloses,
          DayClose(id: 'count', day: w.time, since: w.time, counted: Money.zero, at: w.time),
        );
      for (final (user, kind) in [
        ('cust', LedgerKind.wallet),
        ('cust', LedgerKind.points),
        ('ride1', LedgerKind.earning),
        ('ride1', LedgerKind.cash),
      ]) {
        w.db.put(
          Col.ledger,
          LedgerEntry(
            id: '$user-${kind.name}',
            userId: user,
            kind: kind,
            amount: 100,
            title: 'T',
            at: w.time,
          ),
        );
      }
    }

    test('is decided for every role and every kind', () async {
      await fill();
      const everyone = {
        'cust',
        'other',
        'shop1',
        'ride1',
        'ride2',
        'boss',
        'help',
        'newshop',
        'badride',
      };
      const customersAndRiders = {'cust', 'other', 'ride1', 'ride2', 'badride'};
      const all = <String, Map<Col<Entity>, Set<String>>>{
        'cust': {
          Col.settings: {'shop'},
          Col.users: {'cust'},
          Col.addresses: {'home-cust'},
          Col.categories: {'cat'},
          Col.products: {'para', 'amox'},
          Col.coupons: {'coupon-ON'},
          Col.promos: {'promo-on'},
          Col.reviews: {'rev-cust'},
          Col.prescriptions: {'rx-cust'},
          Col.reminders: {'rem-cust'},
          Col.doses: {'dose-cust'},
          Col.refills: {'ref-cust'},
          Col.notices: {'ntc-cust'},
          Col.threads: {'chat', 'ticket'},
          Col.ledger: {'cust-wallet', 'cust-points'},
        },
        'other': {
          Col.settings: {'shop'},
          Col.users: {'other'},
          Col.addresses: {'home-other'},
          Col.categories: {'cat'},
          Col.products: {'para', 'amox'},
          Col.coupons: {'coupon-ON'},
          Col.promos: {'promo-on'},
          // A hidden review is still there for whoever wrote it.
          Col.reviews: {'rev-cust', 'rev-other'},
          Col.prescriptions: {'rx-other'},
          Col.reminders: {'rem-other'},
          Col.doses: {'dose-other'},
          Col.refills: {'ref-other'},
        },
        'shop1': {
          Col.settings: {'shop'},
          Col.users: {'shop1', ...customersAndRiders},
          Col.categories: {'cat'},
          Col.products: {'para', 'amox', 'hidden'},
          Col.coupons: {'coupon-ON', 'coupon-OFF'},
          Col.promos: {'promo-on'},
          Col.reviews: {'rev-cust', 'rev-other'},
          Col.prescriptions: {'rx-cust', 'rx-other'},
          Col.notices: {'ntc-shop1'},
          Col.threads: {'chat'},
          Col.ledger: {'ride1-earning', 'ride1-cash'},
          Col.purchases: {'awaited'},
          Col.dayCloses: {'count'},
        },
        'ride1': {
          Col.settings: {'shop'},
          Col.users: {'ride1'},
          Col.categories: {'cat'},
          Col.coupons: {'coupon-ON'},
          Col.promos: {'promo-on'},
          Col.reviews: {'rev-cust'},
          Col.notices: {'ntc-ride1'},
          Col.threads: {'chat'},
          Col.ledger: {'ride1-earning', 'ride1-cash'},
        },
        'boss': {
          Col.settings: {'shop'},
          Col.users: everyone,
          Col.categories: {'cat'},
          Col.products: {'para', 'amox', 'hidden'},
          Col.coupons: {'coupon-ON', 'coupon-OFF'},
          Col.promos: {'promo-on', 'promo-off'},
          Col.reviews: {'rev-cust', 'rev-other'},
          Col.notices: {'ntc-boss'},
          Col.threads: {'chat', 'ticket', 'riders', 'report'},
          Col.ledger: {'cust-wallet', 'cust-points', 'ride1-earning', 'ride1-cash'},
          Col.audit: {'log'},
          Col.purchases: {'awaited'},
          Col.dayCloses: {'count'},
        },
        'help': {
          Col.settings: {'shop'},
          Col.users: {'cust', 'other', 'shop1', 'ride1', 'ride2', 'help', 'newshop', 'badride'},
          Col.categories: {'cat'},
          Col.coupons: {'coupon-ON'},
          Col.promos: {'promo-on'},
          Col.reviews: {'rev-cust'},
          Col.notices: {'ntc-help'},
          Col.threads: {'chat', 'ticket', 'riders'},
          Col.ledger: {'cust-wallet', 'cust-points'},
        },
        // Anyone can sign up as staff. Until an admin says yes they see nothing of ours.
        'newshop': {
          Col.settings: {'shop'},
          Col.users: {'newshop'},
          Col.notices: {'ntc-newshop'},
        },
        'badride': {
          Col.settings: {'shop'},
          Col.users: {'badride'},
        },
        'nobody': {},
      };
      all.forEach((id, expected) {
        final db = device(id);
        for (final col in Col.values) {
          expect(
            {for (final row in db.all<Entity>(col)) row.id},
            expected[col] ?? const <String>{},
            reason: '$id and ${col.name}',
          );
        }
      });
    });

    test('goes by the account as it is stored, not by the role a request claims', () async {
      await fill();
      final db = Db()..apply(w.engine.snapshot((id: 'cust', role: Role.admin)));
      expect(db.all(Col.audit), isEmpty);
      expect(db.all(Col.users).single.id, 'cust');
    });

    test('hides health details from people who do not dispense', () {
      w.db.put(
        Col.users,
        w
            .user('cust')
            .copyWith(
              favourites: ['para'],
              patients: [const Patient(id: 'p', name: 'Asha', relation: 'Me')],
            ),
      );
      AppUser as(String id) => device(id).get(Col.users, 'cust');
      expect([as('cust').patients.length, as('cust').favourites.length], [1, 1]);
      expect([as('shop1').patients.length, as('shop1').favourites.length], [1, 0]);
      expect([as('boss').patients.length, as('boss').favourites.length], [1, 0]);
      expect([as('help').patients.length, as('help').favourites.length], [0, 0]);
    });

    test('keeps reviews from leading back to a person', () async {
      await fill();
      w.db.put(Col.reviews, w.db.get(Col.reviews, 'rev-cust').copyWith(userName: 'Asha Rao'));
      (String, String) author(String id) {
        final r = device(id).get(Col.reviews, 'rev-cust');
        return (r.userId, r.userName);
      }

      for (final id in ['cust', 'shop1', 'boss', 'help']) {
        expect(author(id), ('cust', 'Asha Rao'), reason: id);
      }
      for (final id in ['other', 'ride1']) {
        expect(author(id), ('', 'Asha R.'), reason: id);
      }
    });
  });

  group('an order', () {
    Future<Order> at(OrderStatus status, {String? rider = 'ride1'}) => w.orderAt(
      status,
      of: OrderDraft.fromJson({
        ...w.draft({'para': 2}).toJson(),
        'note': 'Ring 9000000001 twice',
      }),
      rider: rider,
    );

    test('shows each side only the code they have to read out', () async {
      for (final status in OrderStatus.values) {
        w = World();
        final o = await at(status);
        for (final id in ['cust', 'shop1', 'boss', 'help', 'ride1', 'ride2', 'other']) {
          final it = seen(id, o);
          final codes = (it?.pickupCode != null, it?.deliveryCode != null);
          expect(codes, switch (id) {
            'cust' => (false, true),
            'shop1' || 'boss' => (true, false),
            _ => (false, false),
          }, reason: '$id at ${status.name}');
        }
        expect(seen('other', o), isNull);
        expect(seen('ride2', o), isNull, reason: 'It is not their job at ${status.name}');
        expect(seen('help', o)!.customer.phone, isNotEmpty);
      }
    });

    test('names patients to the pharmacy, and riders’ pay to those it concerns', () async {
      final rx = await w
          .as('cust')
          .addPrescription(patientName: 'Kavya', doctorName: 'Dr. Mehta', photos: ['p']);
      await w.as('shop1').reviewPrescription(rx.id, approve: true);
      final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'amox': 1}, rx: rx.id));
      final pay = w.order(o.id).riderPay;
      expect(pay, isNot(Money.zero));
      for (final (id, patient, earns) in [
        ('shop1', true, true),
        ('boss', true, true),
        ('cust', true, false),
        ('help', false, false),
        ('ride1', false, true),
      ]) {
        final it = seen(id, o)!;
        expect(
          (it.patientName, it.doctorName, it.checkedBy),
          patient ? ('Kavya', 'Dr. Mehta', 'Person shop1') : ('', '', ''),
          reason: id,
        );
        expect(it.riderPay, earns ? pay : Money.zero, reason: id);
      }
    });

    /// Nothing says who the customer is, where exactly they live or what they take.
    void anonymous(Order o, String reason) {
      final real = w.order(o.id);
      final told = _values(o.toJson());
      for (final secret in [
        real.customer.phone,
        real.customer.id,
        real.address!.line1,
        real.address!.label,
        real.address!.id,
        real.pickupCode!,
        real.deliveryCode!,
        'Ring',
        'guard',
        '${real.address!.at.lat}',
        for (final l in real.lines) ...[l.productId, l.name, l.pack, l.batches.first.batchNo],
      ]) {
        expect(told.where((v) => v.contains(secret)), isEmpty, reason: '$secret $reason');
      }
      expect(o.customer.name, 'Asha', reason: reason);
      expect(o.address!.recipient, '', reason: reason);
      expect(o.address!.areaOnly, 'Indiranagar, Bengaluru', reason: reason);
      expect(o.address!.at.kmTo(real.address!.at), inInclusiveRange(0.01, 0.2), reason: reason);
      expect(o.path, isEmpty, reason: reason);
      expect(o.riderAt, isNull, reason: reason);
      expect(o.lines.map((l) => l.price), everyElement(Money.zero), reason: reason);
      expect((o.units, o.summary), (real.units, 'Tablet'), reason: 'Enough to plan a trip');
      expect(o.bill.payable, real.bill.payable, reason: 'The cash to collect');
    }

    test('tells a rider who and where only while they have the job', () async {
      w.db.put(
        Col.addresses,
        w.db
            .get(Col.addresses, 'home')
            .copyWith(recipient: 'Asha Rao', at: const GeoPoint(12.98123, 77.64531)),
      );
      final o = await at(OrderStatus.accepted, rider: null);
      await w.as('shop1').setShopNote(o.id, 'Leave with the guard at 12 Lake View');
      for (final id in ['ride1', 'ride2']) {
        final offer = seen(id, o)!;
        anonymous(offer, 'in the offer to $id');
        expect(offer.riderPay, w.order(o.id).riderPay);
        expect(offer.distanceKm, w.order(o.id).distanceKm);
      }

      await w.as('ride1').takeJob(o.id);
      expect(seen('ride2', o), isNull);
      for (final status in [
        OrderStatus.accepted,
        OrderStatus.packed,
        OrderStatus.pickedUp,
        OrderStatus.arrived,
      ]) {
        await w.advance(o.id, status);
        final job = seen('ride1', o)!;
        expect(job.customer.phone, '9000000001', reason: status.name);
        expect(job.address!.line1, '12 Lake View', reason: status.name);
        expect(job.customerNote, contains('Ring'), reason: status.name);
        expect(job.path, isNotEmpty, reason: status.name);
        expect(job.summary, 'para', reason: 'What to check at the counter');
        expect([job.pickupCode, job.deliveryCode, job.prescriptionId], [null, null, null]);
      }
      expect(w.order(o.id).riderAt, o.address!.at);

      await w.advance(o.id, OrderStatus.delivered);
      final done = seen('ride1', o)!;
      anonymous(done, 'after the delivery');
      expect(done.riderPay, w.order(o.id).riderPay, reason: 'They keep the record of the trip');
    });

    test('forgets the customer again when the job is passed, moved or fails', () async {
      w.db.put(Col.addresses, w.db.get(Col.addresses, 'home').copyWith(recipient: 'Asha Rao'));
      final passed = await at(OrderStatus.accepted);
      await w.as('ride1').passJob(passed.id);
      expect(seen('ride1', passed), isNull);
      expect(seen('ride2', passed), isNotNull);

      final moved = await at(OrderStatus.packed);
      await w.as('shop1').assignRider(moved.id, 'ride2');
      expect(seen('ride1', moved), isNull);
      expect(seen('ride2', moved)!.customer.phone, isNotEmpty);

      for (final end in [OrderStatus.cancelled, OrderStatus.returned]) {
        final failed = await at(end);
        final own = seen('ride1', failed)!;
        expect(own.customer.phone, '', reason: end.name);
        expect(own.address!.line1, '', reason: end.name);
        expect(own.riderAt, isNull, reason: end.name);
      }
    });

    test('that is only placed, or already claimed, is not offered', () async {
      final placed = await at(OrderStatus.placed);
      expect(seen('ride1', placed), isNull);
      final declined = await at(OrderStatus.accepted, rider: null);
      await w.as('ride1').passJob(declined.id);
      expect(seen('ride1', declined), isNull);
      final later = await w.orderAt(
        OrderStatus.accepted,
        of: w.draft({'para': 1}, slot: slotsFrom(w.db.shop, w.time).last),
        rider: null,
      );
      expect(seen('ride1', later), isNull);
      await w.advance(later.id, OrderStatus.packed);
      expect(seen('ride1', later), isNotNull);
      final sale = await w
          .as('shop1')
          .counterSale(
            items: const [CartItem(productId: 'para', qty: 1)],
            method: PayMethod.cash,
          );
      expect(seen('ride1', sale), isNull);
      expect(seen('cust', sale), isNull);
      expect(seen('shop1', sale), isNotNull);
    });

    test('lets the customer call the rider only until it is over', () async {
      final o = await at(OrderStatus.pickedUp);
      expect(seen('cust', o)!.rider!.phone, '9000000004');
      await w.advance(o.id, OrderStatus.delivered);
      expect(seen('cust', o)!.rider!.phone, '');
      expect(seen('cust', o)!.rider!.name, 'Person ride1');
      expect(seen('shop1', o)!.rider!.phone, '9000000004');
    });
  });

  group('news for a device', () {
    /// The changes of one command, as each of these people would get them.
    Future<Map<String, Delta>> news(Future<void> Function() command) async {
      final heard = <String, Delta>{};
      final listening = w.engine.changes.listen((touched) {
        for (final id in ['cust', 'other', 'shop1', 'ride1', 'ride2', 'boss', 'help']) {
          heard[id] = _wire(w.engine.delta(actor(id), touched));
        }
      });
      await command();
      await listening.cancel();
      return heard;
    }

    test('takes away what they may no longer see', () async {
      var heard = await news(() => w.as('shop1').setProductActive('para', false));
      expect(heard['cust']!.removes[Col.products], ['para']);
      expect(heard['shop1']!.puts[Col.products], hasLength(1));

      final o = await w.orderAt(
        OrderStatus.accepted,
        of: w.draft({'amox': 1}, rx: await w.prescription()),
        rider: null,
      );
      heard = await news(() => w.as('ride1').takeJob(o.id));
      expect(heard['ride2']!.removes[Col.orders], [o.id]);
      // The question whether they want it is gone too, and each hears of their own only.
      expect(heard['ride2']!.removes[Col.notices], ['ntc_${o.id}_offer_ride2']);
      expect(heard['ride1']!.removes[Col.notices], ['ntc_${o.id}_offer_ride1']);
      expect(heard['other']!.isEmpty, isTrue);
      expect(heard['ride1']!.puts[Col.orders], hasLength(1));
      heard = await news(() => w.as('ride1').passJob(o.id));
      expect(heard['ride1']!.removes[Col.orders], [o.id]);
      expect(heard['ride2']!.puts[Col.orders], hasLength(1), reason: 'It is on offer again');
    });

    test('takes away what the shop switches off, and brings it back', () async {
      w.addCoupon('SAVE', CouponKind.flat, value: 1000);
      final boss = w.as('boss');
      await boss.savePromo(const Promo(id: '', title: 'Sale', body: 'This week'));
      final o = await w.orderAt(OrderStatus.delivered, of: w.draft({'para': 1}));
      await w.as('cust').reviewProduct('para', stars: 4, text: 'Works');
      expect(o.status, OrderStatus.delivered);
      final coupon = w.coupon('SAVE');
      final promo = w.db.all(Col.promos).single;
      final review = w.db.all(Col.reviews).single;

      for (final (col, id, show) in <(Col<Entity>, String, Future<void> Function(bool))>[
        (Col.products, 'para', (on) => w.as('shop1').setProductActive('para', on)),
        (Col.coupons, coupon.id, (on) => boss.saveCoupon(coupon.copyWith(active: on))),
        (Col.promos, promo.id, (on) => boss.savePromo(promo.copyWith(active: on))),
        (Col.reviews, review.id, (on) => boss.setReviewHidden(review.id, !on)),
      ]) {
        var heard = await news(() => show(false));
        for (final who in [
          'other',
          if (col != Col.products) ...['ride1', 'help'],
        ]) {
          expect(heard[who]!.removes[col], [id], reason: '${col.name} for $who');
        }
        expect(heard['boss']!.puts[col], hasLength(1), reason: col.name);
        heard = await news(() => show(true));
        expect(heard['other']!.puts[col], hasLength(1), reason: col.name);
      }
    });

    test('takes the chat away from a rider who no longer has the job', () async {
      final o = await w.orderAt(OrderStatus.packed);
      final chat = await w.as('ride1').orderChat(o.id);
      var heard = await news(() => w.as('ride1').passJob(o.id));
      expect(heard['ride1']!.removes[Col.threads], [chat.id]);
      expect(heard['cust']!.puts[Col.threads], hasLength(1));

      heard = await news(() => w.as('ride2').takeJob(o.id));
      expect(heard['ride2']!.puts[Col.threads], hasLength(1));
      await w.advance(o.id, OrderStatus.arrived, rider: 'ride2');
      heard = await news(() => w.advance(o.id, OrderStatus.delivered));
      expect(heard['ride2']!.removes[Col.threads], [chat.id]);
    });

    test('does not mention what is none of their business', () async {
      final heard = await news(() => w.as('cust').placeOrder(w.draft({'para': 1})));
      // Other customers have to know what is left, but not who took it.
      expect(heard['other']!.puts.keys, [Col.products]);
      expect(heard['other']!.removes, isEmpty);
      expect(heard['help']!.removes, isEmpty);
      final Delta(:puts, :removes) = heard['ride1']!;
      expect({...puts.keys, ...removes.keys}, isNot(contains(Col.products)), reason: 'A hint');
      expect(heard['cust']!.puts.keys, {Col.products, Col.orders});
      expect(heard['shop1']!.puts.keys, {Col.products, Col.orders, Col.notices});
      final quiet = await news(() => w.as('cust').addPrescription(patientName: 'A', photos: ['p']));
      expect(quiet['other']!.isEmpty, isTrue);
      expect(quiet['boss']!.isEmpty, isTrue);
    });

    test('starts over when an account is approved, blocked or deleted', () async {
      w.addUser('new', Role.shopkeeper, '9100000001', status: UserStatus.pending);
      final phone = device('new');
      expect(phone.all(Col.products), isEmpty);
      Delta? last;
      w.engine.changes.listen((touched) {
        last = _wire(w.engine.delta(actor('new'), touched));
        phone.apply(last!);
      });
      await w.as('boss').setUserStatus('new', UserStatus.active);
      expect(last!.reset, isTrue);
      expect(phone.all(Col.products), hasLength(2));
      expect(phone.all(Col.users), hasLength(greaterThan(3)));
      await w.as('boss').setUserStatus('new', UserStatus.blocked);
      expect(phone.all(Col.products), isEmpty);
      expect(phone.all(Col.users).single.status, UserStatus.blocked);
      expect(phone.hasShop, isTrue, reason: 'They need the number to call');
      await w.as('boss').setUserStatus('new', UserStatus.active);
      expect(phone.all(Col.products), hasLength(2));
      await w.as('new').deleteAccount('secret1');
      expect(phone.all(Col.products), isEmpty);
      expect(phone.all(Col.users), isEmpty);
    });

    test('a blocked customer keeps the reminders to take their medicines', () async {
      final mine = await w
          .as('cust')
          .saveReminder(
            Reminder(
              id: '',
              userId: '',
              medicine: 'Iron syrup',
              times: const [480],
              startsOn: w.time,
              createdAt: w.time,
            ),
          );
      await w.as('cust').logDose(mine.id, w.time, DoseState.taken);
      await w.orderAt(OrderStatus.delivered);
      final phone = device('cust');
      w.engine.changes.listen((t) => phone.apply(_wire(w.engine.delta(actor('cust'), t))));
      await w.as('boss').setUserStatus('cust', UserStatus.blocked);
      for (final p in [phone, device('cust')]) {
        expect(p.all(Col.reminders).single.id, mine.id);
        expect(p.all(Col.doses), hasLength(1), reason: 'so that a dose taken does not ring');
        expect(p.all(Col.orders), isEmpty);
        expect(p.all(Col.products), isEmpty);
      }
    });
  });

  test(
    'the first load of staff leaves out finished work from long ago, and the money adds up',
    () async {
      final old = await w.orderAt(OrderStatus.delivered);
      final chat = await w.as('cust').orderChat(old.id);
      await w.as('help').creditWallet('cust', Money.of(40), 'Sorry');
      await w.as('shop1').payRider('ride1', Money.of(10));
      final solved = await w.as('cust').openTicket(subject: 'Late', text: 'Where is it?');
      await w.as('help').updateTicket(solved.id, status: TicketStatus.resolved);
      final asked = await w.as('cust').openTicket(subject: 'Refund', text: 'Please');
      final rx = await w.prescription();
      final checking = await w.prescription(approve: null);
      final stuck = await w.orderAt(OrderStatus.accepted);

      w.time = w.time.add(const Duration(days: 90 + Engine.daysOnPhones + 1));
      final fresh = await w.orderAt(OrderStatus.delivered);
      await w.as('help').creditWallet('cust', Money.of(5), 'Sorry');

      for (final id in ['shop1', 'boss', 'help', 'ride1']) {
        final phone = device(id);
        expect(phone.find(Col.orders, old.id), isNull, reason: id);
        expect(phone.find(Col.orders, fresh.id), isNotNull, reason: id);
        expect(phone.find(Col.orders, stuck.id), isNotNull, reason: '$id: it still has to be done');
      }
      final shop = device('shop1'), help = device('help'), boss = device('boss');
      expect(shop.find(Col.threads, chat.id), isNull);
      expect({for (final t in help.all(Col.threads)) t.id}, {asked.id});
      expect({for (final p in shop.all(Col.prescriptions)) p.id}, {checking}, reason: 'not $rx');
      expect(boss.all(Col.audit), hasLength(1));

      // Whoever could work out a balance before still can.
      for (final (id, role, kinds) in [
        ('boss', Role.admin, LedgerKind.values),
        ('help', Role.support, [LedgerKind.wallet, LedgerKind.points]),
        ('shop1', Role.shopkeeper, [LedgerKind.cash, LedgerKind.earning]),
      ]) {
        final phone = Db()..apply(w.engine.snapshot((id: id, role: role)));
        for (final kind in kinds) {
          for (final person in ['cust', 'ride1']) {
            expect(
              balanceOf(phone, person, kind),
              balanceOf(w.db, person, kind),
              reason: '$id: ${kind.name} of $person',
            );
          }
        }
      }
      expect(balanceOf(device('ride1'), 'ride1', LedgerKind.earning), isPositive);
      final carried = boss.all(Col.ledger).where((e) => e.title == 'Carried forward');
      expect(
        {for (final e in carried) (e.userId, e.kind)},
        {
          ('cust', LedgerKind.wallet),
          ('cust', LedgerKind.points),
          ('ride1', LedgerKind.cash),
          ('ride1', LedgerKind.earning),
        }.where((e) => balanceOf(w.db, e.$1, e.$2) != 0).toSet(),
      );

      // Customers keep all of theirs.
      final mine = device('cust');
      expect({for (final o in mine.all(Col.orders)) o.id}, {old.id, stuck.id, fresh.id});
      expect(
        [for (final e in mine.all(Col.ledger)) e.id],
        [
          for (final e in w.db.all(Col.ledger))
            if (e.userId == 'cust') e.id,
        ],
      );
    },
  );

  test('money of long ago does not count twice when its entry changes', () async {
    final name = w.user('cust').name;
    await w.as('help').creditWallet('cust', Money.of(40), 'Sorry, $name');
    w.time = w.time.add(const Duration(days: Engine.daysOnPhones + 1));
    final phone = device('boss');
    expect(phone.all(Col.ledger).single.title, 'Carried forward');

    // Deleting the account takes the name out of that entry.
    w.engine.changes.listen((t) => phone.apply(_wire(w.engine.delta(actor('boss'), t))));
    await w.as('cust').deleteAccount('secret1');
    expect(w.db.all(Col.ledger).first.title, isNot(contains(name)));
    expect(balanceOf(phone, 'cust', LedgerKind.wallet), balanceOf(w.db, 'cust', LedgerKind.wallet));
  });

  test('finished orders go to staff without the road', () async {
    final o = await w.orderAt(OrderStatus.arrived);
    expect(device('shop1').get(Col.orders, o.id).path, isNotEmpty);
    await w.advance(o.id, OrderStatus.delivered);
    for (final id in ['shop1', 'boss', 'help', 'ride1']) {
      expect(device(id).get(Col.orders, o.id).path, isEmpty, reason: id);
    }
    expect(device('cust').get(Col.orders, o.id).path, isNotEmpty, reason: 'they may look again');
  });

  // The heart of syncing. A device gets everything once and only changes after that, so any
  // change it was not told about stays wrong until the app is started again.
  test('a device that follows along has exactly what a new one would get', () async {
    final done = <String, int>{};
    var compared = 0;
    Iterable<String> never() => w.engine.permissions.keys.where((c) => !done.containsKey(c));
    // Some commands seldom find their moment, so there may be more stories than asked for.
    for (var story = 1; story <= _stories || story <= 4 * _stories && never().isNotEmpty; story++) {
      w = World(testMoney: true);
      final crowd = Crowd(w, 500 + story);
      final phones = <String, Db>{};
      final missed = <String, Touched>{};

      void meet(String id) {
        // Every third person's phone sleeps for a while and hears several changes at once.
        if (phones.length % 3 == 2) missed[id] = {};
        phones[id] = device(id);
      }

      void sync(String id, Touched touched) =>
          phones[id]!.apply(_wire(w.engine.delta(actor(id), touched)));

      void wake(String id) {
        final waiting = missed[id];
        if (waiting == null || waiting.isEmpty) return;
        sync(id, {...waiting});
        waiting.clear();
      }

      void compare(String id, String when) {
        wake(id);
        final today = w.engine.snapshot(actor(id));
        for (final col in Col.values) {
          expect(
            {for (final row in phones[id]!.all<Entity>(col)) row.id: jsonEncode(row.toJson())},
            {for (final row in today.puts[col] ?? const <Json>[]) row['id']: jsonEncode(row)},
            reason: '$id, ${col.name}, $when',
          );
        }
        _private(w, id, phones[id]!, when);
        compared++;
      }

      [
        'cust',
        'other',
        'cust3',
        'shop1',
        'shop2',
        'ride1',
        'ride2',
        'ride3',
        'boss',
        'help',
      ].forEach(meet);
      w.engine.changes.listen((touched) {
        for (final id in phones.keys.toList()) {
          final waiting = missed[id];
          if (waiting == null) {
            sync(id, touched);
          } else {
            touched.forEach((col, ids) => (waiting[col] ??= {}).addAll(ids));
          }
        }
        // Somebody new gets everything there is today, and follows along from here.
        for (final id in touched[Col.users] ?? const <String>{}) {
          if (!phones.containsKey(id) && phones.length < 22) meet(id);
        }
      });
      for (var i = 0; i < 1500; i++) {
        final when = 'step $i of story $story';
        await crowd.step();
        if (i.isEven) compare(crowd.pick(phones.keys), when);
        if (i % 250 == 249) {
          for (final id in phones.keys) {
            compare(id, when);
          }
        }
      }
      crowd.done.forEach((c, n) => done.update(c, (all) => all + n, ifAbsent: () => n));
    }
    expect(compared, greaterThan(800 * _stories));
    expect(never(), isEmpty, reason: 'Every command has to be part of the story');
    expect(done['signUp'], isPositive);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

/// For a longer hunt: `dart --define=stories=40 test/access_test.dart`.
const _stories = int.fromEnvironment('stories', defaultValue: 2);

/// What must hold for everything on anybody's phone, at any time.
void _private(World w, String id, Db phone, String when) {
  final me = w.db.find(Col.users, id);
  final role = me?.role;
  for (final o in phone.all(Col.orders)) {
    final why = '${o.number} on the phone of $id, $when';
    if (role != Role.shopkeeper && role != Role.admin) expect(o.pickupCode, isNull, reason: why);
    // Somebody has to tell it to those who order by phone.
    final tells = o.byPhone && (role == Role.shopkeeper || role == Role.admin);
    if (role != Role.customer && !tells) expect(o.deliveryCode, isNull, reason: why);
    if (role == Role.rider) expect(o.offer, isNull, reason: why);
    if (role == Role.customer) expect(o.customer.id, id, reason: why);
    if (role != Role.rider) continue;
    if (o.rider?.id == id && o.status.isOpen) {
      expect(o.customer.phone, isNotEmpty, reason: why);
    } else {
      expect(o.rider == null ? o.isOpenJob : o.rider!.id == id, isTrue, reason: why);
      expect(
        [
          o.customer.id,
          o.customer.phone,
          o.address?.id,
          o.address?.line1,
          o.address?.phone,
          o.customerNote,
        ],
        everyElement(anyOf(isNull, isEmpty)),
        reason: why,
      );
      expect(o.riderAt, isNull, reason: why);
      expect(o.lines.map((l) => l.productId), everyElement(isEmpty), reason: why);
    }
  }
  for (final p in phone.all(Col.prescriptions)) {
    expect(role == Role.shopkeeper || p.userId == id, isTrue, reason: '${p.id} for $id, $when');
  }
  if (role != Role.shopkeeper && role != Role.admin) {
    final recalled = phone.all(Col.products).where((p) => p.batches.any((b) => b.recalled != null));
    expect(recalled, isEmpty, reason: 'Whom the shop rang about a recall, for $id, $when');
  }
  for (final r in phone.all(Col.reviews).where((_) => role != Role.admin)) {
    expect(r.reportedBy, isEmpty, reason: 'Who reported ${r.id}, for $id, $when');
    expect(w.db.get(Col.reviews, r.id).reportedBy, isNot(contains(id)), reason: '$id, $when');
  }
  for (final t in phone.all(Col.threads).where((t) => t.isReport && role != Role.admin)) {
    expect(t.customerId, id, reason: 'A report of somebody else, for $id, $when');
  }
  for (final n in phone.all(Col.notices)) {
    expect(n.userId, id, reason: when);
  }
  if (me == null || !me.isActive) {
    expect(phone.all(Col.orders), isEmpty, reason: '$id, $when');
    expect(phone.all(Col.users).where((u) => u.id != id), isEmpty, reason: '$id, $when');
  }
}
