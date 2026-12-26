import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/link_strip.dart';
import 'package:pharmacy/core/backend/backend.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

/// A pharmacy's server that is only its connection.
final class _Line implements Backend {
  _Line(Link start) : link = ValueNotifier(start);

  @override
  final ValueNotifier<Link> link;

  @override
  final session = ValueNotifier<Session?>(
    const Session(userId: 'usr_a', role: Role.customer, token: 't'),
  );

  @override
  final Db db = Db();

  @override
  bool get isDemo => false;

  @override
  Stream<Set<Col<Entity>>> get changes => const Stream.empty();

  @override
  Future<Uint8List?> photo(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<_Line> start(WidgetTester tester, Link link) async {
    final line = _Line(link);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [firstBackendProvider.overrideWithValue(line)],
        child: MaterialApp(
          theme: buildTheme(Role.customer, Brightness.light),
          home: const LinkStrip(child: Text('The shop')),
        ),
      ),
    );
    return line;
  }

  testWidgets('says nothing while the app connects as usual', (tester) async {
    final line = await start(tester, Link.connecting);
    await tester.pump(const Duration(milliseconds: 900));
    line.link.value = Link.online;
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Connecting'), findsNothing);
    expect(find.text('The shop'), findsOneWidget);
  });

  testWidgets('speaks up when it takes long and leaves when it is back', (tester) async {
    final line = await start(tester, Link.online);
    line.link.value = Link.connecting;
    await tester.pump();
    expect(find.text('Connecting'), findsNothing);
    await tester.pump(LinkStrip.patience);
    await tester.pump();
    expect(find.text('Connecting'), findsOneWidget);

    line.link.value = Link.offline;
    await tester.pump();
    expect(find.textContaining('You are offline'), findsOneWidget);
    line.link.value = Link.online;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('You are offline'), findsNothing);
  });

  testWidgets('asks for an update when the shop is too new for the app', (tester) async {
    final line = await start(tester, Link.online);
    line.link.value = Link.outdated;
    await tester.pump(LinkStrip.patience);
    await tester.pump();
    expect(find.textContaining('This app needs an update.'), findsOneWidget);
    expect(find.text('The shop'), findsOneWidget);
  });

  testWidgets('counts one wait, however often the link tries again', (tester) async {
    final line = await start(tester, Link.connecting);
    for (var i = 0; i < 4; i++) {
      await tester.pump(LinkStrip.patience ~/ 4);
      line.link.value = i.isEven ? Link.offline : Link.connecting;
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(find.text('Connecting'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
