// On a busy machine all of this takes several times as long.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pharmacy_core/pharmacy_core.dart';

import 'fake_server.dart';
import 'support.dart';

/// The phone of a busy shop has megabytes to read, fold and write.
void main() {
  const products = 12000;
  late FakeServer server;
  late Phone phone;

  setUp(() async {
    server = await openShop(products: products);
    server.isPacked = false; // It would do that on this thread, which is not the phone's work.
    phone = await server.phoneOf('shop1');
    await phone.saved();
  });

  /// Renames everything in the shop at once, and returns the message for the phones about it.
  String renameAll(String name) {
    final all = [for (final p in server.db.all(Col.products)) p.copyWith(name: name)];
    for (final p in all) {
      server.db.put(Col.products, p);
    }
    return jsonEncode({
      'seq': server.seq,
      'delta': {
        'puts': {
          'products': [for (final p in all) p.toJson()],
        },
      },
    });
  }

  Future<void> named(String product, String name) =>
      until(() => phone.app.db.get(Col.products, product).name == name);

  /// These run on the thread that draws the screen in the app. No part of the work may keep it
  /// from everything else.
  group('nothing has to wait while', () {
    /// How long it takes to read the whole copy on this thread.
    late int atOnce;

    setUp(() async {
      atOnce = await _best(() async {
        final time = Stopwatch()..start();
        final all = asJson(jsonDecode(phone.copy.split('\n').last)).obj('delta', Delta.fromJson);
        expect((Db()..apply(all)).all(Col.products), hasLength(products));
        return time.elapsedMilliseconds;
      });
    });

    /// Closes the app and starts it again.
    Future<void> restart() async {
      await phone.start();
      await phone.online();
    }

    test('a large copy is read', () async {
      await phone.app.dispose();
      await server.stop();
      final held = await _best(() async {
        final held = await _longestHold(phone.start);
        expect(phone.app.db.all(Col.products), hasLength(products));
        return held;
      });
      expect(held, lessThan(atOnce ~/ 2));
    });

    test('a large copy is written', () async {
      final held = await _best(() async {
        await phone.app.setProductActive('p0', !phone.app.db.get(Col.products, 'p0').active);
        final before = phone.copy;
        final held = await _longestHold(phone.app.dispose);
        expect(phone.copy, isNot(before));
        await restart();
        return held;
      });
      expect(held, lessThan(atOnce ~/ 2));
    });

    test('a large change comes in, and is folded into the copy', () async {
      var i = 0;
      final folding = <int>[];
      final held = await _best(() async {
        final name = 'Name ${i++}';
        final news = renameAll(name);
        final held = await _longestHold(() async {
          server.say(news);
          await named('p0', name);
        });
        folding.add(await _longestHold(phone.app.dispose));
        expect(phone.copy.split('\n'), hasLength(2));
        expect(phone.copy, contains(name));
        await restart();
        return held;
      });
      expect(held, lessThan(atOnce ~/ 2));
      expect(folding.reduce(min), lessThan(atOnce ~/ 2));
    });

    test('a long answer comes in', () async {
      final order = await server.as('cust').placeOrder(server.draft());
      final orders = List.filled(6000, jsonEncode(order.toJson())).join(',');
      final answer = utf8.encode('{"result":[$orders],"seq":1}');
      final asking = Phone(server.address, client: _Prepared(answer));
      await asking.signIn('shop1');
      atOnce = await _best(() async {
        final time = Stopwatch()..start();
        jsonDecode(utf8.decode(answer));
        return time.elapsedMilliseconds;
      });
      final held = await _best(
        () =>
            _longestHold(() async => expect(await asking.app.call('pastOrders'), hasLength(6000))),
      );
      expect(held, lessThan(atOnce ~/ 2));
    });
  });

  group('while the copy is being folded', () {
    late String before;

    setUp(() async {
      server.say(renameAll('Name'));
      await named('p0', 'Name');
      before = phone.copy;
      phone.app.setActive(false);
    });

    /// Changes one more thing while the folding still goes on, and later starts from the copy.
    Future<void> expectNothingLost() async {
      await server.as('shop1').setProductActive('p1', false);
      await until(() => !phone.app.db.get(Col.products, 'p1').active);
      expect(phone.copy, before, reason: 'This came too late to show anything.');
      await until(() => phone.copy != before);
      await phone.kill();
      await phone.start();
      await phone.online();
      expect(server.links.last.hello['seq'], server.seq);
      server.expectLikeNew(phone);
    }

    test('changes find their way into it', expectNothingLost);

    test('it can become useless, because everything comes again', () async {
      for (var i = 10; i < products; i++) {
        server.db.remove(Col.products, 'p$i');
      }
      final all = server.engine.snapshot((id: 'shop1', role: Role.shopkeeper));
      server.say(jsonEncode({'seq': server.seq, 'delta': all.toJson()}));
      await server.as('shop1').setShopOpen(false);
      await expectNothingLost();
    });
  });
}

/// The least of three measurements, because the machine may be busy with something else.
Future<int> _best(Future<int> Function() measure) async =>
    [await measure(), await measure(), await measure()].reduce(min);

/// The longest time in milliseconds that nothing else had a turn while [work] went on.
Future<int> _longestHold(Future<void> Function() work) async {
  final since = Stopwatch()..start();
  var longest = 0;
  void look() {
    longest = max(longest, since.elapsedMilliseconds);
    since.reset();
  }

  final ticks = Timer.periodic(const Duration(milliseconds: 1), (_) => look());
  await work();
  look();
  ticks.cancel();
  return longest;
}

/// Has the answer about old orders ready, so that the server's own work is not measured.
final class _Prepared extends http.BaseClient {
  _Prepared(this._answer);

  final Uint8List _answer;
  final _others = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      request.url.path.endsWith('/pastOrders')
      ? http.StreamedResponse(Stream.value(_answer), 200)
      : await _others.send(request);

  @override
  void close() => _others.close();
}
