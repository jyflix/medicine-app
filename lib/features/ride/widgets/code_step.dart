import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../rides.dart';
import 'job_parts.dart';

/// Where the rider proves a handover with the four digits the other side has, and how to reach
/// whoever that is. When they sent the code in the chat it floats above the strip, and one tap
/// types it in.
class CodeStep extends ConsumerStatefulWidget {
  const CodeStep({
    super.key,
    required this.order,
    required this.label,
    required this.hint,
    required this.from,
    required this.who,
    required this.phone,
    required this.onCode,
  });

  final Order order;

  /// What a screen reader calls the code.
  final String label;

  /// What to do until a message comes, in one sentence.
  final String hint;

  /// Whose messages count.
  final Set<Role> from;
  final String who, phone;

  /// Fails when the code is wrong.
  final Future<void> Function(String code) onCode;

  @override
  ConsumerState<CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends ConsumerState<CodeStep> {
  final _strip = GlobalKey();

  /// With the code in sight nobody needs a keyboard, and it would only cover the page.
  late final bool _typing;

  @override
  void initState() {
    super.initState();
    final chat = jobChatProvider(widget.order.id);
    _typing = sentCode(ref.read(chat), widget.from) == null;
    ref.listenManual(chat, (_, now) => _look(now), fireImmediately: true);
  }

  /// The bubble shows the message with the code. The toast that came with it would only cover
  /// the page, and there is nothing left to read in the chat.
  void _look(ChatThread? chat) {
    final sent = sentCode(chat, widget.from), me = ref.read(sessionProvider)?.userId;
    if (chat == null || me == null || sent?.messageId != chat.messages.lastOrNull?.id) return;
    final unread = chat.unreadFor(me);
    if (unread == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Toast.hide();
      if (unread == 1) ref.read(apiProvider).readThread(chat.id).ignore();
    });
  }

  /// Types [code] one digit after the other. The strip can only be filled the way a keyboard
  /// does it, which also shakes it when the code turns out to be wrong.
  Future<void> _type(String code) async {
    for (var i = 1; i <= code.length; i++) {
      if (!mounted) return;
      _field?.userUpdateTextEditingValue(
        TextEditingValue(
          text: code.substring(0, i),
          selection: TextSelection.collapsed(offset: i),
        ),
        SelectionChangedCause.keyboard,
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
    }
  }

  EditableTextState? get _field {
    EditableTextState? found;
    void look(Element element) {
      if (element case StatefulElement(:final EditableTextState state)) {
        found = state;
      } else if (found == null) {
        element.visitChildElements(look);
      }
    }

    _strip.currentContext?.visitChildElements(look);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final sent = sentCode(ref.watch(jobChatProvider(widget.order.id)), widget.from);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(
          child: sent == null
              ? Padding(
                  key: const ValueKey('hint'),
                  padding: const EdgeInsets.only(bottom: Gap.xl),
                  child: Text(widget.hint, style: context.text.titleLarge),
                )
              : Padding(
                  key: ValueKey(sent.messageId),
                  padding: const EdgeInsets.only(bottom: Gap.l),
                  child: CodeBubble(sent, onTap: () => unawaited(_type(sent.code))),
                ),
        ),
        CodeInput(key: _strip, label: widget.label, autofocus: _typing, onCompleted: widget.onCode),
        const SizedBox(height: Gap.xl),
        ReachRow(order: widget.order, who: widget.who, phone: widget.phone),
      ],
    );
  }
}

/// The message with the code, as it stands in the chat, with the code itself large enough to
/// read at arm's length. A tap uses it.
class CodeBubble extends StatelessWidget {
  const CodeBubble(this.sent, {super.key, required this.onTap});

  final SentCode sent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Springy(
      from: 0,
      target: 1,
      spring: Motion.bouncy,
      builder: (context, t, child) => Transform.scale(
        scale: 0.7 + 0.3 * t,
        // It grows out of its tail, which points at whoever is speaking.
        alignment: Alignment.bottomLeft,
        child: child,
      ),
      child: Pressable(
        onTap: onTap,
        depth: 0.98,
        shape: _bubble,
        label: '${sent.from}: ${sent.text} Type in ${sent.code.split('').join(' ')}',
        child: DecoratedBox(
          decoration: ShapeDecoration(color: pal.surface, shape: _bubble, shadows: pal.lift),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sent.from, style: context.text.labelMedium!.copyWith(color: pal.muted)),
                const SizedBox(height: 2),
                Text(sent.text, style: context.text.bodyLarge),
                const SizedBox(height: Gap.m),
                DecoratedBox(
                  decoration: ShapeDecoration(color: pal.accent, shape: const StadiumBorder()),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 18, 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Use ${sent.code}',
                              style: numberStyle(24, color: pal.onAccent),
                            ),
                          ),
                        ),
                        const SizedBox(width: Gap.s),
                        Icon(Icons.south_rounded, size: 24, color: pal.onAccent),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _bubble = RoundedRectangleBorder(
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(Corner.l),
      topRight: Radius.circular(Corner.l),
      bottomRight: Radius.circular(Corner.l),
      bottomLeft: Radius.circular(8),
    ),
  );
}
