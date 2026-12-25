import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// The pharmacist's decision as a rubber stamp, seen without reading.
///
/// It comes down on the paper, gives a little and is felt in the hand. One that is [still] has
/// been there for a while: it just lies where it is put.
class RxStamp extends StatefulWidget {
  const RxStamp({super.key, required this.approved, this.width, this.still = false})
    : isMissing = false;

  /// For a medicine that is not on a paper which stays good for everything else.
  const RxStamp.missing({super.key})
    : approved = false,
      isMissing = true,
      width = null,
      still = false;

  final bool approved;
  final bool isMissing;

  /// Leave this out for the large one that comes down in the middle of the screen.
  final double? width;
  final bool still;

  /// The [width] of a stamp that stays on its paper.
  static const kept = 96.0;

  /// How long it takes to land and to be seen before the paper goes away.
  static const stay = Duration(milliseconds: 780);

  @override
  State<RxStamp> createState() => _RxStampState();
}

class _RxStampState extends State<RxStamp> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  bool _thumped = false;

  @override
  void initState() {
    super.initState();
    _run.addListener(() {
      if (_thumped || widget.still || _run.value < _lands) return;
      _thumped = true;
      widget.approved ? Haptics.success() : Haptics.snap();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run.isAnimating || _run.isCompleted) return;
    widget.still || Motion.reduced(context) ? _run.value = 1 : _run.forward();
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  /// The share of the time after which it touches the paper. Then it gives a little.
  static const _lands = 0.45;

  @override
  Widget build(BuildContext context) {
    final (words, ink, icon) = switch (widget) {
      RxStamp(approved: true) => ('Approved', context.pal.good, Icons.check_rounded),
      RxStamp(isMissing: true) => ('Not on it', context.pal.warn, Icons.search_off_rounded),
      _ => ('Not accepted', context.pal.bad, Icons.close_rounded),
    };
    final face = _Face(words, ink: ink, icon: icon);
    return Semantics(
      liveRegion: !widget.still,
      label: words,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _run,
        builder: (context, child) {
          final falls = Curves.easeInQuad.transform(part(_run.value, 0, _lands));
          final gives = part(_run.value, _lands, 1);
          return Opacity(
            opacity: part(falls, 0, 0.4),
            child: Transform.rotate(
              angle: -0.13 - 0.12 * (1 - falls),
              child: Transform.scale(
                scale: 2.1 - 1.1 * falls + 0.07 * wobble(gives, speed: 9, fade: 5),
                child: child,
              ),
            ),
          );
        },
        child: widget.width == null
            ? face
            : SizedBox(
                width: widget.width,
                child: FittedBox(child: face),
              ),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face(this.words, {required this.ink, required this.icon});

  final String words;
  final Color ink;
  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.pal.surface.withValues(alpha: 0.94),
      borderRadius: Corner.medium,
      border: Border.all(color: ink, width: 5),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: Corner.small,
          border: Border.all(color: ink, width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 22, 10),
          child: MediaQuery.withNoTextScaling(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 34, color: ink),
                const SizedBox(width: 8),
                Text(words, style: numberStyle(28, color: ink)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
