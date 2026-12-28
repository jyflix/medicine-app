import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../art/prescription_art.dart';
import '../backend/backend.dart';
import '../services/haptics.dart';
import '../state/reads.dart';
import '../theme/app_theme.dart';
import 'empty.dart';
import 'motion.dart';
import 'page.dart';
import 'phone_bars.dart';
import 'skeleton.dart';

/// A photo by the id that `Photos.pick` gave: a prescription, a product, a picture in a chat.
///
/// Fills the space it gets, or [width] by [height], and takes an upright 3:4 shape when it
/// may choose. A quiet box waits in its place while it loads, and a photo that is gone says
/// so. Wrap it in a Pressable that opens [PhotoViewer] to let people look closer: the photo
/// grows out of its place, and goes back there.
class StoredPhoto extends ConsumerStatefulWidget {
  const StoredPhoto(
    this.id, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.label = 'Photo',
    this.radius = Corner.s,
  });

  final String id;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// Read aloud. Say what it is a photo of.
  final String label;

  /// Of the corners. Zero for a photo that runs edge to edge.
  final double radius;

  @override
  ConsumerState<StoredPhoto> createState() => _StoredPhotoState();
}

class _StoredPhotoState extends ConsumerState<StoredPhoto> {
  /// Every photo there is right now, so the viewer can find out where one belongs.
  static final _all = <_StoredPhotoState>{};

  /// The viewer has it. Its place stays empty until it is back.
  final _away = ValueNotifier(false);

  /// What is painted, for the viewer to start from without waiting.
  ImageProvider? _image;

  @override
  void initState() {
    super.initState();
    _all.add(this);
  }

  @override
  void activate() {
    super.activate();
    _all.add(this);
  }

  @override
  void deactivate() {
    _all.remove(this);
    super.deactivate();
  }

  @override
  void dispose() {
    _away.dispose();
    super.dispose();
  }

  /// The photo on [route] with this [id], if there is one that can be seen.
  static _StoredPhotoState? find(String id, ModalRoute<Object?>? route, RenderBox screen) => _all
      .where((p) => p.widget.id == id && ModalRoute.of(p.context) == route)
      .where((p) => p.place(screen) != null)
      .lastOrNull;

  /// Its box on the [screen]. Null when it is out of sight.
  Rect? place(RenderBox screen) {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return null;
    final rect = MatrixUtils.transformRect(box.getTransformTo(screen), Offset.zero & box.size);
    final seen = rect.intersect(Offset.zero & screen.size);
    return seen.width > rect.width * 0.3 && seen.height > rect.height * 0.3 ? rect : null;
  }

  @override
  Widget build(BuildContext context) {
    final photo = SamplePrescription.standsFor(widget.id)
        ? null
        : ref.watch(_photoProvider(widget.id));
    final gone = photo != null && photo.value == null && !photo.isLoading;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: AspectRatio(
        aspectRatio: _upright,
        child: Semantics(
          image: true,
          label: gone ? '${widget.label}, not available' : widget.label,
          excludeSemantics: true,
          child: ValueListenableBuilder(
            valueListenable: _away,
            builder: (context, away, child) => Opacity(opacity: away ? 0 : 1, child: child),
            child: switch (photo) {
              null => _shaped(_upright, SamplePrescription(widget.id)),
              AsyncValue(value: final photo?) => _shaped(photo.aspect, _picture(photo)),
              AsyncValue(isLoading: true) => Skeleton(radius: widget.radius),
              _ => ClipRRect(borderRadius: _corners, child: const _Gone()),
            },
          ),
        ),
      ),
    );
  }

  BorderRadius get _corners => BorderRadius.circular(widget.radius);

  /// A photo that is shown whole has its own corners, not those of the space around it.
  Widget _shaped(double aspect, Widget photo) {
    final shape = ClipRRect(borderRadius: _corners, child: photo);
    return widget.fit == BoxFit.contain
        ? Center(
            child: AspectRatio(aspectRatio: aspect, child: shape),
          )
        : shape;
  }

  Widget _picture(_Photo photo) => LayoutBuilder(
    builder: (context, room) {
      // Decodes no more than what fits here, so a long list of thumbnails stays light.
      final wide = math.max(room.maxWidth, room.maxHeight * photo.aspect);
      final pixels = (wide * MediaQuery.devicePixelRatioOf(context) / 64).ceil() * 64;
      final image = _image = ResizeImage(MemoryImage(photo.bytes), width: pixels);
      return Image(
        image: image,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const _Gone(),
        frameBuilder: (context, child, frame, atOnce) => atOnce
            ? child
            : Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: context.pal.sunken),
                  if (frame == null) const Skeleton(radius: 0),
                  AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: Motion.quick,
                    child: child,
                  ),
                ],
              ),
      );
    },
  );
}

/// The shape of a photo held upright.
const _upright = 3 / 4;

/// Stands in the place of a photo that is gone.
class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return ColoredBox(
      color: pal.sunken,
      child: LayoutBuilder(
        builder: (context, room) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.image_not_supported_rounded,
              size: (room.biggest.shortestSide * 0.36).clamp(16, 30),
              color: pal.muted,
            ),
            if (room.maxWidth >= 92 * scale && room.maxHeight >= 44 + 44 * scale)
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.s, 6, Gap.s, 0),
                child: Text(
                  'Photo not available',
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Loading ─────────────────────────────────────────────────────────────────

/// A photo in memory, with the shape it has the right way up.
typedef _Photo = ({Uint8List bytes, double aspect});

/// Photos by id. Null when one is gone or cannot be reached, until the connection is back.
final _photoProvider = FutureProvider.autoDispose.family<_Photo?, String>((ref, id) async {
  // What one person looked at is dropped before the next one signs in.
  ref.watch(sessionProvider.select((s) => s?.userId));
  final shelf = ref.watch(_shelfProvider);
  var here = false;
  ref.listen(linkProvider, (_, link) {
    if (!here && link == Link.online) ref.invalidateSelf();
  });
  final bytes = await ref.watch(backendProvider).photo(id);
  final aspect = bytes == null ? null : await _shapeOf(bytes);
  if (bytes == null || aspect == null || !ref.mounted) return null;
  here = true;
  shelf.keep(ref.keepAlive());
  return (bytes: bytes, aspect: aspect);
}, retry: (_, _) => null);

Future<double?> _shapeOf(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final image = await ui.ImageDescriptor.encoded(buffer);
    final aspect = image.width / image.height;
    image.dispose();
    buffer.dispose();
    return aspect;
  } on Exception {
    return null; // Not a picture after all.
  }
}

/// Keeps the photos loaded last, so going back to a screen shows them at once.
final class _Shelf {
  final _links = Queue<KeepAliveLink>();

  void keep(KeepAliveLink link) {
    _links.addLast(link);
    if (_links.length > 24) _links.removeFirst().close();
  }
}

final _shelfProvider = Provider((ref) => _Shelf());

// ── Looking closer ──────────────────────────────────────────────────────────

/// Photos on the whole screen, one at a time: pinch or double-tap to zoom, swipe to the
/// next, drag up or down to close.
///
/// ```dart
/// Pressable(
///   onTap: () => PhotoViewer.open(context, rx.photos, i),
///   child: StoredPhoto(rx.photos[i], label: 'Page ${i + 1}'),
/// )
/// ```
abstract final class PhotoViewer {
  /// Shows [ids], starting with the one at [initial]. Completes when it is closed.
  static Future<void> open(BuildContext context, List<String> ids, [int initial = 0]) =>
      _show(context, ids, initial, null);

  /// The same for a page that somebody has to read: it can be turned the right way round, and
  /// [beside] stays at the lower edge to compare it with. Empty words leave only the button.
  static Future<void> read(
    BuildContext context,
    List<String> ids,
    int initial, {
    required String beside,
  }) => _show(context, ids, initial, beside);

  static Future<void> _show(BuildContext context, List<String> ids, int initial, String? beside) {
    if (ids.isEmpty) return Future.value();
    return Navigator.of(context, rootNavigator: true).push(
      _ViewerRoute(
        ids: ids,
        initial: initial.clamp(0, ids.length - 1),
        behind: ModalRoute.of(context),
        beside: beside,
      ),
    );
  }
}

class _ViewerRoute extends PageRoute<void> {
  _ViewerRoute({
    required this.ids,
    required this.initial,
    required this.behind,
    required this.beside,
  });

  final List<String> ids;
  final int initial;

  /// The route the photos were opened from, and grow out of.
  final ModalRoute<Object?>? behind;

  /// What to compare them with. Null for photos that nobody has to read.
  final String? beside;

  @override
  bool get opaque => false;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  /// The screen behind holds still, so the photo can find its place again.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _Viewer(route: this, open: animation);
}

class _Viewer extends ConsumerStatefulWidget {
  const _Viewer({required this.route, required this.open});

  final _ViewerRoute route;

  /// 0 in its place on the screen behind, 1 on the whole screen.
  final Animation<double> open;

  @override
  ConsumerState<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends ConsumerState<_Viewer> with SingleTickerProviderStateMixin {
  /// Letting go this far from the middle closes the viewer.
  static const _far = 96.0;

  /// Between two photos.
  static const _gutter = 16.0;

  late final _pages = PageController(initialPage: widget.route.initial);
  late int _page = widget.route.initial;
  late final _look = buildTheme(ref.read(roleProvider) ?? Role.customer, Brightness.dark);

  /// How far a finger has pulled the photo away from the middle.
  final _pull = ValueNotifier(Offset.zero);
  Offset _grip = Offset.zero, _letGo = Offset.zero;
  late final AnimationController _spring = AnimationController.unbounded(vsync: this)
    ..addListener(() => _pull.value = _letGo * _spring.value);
  bool _past = false;

  /// The photo on the screen behind that this one grew out of, or will go back to.
  _StoredPhotoState? _home;
  bool _zoomed = false;
  int _fingers = 0;

  /// Quarter turns of each photo, by its place.
  final _turns = <int, int>{};
  bool get _turned => (_turns[_page] ?? 0) % 4 != 0;

  List<String> get _ids => widget.route.ids;
  RenderBox? get _screen => widget.route.navigator?.context.findRenderObject() as RenderBox?;

  @override
  void initState() {
    super.initState();
    _home = _findHome();
    widget.open.addStatusListener(_moved);
    WidgetsBinding.instance.addPostFrameCallback((_) => _borrow());
  }

  @override
  void dispose() {
    widget.open.removeStatusListener(_moved);
    // Taken off the screen without closing. The photo behind must not stay hidden.
    final home = _home;
    if (home != null) WidgetsBinding.instance.addPostFrameCallback((_) => _giveBack(home));
    _pages.dispose();
    _spring.dispose();
    _pull.dispose();
    super.dispose();
  }

  _StoredPhotoState? _findHome() {
    final screen = _screen;
    return screen == null ? null : _StoredPhotoState.find(_ids[_page], widget.route.behind, screen);
  }

  void _moved(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.reverse when _zoomed || _turned:
        // From inside a photo there is no clean way back to its place, nor from one that lies
        // on its side. It fades instead.
        _giveBack(_home);
        _home = null;
      case AnimationStatus.reverse:
        _borrow(); // The screen behind may have changed in the meantime.
      case AnimationStatus.dismissed:
        _giveBack(_home);
        _home = null;
      case AnimationStatus.forward || AnimationStatus.completed:
    }
  }

  /// Empties the place of the photo that is shown here.
  void _borrow() {
    if (!mounted) return;
    final home = _findHome();
    if (home != _home) _giveBack(_home);
    _home = home;
    if (!Motion.reduced(context)) home?._away.value = true;
  }

  static void _giveBack(_StoredPhotoState? home) {
    if (home != null && home.mounted) home._away.value = false;
  }

  void _close() {
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
  }

  void _turn() {
    Haptics.snap();
    setState(() => _turns.update(_page, (n) => n + 1, ifAbsent: () => 1));
  }

  void _drag(DragUpdateDetails d) {
    _pull.value = d.globalPosition - _grip;
    final past = _pull.value.dy.abs() > _far;
    if (past == _past) return;
    _past = past;
    past ? Haptics.snap() : Haptics.tick();
  }

  void _drop(double speed) {
    final thrown = speed.abs() > 700 && speed.sign == _pull.value.dy.sign;
    _past || thrown ? _close() : _settle(speed);
    _past = false;
  }

  /// Back to the middle, starting with the [speed] of the finger.
  void _settle([double speed = 0]) {
    _letGo = _pull.value;
    if (Motion.reduced(context) || _letGo.dy == 0) {
      _pull.value = Offset.zero;
      return;
    }
    final push = (speed / _letGo.dy).clamp(-20.0, 20.0);
    _spring.animateWith(SpringSimulation(Motion.snappy, 1, 0, push, snapToEnd: true));
  }

  void _touch(int change) {
    setState(() => _fingers += change);
    // A second finger means zooming, so the first one no longer drags.
    if (_fingers > 1 && _pull.value != Offset.zero) {
      _past = false;
      _settle();
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _ids.length;
    final aspect = SamplePrescription.standsFor(_ids[_page])
        ? _upright
        : ref.watch(_photoProvider(_ids[_page])).value?.aspect;
    final still = _zoomed || _fingers > 1;

    final pages = Listener(
      onPointerDown: (_) => _touch(1),
      onPointerUp: (_) => _touch(-1),
      onPointerCancel: (_) => _touch(-1),
      child: GestureDetector(
        excludeFromSemantics: true,
        onVerticalDragStart: still
            ? null
            : (d) {
                _spring.stop();
                _grip = d.globalPosition - _pull.value;
              },
        onVerticalDragUpdate: still ? null : _drag,
        onVerticalDragEnd: still ? null : (d) => _drop(d.primaryVelocity ?? 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              left: -_gutter / 2,
              right: -_gutter / 2,
              child: PageView.builder(
                controller: _pages,
                itemCount: count,
                allowImplicitScrolling: true, // The neighbours are ready before a swipe.
                physics: still ? const NeverScrollableScrollPhysics() : null,
                onPageChanged: (i) {
                  Haptics.tick();
                  setState(() => _page = i);
                  WidgetsBinding.instance.addPostFrameCallback((_) => _borrow());
                },
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _gutter / 2),
                  child: Semantics(
                    container: true,
                    label: count == 1 ? 'Photo' : 'Photo ${i + 1} of $count',
                    child: _Page(
                      id: _ids[i],
                      preview: i == widget.route.initial ? _home?._image : null,
                      turns: _turns[i] ?? 0,
                      onZoom: (zoomed) => setState(() => _zoomed = zoomed),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Theme(
      data: _look,
      child: PhoneBars(
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: 'Photo viewer',
            child: AnimatedBuilder(
              animation: Listenable.merge([widget.open, _pull]),
              builder: (context, pages) => _scene(context, aspect, pages!),
              child: pages,
            ),
          ),
        ),
      ),
    );
  }

  /// Everything as it is on the way between the screen behind and here.
  Widget _scene(BuildContext context, double? aspect, Widget pages) {
    final size = MediaQuery.sizeOf(context);
    final middle = size.center(Offset.zero);
    final leaving = switch (widget.open.status) {
      AnimationStatus.reverse || AnimationStatus.dismissed => true,
      AnimationStatus.forward || AnimationStatus.completed => false,
    };
    // Quick to start both ways, because the hand let go a moment ago.
    final t = leaving
        ? 1 - Motion.out.transform(1 - widget.open.value)
        : Motion.out.transform(widget.open.value);
    final pull = _pull.value;
    final pulled = (pull.dy.abs() / size.height * 2.2).clamp(0.0, 1.0);
    final held = 1 - pulled * 0.28;

    final screen = _screen;
    final home = t == 1 || aspect == null || screen == null || Motion.reduced(context)
        ? null
        : _home?.place(screen);
    Rect? window;
    var centre = middle + pull, scale = held;
    if (home != null) {
      // The window opens from the thumbnail to the whole photo, and the photo always covers
      // it, so nothing is stretched on the way.
      final photo = _fit(aspect!, size);
      final from = _home!.widget.fit == BoxFit.cover
          ? home
          : Alignment.center.inscribe(_fit(aspect, home.size), home);
      final to = Rect.fromCenter(
        center: centre,
        width: photo.width * held,
        height: photo.height * held,
      );
      window = Rect.lerp(from, to, t)!;
      centre = window.center;
      scale = math.max(window.width / photo.width, window.height / photo.height);
    } else if (t < 1) {
      if (!Motion.reduced(context)) scale *= ui.lerpDouble(0.92, 1, t)!;
      if (leaving) centre += pull * (1 - t);
    }

    // What lies over the photo comes last, and leaves as soon as somebody pulls.
    final around = (t * 2 - 1).clamp(0.0, 1.0) * (1 - pull.dy.abs() / 60).clamp(0.0, 1.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: context.pal.bg.withValues(alpha: t * (1 - pulled * 0.9))),
        Opacity(
          opacity: home == null ? t : 1,
          child: ClipRRect(
            clipper: window == null
                ? null
                : _Window(
                    RRect.fromRectAndRadius(
                      window,
                      Radius.circular(_home!.widget.radius * (1 - t)),
                    ),
                  ),
            clipBehavior: window == null ? Clip.none : Clip.antiAlias,
            child: Transform(
              transform: Matrix4.translationValues(centre.dx, centre.dy, 0)
                ..scaleByDouble(scale, scale, 1, 1)
                ..translateByDouble(-middle.dx, -middle.dy, 0, 1),
              child: pages,
            ),
          ),
        ),
        IgnorePointer(
          child: Opacity(opacity: around, child: const _Shade()),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Opacity(
            opacity: around,
            child: _Bar(page: _page, count: _ids.length, onClose: _close),
          ),
        ),
        if (widget.route.beside case final beside?)
          Align(
            alignment: Alignment.bottomCenter,
            child: Opacity(
              opacity: around,
              child: _Beside(beside, onTurn: _turn),
            ),
          ),
      ],
    );
  }
}

/// The largest size of that shape that fits in [room].
Size _fit(double aspect, Size room) =>
    applyBoxFit(BoxFit.contain, Size(aspect, 1), room).destination;

class _Window extends CustomClipper<RRect> {
  const _Window(this.shape);

  final RRect shape;

  @override
  RRect getClip(Size size) => shape;
  @override
  bool shouldReclip(_Window old) => shape != old.shape;
}

/// Dims a photo behind the clock and the buttons of the phone, where white paper would hide them.
class _Shade extends StatelessWidget {
  const _Shade();

  static const _fade = 24.0;

  @override
  Widget build(BuildContext context) {
    final dim = context.pal.bg.withValues(alpha: 0.6);
    Widget shade(double height, Alignment edge) => Align(
      alignment: edge,
      child: height == 0
          ? null
          : SizedBox(
              width: double.infinity,
              height: height + _fade,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: edge,
                    end: -edge,
                    stops: [height / (height + _fade), 1],
                    colors: [dim, dim.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
    );
    return Stack(
      children: [
        shade(MediaQuery.viewPaddingOf(context).top, Alignment.topCenter),
        shade(ButtonGround.heightOf(context), Alignment.bottomCenter),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.page, required this.count, required this.onClose});

  final int page, count;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l - 2, 0),
        child: SizedBox(
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (count > 1)
                DecoratedBox(
                  decoration: ShapeDecoration(color: pal.surface, shape: const StadiumBorder()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    child: Semantics(
                      liveRegion: true,
                      child: Swap(
                        duration: Motion.quick,
                        child: Text(
                          '${page + 1} of $count',
                          key: ValueKey(page),
                          style: numberStyle(14, weight: FontWeight.w600, color: pal.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: RoundButton(icon: Icons.close_rounded, label: 'Close', onTap: onClose),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What to compare a page with, and the button that turns it the right way round.
class _Beside extends StatelessWidget {
  const _Beside(this.words, {required this.onTurn});

  final String words;
  final VoidCallback onTurn;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.all(Gap.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: words.isEmpty
                ? const SizedBox.shrink()
                : ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.3),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.pal.surface,
                        borderRadius: Corner.medium,
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Text(words, style: context.text.titleMedium),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: Gap.m),
          RoundButton(
            icon: Icons.rotate_90_degrees_cw_outlined,
            label: 'Turn the photo',
            onTap: onTurn,
          ),
        ],
      ),
    ),
  );
}

class _Page extends ConsumerWidget {
  const _Page({required this.id, required this.preview, required this.turns, required this.onZoom});

  final String id;

  /// The thumbnail this grew out of. Shows until the full photo is ready.
  final ImageProvider? preview;

  /// Quarter turns to the right.
  final int turns;
  final ValueChanged<bool> onZoom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (SamplePrescription.standsFor(id)) {
      return _Zoom(aspect: _upright, turns: turns, onZoom: onZoom, child: SamplePrescription(id));
    }
    return switch (ref.watch(_photoProvider(id))) {
      AsyncValue(value: (:final bytes, :final aspect)) => _Zoom(
        aspect: aspect,
        turns: turns,
        onZoom: onZoom,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (preview case final preview?)
              Image(image: preview, fit: BoxFit.cover, excludeFromSemantics: true),
            Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
              frameBuilder: (context, child, frame, atOnce) => atOnce
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: Motion.quick,
                      child: child,
                    ),
            ),
          ],
        ),
      ),
      AsyncValue(isLoading: true) => const LoadingState(label: 'Loading photo'),
      _ => EmptyState(
        title: 'Photo not available',
        body: 'It may have been removed, or there is no connection right now.',
        action: 'Try again',
        onAction: () => ref.invalidate(_photoProvider(id)),
      ),
    };
  }
}

/// How far into a photo someone is: how much larger than fitting the screen, and how far
/// its middle is from the middle of the screen.
typedef _View = ({double scale, Offset at});

/// Pinch, drag and double-tap on one photo. Moves only as far as there is photo to see.
class _Zoom extends StatefulWidget {
  const _Zoom({
    required this.aspect,
    required this.turns,
    required this.onZoom,
    required this.child,
  });

  final double aspect;

  /// Quarter turns to the right. It springs over to each, and fits the screen again.
  final int turns;

  /// Told when someone zooms in, and when the whole photo fits again.
  final ValueChanged<bool> onZoom;
  final Widget child;

  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> with SingleTickerProviderStateMixin {
  /// The most a pinch allows, and where a double-tap goes.
  static const _most = 5.0, _closer = 2.5;
  static const _View _whole = (scale: 1, at: Offset.zero);

  final _view = ValueNotifier<_View>(_whole);
  late final _glide = AnimationController(vsync: this)..addListener(_onGlide);
  _View _from = _whole, _to = _whole;

  /// Where the fingers are, measured from the middle, when they touch down.
  Offset _grip = Offset.zero;
  Offset _tap = Offset.zero;
  bool _in = false;

  @override
  void dispose() {
    _glide.dispose();
    _view.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Zoom old) {
    super.didUpdateWidget(old);
    if (old.turns == widget.turns || !_in) return;
    // Whoever is told that the whole photo shows again is being built right now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _glideTo(_whole);
    });
  }

  Size get _room => MediaQuery.sizeOf(context);

  /// The whole photo in the [_room], upright and on its side.
  Size get _standing => _fit(widget.aspect, _room);
  Size get _lying => _fit(1 / widget.aspect, _room);

  void _show(_View view) {
    _view.value = view;
    final zoomed = view.scale > 1.01;
    if (zoomed != _in) widget.onZoom(_in = zoomed);
  }

  void _onGlide() {
    final t = Motion.out.transform(_glide.value);
    _show((
      scale: ui.lerpDouble(_from.scale, _to.scale, t)!,
      at: Offset.lerp(_from.at, _to.at, t)!,
    ));
  }

  void _glideTo(_View to, [Duration duration = Motion.base]) {
    if (Motion.reduced(context)) return _show(to);
    _from = _view.value;
    _to = to;
    _glide
      ..duration = duration
      ..forward(from: 0).ignore();
  }

  /// Keeps an edge of the photo from coming away from the edge of the screen.
  Offset _within(Offset at, double scale) {
    final photo = (widget.turns.isOdd ? _lying : _standing) * scale;
    final x = math.max(0.0, (photo.width - _room.width) / 2);
    final y = math.max(0.0, (photo.height - _room.height) / 2);
    return Offset(at.dx.clamp(-x, x), at.dy.clamp(-y, y));
  }

  /// The view at [scale] in which what is under [finger] stays there.
  _View _around(Offset finger, double scale, {required _View from, Offset? to}) => (
    scale: scale,
    at: _within((to ?? finger) - (finger - from.at) * (scale / from.scale), scale),
  );

  void _start(ScaleStartDetails d) {
    _glide.stop();
    _from = _view.value;
    _grip = d.localFocalPoint - _room.center(Offset.zero);
  }

  void _update(ScaleUpdateDetails d) {
    final wanted = _from.scale * d.scale;
    // Gives a little at both ends, and springs back.
    final scale = wanted < 1
        ? 1 - (1 - wanted) * 0.4
        : math.min(wanted, _most) + math.max(0.0, wanted - _most) * 0.2;
    final finger = d.localFocalPoint - _room.center(Offset.zero);
    _show(_around(_grip, scale, from: _from, to: finger));
  }

  void _end(ScaleEndDetails d) {
    final (:scale, :at) = _view.value;
    if (scale <= 1.01) return _glideTo(_whole);
    if (scale > _most) return _glideTo(_around(_grip, _most, from: _view.value));
    // Slides on a little, like a photo pushed across a table.
    final on = _within(at + d.velocity.pixelsPerSecond * 0.18, scale);
    if (on != at) _glideTo((scale: scale, at: on), Motion.slow);
  }

  void _toggle() {
    Haptics.tap();
    _glideTo(_in ? _whole : _around(_tap, _closer, from: _view.value));
  }

  @override
  Widget build(BuildContext context) {
    final photo = ClipRect(
      child: Center(
        child: ValueListenableBuilder(
          valueListenable: _view,
          builder: (context, view, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.translationValues(view.at.dx, view.at.dy, 0)
              ..scaleByDouble(view.scale, view.scale, 1, 1),
            child: child,
          ),
          child: Springy(
            target: widget.turns.toDouble(),
            builder: (context, turns, child) => Transform.rotate(
              angle: turns * math.pi / 2,
              child: Transform.scale(
                scale: ui.lerpDouble(
                  1,
                  _lying.width / _standing.height,
                  math.sin(turns * math.pi / 2).abs(),
                ),
                child: child,
              ),
            ),
            child: RepaintBoundary(
              child: SizedBox.fromSize(size: _standing, child: widget.child),
            ),
          ),
        ),
      ),
    );
    return MediaQuery(
      // Inside a photo it follows the finger at once. While the whole photo shows, one finger
      // turns the page or closes, however fast it starts, and only two fingers zoom.
      data: MediaQuery.of(context)
          .copyWith(gestureSettings: DeviceGestureSettings(touchSlop: _in ? 4 : double.maxFinite)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onDoubleTapDown: (d) => _tap = d.localPosition - _room.center(Offset.zero),
        onDoubleTap: _toggle,
        onScaleStart: _start,
        onScaleUpdate: _update,
        onScaleEnd: _end,
        child: photo,
      ),
    );
  }
}
