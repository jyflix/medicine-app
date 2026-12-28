// What all maps share: where street tiles come from and how they look, the colours of the drawn
// town, and the pins, buttons and small print that lie on a map.

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart'
    show
        BuiltInMapCachingProvider,
        InteractionOptions,
        InteractiveFlag,
        KeyboardOptions,
        NetworkTileProvider,
        TileProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/launch.dart';
import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';

/// Where street maps come from and how they look. Everything about the tile server lives
/// here and nowhere else.
///
/// The default server is run by volunteers and is meant for light use. A shop with steady
/// traffic should move to a commercial provider (MapTiler, Stadia and Thunderforest all
/// work) or host its own tiles. Nothing has to change here for that, the build is told:
///
/// ```sh
/// flutter build apk --dart-define=MAP_TILES=https://tiles.example.com/{z}/{x}/{y}.png \
///   --dart-define=MAP_CREDIT='© Example' --dart-define=MAP_LICENCE=https://example.com/maps
/// ```
///
/// See https://operations.osmfoundation.org/policies/tiles.
abstract final class MapStyle {
  /// The address of one tile. `{z}` is the zoom, `{x}` and `{y}` its place in the grid. Empty if
  /// nothing is ever to be downloaded. Then every map is the drawn one.
  static const tiles = String.fromEnvironment(
    'MAP_TILES',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  /// Tells the tile server who is asking, which its rules require. An app with an identifier of its
  /// own puts that here.
  static const userAgent = 'com.jyflix.pharmacy';

  /// Must be readable on every map that shows street tiles, and lead to [licence].
  static const credit = String.fromEnvironment(
    'MAP_CREDIT',
    defaultValue: '© OpenStreetMap contributors',
  );
  static const licence = String.fromEnvironment(
    'MAP_LICENCE',
    defaultValue: 'https://www.openstreetmap.org/copyright',
  );

  /// How far people can zoom out and in.
  static const minZoom = 11.5, maxZoom = 18.0;

  /// Everything but turning: north stays up, because a map that spins loses people. The
  /// arrow keys work once the map has the focus, but it never takes that from a text field.
  static const touch = InteractionOptions(
    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
    keyboardOptions: KeyboardOptions(autofocus: false),
  );

  /// Turns the busy street tiles into a quiet backdrop. White paper becomes the page colour
  /// and black lettering becomes supporting text, so in dark mode the map flips to light on
  /// dark. Colour is kept at under half strength, enough to tell water from parks.
  static ColorFilter calm(Pal pal) {
    final (paper, print) = pal.isDark
        ? (Color.lerp(pal.bg, pal.surface, 0.6)!, pal.muted)
        : (Color.lerp(pal.bg, pal.surface, 0.35)!, Color.lerp(pal.muted, pal.bg, 0.06)!);
    const keep = 0.45;
    const r = 0.2126, g = 0.7152, b = 0.0722;
    List<double> row(double paper, double print, int self) => [
      for (final (k, weight) in const [r, g, b].indexed)
        (paper - print) * weight + keep * ((k == self ? 1 : 0) - weight),
      0,
      print * 255,
    ];
    return ColorFilter.matrix([
      ...row(paper.r, print.r, 0),
      ...row(paper.g, print.g, 1),
      ...row(paper.b, print.b, 2),
      0, 0, 0, 1, 0, //
    ]);
  }
}

/// Makes the object that downloads street tiles. Null means never download, which is what
/// tests get: they always see the drawn map.
final mapTilesProvider = Provider<TileProvider Function()?>((ref) {
  final isTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
  if (isTest || MapStyle.tiles.isEmpty) return null;
  // Kept on the phone, so that nobody downloads the same streets every day: 100 MB of them at most.
  return () => NetworkTileProvider(
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(maxCacheSize: 100000000),
  );
});

/// The colours of the drawn town, mixed from the app's own palette so a map belongs to the
/// screen around it in light and in dark.
@immutable
final class MapTones {
  const MapTones._({
    required this.land,
    required this.block,
    required this.blockAlt,
    required this.plaza,
    required this.street,
    required this.avenue,
    required this.park,
    required this.lawn,
    required this.tree,
    required this.treeShade,
    required this.water,
    required this.ripple,
    required this.roof,
    required this.roofAlt,
    required this.wall,
    required this.tag,
  });

  factory MapTones.of(Pal pal) {
    Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
    return pal.isDark
        ? MapTones._(
            land: mix(pal.bg, pal.surface, 0.5),
            block: mix(pal.surface, pal.sunken, 0.1),
            blockAlt: mix(pal.surface, pal.sunken, 0.5),
            plaza: mix(pal.surface, pal.accent, 0.1),
            street: mix(pal.line, pal.muted, 0.02),
            avenue: mix(pal.line, pal.muted, 0.17),
            park: mix(pal.surface, pal.goodSoft, 0.85),
            lawn: mix(pal.goodSoft, pal.good, 0.1),
            tree: mix(pal.goodSoft, pal.good, 0.24),
            treeShade: mix(pal.goodSoft, pal.bg, 0.5),
            water: mix(pal.infoSoft, pal.bg, 0.12),
            ripple: mix(pal.infoSoft, pal.info, 0.16),
            roof: mix(pal.sunken, pal.line, 0.55),
            roofAlt: mix(pal.line, pal.accent, 0.16),
            wall: mix(pal.bg, Colors.black, 0.25),
            tag: mix(pal.line, pal.muted, 0.1),
          )
        : MapTones._(
            land: mix(pal.bg, pal.sunken, 0.35),
            block: mix(pal.sunken, pal.line, 0.12),
            blockAlt: mix(pal.sunken, pal.line, 0.42),
            plaza: mix(pal.sunken, pal.warnSoft, 0.8),
            street: pal.surface,
            avenue: mix(pal.surface, pal.warnSoft, 0.7),
            park: mix(pal.goodSoft, pal.good, 0.07),
            lawn: mix(pal.goodSoft, pal.good, 0.14),
            tree: mix(pal.goodSoft, pal.good, 0.34),
            treeShade: mix(pal.goodSoft, pal.good, 0.52),
            water: mix(pal.infoSoft, pal.info, 0.13),
            ripple: mix(pal.infoSoft, pal.surface, 0.6),
            roof: mix(pal.surface, pal.bg, 0.35),
            roofAlt: mix(pal.surface, pal.accent, 0.42),
            wall: mix(pal.line, pal.muted, 0.16),
            tag: pal.surface,
          );
  }

  final Color land, block, blockAlt, plaza;
  final Color street, avenue;
  final Color park, lawn, tree, treeShade;
  final Color water, ripple;
  final Color roof, roofAlt, wall;

  /// Behind the words that float over a map. Stands out from the ground in the dark too,
  /// where the usual surface colour would sink into it.
  final Color tag;
}

/// The small print in the corner of a map: who made the street map, or a note that it is
/// only a sketch.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key, required this.street});

  /// Whether real street tiles are showing.
  final bool street;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final open = street ? () => Launch.web(context, MapStyle.licence).ignore() : null;
    return Semantics(
      link: street,
      label: street ? 'Map data ${MapStyle.credit}' : 'Sketch map. Streets are not exact.',
      excludeSemantics: true,
      onTap: open,
      // Sees taps without swallowing drags, so the map still moves from here.
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.bottomLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: MapTones.of(pal).tag,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  // Small print may grow a little, but it must fit in full and leave the
                  // map to the map.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.4,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        street ? MapStyle.credit : 'Sketch map',
                        style: context.text.labelSmall!.copyWith(
                          fontSize: 10.5,
                          color: pal.muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lower edge of a map: the small print on the left and one button on the right. With
/// large text the button moves above the print instead of squeezing it.
class MapFooter extends StatelessWidget {
  const MapFooter({super.key, required this.street, this.padding = EdgeInsets.zero, this.button});

  /// Whether real street tiles are showing. The ground of the map keeps this up to date.
  final ValueNotifier<bool> street;

  /// The part of the map that is covered.
  final EdgeInsets padding;
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    final stack = MediaQuery.textScalerOf(context).scale(10) > 12.5;
    return Padding(
      padding: padding + const EdgeInsets.all(10),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.bottomLeft,
            child: ValueListenableBuilder(
              valueListenable: street,
              builder: (context, street, _) => MapCredit(street: street),
            ),
          ),
          if (button case final button?)
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: EdgeInsets.only(bottom: stack ? 34 : 0),
                child: button,
              ),
            ),
        ],
      ),
    );
  }
}

/// A map pin shaped like a capsule standing on its narrow end, in two colours.
///
/// The tip is at the bottom centre of the box. [lift] raises it off the ground, leaving a
/// dot on the exact spot, and [squash] flattens it as it lands.
class MapPinPainter extends CustomPainter {
  const MapPinPainter({
    required this.head,
    required this.tip,
    required this.shadow,
    this.lift = 0,
    this.squash = 0,
    this.opacity = 1,
  });

  /// Size of the box. The pin itself is 40 wide and 52 tall.
  static const size = Size(64, 60);

  /// Where the icon goes, up from the tip. It is the middle of the round head.
  static const iconAt = 32.0;
  static const headRadius = 20.0;

  final Color head, tip, shadow;

  /// Pixels above the ground.
  final double lift;

  /// 0 is its normal shape. Positive is flatter, negative is stretched.
  final double squash;
  final double opacity;

  /// The outline: a wide round head joined to a narrow round foot.
  static final Path _shape = () {
    const top = headRadius, foot = 5.0, apart = 27.0;
    // Where a straight line touches both circles.
    final lean = math.asin((top - foot) / apart);
    final c = math.cos(lean), s = math.sin(lean);
    return Path()
      ..moveTo(-top * c, -32 + top * s)
      ..arcToPoint(
        Offset(top * c, -32 + top * s),
        radius: const Radius.circular(top),
        largeArc: true,
      )
      ..lineTo(foot * c, -foot + foot * s)
      ..arcToPoint(Offset(-foot * c, -foot + foot * s), radius: const Radius.circular(foot))
      ..close();
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final foot = Offset(size.width / 2, size.height - 4);
    final near = 1 - (lift / 40).clamp(0.0, 1.0);
    canvas.drawOval(
      Rect.fromCenter(center: foot, width: 8 + 14 * near, height: 4 + 4 * near),
      Paint()..color = shadow.withValues(alpha: shadow.a * opacity),
    );
    if (lift > 0) {
      // The exact spot, for aiming.
      final show = (lift / 8).clamp(0.0, 1.0) * opacity;
      canvas.drawCircle(foot, 2.6, Paint()..color = tip.withValues(alpha: show));
    }
    canvas
      ..save()
      ..translate(foot.dx, foot.dy - lift)
      ..scale(1 + squash * 0.7, 1 - squash);
    canvas
      ..clipPath(_shape)
      ..drawRect(
        const Rect.fromLTRB(-22, -54, 22, -16),
        Paint()..color = head.withValues(alpha: opacity),
      )
      ..drawRect(
        const Rect.fromLTRB(-22, -16, 22, 2),
        Paint()..color = tip.withValues(alpha: opacity),
      )
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(const Rect.fromLTRB(-22, -54, 22, 2))
          ..addPath(_shape, const Offset(-3, -5)),
        Paint()..color = Colors.black.withValues(alpha: 0.1 * opacity),
      )
      ..drawArc(
        Rect.fromCircle(center: const Offset(0, -32), radius: 15),
        math.pi * 1.08,
        math.pi * 0.34,
        false,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.42 * opacity)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.6,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(MapPinPainter old) =>
      head != old.head ||
      tip != old.tip ||
      shadow != old.shadow ||
      lift != old.lift ||
      squash != old.squash ||
      opacity != old.opacity;
}

/// A [MapPinPainter] with an icon in its head. The shop, the door, the place being picked.
class MapPin extends StatelessWidget {
  const MapPin({
    super.key,
    required this.icon,
    required this.head,
    required this.ink,
    required this.tip,
    this.lift = 0,
    this.squash = 0,
    this.opacity = 1,
  });

  /// How far the tip is from the lower edge of the widget.
  static const foot = 4.0;

  /// Where on the widget the tip is, and where the middle of the round head.
  static Offset tipOf(Size size) => Offset(size.width / 2, size.height - foot);
  static Offset headOf(Size size) => tipOf(size).translate(0, -MapPinPainter.iconAt);

  final IconData icon;
  final Color head, ink, tip;

  /// As in [MapPinPainter].
  final double lift, squash, opacity;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: MapPinPainter.size,
      painter: MapPinPainter(
        head: head,
        tip: tip,
        shadow: Colors.black.withValues(alpha: context.pal.isDark ? 0.45 : 0.18),
        lift: lift,
        squash: squash,
        opacity: opacity,
      ),
      child: SizedBox.fromSize(
        size: MapPinPainter.size,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Transform.translate(
            offset: Offset(0, 11 - foot - MapPinPainter.iconAt * (1 - squash) - lift),
            child: Icon(icon, size: 22, color: ink.withValues(alpha: opacity)),
          ),
        ),
      ),
    ),
  );
}

/// A floating capsule on top of a map with something to do, such as going back to the
/// route. It springs up when [shown] and drops away when not.
class MapPill extends StatelessWidget {
  const MapPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.shown = true,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool shown;

  /// Shows the tumbling capsule instead of the icon, and ignores taps.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      target: shown ? 1 : 0,
      spring: shown ? Motion.bouncy : Motion.snappy,
      builder: (context, t, child) => IgnorePointer(
        ignoring: !shown,
        child: ExcludeSemantics(
          excluding: !shown,
          child: Opacity(
            opacity: t.clamp(0, 1),
            child: Transform.translate(
              offset: Offset(0, (1 - t) * 18),
              child: Transform.scale(scale: 0.8 + 0.2 * t, child: child),
            ),
          ),
        ),
      ),
      child: Pressable(
        onTap: busy ? null : onTap,
        shape: const StadiumBorder(),
        label: label,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: MapTones.of(pal).tag,
            shadows: pal.lift,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 18, 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 22,
                    child: Swap(
                      child: busy
                          ? const CapsuleLoader(key: ValueKey(1), size: 22, label: '')
                          : Icon(icon, key: const ValueKey(0), size: 20, color: pal.primaryText),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(label, style: context.text.labelMedium!.copyWith(color: pal.ink)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The delivery scooter seen from above, pointing the way it travels. The light stays in
/// the top left of the screen while the scooter turns underneath it.
class MapScooterPainter {
  MapScooterPainter({required Pal pal, Color? color})
    : _body = color ?? pal.primary,
      _shirt = Color.lerp(color ?? pal.primary, Colors.black, 0.22)!,
      _box = pal.accent,
      _mark = pal.onAccent,
      _tyre = pal.isDark ? pal.bg : pal.ink,
      _shadow = Colors.black.withValues(alpha: pal.isDark ? 0.42 : 0.16);

  final Color _body, _shirt, _box, _mark, _tyre, _shadow;

  static RRect _block(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset(x, y), width: w, height: h),
    Radius.circular(r),
  );

  static final _front = _block(0, -12, 13, 17, 6.5);
  static final _deck = _block(0, 3, 11, 24, 5);
  static final _shoulders = _block(0, 3.4, 20, 11, 5.5);
  static final _crate = _block(0, 15.5, 19, 16, 4.5);
  static final _wheels = [_block(0, -20.5, 5, 8, 2.5), _block(0, 23.5, 5, 5, 2.5)];
  static const _helmet = Offset(0, 0.6);
  static const _helmetRadius = 7.2;

  static final _outline = Path()
    ..addRRect(_front)
    ..addRRect(_shoulders)
    ..addRRect(_crate)
    ..addRRect(_block(0, -12.5, 25, 5, 2.5));

  /// Draws it centred on [at], [size] long from wheel to wheel, turned to [heading] radians
  /// clockwise from north.
  void paint(Canvas canvas, Offset at, double size, double heading) {
    final c = math.cos(heading), s = math.sin(heading);
    // Directions on the screen, as seen from the turned scooter.
    Offset fixed(double dx, double dy) => Offset(dx * c + dy * s, dy * c - dx * s);
    final paint = Paint()..isAntiAlias = true;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(size / 50)
      ..rotate(heading)
      ..drawPath(_outline.shift(fixed(1.4, 3.4)), paint..color = _shadow);
    for (final wheel in _wheels) {
      canvas.drawRRect(wheel, paint..color = _tyre);
    }
    final under = fixed(-0.9, -2.2);
    _lit(canvas, _deck, _shirt, under);
    _lit(canvas, _front, _body, under);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(
        const Offset(-10.6, -12.6),
        const Offset(10.6, -12.6),
        line
          ..color = _tyre
          ..strokeWidth = 3.4,
      )
      ..drawLine(
        const Offset(-2, -17.4),
        const Offset(2, -17.4),
        line
          ..color = _box
          ..strokeWidth = 2.6,
      );
    line
      ..color = _shirt
      ..strokeWidth = 5;
    for (final x in const [-1.0, 1.0]) {
      canvas.drawLine(Offset(8 * x, 2.4), Offset(9.6 * x, -10.6), line);
    }
    _lit(canvas, _crate, _box, under);
    _lit(canvas, _shoulders, _shirt, under);
    // The mark on the box is a capsule too.
    canvas.drawLine(
      const Offset(-3.2, 18.2),
      const Offset(3.2, 18.2),
      line
        ..color = _mark.withValues(alpha: 0.8)
        ..strokeWidth = 3,
    );
    _lit(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromCircle(center: _helmet, radius: _helmetRadius),
        const Radius.circular(_helmetRadius),
      ),
      Colors.white,
      under,
    );
    canvas
      ..drawArc(
        Rect.fromCircle(center: _helmet, radius: _helmetRadius - 1.7),
        -math.pi * 0.82,
        math.pi * 0.64,
        false,
        line
          ..color = _tyre
          ..strokeWidth = 2.6,
      )
      ..restore();
  }

  static void _lit(Canvas canvas, RRect shape, Color color, Offset light) {
    canvas
      ..drawRRect(shape, Paint()..color = color)
      ..save()
      ..clipRRect(shape)
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(shape.outerRect.inflate(1))
          ..addRRect(shape.shift(light)),
        Paint()..color = Colors.black.withValues(alpha: 0.12),
      )
      ..restore();
  }
}
