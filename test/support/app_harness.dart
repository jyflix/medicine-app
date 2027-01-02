import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/app.dart';
import 'package:pharmacy/app/backends.dart';
import 'package:pharmacy/app/router.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/backend/secrets.dart';
import 'package:pharmacy/core/edition.dart';
import 'package:pharmacy/core/services/alerts.dart';
import 'package:pharmacy/core/services/bell.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/features/welcome/made_by.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import 'pharmacy_server.dart';
import 'shots.dart';

export 'shots.dart';

/// The whole app running against the demo pharmacy, for tests and screenshots.
///
/// ```dart
/// final app = await startApp(tester, role: Role.customer, path: Paths.cart);
/// await tester.tap(find.text('Checkout'));
/// ```
final class TestApp {
  TestApp(this.tester, this.backend, this.container, this.alerts, this.bell);

  final WidgetTester tester;
  final LocalBackend backend;
  final ProviderContainer container;

  /// What the phone's own notifications were asked to do.
  final SilentAlerts alerts;

  /// How often the phone would have rung for new work, and whether it stays awake.
  final SilentBell bell;

  GoRouter get router => container.read(routerProvider);

  /// The page on show, also when it was pushed on top of a tab.
  String get path => '${router.state.uri}';

  /// Everything in the shop, including what the signed-in person cannot see.
  Db get all => backend.engine.db;

  /// The signed-in person.
  AppUser get me => container.read(meProvider)!;

  /// Runs a command as someone else, for example the shop accepting an order.
  Object? as(String userId, String method, [Json args = const {}]) =>
      backend.engine.run(userId, method, args);

  /// The demo account for [role].
  AppUser person(Role role) =>
      all.all(Col.users).firstWhere((u) => phoneKey(u.phone) == phoneKey(demoLogins[role]!));

  Future<void> go(String path) async {
    router.go(path);
    await settle();
  }

  Future<void> push(String path) async {
    router.push<void>(path).ignore();
    await settle();
  }

  /// Leaves the demo for a pharmacy with a [server], where the same people work with the same
  /// records. Nobody is signed in there unless there is a [role].
  Future<S> connectTo<S extends PharmacyServer>(
    S Function(LocalBackend inner) server, [
    Role? role,
  ]) async {
    final engine = backend.engine;
    final inner = LocalBackend.inMemory(
      engine.db,
      engine.vault,
      clock: container.read(clockProvider),
    );
    if (role != null) await inner.signIn(demoLogins[role]!, demoPassword);
    final shop = server(inner);
    container.read(backendProvider.notifier).use(shop).ignore();
    await settle();
    return shop;
  }

  /// Lets entrances finish. Scenes that loop never "settle", so this waits a fixed time.
  Future<void> settle([int ms = 1200]) async {
    for (var t = 0; t < ms; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
      if (t % 200 == 0) _everyWordHasAStyle();
    }
  }

  /// Puts the phone away for [span], and comes back to the app as it was.
  Future<void> putAway(Duration span) async {
    const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    away.forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump(span);
    away.reversed.skip(1).forEach(tester.binding.handleAppLifecycleStateChanged);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
  }

  /// Flutter underlines words in yellow when nothing around them says how they should look.
  void _everyWordHasAStyle() {
    for (final words in tester.widgetList<RichText>(find.byType(RichText))) {
      if (words.text.style?.decorationColor == const Color(0xFFFFFF00)) {
        fail('"${words.text.toPlainText()}" has no style of its own');
      }
    }
  }
}

/// Starts the app. Leave out [role] to start signed out.
///
/// The demo data is the same every time for the same [now]. The demo helpers are off;
/// play other people's parts with [TestApp.as].
///
/// [edition] is the way the app was built. It starts in the demo all the same, also when it belongs
/// to a pharmacy: [TestApp.connectTo] leads there. The page that says who made the demo only stands
/// in front of it with [madeBy].
Future<TestApp> startApp(
  WidgetTester tester, {
  Role? role,
  String? path,
  bool dark = false,
  double text = 1,
  bool lessMotion = false,
  bool welcomed = true,
  Size size = phone,
  double scale = 1,
  bool buttons = false,
  DateTime? now,
  void Function(Db db)? prepare,
  Edition? edition,
  bool madeBy = false,
  bool wait = true,
}) async {
  usePhone(tester, size: size, scale: scale, text: text, buttons: buttons);
  final started = now ?? DateTime(2026, 6, 18, 11, 20); // A Thursday, late in the morning.
  // Moves with the test's pretend time, so countdowns and pauses behave.
  final watch = tester.binding.clock.stopwatch()..start();
  DateTime clock() => started.add(watch.elapsed);
  final world = buildDemoWorld(started);
  prepare?.call(world.db);
  final backend = LocalBackend.inMemory(world.db, world.vault, clock: clock);
  if (role != null) await backend.signIn(demoLogins[role]!, demoPassword);
  final alerts = SilentAlerts(), bell = SilentBell();
  final container = ProviderContainer(
    overrides: [
      storeProvider.overrideWithValue(MemoryStore()),
      filesProvider.overrideWithValue(MemoryFiles()),
      secretsProvider.overrideWithValue(MemorySecrets()),
      firstBackendProvider.overrideWithValue(backend),
      // As in the app, another one after every midnight.
      clockProvider.overrideWith(
        (ref) =>
            () => clock(),
      ),
      alertsProvider.overrideWithValue(alerts),
      bellProvider.overrideWithValue(bell),
      if (edition != null) editionProvider.overrideWithValue(edition),
      if (!madeBy) saysWhoMadeItProvider.overrideWithValue(false),
    ],
  );
  container
      .read(settingsProvider.notifier)
      .change(
        (s) => s.copyWith(
          theme: dark ? ThemeMode.dark : ThemeMode.light,
          lessMotion: lessMotion,
          welcomed: welcomed,
          lively: false,
          streetMap: false,
          server: '',
          serverName: '',
        ),
      );
  // The test's pretend time has stopped by then, so nothing here may be awaited.
  addTearDown(() {
    container.dispose();
    backend.dispose().ignore();
  });
  await tester.pumpWidget(
    // A second start in one test is a new app, and not the first one with another shop in it.
    UncontrolledProviderScope(key: UniqueKey(), container: container, child: const PharmacyApp()),
  );
  final app = TestApp(tester, backend, container, alerts, bell);
  if (path != null) app.router.go(path);
  if (wait) await app.settle();
  return app;
}
