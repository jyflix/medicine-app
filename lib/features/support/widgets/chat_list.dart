import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../chats.dart';
import 'chat_scroll.dart';

/// The lines of a conversation from the bottom up. What was there when it was opened grows
/// up from the place where reading began, and what comes in later goes below it.
class ChatList extends StatelessWidget {
  const ChatList({
    super.key,
    required this.scroll,
    required this.lines,
    required this.line,
    required this.ending,
    required this.side,
    required this.flying,
    required this.onMoved,
  });

  final ChatScroll scroll;
  final ChatLines lines;
  final Widget Function(ChatLine line) line;

  /// What stands below the last message, from the bottom up.
  final List<Widget> ending;

  /// The page margin.
  final double side;

  /// Whether a message is just on its way out of the field, which is below this list.
  final bool flying;

  /// The list has moved, or something in it has changed its height.
  final VoidCallback onMoved;

  static const _older = ValueKey('older');

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: _Cut(open: flying),
    child: NotificationListener<Notification>(
      onNotification: (news) {
        if (news is ScrollMetricsNotification || news is ScrollUpdateNotification) onMoved();
        return false;
      },
      child: CustomScrollView(
        controller: scroll,
        reverse: true,
        center: _older,
        clipBehavior: Clip.none,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: Gap.m)),
          for (final mark in ending) _inside(SliverToBoxAdapter(child: mark)),
          _inside(_part(lines.newer, up: false)),
          _inside(_part(lines.older, up: true), key: _older),
          ChatStart(scroll),
        ],
      ),
    ),
  );

  Widget _inside(Widget sliver, {Key? key}) => SliverPadding(
    key: key,
    padding: EdgeInsets.symmetric(horizontal: side),
    sliver: sliver,
  );

  Widget _part(List<ChatLine> lines, {required bool up}) => SliverList.builder(
    itemCount: lines.length,
    findChildIndexCallback: (key) {
      final at = lines.indexWhere((l) => ValueKey(l.key) == key);
      return at < 0
          ? null
          : up
          ? lines.length - 1 - at
          : at;
    },
    itemBuilder: (_, i) => line(lines[up ? lines.length - 1 - i : i]),
  );
}

/// Cuts the list off at the top, where the bar is. At the bottom only while nothing flies.
class _Cut extends CustomClipper<Rect> {
  const _Cut({required this.open});

  final bool open;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-80, 0, size.width + 80, size.height + (open ? 900 : 0));

  @override
  bool shouldReclip(_Cut old) => old.open != open;
}
