import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy/core/backend/remote_backend.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'support.dart';

/// Quick to rest, to save and to try again, but patient when everything happens at once.
const _restless = RemoteTiming(
  breather: Duration(milliseconds: 5),
  start: Duration(seconds: 20),
  catchUp: Duration(seconds: 20),
  firstRetry: Duration(milliseconds: 5),
  lastRetry: Duration(milliseconds: 40),
  sleepAfter: Duration(milliseconds: 5),
  saveAfter: Duration(milliseconds: 30),
);

/// One phone and the network it is on.
typedef _Device = ({Phone phone, FakeNetwork network});

/// Weeks in a busy shop, in a few seconds. Everybody works, buys and rides, while the phones
/// lose their connection, sleep, restart and die, and the server has its own troubles.
final class _Weeks {
  _Weeks(int seed) : _random = Random(seed);

  final Random _random;
  final server = FakeServer(world: buildDemoWorld(FakeServer.monday));
  late final _pilot = DemoAutopilot(
    server.engine,
    playing: () => Role.support,
    random: Random(_random.nextInt(1 << 30)),
  );
  final _devices = <_Device>[];

  /// What happened to the phones, for when something does not add up.
  final _log = <String>[];

  bool _chance(double share) => _random.nextDouble() < share;

  /// One of [from]. When there is none, whatever it was for does not happen.
  T _any<T>(Iterable<T> from) =>
      from.isEmpty ? throw const AppFault.notFound() : from.elementAt(_random.nextInt(from.length));

  /// The rules can be against it, and so can the connection.
  static Future<void> _try(Future<void> Function() work) async {
    try {
      await work();
    } on AppFault {
      return;
    }
  }

  Future<void> begin() async {
    await server.start();
    for (final id in [...demoIds.values, 'usr_faizan', 'usr_divya']) {
      final network = await FakeNetwork.to(server);
      final phone = Phone(network.address, timing: _restless, clock: () => server.now);
      _devices.add((phone: phone, network: network));
      await phone.start();
      await _enter(phone, id);
    }
  }

  Future<void> end() async {
    for (final (:phone, :network) in _devices) {
      await phone.app.dispose();
      await network.close();
    }
    await server.stop();
  }

  Future<void> _enter(Phone phone, String id) =>
      phone.app.signIn(server.db.get(Col.users, id).phone, demoPassword);

  // ── The shop ──────────────────────────────────────────────────────────────

  /// Up to two days go by, with whatever people do in them.
  Future<void> live() async {
    for (var i = _random.nextInt(30); i > 0; i--) {
      server.now = server.now.add(const Duration(seconds: 2));
      _pilot.step();
    }
    if (_chance(0.7)) server.now = server.now.add(Duration(minutes: _random.nextInt(2880)));
    if (_chance(0.3)) server.engine.tick();
    for (var i = _random.nextInt(4); i > 0; i--) {
      await _try(_somebodyDoesSomething);
    }
  }

  Future<void> _somebodyDoesSomething() {
    final db = server.db;
    final boss = server.as(demoIds[Role.admin]!), shop = server.as(demoIds[Role.shopkeeper]!);
    final cust = server.as(demoIds[Role.customer]!), help = server.as(demoIds[Role.support]!);
    final product = _any(db.all(Col.products));
    final buyer = _any(db.all(Col.users).where((u) => u.role == Role.customer)).id;
    final watched = _any(_devices).phone.app.session.value?.userId ?? buyer;
    return switch (_random.nextInt(15)) {
      0 => shop.saveProduct(product.copyWith(name: 'Name ${_random.nextInt(99)}')),
      1 || 2 => shop.setProductActive(product.id, !product.active),
      3 => boss.deleteCoupon(_any(db.all(Col.coupons)).id),
      4 => boss.deletePromo(_any(db.all(Col.promos)).id),
      5 => boss.setReviewHidden(_any(db.all(Col.reviews)).id, _chance(0.5)),
      6 => boss.broadcast(title: 'Hello', body: 'All of you', roles: {Role.customer, Role.rider}),
      7 => help.creditWallet(buyer, Money.of(1 + _random.nextInt(50)), 'A gift'),
      8 => cust.logDose(_any(db.all(Col.reminders)).id, server.now, DoseState.taken),
      9 => cust.clearNotices(),
      10 => boss.setUserStatus(watched, UserStatus.blocked),
      11 || 12 => boss.setUserStatus(watched, UserStatus.active),
      13 when _chance(0.3) => server.as(buyer).deleteAccount(demoPassword),
      14 => server.as(watched).report(_any(db.all(Col.reviews)).id, reason: ReportReason.rude),
      _ => cust.toggleFavourite(product.id),
    };
  }

  // ── The phones ────────────────────────────────────────────────────────────

  /// Something goes wrong for one of them, or it is put away for a while.
  Future<void> upset() async {
    server.frameDelay = Duration(milliseconds: _random.nextInt(4));
    for (final (:phone, :network) in _devices) {
      if (_chance(0.3)) network.isDown = false;
      if (_chance(0.2)) phone.app.setActive(true);
    }
    final (:phone, :network) = _any(_devices);
    final what = _random.nextInt(40);
    _log.add('$what for ${phone.app.session.value?.userId}');
    switch (what) {
      case < 8:
        network.cut();
      case < 11:
        network
          ..isDown = true
          ..cut();
      case < 18:
        phone.app.setActive(false);
      case < 23:
        await phone.kill();
        await _start(phone);
      case < 28:
        await phone.app.dispose();
        await _start(phone);
      case 28:
        await server.stop();
        if (_chance(0.5)) await live();
        await server.start();
      case 29:
        server.forgetChanges();
      case 30 || 31 when !network.isDown:
        // Somebody else signs in on this one.
        phone.app.setActive(true);
        await _try(() => _enter(phone, _any(_welcome)));
      default:
        final id = _any(server.db.all(Col.products)).id;
        unawaited(_try(() => phone.app.toggleFavourite(id)));
    }
    await pause(_random.nextInt(12));
  }

  /// Without anything to show, the app waits for the network before it opens. The shop does
  /// not wait for that.
  Future<void> _start(Phone phone) => Future.any([phone.start(), pause(300)]);

  /// Whoever can sign in now. The admin always can.
  Iterable<String> get _welcome =>
      demoIds.values.where((id) => server.db.find(Col.users, id)?.isActive ?? false);

  /// Lets everybody catch up, and compares each phone with a new one.
  Future<void> compare() async {
    server.frameDelay = Duration.zero;
    for (final (:phone, :network) in _devices) {
      network.isDown = false;
      phone.app.setActive(true);
    }
    for (final (:phone, network: _) in _devices) {
      AppUser? user() => server.db.find(Col.users, phone.app.session.value?.userId);
      // Whoever deleted their account has to be sent away first.
      await until(() => user() != null || phone.secrets.all.isEmpty);
      if (user() == null) await _enter(phone, _any(_welcome));
      await phone.online();
      final me = user()!;
      if (me.isActive) {
        // This returns once everything that was sent before is in.
        await phone.app.readNotices([]);
      } else {
        await until(() => server.whatDiffers(phone).isEmpty);
      }
      final last = _log.skip(max(0, _log.length - 40)).join(', ');
      server.expectLikeNew(phone, reason: '${me.id} after $last');
    }
  }
}

void main() {
  for (final seed in [1, 2]) {
    test('phones that come and go end up like a new one, in run $seed', () async {
      final weeks = _Weeks(seed);
      addTearDown(weeks.end);
      await weeks.begin();
      for (var round = 1; round <= 100; round++) {
        await weeks.live();
        await weeks.upset();
        if (round % 20 == 0) await weeks.compare();
      }
      // Or all of this would only show that everything can be sent again.
      final resumed = weeks.server.links.where((l) => l.hello['run'] == l.opening['run']);
      expect(resumed, isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
