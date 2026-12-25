import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';

/// Where the message will be: an empty shape, so that people know what the page is about.
class MessageWaiting extends StatelessWidget {
  const MessageWaiting({super.key});

  @override
  Widget build(BuildContext context) {
    Widget bar(double width) => Container(
      width: width,
      height: 9,
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.32),
        shape: const StadiumBorder(),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: Corner.medium,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(width: 11),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [bar(118), bar(76)],
            ),
          ],
        ),
      ),
    );
  }
}

/// Drops in from the top with a bounce, and goes back up.
class MessageLanding extends StatelessWidget {
  const MessageLanding({super.key, required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => Springy(
    target: shown ? 1 : 0,
    spring: shown ? Motion.bouncy : Motion.snappy,
    builder: (context, t, child) => Transform.translate(
      offset: Offset(0, -150 * (1 - t)),
      child: Transform.scale(
        scale: 0.9 + 0.1 * t,
        alignment: Alignment.topCenter,
        child: Opacity(opacity: (t * 1.6).clamp(0, 1), child: child),
      ),
    ),
    child: child,
  );
}

/// The message as the phone shows it.
class MessageCard extends StatelessWidget {
  const MessageCard({
    super.key,
    required this.role,
    required this.shop,
    required this.title,
    required this.body,
    required this.lines,
  });

  /// Whose phone it is on.
  final Role role;
  final String shop, title, body;

  /// How many lines of [body] there is room for. Without any it is only the title.
  final int lines;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(role, Brightness.light);
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xF7FFFFFF), borderRadius: Corner.medium),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 13, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: pal.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SizedBox.square(
                dimension: 34,
                child: Center(
                  child: CapsuleMark(size: 22, a: Colors.white, b: pal.accent),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AnimatedSize(
                duration: Motion.reduced(context) ? const Duration(milliseconds: 1) : Motion.quick,
                curve: Motion.out,
                alignment: Alignment.topLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            shop,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.labelSmall!.copyWith(color: pal.muted),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text('now', style: context.text.labelSmall!.copyWith(color: pal.muted)),
                      ],
                    ),
                    Text(
                      title.isEmpty ? ' ' : title,
                      maxLines: lines == 0 ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall!.copyWith(color: pal.ink),
                    ),
                    if (body.isNotEmpty && lines > 0)
                      Text(
                        body,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall!.copyWith(color: pal.ink, height: 1.35),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
