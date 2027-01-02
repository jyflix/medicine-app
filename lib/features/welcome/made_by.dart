import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/edition.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';

/// Whether the app opens with [MadeBy]: at every start of the demo.
///
/// An app for a store or for a pharmacy never does, also while it shows its demo. The stores take
/// no demos, and at a pharmacy its own name comes first.
final saysWhoMadeItProvider = Provider<bool>((ref) {
  final edition = ref.watch(editionProvider);
  return !edition.forStore && edition.server.isEmpty && ref.watch(backendProvider).isDemo;
});

/// Stands in front of the demo until somebody opens it, and says who made it.
///
/// The scooter of the app rides through a town in the colours of [YouCric], by day in the light
/// theme and by night in the dark one. "Open the demo" sends it off, and it pulls the app in behind
/// it. Nothing of [child] is built before that, so that no page rings, asks or opens the keyboard
/// out of sight.
class MadeBy extends StatefulWidget {
  const MadeBy({super.key, required this.onOpen, required this.child});

  /// Called once, when somebody opens the demo.
  final VoidCallback onOpen;

  /// The app.
  final Widget child;

  @override
  State<MadeBy> createState() => _MadeByState();
}

class _MadeByState extends State<MadeBy> with SingleTickerProviderStateMixin {
  late final _away = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
    // Whoever wants less motion still needs the moment in which a second tap does nothing.
    animationBehavior: AnimationBehavior.preserve,
  );

  /// Slow to pull away and soft to arrive, for the scooter and for the app behind it.
  late final _pull = CurvedAnimation(parent: _away, curve: const Cubic(0.5, 0, 0.25, 1));
  var _opened = false, _arrived = false, _ready = false;

  @override
  void dispose() {
    _pull.dispose();
    _away.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_opened) return;
    Haptics.snap();
    Toast.clear();
    widget.onOpen();
    final still = Motion.reduced(context);
    setState(() {
      _opened = true;
      _arrived = still;
    });
    // Building the app takes a moment. Nothing moves off before it is there, or it would stumble.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _away.animateTo(1, duration: still ? const Duration(milliseconds: 400) : null);
    if (mounted) setState(() => _arrived = _ready = true);
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    // A quick second tap would land on whatever the app brings along.
    absorbing: _opened && !_ready,
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (!_arrived)
          ExcludeSemantics(
            excluding: _opened,
            // A page of its own for screen readers, which start to read at its name.
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              // Messages need something to lie on, and the one of the app is not there yet.
              child: Overlay.wrap(
                child: _Page(away: _pull, onOpen: _open),
              ),
            ),
          ),
        if (_opened)
          AnimatedBuilder(
            key: const ValueKey('app'),
            animation: _pull,
            builder: (context, app) => FractionalTranslation(
              translation: Offset(_arrived ? 0 : _pull.value - 1, 0),
              child: app,
            ),
            child: RepaintBoundary(child: widget.child),
          ),
      ],
    ),
  );
}

/// The page itself. [away] is how far the scooter has gone with the app in tow.
class _Page extends StatefulWidget {
  const _Page({required this.away, required this.onOpen});

  final Animation<double> away;
  final VoidCallback onOpen;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  /// The doors of the opening are on their way apart by then, see `Boot`.
  static const _start = 0.45;

  /// When the letters of the logo begin to come.
  static const _letters = _start + 0.25;

  /// When everything has come to rest, for whoever wants less movement.
  static const _rest = _letters + YouCricLogo.arrived;

  static const _rise = Cubic(0.2, 0.7, 0.4, 1);

  /// It comes in a little faster than it goes on.
  final _ride = Ride(1.8);
  Street? _street;
  bool? _night;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final night = Theme.of(context).brightness == Brightness.dark;
    if (night == _night) return;
    _night = night;
    _street?.dispose();
    _street = Street(night ? YouCric.nightTown : YouCric.dayTown);
  }

  @override
  void dispose() {
    _street?.dispose();
    super.dispose();
  }

  /// 0 before [from] and 1 once [length] seconds have gone by since.
  static double _come(double seconds, double from, double length) =>
      _rise.transform(((seconds - from) / length).clamp(0, 1));

  @override
  Widget build(BuildContext context) {
    final night = _night!, still = Motion.reduced(context);
    final ink = night ? Colors.white : YouCric.ink;
    final letters = MediaQuery.textScalerOf(context), edges = MediaQuery.paddingOf(context);
    return PhoneBars(
      below: _street!.colors.road,
      child: LayoutBuilder(
        builder: (context, box) {
          final plan = _Plan(box.biggest, edges, letters);
          final controls = [
            Positioned.fromRect(
              rect: plan.button,
              child: _OpenButton(night: night, grown: plan.grown, onTap: widget.onOpen),
            ),
            Positioned(
              top: plan.site.top,
              right: plan.site.right,
              height: plan.site.height,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: plan.site.most),
                child: _Site(grown: plan.grown),
              ),
            ),
          ];
          return Ambient(
            builder: (context, seconds, _) {
              final now = still ? _rest : seconds;
              final away = widget.away.value;
              still ? _ride.settle(speed: 1) : _ride.advance(now, speed: away > 0 ? 2.2 : 1);
              // From out of sight on the left to its place, and out of sight on the right.
              final coming = 1 - _come(now, _start + 0.05, 1.3);
              final ahead = away * plan.toLeave - coming * plan.toCome;
              return CustomPaint(
                painter: _TownPainter(
                  plan: plan,
                  street: _street!,
                  look: night ? YouCric.nightScooter : YouCric.dayScooter,
                  pose: _ride.pose(now, ahead: ahead / plan.scale),
                  seconds: now,
                  travel: _ride.travel,
                  ahead: ahead,
                  lift: _lift(away),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: plan.words.dx,
                      top: plan.words.dy,
                      child: _Words(
                        size: plan.size,
                        title: plan.title,
                        shown: _come(now, _start, 0.6),
                        seconds: math.max(0, now - _letters),
                        ink: ink,
                        eyes: night ? YouCric.yellow : YouCric.red,
                      ),
                    ),
                    ...controls,
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// How far the front wheel is off the road while the scooter pulls away, 0 to 1.
  static double _lift(double away) => away <= 0 || away >= 1 ? 0 : math.sin(math.pi * away);
}

/// Where everything goes on a screen of a certain size. Held upright, the words are above the
/// picture. On a wide screen they are beside it. All sizes are in pixels.
final class _Plan {
  factory _Plan(Size screen, EdgeInsets edges, TextScaler scaler) =>
      screen.width > screen.height * 1.1
      ? _Plan._wide(screen, edges, scaler)
      : _Plan._tall(screen, edges, scaler);

  factory _Plan._tall(Size screen, EdgeInsets edges, TextScaler scaler) {
    final side = _sideOf(screen), words = _Measure(scaler);
    final room = screen.width - edges.horizontal - 2 * side;
    final fits = math.min(room / _logo, _most), buttons = words.buttons(fits);
    final top = math.max(edges.top, 8) + 6.0, start = top + buttons.site + 26 * fits;
    final bottom = screen.height - math.max(edges.bottom + 16, 24) - buttons.open;
    // The words leave enough for a small scooter. The rest is for a larger one.
    final free = bottom - start;
    final beside = (free - _stand * _least) / words.height;
    final hasTown = beside >= 0.55;
    final size = math.max(_tiny, math.min(fits, hasTown ? beside : (free - 24) / words.height));
    final scale = math.min(screen.width / _across, (free - words.height * size) / _stand);
    final road = bottom - 53.5 * scale;
    return _Plan._(
      size: size,
      title: words.title,
      words: Offset(edges.left + side, start),
      button: Rect.fromLTWH(edges.left + side, bottom, _logo * fits, buttons.open),
      site: (
        top: top,
        right: edges.right + 16,
        height: buttons.site,
        most: screen.width - edges.horizontal - 32,
      ),
      grown: buttons.grown,
      picture: hasTown ? Offset.zero & screen : null,
      sky: Rect.fromLTRB(0, start + words.height * size + 8, screen.width, road - _roofs * scale),
      scale: scale,
      scooter: Offset(screen.width * 0.42, road),
    );
  }

  factory _Plan._wide(Size screen, EdgeInsets edges, TextScaler scaler) {
    final Size(:width, :height) = screen;
    final side = _sideOf(screen), words = _Measure(scaler);
    final left = edges.left + side, fits = math.min((width / 2 - left - 24) / _logo, _most);
    final buttons = words.buttons(fits);
    final top = math.max(edges.top, 16) + 8.0;
    final free = height - math.max(edges.bottom, 16) - 8 - top;
    // The words with the button below them, all in the middle of the left half.
    final tall = words.height + 28;
    final size = math.max(_tiny, math.min(fits, (free - buttons.open) / tall));
    final start = top + (free - tall * size - buttons.open) / 2;
    final picture = Rect.fromLTRB(width / 2, 0, width, height);
    final siteTop = math.max(edges.top, 8) + 6.0, under = siteTop + buttons.site;
    final scale = [
      picture.width / _across,
      (height - edges.bottom - under) / 222,
      2.4,
    ].reduce(math.min);
    final road = height - edges.bottom - 40 * scale;
    return _Plan._(
      size: size,
      title: words.title,
      words: Offset(left, start),
      button: Rect.fromLTWH(left, start + tall * size, _logo * size, buttons.open),
      site: (
        top: siteTop,
        right: edges.right + 16,
        height: buttons.site,
        // It stays in its half, and out of the words.
        most: width / 2 - edges.right - 24,
      ),
      grown: buttons.grown,
      picture: scale < _least ? null : picture,
      sky: Rect.fromLTRB(picture.left, under, width, road - _roofs * scale),
      scale: scale,
      scooter: Offset(picture.center.dx, road),
    );
  }

  const _Plan._({
    required this.size,
    required this.title,
    required this.words,
    required this.button,
    required this.site,
    required this.grown,
    required this.picture,
    required this.sky,
    required this.scale,
    required this.scooter,
  });

  /// On a phone of the usual width, how wide the logo is and how much is between it and the title.
  static const _logo = 342.0, _gap = 22.0;

  /// How much larger the words get on a tablet, and how small in a window that hardly has room.
  static const _most = 1.75, _tiny = 0.2;

  /// In units of the scooter: how much of the street the screen shows across, and how much room the
  /// rider, the road and a little air need between the words and the button.
  static const _across = 300.0, _stand = 241.0;

  /// How high the first roofs are above the road, in the same units.
  static const _roofs = 60.0;

  /// The smallest scooter that is still worth looking at.
  static const _least = 0.5;

  static double _sideOf(Size screen) => screen.width < 600 ? 24 : 48;

  /// Of the words and the logo, as a share of the usual.
  final double size;

  /// Of the letters of the title, before [size].
  final double title;

  /// The upper left corner of the words.
  final Offset words;
  final Rect button;

  /// The button for the website, and how wide it may be at most.
  final ({double top, double right, double height, double most}) site;

  /// How much larger than usual the letters on the buttons are, for a tablet.
  final double grown;

  /// The street, and the part of its sky that is free. There is none on a screen that only has room
  /// for the words, such as the half of a phone.
  final Rect? picture;
  final Rect sky;

  /// Pixels for each unit of the scooter, and where it stands on the road.
  final double scale;
  final Offset scooter;

  /// How far it is to its place from out of sight on the left, and from there out of sight on the
  /// right.
  double get toCome => scooter.dx - (picture?.left ?? 0) + 90 * scale;
  double get toLeave => (picture?.right ?? 0) - scooter.dx + 110 * scale;
}

/// How much room the words and the buttons need with the text size of the reader.
final class _Measure {
  _Measure(this.scaler)
    // The title is large already, and "This is a demo" has to stay on one line.
    : title = 48 * (scaler.scale(48) / 48).clamp(0.9, 1.15);

  final TextScaler scaler;

  /// Size of the letters in the title.
  final double title;

  /// Of the title, the logo and what is between them.
  double get height => 2 * _Words.line * title + _Plan._gap + YouCricLogo.heightFor(_Plan._logo);

  /// The buttons next to words of this [size].
  ({double site, double open, double grown}) buttons(double size) {
    final grown = size.clamp(1.0, 1.35);
    return (
      site: math.max(48.0, scaler.scale(_Site.letters * grown) * 1.25 + 24),
      open: math.max(56.0 * grown, scaler.scale(_OpenButton.letters * grown) * 1.3 + 24),
      grown: grown,
    );
  }
}

/// The town, the road and the scooter on it.
class _TownPainter extends CustomPainter {
  const _TownPainter({
    required this.plan,
    required this.street,
    required this.look,
    required this.pose,
    required this.seconds,
    required this.travel,
    required this.ahead,
    required this.lift,
  });

  final _Plan plan;
  final Street street;
  final ScooterLook look;
  final ScooterPose pose;
  final double seconds, travel;

  /// Pixels from its place.
  final double ahead;

  /// How far it is on its back wheel, 0 to 1.
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final _Plan(:picture, :sky, :scale, :scooter) = plan;
    canvas.drawRect(Offset.zero & size, Paint()..color = street.colors.skyTop);
    if (picture == null) return;
    // In a low sky the birds would fly around the helmet, and the sun would stand on a roof.
    final roomy = sky.height > 130 * scale;
    Rect inUnits(Rect box) => Rect.fromLTRB(
      (box.left - scooter.dx) / scale,
      (box.top - scooter.dy) / scale,
      (box.right - scooter.dx) / scale,
      (box.bottom - scooter.dy) / scale,
    );
    canvas
      ..save()
      ..clipRect(picture)
      ..translate(scooter.dx, scooter.dy)
      ..scale(scale);
    street.paint(
      canvas,
      inUnits(picture),
      travel: travel,
      time: seconds,
      sky: inUnits(sky),
      sun: Offset(0.82, roomy ? 0.38 : 0.2),
      birds: roomy ? 1 : 0,
    );
    canvas
      ..translate(ahead / scale + ScooterPainter.rear.dx, 0)
      ..rotate(-0.157 * lift)
      ..translate(-ScooterPainter.rear.dx, 0);
    ScooterPainter(look: look, pose: pose, light: street.colors.night).draw(canvas);
    canvas.restore();
    if (picture.left > 0) _soften(canvas, picture);
  }

  /// The street comes out of the plain half of a wide screen without an edge, and so does the
  /// scooter. At its place all of it is to be seen.
  void _soften(Canvas canvas, Rect picture) {
    final plain = street.colors.skyTop;
    final edge = Rect.fromLTRB(
      // A whole pixel, or a thin line of the street would shine through on the left of it.
      picture.left.floorToDouble(),
      picture.top,
      plan.scooter.dx - 106 * plan.scale,
      picture.bottom,
    );
    canvas.drawRect(
      edge,
      Paint()
        ..shader = LinearGradient(colors: [plain, plain.withValues(alpha: 0)]).createShader(edge),
    );
  }

  @override
  bool shouldRepaint(_TownPainter old) =>
      plan != old.plan ||
      street != old.street ||
      look != old.look ||
      pose != old.pose ||
      seconds != old.seconds ||
      travel != old.travel ||
      ahead != old.ahead ||
      lift != old.lift;
}

/// "This is a demo made by youcric.in", with the logo in the place of the address.
class _Words extends StatelessWidget {
  const _Words({
    required this.size,
    required this.title,
    required this.shown,
    required this.seconds,
    required this.ink,
    required this.eyes,
  });

  /// See [_Plan].
  final double size, title;

  /// Height of a line, in letters.
  static const line = 1.1;

  /// How much of the title is there, 0 to 1. It rises to its place.
  final double shown;

  /// How long the logo has been there.
  final double seconds;
  final Color ink, eyes;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    namesRoute: true,
    header: true,
    label: 'This is a demo made by ${YouCric.site}',
    excludeSemantics: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Opacity(
          opacity: shown,
          child: Transform.translate(
            offset: Offset(0, 24 * (1 - shown)),
            child: Text(
              'This is a demo\nmade by',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: YouCric.font,
                fontWeight: FontWeight.w700,
                fontSize: title * size,
                height: line,
                leadingDistribution: TextLeadingDistribution.even,
                letterSpacing: -0.02 * title * size,
                color: ink,
              ),
            ),
          ),
        ),
        SizedBox(height: _Plan._gap * size),
        YouCricLogo(width: _Plan._logo * size, seconds: seconds, letters: ink, eyes: eyes),
      ],
    ),
  );
}

/// Opens the demo.
class _OpenButton extends StatelessWidget {
  const _OpenButton({required this.night, required this.grown, required this.onTap});

  final bool night;
  final double grown;
  final VoidCallback onTap;

  static const letters = 18.0;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    haptic: false,
    shape: const StadiumBorder(),
    ring: night ? YouCric.ink : YouCric.yellow,
    child: _Pill(
      color: night ? YouCric.yellow : YouCric.ink,
      child: Text(
        'Open the demo',
        style: TextStyle(
          fontFamily: YouCric.font,
          fontWeight: FontWeight.w600,
          fontSize: letters * grown,
          height: 1.3,
          leadingDistribution: TextLeadingDistribution.even,
          color: night ? YouCric.ink : Colors.white,
        ),
      ),
    ),
  );
}

/// Leads to the website, in the browser of the phone.
class _Site extends StatelessWidget {
  const _Site({required this.grown});

  final double grown;

  static const letters = 16.0;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => Launch.web(context, YouCric.site, outside: true).ignore(),
    shape: const StadiumBorder(),
    ring: YouCric.ink,
    label: YouCric.site,
    hint: 'Opens the website',
    child: _Pill(
      color: Colors.white,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            YouCric.site,
            style: TextStyle(
              fontFamily: YouCric.font,
              fontWeight: FontWeight.w600,
              fontSize: letters * grown,
              height: 1.25,
              leadingDistribution: TextLeadingDistribution.even,
              color: YouCric.ink,
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            Icons.arrow_outward_rounded,
            size: MediaQuery.textScalerOf(context).scale(18 * grown),
            color: YouCric.ink,
          ),
        ],
      ),
    ),
  );
}

/// A flat button with round ends. What is on it gets smaller before it runs over them.
class _Pill extends StatelessWidget {
  const _Pill({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Center(
        widthFactor: 1,
        child: FittedBox(fit: BoxFit.scaleDown, child: child),
      ),
    ),
  );
}
