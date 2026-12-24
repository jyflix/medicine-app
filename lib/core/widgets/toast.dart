import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart' show AppFault;

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import 'motion.dart';
import 'pressable.dart';

enum Tone { plain, good, warn, bad }

/// A short message in a capsule that drops from the top, stays a moment and slips away.
///
/// Swipe it up to dismiss. A new one sends the one before it away.
abstract final class Toast {
  static ({GlobalKey<_ToastViewState> key, OverlayEntry entry})? _now;

  static void show(
    BuildContext context,
    String message, {
    Tone tone = Tone.plain,
    IconData? icon,
    String? action,
    VoidCallback? onAction,
    Duration stay = const Duration(milliseconds: 3200),
    OverlayState? on,
  }) {
    final overlay = on ?? Overlay.of(context, rootOverlay: true);
    if (_now case final before?) {
      final view = before.key.currentState;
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
        onGone: () {
          if (_now?.key == key) _now = null;
          entry.remove();
        },
      ),
    );
    _now = (key: key, entry: entry);
    overlay.insert(entry);
  }

  static void hide() => _now?.key.currentState?.leave();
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
    required this.onGone,
  });

  final Pal pal;
  final String message;
  final Tone tone;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  final Duration stay;
  final VoidCallback onGone;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> {
  bool _in = true, _gone = false;
  double _drag = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    stay();
  }

  bool says(String message, Tone tone) =>
      _in && widget.message == message && widget.tone == tone && widget.action == null;

  /// Counts its time from now.
  void stay() {
    _timer?.cancel();
    _timer = Timer(widget.stay, leave);
  }

  void leave() {
    if (mounted && _in) setState(() => _in = false);
  }

  void _finish() {
    if (_gone || !mounted) return;
    _gone = true;
    widget.onGone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = widget.pal;
    final (back, front, icon) = switch (widget.tone) {
      Tone.plain => (pal.ink, pal.bg, widget.icon),
      Tone.good => (pal.goodSoft, pal.good, widget.icon ?? Icons.check_circle_rounded),
      Tone.warn => (pal.warnSoft, pal.warn, widget.icon ?? Icons.info_rounded),
      Tone.bad => (pal.badSoft, pal.bad, widget.icon ?? Icons.error_rounded),
    };
    final words = widget.tone == Tone.plain ? front : pal.ink;
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 10,
      left: 16,
      right: 16,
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
          onVerticalDragEnd: (d) =>
              _drag < -18 || (d.primaryVelocity ?? 0) < -200 ? leave() : setState(() => _drag = 0),
          child: Center(
            child: Semantics(
              liveRegion: true,
              container: true,
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520, minHeight: 52),
                  padding: EdgeInsets.fromLTRB(icon == null ? 22 : 16, 12, 18, 12),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(back, pal.surface),
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: pal.lift,
                  ),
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
                          style: context.text.bodyMedium!.copyWith(
                            color: words,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (widget.action case final action?) ...[
                        const SizedBox(width: 8),
                        Pressable(
                          shape: const StadiumBorder(),
                          onTap: () {
                            leave();
                            widget.onAction?.call();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                            child: Text(
                              action,
                              style: context.text.labelLarge!.copyWith(
                                color: widget.tone == Tone.plain ? pal.accent : front,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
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
