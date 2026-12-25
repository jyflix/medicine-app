import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// One step of something that takes a while, such as the check of a prescription: a round sign,
/// words, and a tube that fills on its way down to the next step.
///
/// What a step is called may change while the page is open: the old words lift away and the new
/// ones rise in.
class TubeStep extends StatelessWidget {
  const TubeStep({
    super.key,
    required this.mark,
    required this.title,
    this.body = '',
    this.fill = 0,
    this.last = false,
    this.ahead = false,
    this.onTap,
    this.open = false,
    this.child,
  });

  /// Usually a [StepMark].
  final Widget mark;
  final String title, body;

  /// How much of the tube to the next step is full, 0 to 1.
  final double fill;
  final bool last;

  /// Still to come.
  final bool ahead;

  /// For a step in which there is something to do: opens or closes [child] below the words.
  final VoidCallback? onTap;
  final bool open;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, child = this.child;
    Widget words = Padding(
      padding: EdgeInsets.only(top: 5, bottom: child != null ? Gap.xl : (last ? 0 : 20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Swap(
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              key: ValueKey(title),
              style: context.text.titleMedium!.copyWith(color: ahead ? pal.muted : null),
            ),
          ),
          if (body.isNotEmpty)
            Swap(
              alignment: Alignment.topLeft,
              child: Text(body, key: ValueKey(body), style: context.text.bodySmall),
            ),
        ],
      ),
    );
    if (child != null) {
      words = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: open,
            child: Pressable(
              onTap: onTap,
              depth: 0.99,
              child: Align(alignment: Alignment.topLeft, child: words),
            ),
          ),
          Unfold(
            child: open
                ? Padding(
                    key: const ValueKey('open'),
                    padding: const EdgeInsets.only(bottom: Gap.xl),
                    child: child,
                  )
                : null,
          ),
        ],
      );
    }
    final step = CustomPaint(
      painter: last ? null : _TubePainter(fill.clamp(0, 1), pal.primary, pal.track),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _mark,
            // Leaves enough of the tube to see it fill below a step with one line of words.
            height: last ? _mark : 60,
            child: Align(alignment: Alignment.topCenter, child: mark),
          ),
          const SizedBox(width: 14),
          Expanded(child: words),
        ],
      ),
    );
    return child == null ? MergeSemantics(child: step) : step;
  }

  /// How wide and tall the sign is. The tube begins right below it.
  static const _mark = 34.0;
}

/// The round sign of a [TubeStep]. Without an [icon] the step is still to come.
class StepMark extends StatelessWidget {
  const StepMark(this.icon, {super.key, this.color, this.waits = false});

  final IconData? icon;
  final Color? color;

  /// Somebody is at it right now, so it breathes.
  final bool waits;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, icon = this.icon;
    final face = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: icon == null ? pal.surface : (waits ? pal.accent : color ?? pal.primary),
        border: icon == null ? Border.all(color: pal.track, width: 3) : null,
      ),
      child: icon == null ? null : Icon(icon, size: 19, color: waits ? pal.onAccent : pal.surface),
    );
    if (!waits) return face;
    return Ambient(
      child: face,
      builder: (context, seconds, child) {
        final t = (seconds / 2.2) % 1;
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Transform.scale(
              scale: 1 + t * 0.55,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: pal.accent.withValues(alpha: 0.42 * (1 - t)),
                ),
              ),
            ),
            child!,
          ],
        );
      },
    );
  }
}

/// The tube from below the sign of a step down to the next one.
class _TubePainter extends CustomPainter {
  const _TubePainter(this.t, this.color, this.track);

  final double t;
  final Color color, track;

  static const _wide = 5.0, _gap = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    const round = Radius.circular(_wide / 2), top = TubeStep._mark + _gap;
    final high = size.height - top - _gap;
    if (high <= 0) return;
    void tube(double share, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH((TubeStep._mark - _wide) / 2, top, _wide, high * share),
        round,
      ),
      Paint()..color = color,
    );
    tube(1, track);
    if (t > 0) tube(t, color);
  }

  @override
  bool shouldRepaint(_TubePainter old) => t != old.t || color != old.color || track != old.track;
}
