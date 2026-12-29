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
  const ReadMark(this.state, {super.key, required this.ink});

  final MessageState state;

  /// The colour of the time beside it.
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final accent = context.pal.accent, seen = state == MessageState.seen, large = context.letters;
    return Springy(
      target: seen ? 1 : 0,
      spring: _click,
      builder: (context, t, _) {
        final shut = t.clamp(0.0, 1.0);
        final waiting = ink.withValues(alpha: state == MessageState.sending ? 0.4 : 0.7);
        return CustomPaint(
          size: Size(23, 9.5) * large,
          painter: CapsulePainter(
            a: Color.lerp(waiting, ink, shut)!,
            b: Color.lerp(waiting, accent, shut)!,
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
