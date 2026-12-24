import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// How far a message has come.
enum MessageState {
  sending('Sending'),
  sent('Sent'),
  seen('Seen'),
  failed('Not sent');

  const MessageState(this.words);

  final String words;
}

/// A tiny capsule beside the time of a message. It is open while nobody has read the message
/// and clicks shut when somebody has.
class ReadMark extends StatelessWidget {
  const ReadMark(this.state, {super.key});

  final MessageState state;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, seen = state == MessageState.seen;
    return Springy(
      target: seen ? 1 : 0,
      spring: _click,
      builder: (context, t, _) {
        final shut = t.clamp(0.0, 1.0);
        final waiting = pal.muted.withValues(alpha: state == MessageState.sending ? 0.35 : 0.65);
        return CustomPaint(
          size: const Size(24, 10),
          painter: CapsulePainter(
            a: Color.lerp(waiting, pal.primary, shut)!,
            b: Color.lerp(waiting, pal.accent, shut)!,
            // It gives a little when the halves meet, like a real one does.
            split: (0.62 * (1 - t)).abs(),
            gloss: false,
          ),
        );
      },
    );
  }

  static final _click = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 420),
    bounce: 0.5,
  );
}
