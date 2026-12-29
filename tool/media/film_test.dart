import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/app/app.dart';
import 'package:pharmacy/app/backends.dart';
import 'package:pharmacy/app/boot.dart';
import 'package:pharmacy/core/backend/files.dart';
import 'package:pharmacy/core/backend/local_backend.dart';
import 'package:pharmacy/core/backend/secrets.dart';
import 'package:pharmacy/core/brand.dart';
import 'package:pharmacy/core/kit.dart';
import 'package:pharmacy/core/state/reads.dart';
import 'package:pharmacy/core/state/settings.dart';
import 'package:pharmacy/core/state/store.dart';
import 'package:pharmacy/features/common/on_paper.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../test/support/app_harness.dart';
import 'camera.dart';
import 'film.dart';
import 'phone.dart';

/// The scenes in their order, with what stands next to the phone.
enum _Scene {
  start(Role.customer, appName, 'Medicines from the\npharmacy around the corner'),
  order(
    Role.customer,
    'Order in a few taps',
    'What the family needs every month is already on the first page.',
  ),
  follow(
    Role.customer,
    'Follow it to the door',
    'A code makes sure that the bag gets to the right person.',
  ),
  care(Role.customer, 'Remember every dose', 'For everybody in the family.'),
  paper(
    Role.customer,
    'From paper to reminders',
    'The pharmacist has read the prescription. One tap sets up all of it.',
  ),
  shop(
    Role.shopkeeper,
    'Check, pack, hand over',
    'A new order rings at the counter. The bag shows what is still missing.',
  ),
  till(
    Role.shopkeeper,
    'Sell at the counter',
    'The same shelves and the same bills for people who walk in.',
  ),
  rider(
    Role.rider,
    'Pick up and deliver',
    'The way there, the right change, and what the trip brings.',
  ),
  admin(Role.admin, 'Run the whole pharmacy', 'Sales, people, stock and offers, wherever you are.'),
  support(
    Role.support,
    'Help people quickly',
    'Every question comes with the order that it is about.',
  );

  const _Scene(this.role, this.title, this.words);

  final Role role;
  final String title, words;
}

const _fps = int.fromEnvironment('FPS', defaultValue: 60);
const _stage = Size(1920, 1080);

/// How wide the screen of the phone is on the stage.
const _wide = 434.0;

/// The film of the whole app, one minute and a half of every role at work.
///
/// Each scene is filmed by a test of its own. Then it gets its wall and its words, and in the end
/// all are joined to `build/media/upchaar.mp4`.
void main() {
  final scale = _wide / phone.width;

  Finder said(Pattern words) => find.bySemanticsLabel(words);
  Finder button(String label) => find.widgetWithText(CapsuleButton, label);

  /// The newest open order of [who].
  Order orderOf(TestApp app, String who, [bool Function(Order o)? test]) => app.all
      .all(Col.orders)
      .where((o) => o.customer.id == who && o.status.isOpen && (test == null || test(o)))
      .reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);

  /// Films [play] in the app of the scene's role, opened on [path].
  void scene(
    _Scene scene,
    Future<void> Function(TestApp app, Camera film, WidgetTester tester) play, {
    String? path,
    DateTime? now,
    void Function(Db db)? prepare,
    Future<void> Function(TestApp app)? before,
  }) => testWidgets(scene.name, (tester) async {
    final app = await startApp(
      tester,
      role: scene.role,
      path: path,
      scale: scale,
      now: now,
      prepare: prepare,
    );
    await before?.call(app);
    final film = Camera(
      tester,
      'film-${scene.name}',
      fps: _fps,
      clock: app.container.read(clockProvider),
    );
    await film.start();
    await play(app, film, tester);
    await film.stop();
  });

  /// Slides the capsule in [track] across.
  Future<void> swipe(Camera film, Rect track, {required int then}) => film.drag(
    track.centerLeft + const Offset(40, 0),
    Offset(track.width - 80, 0),
    ms: 620,
    then: then,
  );

  testWidgets(_Scene.start.name, (tester) async {
    usePhone(tester, scale: scale);
    final started = DateTime(2026, 6, 18, 11, 20);
    final watch = tester.binding.clock.stopwatch()..start();
    DateTime clock() => started.add(watch.elapsed);
    final world = buildDemoWorld(started);
    final backend = LocalBackend.inMemory(world.db, world.vault, clock: clock);
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(MemoryStore()),
        filesProvider.overrideWithValue(MemoryFiles()),
        secretsProvider.overrideWithValue(MemorySecrets()),
        firstBackendProvider.overrideWithValue(backend),
        clockProvider.overrideWithValue(clock),
        alertsProvider.overrideWithValue(SilentAlerts()),
      ],
    );
    container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(theme: ThemeMode.light, lively: false, streetMap: false));
    addTearDown(() {
      container.dispose();
      backend.dispose().ignore();
    });
    await tester.pumpWidget(
      Boot(
        start: () async =>
            UncontrolledProviderScope(container: container, child: const PharmacyApp()),
      ),
    );
    final film = Camera(tester, 'film-start', fps: _fps, clock: clock);
    await film.start();
    await film.roll(3000);
    while (find.text('Next').evaluate().isNotEmpty) {
      await film.tap(find.text('Next').last, then: 1500);
    }
    await film.tap(find.text('Get started').last, then: 1500);
    await film.tap(find.text('Customer'), then: 1200);
    await film.type(find.byType(EditableText), '98765 43210', then: 300);
    await film.tap(find.text('Continue'), then: 2800);
    await film.stop();
  });

  scene(_Scene.order, (app, film, tester) async {
    await film.roll(700);
    await film.tap(said(RegExp('^Add Metformin 500')).first, then: 900);
    await film.tap(said(RegExp('^Add Paracetamol 650')).first, then: 1200);
    await film.tap(said(RegExp('^View basket')).first, then: 1600);
    await film.tap(said(RegExp('^Checkout')).last, then: 1500);
    await swipe(film, tester.getRect(find.byType(SwipeToConfirm).last), then: 3600);
    expect(app.path, contains('placed'));
  });

  var orderId = '', riderId = '';
  var road = <GeoPoint>[];
  void ride(TestApp app, double t) {
    final spot = pointAlong(road, t);
    app.as(riderId, 'moveRider', {'at': spot.at.toJson(), 'heading': spot.heading});
  }

  scene(
    _Scene.follow,
    before: (app) async {
      final order = orderOf(app, app.me.id, (o) => o.status == OrderStatus.pickedUp);
      orderId = order.id;
      riderId = order.rider!.id;
      road = order.path;
      ride(app, 0.36);
      await app.settle(1500);
    },
    (app, film, tester) async {
      await film.roll(700);
      await film.tap(find.textContaining('On the way').first, then: 900);
      for (var t = 0.36; t < 0.965; t += 0.0275) {
        ride(app, t);
        await film.roll(200);
      }
      app.as(riderId, 'arrive', {'id': orderId});
      await film.roll(2300);
      final code = app.all.get(Col.orders, orderId).deliveryCode;
      app.as(riderId, 'deliver', {'id': orderId, 'code': code, 'paidBy': 'upi'});
      await film.roll(3200);
      await film.tap(said('Rating for this order').first, nudge: const Offset(112, 0), then: 1500);
    },
  );

  scene(_Scene.care, path: Paths.customerCare, now: DateTime(2026, 6, 18, 20, 25), (
    app,
    film,
    tester,
  ) async {
    await film.roll(900);
    await film.tap(find.text('Take now').first, then: 2200);
    await film.tap(find.text('Take now').first, then: 2800);
  });

  scene(
    _Scene.paper,
    path: startRemindersPath('rx_ananya'),
    prepare: (db) {
      for (final r in db.all(Col.reminders).toList()) {
        db.remove(Col.reminders, r.id);
      }
    },
    (app, film, tester) async {
      await film.roll(1500);
      await film.tap(find.byType(CapsuleButton).last, then: 3200);
      expect(app.all.all(Col.reminders), isNotEmpty);
    },
  );

  scene(_Scene.shop, path: Paths.shopOrders, (app, film, tester) async {
    await film.roll(900);
    await film.tap(button('Accept').first, then: 1500);
    await film.tap(button('Check prescription').first, then: 1900);
    await film.tap(find.textContaining(RegExp('^Approve')).last, then: 2400);
    if (app.path != Paths.shopOrders) {
      app.router.go(Paths.shopOrders);
      await film.roll(900);
    }
    final bag = orderOf(app, 'usr_lalitha');
    app.router.push<void>(Paths.shopOrder(bag.id)).ignore();
    await film.roll(1200);
    await film.drag(const Offset(195, 640), const Offset(0, -270), then: 400);
    for (final line in bag.lines.where((l) => !l.packed)) {
      await film.tap(find.textContaining(line.name).last, then: 900);
    }
    await film.roll(400);
    await film.tap(button('Packed').first, then: 2200);
  });

  scene(_Scene.till, path: Paths.shopCounter, (app, film, tester) async {
    await film.roll(700);
    await film.tap(said(RegExp('^Add Paracetamol 650')).first, then: 800);
    await film.tap(said(RegExp('^Add ORS')).first, then: 800);
    await film.tap(said(RegExp('^Add ORS')).first, then: 800);
    await film.tap(button('Take payment').first, then: 1200);
    await film.tap(find.text('₹200').first, then: 1200);
    await film.tap(button('Finish sale').first, then: 3300);
    await film.tap(button('Next customer').first, then: 1400);
  });

  scene(_Scene.rider, path: Paths.riderHome, (app, film, tester) async {
    await film.roll(1000);
    // The offer on top, wherever it stands in the tree.
    final tracks = [
      for (final e in find.byType(SwipeToConfirm).evaluate())
        tester.getRect(find.byElementPredicate((x) => x == e)),
    ]..sort((a, b) => a.top.compareTo(b.top));
    await swipe(film, tracks.first, then: 2200);
    final mine = app.all
        .all(Col.orders)
        .firstWhere((o) => o.rider?.id == app.me.id && o.status.isOpen && app.path.contains(o.id));
    final shop = app.person(Role.shopkeeper).id;
    if (mine.status == OrderStatus.accepted) {
      for (final l in mine.lines.where((l) => !l.packed)) {
        app.as(shop, 'setLinePacked', {'id': mine.id, 'productId': l.productId, 'packed': true});
      }
      app.as(shop, 'packOrder', {'id': mine.id});
    }
    void write(String from, String text) {
      final chat = app.as(from, 'orderChat', {'id': mine.id})! as Json;
      app.as(from, 'sendMessage', {'id': chat['id'], 'text': text});
    }

    await film.tap(find.text('I am at the counter'), then: 1000);
    write(shop, 'It is ready at the counter. The pickup code is ${mine.pickupCode}.');
    await film.roll(1100);
    await film.tap(find.text('Use ${mine.pickupCode}'), then: 3800);
    if (find.text('I am already there').evaluate().isNotEmpty) {
      await film.tap(find.text('I am already there'), then: 900);
    }
    await swipe(film, tester.getRect(find.byType(SwipeToConfirm).last), then: 1500);
    await film.tap(find.text('I have the cash'), then: 1200);
    final now = app.all.get(Col.orders, mine.id);
    write(now.customer.id, 'Coming to the door. My code is ${now.deliveryCode}.');
    await film.roll(1100);
    await film.tap(find.text('Use ${now.deliveryCode}'), then: 4000);
  });

  scene(_Scene.admin, (app, film, tester) async {
    await film.roll(1500);
    await film.drag(const Offset(195, 640), const Offset(0, -330), ms: 650, then: 1200);
    await film.drag(const Offset(195, 640), const Offset(0, -360), ms: 650, then: 1200);
    await film.tap(find.text('Manage').last, then: 1600);
    app.router.push<void>(Paths.adminPromos).ignore();
    await film.roll(2200);
  });

  scene(_Scene.support, (app, film, tester) async {
    final ticket = app.all.all(Col.threads).firstWhere((t) => t.subject.contains('Wrong item'));
    await film.roll(900);
    await film.tap(find.textContaining('Wrong item').first, then: 1500);
    await film.type(
      find.byType(TextField).last,
      'Sorry, Harish! Kiran swaps it on the next trip.',
      then: 300,
    );
    await film.tap(said('Send').last, then: 1500);
    app.as(ticket.customerId, 'readThread', {'id': ticket.id});
    await film.roll(1400);
    app.as(ticket.customerId, 'sendMessage', {
      'id': ticket.id,
      'text': 'That was quick. Thank you!',
    });
    await film.roll(1600);
    await film.tap(said('Mark as solved').first, then: 2200);
  });

  /// Puts [child] on a stage of [size] and films it as long as [next] has something new.
  Future<void> onStage(
    WidgetTester tester,
    String name, {
    required Widget Function(int ms) child,
    required Future<bool> Function() next,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = _stage;
    addTearDown(tester.view.reset);
    late StateSetter refresh;
    late final Camera film;
    var goesOn = true;
    film = Camera(
      tester,
      name,
      fps: _fps,
      format: Camera.compact,
      before: () async {
        goesOn = (await tester.runAsync(next))!;
        refresh(() {});
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Role.customer, Brightness.light),
        home: StatefulBuilder(
          builder: (context, setState) {
            refresh = setState;
            return Material(child: child(film.now));
          },
        ),
      ),
    );
    await film.start();
    while (goesOn) {
      await film.roll(1);
    }
    await film.stop();
  }

  for (final scene in _Scene.values) {
    testWidgets('${scene.name} on stage', (tester) async {
      final film = (await tester.runAsync(
        () => Film.open('film-${scene.name}', pixels: Camera.pixels(phone * scale)),
      ))!;
      ui.Image? screen;
      await onStage(
        tester,
        'stage-${scene.name}',
        child: (ms) => _Stage(scene, screen: screen, ms: ms),
        next: () async {
          final image = await film.next();
          if (image == null) return false;
          screen?.dispose();
          screen = image;
          return true;
        },
      );
      film.close();
    });
  }

  testWidgets('end on stage', (tester) async {
    var frames = 4 * _fps;
    await onStage(
      tester,
      'stage-end',
      child: (ms) => _End(ms: ms),
      next: () async => frames-- > 0,
    );
  });

  testWidgets('joined', (tester) async {
    const fade = 0.4;
    final names = [for (final scene in _Scene.values) scene.name, 'end'];
    await tester.runAsync(() async {
      Future<String> run(String program, List<String> arguments) async {
        final done = await Process.run(program, arguments);
        if (done.exitCode != 0) fail('${done.stderr}');
        return '${done.stdout}';
      }

      final joints = <String>[];
      var at = 0.0;
      for (final (i, name) in names.indexed) {
        final length = await run('ffprobe', [
          ...['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0'],
          'build/media/stage-$name.mkv',
        ]);
        if (i > 0) {
          joints.add(
            '[${i == 1 ? '0:v' : 'v${i - 1}'}][$i:v]'
            'xfade=transition=fade:duration=$fade:offset=${(at - fade).toStringAsFixed(3)}[v$i]',
          );
        }
        at += double.parse(length) - (i == 0 ? 0 : fade);
      }
      await run('ffmpeg', [
        ...['-nostdin', '-loglevel', 'error', '-y'],
        for (final name in names) ...['-i', 'build/media/stage-$name.mkv'],
        ...['-filter_complex', joints.join(';'), '-map', '[v${names.length - 1}]'],
        // Small enough for GitHub, which plays films of up to 10 MB inside of a README.
        ...['-c:v', 'libx264', '-preset', 'slow', '-crf', '22', ...Camera.everywhere],
        ...['-movflags', '+faststart', 'build/media/upchaar.mp4'],
      ]);
    });
  });
}

/// How far something is that comes in between [from] and [from] + 700 milliseconds.
double _in(int ms, [int from = 0]) =>
    Curves.easeOutCubic.transform(((ms - from) / 700).clamp(0.0, 1.0));

/// Lets [child] come up from below, and out of nothing.
Widget _rising(double t, {double by = 46, bool fades = true, required Widget child}) =>
    Transform.translate(
      offset: Offset(0, (1 - t) * by),
      child: fades ? Opacity(opacity: t, child: child) : child,
    );

class _Stage extends StatelessWidget {
  const _Stage(this.scene, {required this.screen, required this.ms});

  final _Scene scene;
  final ui.Image? screen;
  final int ms;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(scene.role, Brightness.light);
    return RoleWall(
      scene.role,
      corner: 0,
      child: Stack(
        children: [
          Positioned(
            left: 150,
            top: 0,
            bottom: 0,
            width: 960,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _rising(
                  _in(ms, 80),
                  child: scene == _Scene.start
                      ? CustomPaint(
                          size: const Size(210, 92),
                          painter: CapsulePainter(a: Colors.white, b: pal.accent),
                        )
                      : DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: pal.accent,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 13),
                            child: Text(
                              scene.role.label,
                              style: numberStyle(32, weight: FontWeight.w600, color: pal.onAccent),
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 44),
                _rising(
                  _in(ms, 160),
                  child: Text(
                    scene.title,
                    style: numberStyle(
                      scene == _Scene.start ? 150 : 104,
                      weight: FontWeight.w800,
                      color: pal.onPrimary,
                    ).copyWith(height: 1.08),
                  ),
                ),
                const SizedBox(height: 34),
                _rising(
                  _in(ms, 240),
                  child: SizedBox(
                    width: 820,
                    child: Text(
                      scene.words,
                      style: numberStyle(
                        42,
                        weight: FontWeight.w400,
                        color: pal.onPrimary,
                      ).copyWith(height: 1.38),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 200,
            top: 0,
            bottom: 0,
            child: Center(
              child: _rising(
                _in(ms),
                by: 70,
                fades: false,
                child: PhoneBody(width: _wide, screen: screen),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The last picture: the name, and everybody the app is for.
class _End extends StatelessWidget {
  const _End({required this.ms});

  final int ms;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(Role.customer, Brightness.light);
    return ColoredBox(
      color: pal.bg,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _rising(
            _in(ms, 100),
            child: Transform.rotate(
              angle: -math.pi / 8,
              child: CustomPaint(
                size: const Size(230, 100),
                painter: CapsulePainter(a: pal.primary, b: pal.accent),
              ),
            ),
          ),
          const SizedBox(height: 64),
          _rising(
            _in(ms, 200),
            child: Text(
              appName,
              style: numberStyle(170, weight: FontWeight.w800, color: pal.ink),
            ),
          ),
          const SizedBox(height: 18),
          _rising(
            _in(ms, 300),
            child: Text(
              'One app for the whole pharmacy',
              style: numberStyle(48, weight: FontWeight.w400, color: pal.muted),
            ),
          ),
          const SizedBox(height: 74),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 24,
            children: [
              for (final (i, role) in Role.values.indexed)
                _rising(_in(ms, 420 + 90 * i), child: _RolePill(role)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill(this.role);

  final Role role;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(role, Brightness.light);
    return DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: pal.primary),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 18),
        child: Text(
          role.label,
          style: numberStyle(34, weight: FontWeight.w600, color: pal.onPrimary),
        ),
      ),
    );
  }
}
