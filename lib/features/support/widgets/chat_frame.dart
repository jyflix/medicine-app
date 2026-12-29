import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import 'chat_paper.dart';

/// Where the parts of a conversation are: the header, the messages and the field to write in,
/// which stays above the keyboard. Below all of it lies the paper it is written on.
///
/// Everything is laid from the bottom up. So a message can leave the field and pass over it,
/// and the header covers what goes by below it.
class ChatFrame extends StatelessWidget {
  const ChatFrame({super.key, this.header, required this.messages, required this.field});

  final Widget? header;

  /// Both get the margin of the page.
  final Widget Function(double side) messages, field;

  /// With less height than this next to the keyboard there is only room for the conversation.
  static const _least = 420.0;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [const ChatPaper(), _parts(context)],
  );

  Widget _parts(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = pageInset(box.maxWidth), keyboard = MediaQuery.viewInsetsOf(context).bottom;
      return Column(
        verticalDirection: VerticalDirection.up,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(
              bottom: keyboard > 0
                  ? keyboard + Gap.s
                  : math.max(MediaQuery.paddingOf(context).bottom, Gap.m),
            ),
            child: field(side),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, room) => Column(
                verticalDirection: VerticalDirection.up,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: messages(side)),
                  if (header != null)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.pal.bg,
                        border: Border(bottom: BorderSide(color: context.pal.line)),
                      ),
                      child: ConstrainedBox(
                        // A little of the conversation always stays in sight.
                        constraints: BoxConstraints(maxHeight: room.maxHeight * 0.86),
                        child: Unfold(
                          child: keyboard > 0 && box.maxHeight - keyboard < _least ? null : header,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
