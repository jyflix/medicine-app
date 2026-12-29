import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Promo;

import '../theme/app_theme.dart';
import '../widgets/capsule.dart';
import '../widgets/motion.dart';
import '../widgets/pressable.dart';
import 'scooter.dart';
import 'spot_art.dart';

/// The pictures an admin can put on a banner, by the key stored in `Promo.art`. Shown in a
/// round window in the banner's own colours, for the picker in the banner editor. On the
/// banner itself use [PromoCard].
class PromoArt extends StatelessWidget {
  const PromoArt(this.art, {super.key, this.size = 120, required this.a, required this.b});

  /// One of [keys]. Anything else shows the capsule.
  final String art;
  final double size;

  /// The banner's main colour and its second one.
  final Color a;
  final Color b;

  static final List<String> keys = List.unmodifiable(_acts.keys);

  @override
  Widget build(BuildContext context) {
    final act = _act(art), look = _Look(a, b);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Ambient(
          rest: act.rest,
          builder: (context, seconds, _) => CustomPaint(
            size: Size.square(size),
            painter: _PromoPainter(
              act: act,
              look: look,
              seconds: seconds,
              panel: RRect.fromLTRBR(
                size * 0.04,
                size * 0.08,
                size * 0.96,
                size,
                Radius.circular(size * 0.46),
              ),
              art: Rect.fromLTWH(-size * 0.02, size * 0.05, size * 0.94, size * 0.94),
            ),
          ),
        ),
      ),
    );
  }
}

/// A banner for the home carousel, about 2.1 times as wide as it is high. The picture is
/// bigger than the card and rises above its top edge, so leave [rise] free there.
///
/// Drive [shift] with the carousel and the layers slide past each other:
///
/// ```dart
/// SizedBox(
///   height: PromoCard.heightFor(context, width, promos),
///   child: PageView.builder(
///     controller: pages,
///     itemBuilder: (context, i) => ListenableBuilder(
///       listenable: pages,
///       builder: (context, _) =>
///           PromoCard(promo: promos[i], shift: PromoCard.shiftOf(pages, i), onTap: ...),
///     ),
///   ),
/// )
/// ```
class PromoCard extends StatefulWidget {
  const PromoCard({super.key, required this.promo, required this.onTap, this.shift = 0});

  final Promo promo;
  final VoidCallback onTap;

  /// Where the card is: 0 in the middle, -1 one card to the left, 1 one to the right.
  final double shift;

  /// How far the picture stands out above the card. Included in the card's own height.
  static const double rise = 16;

  /// The height at which every one of [promos] fits on a card this wide, [rise] included.
  /// A card that is given no height takes only what it needs.
  static double heightFor(BuildContext context, double width, Iterable<Promo> promos) {
    final type = _Type.of(context, width);
    return rise + promos.fold<double>(width / 2.1, (most, p) => math.max(most, type.height(p)));
  }

  /// The [shift] of card [index] in a [PageView], safe to ask before the first layout.
  static double shiftOf(PageController pages, int index) {
    final ready = pages.hasClients && pages.position.hasContentDimensions;
    return index - (ready ? pages.page! : pages.initialPage.toDouble());
  }

  @override
  State<PromoCard> createState() => _PromoCardState();
}

class _PromoCardState extends State<PromoCard> {
  late _Look _look;

  /// Stays the same widget while only [PromoCard.shift] changes, so a swipe never lays out
  /// the words again.
  late Widget _words;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(PromoCard old) {
    super.didUpdateWidget(old);
    if (old.promo != widget.promo) _read();
  }

  void _read() {
    _look = _Look(Color(widget.promo.colorA), Color(widget.promo.colorB));
    _words = _Words(widget.promo, look: _look);
  }

  @override
  Widget build(BuildContext context) {
    final promo = widget.promo, act = _act(promo.art), at = widget.shift.clamp(-1.0, 1.0);
    final small = _Type.isLarge(MediaQuery.textScalerOf(context));
    return Padding(
      padding: const EdgeInsets.only(top: PromoCard.rise),
      child: Pressable(
        onTap: widget.onTap,
        depth: 0.98,
        label: '${promo.title}. ${promo.body} ${promo.cta}',
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: Ambient(
                  // Cards waiting at the side hold still.
                  playing: at.abs() < 0.5,
                  rest: act.rest,
                  builder: (context, seconds, _) => CustomPaint(
                    painter: _PromoPainter(
                      act: act,
                      look: _look,
                      seconds: seconds,
                      shift: at,
                      small: small,
                    ),
                  ),
                ),
              ),
            ),
            Transform.translate(offset: Offset(at * 18, 0), child: _words),
          ],
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.promo, {required this.look});

  final Promo promo;
  final _Look look;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final type = _Type.of(context, box.maxWidth);
      final titles = type.titleScaler(promo.title), bodies = type.bodyScaler(promo.body);
      return Container(
        constraints: BoxConstraints(minHeight: box.maxWidth / 2.1),
        padding: _Type.pad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: _Type.gap),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: type.evenWidth(promo.title, type.title, titles, type.titleWidth),
                    constraints: BoxConstraints(minHeight: type.titleHeight),
                    alignment: Alignment.centerLeft,
                    child: Text(
                      promo.title,
                      maxLines: _Type.titleLines,
                      overflow: TextOverflow.ellipsis,
                      textScaler: titles,
                      style: type.title.copyWith(color: look.ink),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: type.evenWidth(promo.body, type.body, bodies, type.bodyWidth),
                    child: Text(
                      promo.body,
                      maxLines: type.bodyLines,
                      overflow: TextOverflow.ellipsis,
                      textScaler: bodies,
                      style: type.body.copyWith(color: look.ink),
                    ),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: type.bodyWidth + 14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _Cta(promo.cta, type: type, look: look),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Cta extends StatelessWidget {
  const _Cta(this.label, {required this.type, required this.look});

  final String label;
  final _Type type;
  final _Look look;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(shape: const StadiumBorder(), color: look.b),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, _Type.ctaPad, 10, _Type.ctaPad),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            textScaler: type.ctaScaler,
            style: type.cta.copyWith(color: look.onB),
          ),
          const SizedBox(width: 6),
          Icon(Icons.arrow_forward_rounded, size: 17, color: look.onB),
        ],
      ),
    ),
  );
}

/// The words on a card this wide, shared by building and measuring it.
final class _Type {
  _Type.of(BuildContext context, double width)
    : scaler = MediaQuery.textScalerOf(context),
      direction = Directionality.of(context),
      title = context.text.headlineSmall!.copyWith(height: 1.15),
      body = context.text.bodySmall!.copyWith(height: 1.3),
      cta = context.text.labelLarge!.copyWith(fontSize: 14) {
    large = isLarge(scaler);
    final room = width - pad.horizontal, art = _artSize(width) * 0.7;
    titleWidth = math.max(0, room - (large ? 76 : art));
    bodyWidth = math.max(0, large ? room : room - art);
  }

  static const pad = EdgeInsets.fromLTRB(20, 14, 14, 14);
  static const gap = 10.0, ctaPad = 8.5, titleLines = 3;

  final TextScaler scaler;
  final TextDirection direction;
  final TextStyle title, body, cta;

  /// The very large words of some phones take the whole width, with the picture small in the
  /// corner. With every size in the settings of the app a card looks the same.
  static bool isLarge(TextScaler scaler) => scaler.scale(1) > 1.42;
  late final bool large;
  late final double titleWidth, bodyWidth;

  /// Keeps the words below the title clear of the picture in the corner.
  double get titleHeight => large ? 68 : 0;
  int get bodyLines => large ? 7 : 5;
  TextScaler get ctaScaler => scaler.clamp(maxScaleFactor: 1.4);

  TextScaler titleScaler(String text) =>
      _fitted(text, title, scaler.clamp(maxScaleFactor: 1.6), titleWidth);

  TextScaler bodyScaler(String text) => _fitted(text, body, scaler, bodyWidth);

  static const _least = 0.8;

  /// Letters as large as [most], until the longest word fills [width]. Words that are only a little
  /// too long for a single line give way too, so that with large letters they stay on it and clear
  /// of the picture beside them.
  TextScaler _fitted(String text, TextStyle style, TextScaler most, double width) {
    final line = width - (large ? 0 : 10);
    final whole = _lay(text, style, most, null, (words) => words.width);
    if (whole <= line) return most;
    final (needs, room) = whole * _least < line
        ? (whole, line)
        : (_lay(text, style, most, null, (words) => words.minIntrinsicWidth), width);
    if (needs < room) return most;
    // The space between the letters stays as it is.
    final gaps = (style.letterSpacing ?? 0) * text.length, size = style.fontSize!;
    return TextScaler.linear(most.scale(size) / size * (room - 1 - gaps) / (needs - gaps));
  }

  /// The narrowest [text] can be without taking another line. Its lines are then about as
  /// long as each other, and no word is left alone at the end.
  double evenWidth(String text, TextStyle style, TextScaler scaler, double width) {
    int lines(double width) => _lay(
      text,
      style,
      scaler,
      null,
      (words) => (words..layout(maxWidth: width)).computeLineMetrics().length,
    );
    final least = lines(width);
    // Never narrower than the longest word, which would then be broken in two.
    var low = _lay(text, style, scaler, null, (words) => words.minIntrinsicWidth);
    var high = width;
    while (least > 1 && high - low > 2) {
      final middle = (low + high) / 2;
      lines(middle) > least ? low = middle : high = middle;
    }
    return high;
  }

  /// What [promo] needs, without the part that rises above the card.
  double height(Promo promo) {
    double tall(String text, TextStyle style, TextScaler scaler, int lines, double width) =>
        _lay(text, style, scaler, lines, (words) => (words..layout(maxWidth: width)).height);
    final heading = tall(promo.title, title, titleScaler(promo.title), titleLines, titleWidth);
    return pad.vertical +
        math.max(titleHeight, heading) +
        4 +
        tall(promo.body, body, bodyScaler(promo.body), bodyLines, bodyWidth) +
        gap +
        math.max(17, tall(promo.cta, cta, ctaScaler, 1, double.infinity)) +
        ctaPad * 2;
  }

  T _lay<T>(
    String text,
    TextStyle style,
    TextScaler scaler,
    int? lines,
    T Function(TextPainter words) read,
  ) {
    final words = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: lines,
      ellipsis: lines == null ? null : '…',
    )..layout();
    final answer = read(words);
    words.dispose();
    return answer;
  }
}

double _artSize(double width) => math.min(width * 0.55, 230);

/// Colours for a banner, whatever two an admin has picked. Text always stays readable.
@immutable
final class _Look {
  factory _Look(Color a, Color b) {
    // Mid tones such as orange are a touch too light for white words, so they go darker.
    var back = a;
    final white = _contrast(Colors.white, a) > 2.9;
    while (white && _contrast(Colors.white, back) < 4.6) {
      back = Color.lerp(back, Colors.black, 0.03)!;
    }
    return _Look._(back, white ? Colors.white : _dark(a), b, _on(b));
  }

  const _Look._(this.a, this.ink, this.b, this.onB);

  /// The card, and the words on it.
  final Color a;
  final Color ink;

  /// The button, and the words on it.
  final Color b;
  final Color onB;

  Inks get inks => (
    a: a,
    b: b,
    paper: Colors.white,
    deep: Color.lerp(a, Colors.black, 0.66)!,
    onStage: ink,
    soft: Color.lerp(a, Colors.white, 0.14)!,
    warm: Color.lerp(a, Colors.white, 0.24)!,
    mid: Color.lerp(a, Colors.white, 0.42)!,
  );

  static Color _dark(Color of) => Color.lerp(of, Colors.black, 0.82)!;

  static Color _on(Color back) {
    final dark = _dark(back);
    return _contrast(dark, back) > _contrast(Colors.white, back) ? dark : Colors.white;
  }

  static double _contrast(Color x, Color y) {
    final (p, q) = (x.computeLuminance(), y.computeLuminance());
    return (math.max(p, q) + 0.05) / (math.min(p, q) + 0.05);
  }

  @override
  bool operator ==(Object other) => other is _Look && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);
}

/// Paints the card and its picture. What belongs to the ground stays inside the card, the
/// hero of the picture may stand out of it.
class _PromoPainter extends CustomPainter {
  const _PromoPainter({
    required this.act,
    required this.look,
    required this.seconds,
    this.shift = 0,
    this.small = false,
    this.panel,
    this.art,
  });

  final _Act act;
  final _Look look;
  final double seconds;
  final double shift;

  /// Only the hero, small in the top corner.
  final bool small;

  /// The card and the square the picture is drawn in. Fills the box when left out.
  final RRect? panel;
  final Rect? art;

  @override
  void paint(Canvas canvas, Size size) {
    final inks = look.inks;
    final card =
        panel ?? RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Corner.l));
    final side = small ? 96.0 : math.min(_artSize(size.width), size.height + PromoCard.rise);
    final box =
        art ??
        (small
            ? Rect.fromLTWH(size.width - side + 2, -PromoCard.rise, side, side)
            : Rect.fromLTWH(size.width - side - 2, -PromoCard.rise, side, side));
    canvas.drawRRect(card, Paint()..color = look.a);
    if (!small) {
      canvas
        ..save()
        ..clipRRect(card)
        ..place(box.left - shift * 26, box.top, size: box.width / 100);
      act.ground(canvas, inks, seconds);
      canvas.restore();
      canvas.restore();
    }
    canvas.place(box.left + shift * 46, box.top, size: box.width / 100);
    act.hero(canvas, inks, seconds);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PromoPainter old) =>
      act != old.act ||
      look != old.look ||
      seconds != old.seconds ||
      shift != old.shift ||
      small != old.small ||
      panel != old.panel ||
      art != old.art;
}

// ---------------------------------------------------------------------------------------
// The pictures. Words sit to the left, so each hero keeps clear of the first 26 units and
// reaches up to about 4.

/// One picture: what lies behind, the hero, and the moment to show when standing still.
typedef _Act = ({Scene ground, Scene hero, double rest});

const _acts = <String, _Act>{
  'scooter': (ground: _town, hero: _ride, rest: 0.4),
  'prescription': (ground: _stage, hero: _scan, rest: 3),
  'capsule': (ground: _stage, hero: _open, rest: 1.6),
  'vitamins': (ground: _stage, hero: _juggle, rest: 0.35),
  'device': (ground: _stage, hero: _monitor, rest: 2.6),
  'heart': (ground: _stage, hero: _beat, rest: 0.9),
};

_Act _act(String key) => _acts[key] ?? _acts['capsule']!;

final _halves = [
  for (final right in [true, false])
    (Path()..addRRect(
          RRect.fromRectAndCorners(
            right ? const Rect.fromLTRB(-0.2, -40, 80, 40) : const Rect.fromLTRB(-44, -40, 0.2, 40),
            topLeft: Radius.circular(right ? 0 : 40),
            bottomLeft: Radius.circular(right ? 0 : 40),
            topRight: Radius.circular(right ? 40 : 0),
            bottomRight: Radius.circular(right ? 40 : 0),
          ),
        ))
        .transform((Matrix4.translationValues(66, 62, 0)..rotateZ(-0.62)).storage),
];

/// The big pale capsule that lies behind most pictures. It ends before the words begin, so
/// they always stand on the plain colour.
void _stage(Canvas canvas, Inks ink, double s) => canvas
  ..fill(_halves[0], ink.warm)
  ..fill(_halves[1], ink.soft);

// scooter: it rides around a very small town.

const _hub = Offset(62, 126.5);
const _radius = 66.0;
const _spin = 0.62;

final _house = softPolygon(const [
  Offset(-6, 0),
  Offset(-6, -9),
  Offset(0, -15),
  Offset(6, -9),
  Offset(6, 0),
], 1.6);

void _town(Canvas canvas, Inks ink, double s) {
  const count = 11;
  for (final (x, y, long, slow) in const [(20.0, 20.0, 19.0, 2.2), (74.0, 32.0, 14.0, 3.1)]) {
    final at = (x - s * slow) % 130 - 18;
    // Gone before they reach the words.
    canvas.pill(at, y, at + long, y + 5, ink.soft.withValues(alpha: part(at, 22, 40)));
  }
  for (var i = 0; i < count; i++) {
    canvas
      ..pivot(_hub.dx, _hub.dy, angle: i * math.pi * 2 / count - s * _spin)
      ..place(_hub.dx, _hub.dy - _radius + 1);
    if (i % 3 == 0) {
      canvas
        ..fill(_house, ink.warm)
        ..pill(-1.8, -6.4, 1.8, 2, ink.soft);
    } else {
      final tall = i.isEven ? 15.0 : 11.0;
      canvas
        ..line(0, 0, 0, -5, ink.mid, 1.4)
        ..pill(-3.4, -tall, 3.4, -3.6, ink.warm);
    }
    canvas
      ..restore()
      ..restore();
  }
  canvas.dot(_hub.dx, _hub.dy, _radius, ink.soft);
  final road = Rect.fromCircle(center: _hub, radius: _radius - 5);
  const dashes = 30, step = math.pi * 2 / dashes;
  for (var i = 0; i < dashes; i++) {
    final from = (i * step - s * _spin) % (math.pi * 2);
    // Only the ones above the edge of the card.
    if (from < math.pi || from > math.pi * 2 - step) continue;
    canvas.stroke(Path()..addArc(road, from, step * 0.45), ink.mid, 1.6);
  }
}

void _ride(Canvas canvas, Inks ink, double s) {
  const size = 0.385;
  // The wheels touch a round road a little lower than its top.
  const reach = 54 * size;
  final ground = _hub.dy - math.sqrt(_radius * _radius - reach * reach);
  final bump = math.sin(s * 5.2) * 0.12 + math.sin(s * 8.7) * 0.08;
  canvas.place(_hub.dx, ground, size: size);
  ScooterPainter(
    look: ScooterLook(
      a: ink.b,
      b: ink.paper,
      dark: ink.deep,
      cloth: Color.lerp(ink.deep, ink.a, 0.6)!,
      pale: ink.paper,
      signal: const Color(0xFFE5584F),
      beam: ink.b,
    ),
    pose: ScooterPose(
      wheels: s * _spin * _radius / (ScooterPainter.wheelRadius * size),
      squash: bump,
      wind: 0.8,
      time: s,
    ),
  ).draw(canvas);
  canvas.restore();
}

// prescription: a camera finds the paper, reads it and is happy with it.

final _sheet = Solid.round(36, 9, 84, 77, 5, depth: 3);
final _corners = [
  for (final (x, y, dx, dy) in const [
    (29.0, 3.0, 1.0, 1.0),
    (91.0, 3.0, -1.0, 1.0),
    (29.0, 84.0, 1.0, -1.0),
    (91.0, 84.0, -1.0, -1.0),
  ])
    Path()
      ..moveTo(x, y + 14 * dy)
      ..lineTo(x, y + 8 * dy)
      ..quadraticBezierTo(x, y, x + 8 * dx, y)
      ..lineTo(x + 14 * dx, y),
];
final _tick = track(const [Offset(-4.8, 0.2), Offset(-1.4, 3.6), Offset(5, -3.4)]);

void _scan(Canvas canvas, Inks ink, double s) {
  final t = s % 4.6;
  final focus = part(t, 0.1, 0.45, Motion.travel) * (1 - part(t, 4.2, 4.6, Motion.travel));
  final zoom = 1.07 - 0.07 * focus - wobble(t - 0.45, speed: 24, fade: 8) * 0.03;
  final sweep = part(t, 0.75, 1.75, Motion.travel);
  final seen = part(t, 1.9, 2.25, Motion.pop) - part(t, 4.2, 4.45, Curves.easeIn);
  canvas
    ..pivot(60, 43, angle: 0.09)
    ..solid(_sheet, ink.paper)
    ..place(9, -5)
    ..stroke(kRxSign, ink.a, 3.8)
    ..restore();
  for (final (i, to) in const [77.0, 71.0, 75.0].indexed) {
    canvas.pill(43, 44 + i * 8, to, 47.4 + i * 8, Color.lerp(ink.paper, ink.a, 0.26)!);
  }
  canvas.restore();
  if (sweep > 0 && sweep < 1) {
    final y = 9 + 68 * sweep;
    canvas
      ..drawRect(
        Rect.fromLTRB(33, math.max(6, y - 13), 87, y),
        Paint()..color = ink.b.withValues(alpha: 0.28),
      )
      ..pill(31, y - 1.5, 89, y + 1.5, ink.b);
  }
  canvas.pivot(60, 43, sx: zoom, sy: zoom);
  for (final (i, corner) in _corners.indexed) {
    // The last one makes room for the tick.
    canvas.stroke(corner, i == 3 ? ink.b.withValues(alpha: 1 - seen.clamp(0, 1)) : ink.b, 4.6);
  }
  canvas.restore();
  if (seen > 0.01) {
    canvas
      ..place(85, 77, size: seen)
      ..dot(0, 0, 11.5, ink.b)
      ..stroke(_tick, _Look._on(ink.b), 3.6)
      ..restore();
  }
}

// capsule: it opens to show what is inside, and clicks shut.

void _open(Canvas canvas, Inks ink, double s) {
  final t = s % 4.4;
  final split =
      part(t, 0.5, 1.3, Curves.easeOutBack) * (1 - part(t, 3, 3.3, Curves.easeInQuad)) * 0.62;
  final knock = wobble(t - 3.3, speed: 24, fade: 7);
  final box = Size(math.max(30, 66 + 23 * split), math.max(30, 70 + 21 * split));
  canvas
    ..pivot(64, 46, angle: math.sin(s * 1.1) * 0.05, dy: math.sin(s * 1.5) * 1.6)
    ..translate(64 - box.width / 2, 44 - box.height / 2)
    ..scale(1 + knock * 0.05, 1 - knock * 0.05);
  CapsulePainter(
    a: ink.b,
    b: ink.paper,
    split: math.max(0, split),
    grains: math.max(0, split) * 1.4,
    angle: -math.pi / 4,
  ).paint(canvas, box);
  canvas.restore();
}

// vitamins: C, D and E jump out of the jar in turn.

final _jar = Solid.round(36, 53, 88, 94, 12, depth: 4);
final _jarNeck = Solid.round(39, 46, 85, 56, 5, depth: 2.2);
final _letters = [
  Path()..addArc(const Rect.fromLTRB(-3.6, -3.8, 4, 3.8), 0.75, math.pi * 2 - 1.5),
  Path()
    ..moveTo(-2.6, -3.7)
    ..lineTo(-0.6, -3.7)
    ..arcToPoint(const Offset(-0.6, 3.7), radius: const Radius.circular(3.7))
    ..lineTo(-2.6, 3.7)
    ..close(),
  Path()
    ..moveTo(2.4, -3.6)
    ..lineTo(-2.2, -3.6)
    ..lineTo(-2.2, 3.6)
    ..lineTo(2.4, 3.6)
    ..moveTo(-2.2, 0)
    ..lineTo(1.6, 0),
];
final _pill = Solid(Path()..addOval(const Rect.fromLTRB(-9, -9, 9, 9)), depth: 3);
final _pillShine = Path()..addArc(const Rect.fromLTRB(-6.6, -6.6, 6.6, 6.6), 3.5, 1);

void _juggle(Canvas canvas, Inks ink, double s) {
  canvas
    ..pill(30, 92.5, 94, 96, ink.mid)
    ..pill(43, 45, 81, 53, ink.deep);
  for (var i = 0; i < 3; i++) {
    final beat = s / 2.1 + i / 3, u = beat % 1;
    // It changes sides on every throw, like a juggler's ball.
    final side = beat.floor().isEven ? 1 : -1;
    final x = 62 + side * (1 - 2 * u) * 12, y = 55 - toss(u, 0, 1) * 43;
    canvas
      ..place(x, y, angle: side * (u - 0.5) * 1.3)
      ..solid(_pill, i == 1 ? ink.paper : ink.b)
      ..stroke(_letters[i], i == 1 ? ink.a : _Look._on(ink.b), 2.1)
      ..stroke(_pillShine, kShine, 1.8)
      ..restore();
  }
  canvas
    ..solid(_jar, ink.paper)
    ..solid(_jarNeck, ink.paper)
    ..drawRect(const Rect.fromLTRB(40, 56, 84, 57.8), Paint()..color = kShade)
    ..drawRect(const Rect.fromLTRB(36, 65, 88, 84), Paint()..color = ink.b)
    ..drawRect(const Rect.fromLTRB(86.4, 65, 88, 84), Paint()..color = kShade)
    ..capsule(62, 74.5, 24, 0, ink.a, ink.paper);
}

// device: the cuff fills, the numbers climb, the heart blinks.

final _unit = Solid.round(28, 33, 94, 92, 14, depth: 4);
final _cuff = Solid.round(40, 2, 82, 40, 12);
final _hose = Path()
  ..moveTo(80, 23)
  ..cubicTo(98, 22, 99, 40, 90, 48);

/// Which of the seven bars light up for each digit: top, upper left, upper right, middle,
/// lower left, lower right, bottom.
const _bars = [0x77, 0x24, 0x5D, 0x6D, 0x2E, 0x6B, 0x7B, 0x25, 0x7F, 0x6F];

/// Writes [value] with its right edge at [right], [tall] high.
void _digits(Canvas canvas, int value, double right, double top, double tall, Color color) {
  final wide = tall * 0.56, thick = tall * 0.15, half = (tall - thick) / 2;
  final paint = Paint()
    ..color = color
    ..strokeWidth = thick
    ..strokeCap = StrokeCap.round;
  var left = right - wide, rest = value;
  do {
    final bars = _bars[rest % 10];
    final l = left + thick / 2, r = left + wide - thick / 2, t = top + thick / 2;
    final inset = thick * 0.55;
    for (var i = 0; i < 7; i++) {
      if (bars & (1 << i) == 0) continue;
      final (x0, y0, x1, y1) = switch (i) {
        0 => (l + inset, t, r - inset, t),
        1 => (l, t + inset, l, t + half - inset),
        2 => (r, t + inset, r, t + half - inset),
        3 => (l + inset, t + half, r - inset, t + half),
        4 => (l, t + half + inset, l, t + half * 2 - inset),
        5 => (r, t + half + inset, r, t + half * 2 - inset),
        _ => (l + inset, t + half * 2, r - inset, t + half * 2),
      };
      canvas.drawLine(Offset(x0, y0), Offset(x1, y1), paint);
    }
    left -= wide + thick * 1.5;
    rest ~/= 10;
  } while (rest > 0);
}

void _monitor(Canvas canvas, Inks ink, double s) {
  final t = s % 5;
  final climb = part(t, 0.4, 1.9, Curves.easeInOut), off = part(t, 4.5, 4.8);
  final puff = climb * (1 - part(t, 2, 2.6)) + toss((t * 2.4) % 1, 0, 1) * 0.3 * (climb % 1);
  final pulse = t > 1.9 ? toss((t - 1.9) / 0.85 % 1, 0, 0.35) : 0.0;
  final glow = _Look._contrast(ink.b, ink.deep) > 4 ? ink.b : ink.paper;
  final lit = glow.withValues(alpha: 1 - off);
  canvas
    ..pill(26, 90.5, 96, 94, ink.mid)
    ..stroke(_hose, ink.deep, 3.4)
    ..pivot(61, 24, sx: 1 + puff * 0.05, sy: 1 + puff * 0.1)
    ..solid(_cuff, ink.b)
    ..pill(58, 2, 64, 40, ink.paper)
    ..restore()
    ..solid(_unit, ink.paper)
    ..drawRRect(
      RRect.fromLTRBR(35, 40, 87, 72, const Radius.circular(8)),
      Paint()..color = ink.deep,
    )
    ..pill(48, 77.5, 74, 86, ink.b)
    ..dot(39.5, 81.6, 2.6, ink.mid)
    ..dot(82.5, 81.6, 2.6, ink.mid);
  _digits(canvas, (118 * climb).round(), 82, 44, 14, lit);
  _digits(canvas, (76 * climb).round(), 82, 61, 8, lit.withValues(alpha: lit.a * 0.8));
  canvas
    ..place(46, 63, size: 0.2 * (1 + pulse * 0.35) * (1 - off))
    ..translate(-50, -55);
  paintHeart(canvas, glow, glow);
  canvas.restore();
}

// heart: a pulse runs through it, and it answers.

final _trace =
    (Path()..addPolygon(const [
          Offset(24, 53),
          Offset(38, 53),
          Offset(43, 45),
          Offset(50, 65),
          Offset(56, 41),
          Offset(61, 53),
          Offset(76, 53),
        ], false))
        .computeMetrics()
        .first;

void _beat(Canvas canvas, Inks ink, double s) {
  const every = 1.7;
  final t = s % every;
  final beat = wobble(t - 0.55, speed: 15, fade: 8);
  final float = math.sin(s * 1.3) * 1.6;
  canvas
    ..pill(44 + float, 84, 82 - float, 87.4, ink.mid)
    ..pivot(
      50,
      55,
      dx: 13,
      dy: float - 25,
      sx: 1.13 * (1 + beat * 0.09),
      sy: 1.13 * (1 + beat * 0.09),
    );
  paintHeart(canvas, ink.b, ink.paper);
  final head = part(t, 0.1, 0.95, Curves.easeInOut), tail = part(t, 0.75, every, Curves.easeInOut);
  if (head > tail) {
    canvas.stroke(_trace.extractPath(_trace.length * tail, _trace.length * head), ink.a, 4.2);
  }
  canvas.restore();
}
