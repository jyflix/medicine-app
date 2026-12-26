import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/art/ride_scene.dart';
import 'package:pharmacy/core/art/scooter.dart';
import 'package:pharmacy/core/art/welcome_scenes.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

Widget host(Widget child, {bool still = false, Brightness mode = Brightness.light}) => MaterialApp(
  theme: buildTheme(Role.customer, mode),
  themeAnimationDuration: Duration.zero,
  builder: (context, page) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: page!,
  ),
  home: Scaffold(body: Center(child: child)),
);

typedef Drawn = ({double travel, ScooterPose pose, bool light});

/// What the ride is about to draw. Its painter is private, so this reads it by name.
Drawn drawn(WidgetTester tester) {
  final paint = find.descendant(of: find.byType(RideScene), matching: find.byType(CustomPaint));
  final dynamic painter = tester.widget<CustomPaint>(paint.first).painter;
  return (
    travel: painter.travel as double,
    pose: painter.pose as ScooterPose,
    light: painter.light as bool,
  );
}

/// Plays [ms] milliseconds the way a phone would and gives every frame of it.
Future<List<Drawn>> play(WidgetTester tester, int ms) async {
  final frames = <Drawn>[];
  for (var i = 0; i < ms; i += 16) {
    await tester.pump(const Duration(milliseconds: 16));
    frames.add(drawn(tester));
  }
  return frames;
}

/// How far the street moves from each frame to the next.
List<double> steps(List<Drawn> frames) => [
  for (var i = 1; i < frames.length; i++) frames[i].travel - frames[i - 1].travel,
];

double largest(Iterable<double> values) => values.fold(0, (a, b) => math.max(a, b.abs()));

/// How much the pace changes at most from one frame to the next.
double jolt(List<Drawn> frames) {
  final by = steps(frames);
  return largest([for (var i = 1; i < by.length; i++) by[i] - by[i - 1]]);
}

void main() {
  group('RideScene', () {
    testWidgets('eases to a new speed and back to a stop', (tester) async {
      await tester.pumpWidget(host(const RideScene(speed: 0)));
      expect(largest(steps(await play(tester, 400))), 0, reason: 'parked means parked');

      await tester.pumpWidget(host(const RideScene(speed: 1)));
      final away = await play(tester, 2600);
      expect(steps(away).first, lessThan(0.1));
      expect(steps(away).last, closeTo(150 * 0.016, 0.05));
      expect(jolt(away), lessThan(0.15));

      await tester.pumpWidget(host(const RideScene(speed: 0)));
      final halt = await play(tester, 3200);
      expect(steps(halt).first, greaterThan(2));
      expect(jolt(halt), lessThan(0.15));
      expect(steps(halt).every((by) => by >= 0), isTrue, reason: 'it never rolls back');
      expect(steps(halt).last, 0);
    });

    testWidgets('only leaves once the stand is up, and only leans on it once it has stopped', (
      tester,
    ) async {
      await tester.pumpWidget(host(const RideScene(speed: 0)));
      expect(drawn(tester).pose.stand, 1);
      expect(drawn(tester).pose.foot, 1);

      await tester.pumpWidget(host(const RideScene(speed: 1)));
      final away = await play(tester, 1500);
      final by = steps(away);
      for (var i = 0; i < by.length; i++) {
        if (away[i].pose.stand > 0.4) expect(by[i], 0, reason: 'frame $i');
      }
      expect(away.last.pose.stand, 0);
      expect(away.every((frame) => frame.pose.stand >= 0), isTrue, reason: 'wheels on the road');

      await tester.pumpWidget(host(const RideScene(speed: 0)));
      final halt = await play(tester, 3200);
      final back = steps(halt);
      for (var i = 0; i < back.length; i++) {
        if (back[i] > 0.2) expect(halt[i].pose.stand, 0, reason: 'frame $i');
      }
      expect(halt.last.pose.stand, closeTo(1, 0.01));
    });

    testWidgets('is already on its way when it is built with a speed', (tester) async {
      await tester.pumpWidget(host(const RideScene(speed: 1)));
      expect(drawn(tester).pose.stand, 0);
      expect(steps(await play(tester, 64)).last, closeTo(150 * 0.016, 0.01));
    });

    testWidgets('dips when it brakes and lifts when it pulls away', (tester) async {
      await tester.pumpWidget(host(const RideScene(speed: 0)));
      await tester.pumpWidget(host(const RideScene(speed: 1)));
      final away = await play(tester, 900);
      expect(away.map((frame) => frame.pose.lean).reduce(math.min), lessThan(-0.3));

      await play(tester, 2000);
      await tester.pumpWidget(host(const RideScene(speed: 0)));
      final halt = await play(tester, 900);
      expect(halt.map((frame) => frame.pose.lean).reduce(math.max), greaterThan(0.3));
    });

    testWidgets('lets the rider hop off and on again', (tester) async {
      await tester.pumpWidget(host(const RideScene(speed: 0)));
      expect(drawn(tester).pose.hop, 0);

      await tester.pumpWidget(host(const RideScene(speed: 0, rider: false)));
      final off = await play(tester, 400);
      expect(off[4].pose.hop, inExclusiveRange(0, 1));
      expect(off.last.pose.hop, 1);

      await tester.pumpWidget(host(const RideScene(speed: 0)));
      expect((await play(tester, 440)).last.pose.hop, 0);
    });

    testWidgets('glides along with a distance that is measured now and then', (tester) async {
      await tester.pumpWidget(host(const RideScene(speed: 1, distance: 0)));
      final frames = await play(tester, 32);
      final start = frames.last.travel;
      for (var metres = 8.0; metres <= 48; metres += 8) {
        await tester.pumpWidget(host(RideScene(speed: 1, distance: metres)));
        frames.addAll(await play(tester, 1000));
      }
      expect(jolt(frames), lessThan(0.4));
      frames.addAll(await play(tester, 4000));
      expect(frames.last.travel - start, closeTo(48 * 18, 6));
      expect(steps(frames).last, closeTo(0, 0.02));

      // Hours later, somewhere else entirely.
      await tester.pumpWidget(host(const RideScene(speed: 1, distance: 9000)));
      final leap = await play(tester, 5000);
      expect(leap.last.travel - frames.last.travel, inInclusiveRange(500, 1000));
      expect(largest(steps(leap)), lessThan(14));

      await tester.pumpWidget(host(const RideScene(speed: 0, distance: 9000)));
      expect((await play(tester, 4000)).last.pose.stand, closeTo(1, 0.01));
    });

    testWidgets('has its headlight on while riding at night, unless told otherwise', (
      tester,
    ) async {
      Future<bool> lit(RideScene scene, Brightness mode) async {
        await tester.pumpWidget(host(scene, mode: mode));
        return drawn(tester).light;
      }

      expect(await lit(const RideScene(speed: 1), Brightness.light), isFalse);
      expect(await lit(const RideScene(speed: 1), Brightness.dark), isTrue);
      expect(await lit(const RideScene(speed: 0), Brightness.dark), isFalse);
      expect(await lit(const RideScene(speed: 0, light: true), Brightness.light), isTrue);
      expect(await lit(const RideScene(speed: 1, light: false), Brightness.dark), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stands still and jumps to the end when less motion is asked for', (tester) async {
      await tester.pumpWidget(host(still: true, const RideScene(speed: 0)));
      expect(tester.binding.transientCallbackCount, 0);
      expect(drawn(tester).pose.stand, 1);

      await tester.pumpWidget(host(still: true, const RideScene(speed: 1, rider: false)));
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(drawn(tester).pose, isA<ScooterPose>().having((p) => p.stand, 'stand', 0));
      expect(drawn(tester).pose.hop, 1);

      // A known distance still shows, one step at a time.
      final before = drawn(tester).travel;
      await tester.pumpWidget(host(still: true, const RideScene(speed: 1, distance: 100)));
      expect(drawn(tester).travel, isNot(before));
    });

    testWidgets('takes over smoothly when motion is allowed again', (tester) async {
      await tester.pumpWidget(host(still: true, const RideScene(speed: 1, distance: 100)));
      await tester.pumpWidget(host(const RideScene(speed: 1, distance: 100)));
      final frames = await play(tester, 800);
      expect(largest(steps(frames)), lessThan(3));
    });

    testWidgets('keeps riding through a change of palette', (tester) async {
      await tester.pumpWidget(host(const RideScene(speed: 1)));
      final day = await play(tester, 800);
      await tester.pumpWidget(host(const RideScene(speed: 1), mode: Brightness.dark));
      final night = await play(tester, 160);
      expect(jolt([...day, ...night]), lessThan(0.15));
    });

    testWidgets('has a name of its own and leaves the foreground reachable', (tester) async {
      final semantics = tester.ensureSemantics();
      var calls = 0;
      await tester.pumpWidget(
        host(
          RideScene(
            speed: 1,
            label: 'Your order is on its way',
            foreground: Center(
              child: TextButton(onPressed: () => calls++, child: const Text('Call the rider')),
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Your order is on its way')),
        isSemantics(label: 'Your order is on its way', isImage: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Call the rider')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(find.text('Call the rider'));
      expect(calls, 1);

      await tester.pumpWidget(host(const RideScene(speed: 1)));
      expect(find.semantics.byFlag(ui.SemanticsFlag.isImage), findsNothing);
      semantics.dispose();
    });
  });

  group('Street', () {
    testWidgets('makes way for a building long before anybody sees it', (tester) async {
      final street = Street(TownColors.of(Pal.of(Role.customer, Brightness.light)));
      addTearDown(street.dispose);
      await expectSeamless(
        tester,
        to: 2600,
        step: 4,
        (travel) => SizedBox(
          height: 300,
          width: double.infinity,
          child: CustomPaint(painter: StreetView(street, travel)),
        ),
      );
    });
  });

  group('WelcomeScenes', () {
    testWidgets('comes alive by itself at the counter, in town and at the door', (tester) async {
      for (final page in const [0.0, 1.0, 2.0]) {
        await tester.pumpWidget(host(shown(WelcomeScenes(page: page, height: 200))));
        await tester.pump(const Duration(milliseconds: 16));
        final before = await snap(tester);
        // Long enough for the first pack to be on its way down.
        for (var i = 0; i < 90; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(difference(before, await snap(tester)), greaterThan(0.05), reason: 'page $page');
      }
    });

    testWidgets('never jumps while it is dragged', (tester) async {
      await expectSeamless(tester, to: 2, (page) => WelcomeScenes(page: page, height: 300));
    });

    testWidgets('stops at the ends of the pager', (tester) async {
      Future<Uint8List> at(double page) async {
        await tester.pumpWidget(host(still: true, shown(WelcomeScenes(page: page, height: 200))));
        return snap(tester);
      }

      expect(await at(-0.3), await at(0));
      expect(await at(2.4), await at(2));
    });

    testWidgets('is named only when asked to', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const WelcomeScenes(page: 0, height: 200)));
      expect(find.semantics.byFlag(ui.SemanticsFlag.isImage), findsNothing);
      await tester.pumpWidget(
        host(const WelcomeScenes(page: 0, height: 200, label: 'A pharmacy counter')),
      );
      expect(find.bySemanticsLabel('A pharmacy counter'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('ArrivalScene', () {
    testWidgets('never jumps on its way from the closed door to the wave', (tester) async {
      await expectSeamless(tester, to: 1, (t) => ArrivalScene(t: t, height: 240));
    });

    testWidgets('never jumps on the way to the door either', (tester) async {
      await expectSeamless(tester, to: 1, (way) => ArrivalScene(enter: way, t: 0, height: 240));
    });

    testWidgets('takes a controller that overshoots', (tester) async {
      for (final t in const [-0.2, 0.0, 1.0, 1.3]) {
        await tester.pumpWidget(host(ArrivalScene(t: t)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('scenes are still when less motion is asked for', (tester) async {
    for (final scene in const <Widget>[
      RideScene(speed: 1),
      WelcomeScenes(page: 0, height: 200),
      WelcomeScenes(page: 1, height: 200),
      WelcomeScenes(page: 2, height: 200),
      ArrivalScene(t: 1),
    ]) {
      await tester.pumpWidget(host(still: true, shown(scene)));
      expect(tester.binding.transientCallbackCount, 0, reason: '$scene');
      final before = await snap(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(await snap(tester), before, reason: '$scene');
    }
  });

  testWidgets('scenes fit any screen, with large text on top', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [Size(280, 400), Size(390, 844), Size(844, 390), Size(1366, 1024)]) {
      tester.view.physicalSize = size;
      for (final height in [110.0, 240.0, size.height]) {
        for (final scene in [
          RideScene(
            speed: 1,
            height: height,
            foreground: const Align(
              alignment: Alignment.topLeft,
              child: Text('8 min away', textScaler: TextScaler.linear(2)),
            ),
          ),
          WelcomeScenes(page: 0.5, height: height),
          ArrivalScene(t: 0.5, height: height),
        ]) {
          await tester.pumpWidget(host(scene));
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getSize(find.byWidget(scene)), Size(size.width, height));
          expect(tester.takeException(), isNull, reason: '$scene at $size, $height high');
        }
      }
    }
  });

  testWidgets('scenes follow a change of theme', (tester) async {
    for (final scene in const <Widget>[
      RideScene(speed: 1),
      WelcomeScenes(page: 1, height: 200),
      ArrivalScene(t: 0.5),
    ]) {
      await tester.pumpWidget(host(shown(scene)));
      final day = await snap(tester);
      await tester.pumpWidget(host(shown(scene), mode: Brightness.dark));
      await tester.pump(const Duration(milliseconds: 16));
      final night = await snap(tester);
      expect(brightness(night), lessThan(brightness(day) * 0.5), reason: '$scene');
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    }
  });

  group('Scooter', () {
    testWidgets('is as wide as asked and lower without a rider', (tester) async {
      await tester.pumpWidget(host(const Scooter(size: 180)));
      expect(tester.getSize(find.byType(Scooter)), const Size(180, 166));
      await tester.pumpWidget(host(const Scooter(size: 180, rider: false)));
      expect(tester.getSize(find.byType(Scooter)), const Size(180, 126));
    });

    testWidgets('is an image with a name, or nothing at all', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(const Scooter(label: 'A rider on a green scooter')));
      expect(
        tester.getSemantics(find.bySemanticsLabel('A rider on a green scooter')),
        isSemantics(label: 'A rider on a green scooter', isImage: true),
      );
      await tester.pumpWidget(host(const Scooter()));
      expect(find.semantics.byFlag(ui.SemanticsFlag.isImage), findsNothing);
      semantics.dispose();
    });

    test('place() says where the load really is', () {
      final look = ScooterLook.of(Pal.of(Role.customer, Brightness.light));
      for (final pose in const [
        ScooterPose(),
        ScooterPose(stand: 1),
        ScooterPose(lean: 1, squash: 0.6),
        ScooterPose(lean: -0.7, squash: -0.4, stand: 0.5),
      ]) {
        Offset? at;
        double? turn;
        final painter = ScooterPainter(
          look: look,
          pose: pose,
          parcel: false,
          cargo: (canvas) {
            final now = canvas.getTransform();
            at = Offset(now[12], now[13]);
            turn = math.atan2(now[1], now[0]);
          },
        );
        final recorder = ui.PictureRecorder();
        painter.draw(Canvas(recorder));
        recorder.endRecording().dispose();
        final placed = painter.place(ScooterPainter.backSeat);
        expect((placed - at!).distance, lessThan(0.001), reason: '${pose.lean} ${pose.stand}');
        expect(painter.turned, closeTo(turn!, 0.0001));
      }
    });

    test('repaints when something changed and not otherwise', () {
      final look = ScooterLook.of(Pal.of(Role.customer, Brightness.light));
      final painter = ScooterPainter(look: look);
      expect(
        ScooterPainter(look: ScooterLook.of(Pal.of(Role.customer, Brightness.light)))
            .shouldRepaint(painter),
        isFalse,
      );
      for (final other in [
        ScooterPainter(look: ScooterLook.of(Pal.of(Role.rider, Brightness.light))),
        ScooterPainter(look: look, pose: const ScooterPose(wheels: 0.1)),
        ScooterPainter(look: look, rider: false),
        ScooterPainter(look: look, parcel: false),
        ScooterPainter(look: look, light: true),
      ]) {
        expect(other.shouldRepaint(painter), isTrue);
      }
    });
  });

  group('ScooterPin', () {
    /// Degrees, read from the private painter by name.
    double heading(WidgetTester tester) {
      final paint = find.descendant(
        of: find.byType(ScooterPin),
        matching: find.byType(CustomPaint),
      );
      final dynamic painter = tester.widget<CustomPaint>(paint).painter;
      return (painter.angle as double) * 180 / math.pi;
    }

    testWidgets('turns the short way round', (tester) async {
      await tester.pumpWidget(host(const ScooterPin(heading: 350)));
      expect(heading(tester), closeTo(350, 0.001));

      await tester.pumpWidget(host(const ScooterPin(heading: 10)));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(heading(tester), inInclusiveRange(349, 380));
      }
      expect(heading(tester), closeTo(370, 0.5));

      await tester.pumpWidget(host(const ScooterPin(heading: 340)));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(heading(tester), inInclusiveRange(330, 371));
      }
      expect(heading(tester), closeTo(340, 0.5));
    });

    testWidgets('points there at once when less motion is asked for', (tester) async {
      await tester.pumpWidget(host(still: true, const ScooterPin()));
      await tester.pumpWidget(host(still: true, const ScooterPin(heading: 90)));
      await tester.pump();
      expect(heading(tester), closeTo(90, 0.001));
    });
  });
}

/// Gives [snap] something to take a picture of.
Widget shown(Widget child) => RepaintBoundary(key: const ValueKey('shown'), child: child);

/// The picture as it is right now, small, as red, green, blue and alpha for each pixel.
Future<Uint8List> snap(WidgetTester tester, {double scale = 0.25}) async {
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shown')));
  return (await tester.runAsync(() async {
    final image = await box.toImage(pixelRatio: scale);
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

/// Mean of red, green and blue, 0 to 255.
double brightness(Uint8List rgba) {
  var sum = 0;
  for (var i = 0; i < rgba.length; i++) {
    if (i % 4 != 3) sum += rgba[i];
  }
  return sum / (rgba.length * 3 / 4);
}

/// Mean difference of two pictures of the same size, 0 to 255.
double difference(Uint8List a, Uint8List b) {
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

/// Goes from 0 to [to] and stops wherever [build] starts or stops drawing something. There the
/// picture has to be the same just before and just after, or that thing would pop up or
/// vanish under somebody's finger. Soft edges may come out a little different.
Future<void> expectSeamless(
  WidgetTester tester,
  Widget Function(double value) build, {
  required double to,
  double step = 0.002,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(390, 400);
  addTearDown(tester.view.reset);
  final at = ValueNotifier(0.0);
  addTearDown(at.dispose);
  await tester.pumpWidget(
    host(
      still: true,
      shown(ValueListenableBuilder(valueListenable: at, builder: (_, value, _) => build(value))),
    ),
  );
  final paint = find.descendant(
    of: find.byKey(const ValueKey('shown')),
    matching: find.byType(CustomPaint),
  );

  Future<List<Object>> calls(double value) async {
    at.value = value;
    await tester.pump();
    final log = CallLog();
    tester.widget<CustomPaint>(paint).painter!.paint(log, tester.getSize(paint));
    return log.calls;
  }

  var here = 0.0;
  var drawn = await calls(here);
  final pops = <String>[];
  while (here < to) {
    final next = math.min(here + step, to);
    final then = await calls(next);
    if (listEquals(drawn, then)) {
      here = next;
      continue;
    }
    var (low, high) = (here, next);
    while (high - low > step / 1e4) {
      final middle = (low + high) / 2;
      listEquals(drawn, await calls(middle)) ? low = middle : high = middle;
    }
    await calls(low);
    final before = await snap(tester, scale: 0.5);
    drawn = await calls(high);
    final after = await snap(tester, scale: 0.5);
    var changed = 0;
    for (var i = 0; i < before.length; i++) {
      if ((before[i] - after[i]).abs() > 12) changed++;
    }
    if (changed > 48) pops.add('$changed values at ${high.toStringAsFixed(4)}');
    here = high;
  }
  expect(pops, isEmpty);
}

/// Everything a painter does, by name, with the pictures it replays. Numbers are left out, so
/// two of these are only different when something comes or goes.
final class CallLog implements Canvas {
  final calls = <Object>[];

  @override
  void drawPicture(ui.Picture picture) => calls.add(picture);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation.memberName);
    return null;
  }
}

/// The street with a building 1500 units down the road.
final class StreetView extends CustomPainter {
  const StreetView(this.street, this.travel);

  final Street street;
  final double travel;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height - Street.depth);
    street.paint(
      canvas,
      Rect.fromLTRB(-size.width / 2, Street.depth - size.height, size.width / 2, Street.depth),
      travel: travel,
      time: 0,
      clear: [(1200 - travel, 1800 - travel)],
    );
  }

  @override
  bool shouldRepaint(StreetView old) => travel != old.travel;
}
