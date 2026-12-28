import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show AppFault, Notice;

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';
import 'pressable.dart';

/// What kind of news it is, which decides the colour. Toasts, tags and rows share it.
enum Tone {
  /// Nothing special.
  plain,

  /// Something went well.
  good,

  /// Something to look at or to wait for.
  warn,

  /// Something failed or ended badly.
  bad,
}

/// A short message in a capsule that drops from the top, stays a moment and slips away. What
/// can be done about it is the other half of the capsule. On a page with a way back it comes
/// out from under the bar.
///
/// Swipe it up to dismiss. A new one sends the one before it away.
abstract final class Toast {
  static ({GlobalKey<_ToastViewState> key, OverlayEntry entry, Object? about})? _now;

  /// News that lets the message on show finish first.
  static ({VoidCallback show, Object? about})? _next;

  /// How far the message on show reaches down from the top edge, below the notch. Whatever
  /// else lives up there makes room for it.
  static ValueListenable<double> get room => _room;
  static final _room = ValueNotifier(0.0);

  /// How long something can be done about a message that stays for [usual]. Whoever has the
  /// phone read out to them hears it first and then has to find the button, so they get more.
  /// Work that waits until nobody can undo it any more waits as long.
  static Duration timeFor(Duration usual) =>
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.accessibleNavigation
      ? const Duration(seconds: 30)
      : usual;

  /// [about] is what the message is about, so that it can be taken down once the person sees
  /// that for themselves.
  ///
  /// News [waits] for as long as something else can be undone or done about the message on
  /// show. Of several that wait only the last is told.
  static void show(
    BuildContext context,
    String message, {
    Tone tone = Tone.plain,
    IconData? icon,
    String? action,
    VoidCallback? onAction,
    Duration stay = const Duration(milliseconds: 3200),
    OverlayState? on,
    Object? about,
    bool waits = false,
  }) {
    final overlay = on ?? _over(context);
    if (_now case final before?) {
      final view = before.key.currentState;
      if (waits && (view?.isNeeded ?? false)) {
        _next = (
          show: () {
            if (!overlay.mounted) return;
            show(
              overlay.context,
              message,
              tone: tone,
              icon: icon,
              action: action,
              onAction: onAction,
              stay: stay,
              on: overlay,
              about: about,
              waits: true,
            );
          },
          about: about,
        );
        return;
      }
      // Tapping the same refused button again keeps the words up instead of dropping them
      // in once more.
      if (view != null && view.says(message, tone) && action == null) return view.stay();
      _now = null;
      view == null ? before.entry.remove() : view.leave();
    }
    final pal = context.pal;
    final key = GlobalKey<_ToastViewState>();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _ToastView(
        key: key,
        pal: pal,
        message: message,
        tone: tone,
        icon: icon,
        action: action,
        onAction: onAction,
        stay: stay,
        isNews: waits,
        onRoom: (room) {
          if (_now?.key == key) _room.value = room;
        },
        onGone: () {
          entry.remove();
          if (_now?.key != key) return;
          _now = null;
          final next = _next;
          _next = null;
          next?.show();
        },
      ),
    );
    _now = (key: key, entry: entry, about: about);
    overlay.insert(entry);
  }

  /// Above every page. The [context] may be its own, which is all that is left once the page
  /// that asked is gone.
  static OverlayState _over(BuildContext context) => switch (context) {
    StatefulElement(state: final OverlayState itself) => itself,
    _ => Overlay.of(context, rootOverlay: true),
  };

  static void hide() {
    final now = _now;
    if (now?.key.currentState case final view?) return view.leave();
    // It was only just asked for and is not on the screen yet.
    now?.entry.remove();
    _now = null;
  }

  /// Takes down the message on show and forgets what waits, because somebody else has the app now.
  static void clear() {
    _next = null;
    hide();
  }

  /// Takes down the message on show if it is [about] this.
  static void settled(Object about) {
    if (_next?.about == about) _next = null;
    if (_now?.about == about) hide();
  }
}

/// Marks buttons at the top of a page that stay in reach. News comes whenever it likes, and
/// nobody who wants to leave should hit a message: it comes out below them.
class KeepClear extends StatefulWidget {
  const KeepClear({super.key, required this.child});

  final Widget child;

  static final _all = <_KeepClearState>{};
  static final _changed = ValueNotifier(0);

  /// How far down the ones in sight reach, or null if there are none.
  static double? get _edge => [
    for (final place in _all)
      if (place._inSight) ?place._bottom,
  ].fold(null, (edge, at) => edge == null || at > edge ? at : edge);

  @override
  State<KeepClear> createState() => _KeepClearState();
}

class _KeepClearState extends State<KeepClear> {
  bool _inSight = false;

  /// Within the page, which may still be on its way in.
  double? get _bottom {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final page = Scaffold.maybeOf(context)?.context.findRenderObject();
    return box.localToGlobal(Offset(0, box.size.height), ancestor: page).dy;
  }

  @override
  void initState() {
    super.initState();
    KeepClear._all.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inSight = (ModalRoute.isCurrentOf(context) ?? true) && TickerMode.valuesOf(context).enabled;
    KeepClear._changed.value++;
  }

  @override
  void dispose() {
    KeepClear._all.remove(this);
    KeepClear._changed.value++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Marks a part of a page that tells some news by itself. While it is in sight, no toast comes
/// on top of that.
class TellsNews extends StatefulWidget {
  const TellsNews(this.which, {super.key, required this.child});

  /// Whether the page tells this one.
  final bool Function(Notice news) which;
  final Widget child;

  static final _inSight = <_TellsNewsState>{};

  /// Whether something in sight tells [news] by itself.
  static bool of(Notice news) => _inSight.any((place) => place._tells(news));

  @override
  State<TellsNews> createState() => _TellsNewsState();
}

class _TellsNewsState extends State<TellsNews> {
  @override
  void initState() {
    super.initState();
    TellsNews._inSight.add(this);
  }

  @override
  void dispose() {
    TellsNews._inSight.remove(this);
    super.dispose();
  }

  bool _tells(Notice news) =>
      (ModalRoute.isCurrentOf(context) ?? true) &&
      TickerMode.valuesOf(context).enabled &&
      widget.which(news);

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tells the person what went wrong, in the words the rule was written in.
void showFault(BuildContext context, Object error) {
  Haptics.error();
  if (error is! AppFault) debugPrint('Unexpected error: $error');
  if (!context.mounted) return;
  Toast.show(
    context,
    error is AppFault ? error.message : 'Something went wrong. Please try again.',
    tone: Tone.bad,
  );
}

/// Runs [work] and shows a toast if it is refused. Returns whether it went through.
Future<bool> attempt(BuildContext context, FutureOr<void> Function() work, {String? done}) async {
  try {
    await work();
    if (done != null && context.mounted) Toast.show(context, done, tone: Tone.good);
    return true;
  } on Object catch (error) {
    if (context.mounted) showFault(context, error);
    return false;
  }
}

class _ToastView extends StatefulWidget {
  const _ToastView({
    super.key,
    required this.pal,
    required this.message,
    required this.tone,
    required this.icon,
    required this.action,
    required this.onAction,
    required this.stay,
    required this.isNews,
    required this.onRoom,
    required this.onGone,
  });

  final Pal pal;
  final String message;
  final Tone tone;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  final Duration stay;

  /// Newer news may take its place.
  final bool isNews;
  final ValueChanged<double> onRoom;
  final VoidCallback onGone;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> {
  /// From the notch, or the buttons it stays below, to the capsule.
  static const _gap = 10.0;

  /// A finger that is already on its way when news drops in was aiming at the page.
  static const _aimed = Duration(milliseconds: 400);

  bool _in = true, _gone = false;
  double _drag = 0;
  Timer? _timer, _aiming;

  /// How far the buttons reach that it stays below.
  double? _edge = KeepClear._edge;

  @override
  void initState() {
    super.initState();
    stay();
    if (widget.isNews) _aiming = Timer(_aimed, () => setState(() => _aiming = null));
    KeepClear._changed.addListener(_place);
    _place();
  }

  /// Finds its place again once the page is laid out: another one may have come in.
  void _place() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_in) return;
    final edge = KeepClear._edge;
    if (edge != _edge) setState(() => _edge = edge);
    final notch = MediaQuery.paddingOf(context).top;
    widget.onRoom((edge ?? notch) - notch + _gap + context.size!.height);
  });

  /// Whether there is something to do about it that is lost with it.
  bool get isNeeded => _in && widget.action != null && !widget.isNews;

  bool says(String message, Tone tone) =>
      _in && widget.message == message && widget.tone == tone && widget.action == null;

  /// Counts its time from now.
  void stay() {
    _timer?.cancel();
    _timer = Timer(widget.action == null ? widget.stay : Toast.timeFor(widget.stay), leave);
  }

  void leave() {
    if (!mounted || !_in) return;
    setState(() => _in = false);
    widget.onRoom(0);
  }

  void _finish() {
    if (_gone || !mounted) return;
    _gone = true;
    widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _aiming?.cancel();
    KeepClear._changed.removeListener(_place);
    // Taken down with the whole app. Nothing may hear of it before that is over.
    if (_in) Future.microtask(() => widget.onRoom(0)).ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedPositioned(
    duration: Motion.reduced(context) ? Duration.zero : Motion.base,
    curve: Motion.out,
    top: (_edge ?? MediaQuery.paddingOf(context).top) + _gap,
    left: 16,
    right: 16,
    child: ClipRect(
      clipper: const _FromUnder(),
      clipBehavior: _edge == null ? Clip.none : Clip.hardEdge,
      child: IgnorePointer(
        ignoring: _aiming != null,
        child: Springy(
          from: 0,
          target: _in ? 1 : 0,
          spring: _in ? Motion.bouncy : Motion.snappy,
          builder: (context, t, child) {
            if (!_in && t <= 0.01) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
            }
            return Transform.translate(
              offset: Offset(0, (t - 1) * 110 + _drag),
              // Lands wide like a drop settling, then relaxes to its size.
              child: Transform.scale(
                scaleX: 0.7 + 0.3 * t,
                child: Opacity(opacity: t.clamp(0, 1), child: child),
              ),
            );
          },
          child: GestureDetector(
            onVerticalDragUpdate: (d) =>
                setState(() => _drag = (_drag + d.delta.dy).clamp(-90.0, 14.0)),
            onVerticalDragEnd: (d) => _drag < -18 || (d.primaryVelocity ?? 0) < -200
                ? leave()
                : setState(() => _drag = 0),
            child: Center(
              child: Semantics(
                liveRegion: true,
                container: true,
                onDismiss: leave,
                child: _capsule(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _capsule(BuildContext context) {
    final pal = widget.pal;
    final (back, front, icon) = switch (widget.tone) {
      Tone.plain => (pal.ink, pal.bg, widget.icon),
      Tone.good => (pal.goodSoft, pal.good, widget.icon ?? Icons.check_circle_rounded),
      Tone.warn => (pal.warnSoft, pal.warn, widget.icon ?? Icons.info_rounded),
      Tone.bad => (pal.badSoft, pal.bad, widget.icon ?? Icons.error_rounded),
    };
    final plain = widget.tone == Tone.plain;
    final fill = Color.alphaBlend(back, pal.surface);
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(_round),
          boxShadow: pal.lift,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, minHeight: 52),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(icon == null ? 22 : 16, 12, 18, 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, color: front, size: 24),
                          const SizedBox(width: 10),
                        ],
                        Flexible(
                          child: Text(
                            widget.message,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodyMedium!.copyWith(
                              color: plain ? front : pal.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.action case final action?)
                  _Half(
                    action,
                    color: plain ? pal.accent : front,
                    ink: plain ? pal.onAccent : fill,
                    onTap: () {
                      leave();
                      widget.onAction?.call();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cuts off what is still behind the bar above, and leaves room for the shadow on the other
/// sides.
class _FromUnder extends CustomClipper<Rect> {
  const _FromUnder();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-16, -4, size.width + 16, size.height + 60);

  @override
  bool shouldReclip(_FromUnder old) => false;
}

const _round = 30.0;

/// What can be done about the message.
class _Half extends StatelessWidget {
  const _Half(this.label, {required this.color, required this.ink, required this.onTap});

  final String label;
  final Color color, ink;
  final VoidCallback onTap;

  static const _shape = BorderRadius.horizontal(
    left: Radius.circular(8),
    right: Radius.circular(_round),
  );

  @override
  Widget build(BuildContext context) => Pressable(
    shape: const RoundedRectangleBorder(borderRadius: _shape),
    onTap: onTap,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: _shape),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 20, 12),
        child: Center(
          widthFactor: 1,
          child: Text(label, style: context.text.labelLarge!.copyWith(color: ink)),
        ),
      ),
    ),
  );
}
