import 'dart:convert';
import 'dart:io';

import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:pharmacy_server/pharmacy_server.dart';

import 'support.dart';

/// Real servers for the tests of the app. Those run inside Flutter, which cannot load the server.
///
/// Every line is an order and gets a line back, `done` or a port:
/// - `open` opens the small shop, on Monday, 15 June 2026, 11 in the morning.
/// - `first` opens the one that the first version left, a little later on that day.
/// - `pass <port> <seconds>` moves the clock of that shop on, and does what is due by then.
/// - `restart <port>` closes the shop and opens it again from what is on its disk.
Future<void> main() async {
  final shops = <int, _Shop>{};
  try {
    await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      final words = line.split(' ');
      final shop = shops[int.tryParse(words.elementAtOrNull(1) ?? '')];
      switch (words.first) {
        case 'open' || 'first':
          final opened = _Shop();
          if (words.first == 'first') opened.goOnFromTheFirstVersion();
          await opened.open();
          shops[opened.port] = opened;
          stdout.writeln(opened.port);
        case 'pass':
          await shop!.pass(Duration(seconds: int.parse(words[2])));
          stdout.writeln('done');
        case 'restart':
          await shop!.server.stop();
          await shop.open();
          stdout.writeln('done');
      }
    }
  } finally {
    for (final shop in shops.values) {
      await shop.server.stop();
      shop.folder.deleteSync(recursive: true);
    }
  }
  exit(0);
}

final class _Shop {
  final folder = Directory.systemTemp.createTempSync('pharmacy_app_');
  DateTime time = DateTime(2026, 6, 15, 11);
  int port = 0;
  late PharmacyServer server;

  void goOnFromTheFirstVersion() {
    asJson(
      firstVersion['files'],
    ).forEach((name, text) => File('${folder.path}/$name').writeAsStringSync(text! as String));
    time = firstVersionLeft;
  }

  /// On the same port as before, if there was one.
  Future<void> open() async {
    server = await PharmacyServer.start(
      Config(data: folder.path, host: '127.0.0.1', port: port),
      say: stderr.writeln,
      now: () => time,
      hasher: Hasher(strong: cheap),
      firstBooks: smallShop(time),
    );
    port = server.port;
  }

  Future<void> pass(Duration time) {
    this.time = this.time.add(time);
    return server.remind();
  }
}
