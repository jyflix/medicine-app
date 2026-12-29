import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../chats.dart';
import 'bubble_parts.dart';
import 'landing.dart';
import 'linked_text.dart';
import 'message_menu.dart';
import 'product_card.dart';
import 'read_mark.dart';

/// The space around the words of a bubble. The field has the same, so the words stay where
/// they are when a message leaves it.
const kWordsPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

/// One message: who wrote it, a photo or a product, the words, and in the corner the time and how
/// far it has come. Press long to copy it, or to see what else can be done with it.
class MessageBubble extends StatelessWidget {
  const MessageBubble(
    this.line, {
    super.key,
    this.arrival,
    this.state,
    this.newest = false,
    this.why,
    required this.onPhoto,
    required this.orderOf,
    required this.onOrder,
    this.onMore,
    this.onRetry,
    this.onDrop,
  });

  final SaidLine line;
  final Arrival? arrival;

  /// How far a message of mine has come. Null for those of others.
  final MessageState? state;

  /// Whether nobody has written anything since. Then a message of mine says its state in words.
  final bool newest;

  /// Why it could not be sent.
  final String? why;
  final ValueChanged<String> onPhoto;

  /// The id of the order with this number, when whoever reads this may open it.
  final String? Function(String number) orderOf;
  final ValueChanged<String> onOrder;

  /// Shows what can be done with it. Null when it can only be copied.
  final VoidCallback? onMore;
  final VoidCallback? onRetry, onDrop;

  @override
  Widget build(BuildContext context) {
    final m = line.message, mine = line.mine, more = onMore, pal = context.pal;
    final theirs = Pal.of(m.senderRole, pal.brightness);
    final who = [mine ? 'You' : m.senderName, clockLabel(m.at), ?state?.words.toLowerCase()];
    final side = mine ? Alignment.topRight : Alignment.topLeft;
    return Landing(
      arrival: arrival,
      builder: (context, way, after) => Padding(
        padding: EdgeInsets.only(top: line.first ? Gap.m : 3),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) => ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.min(box.maxWidth * 0.86, 460)),
                child: Semantics(
                  container: true,
                  label: who.join(', '),
                  customSemanticsActions: {
                    if (m.text.isNotEmpty)
                      const CustomSemanticsAction(label: 'Copy'): () => copyMessage(context, m),
                  },
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    onLongPress: more != null
                        ? () {
                            Haptics.tick();
                            more();
                          }
                        : m.text.isEmpty
                        ? null
                        : () => copyMessage(context, m),
                    child: BubbleShape(
                      way: way,
                      arrival: arrival,
                      color: mine ? pal.primary : theirs.soft,
                      corners: _corners,
                      fromRight: mine,
                      child: _Content(this, way: way, after: after, name: theirs.primaryText),
                    ),
                  ),
                ),
              ),
            ),
            Unfold(
              alignment: side,
              child: state != null && newest && why == null
                  ? FadeTransition(
                      key: const ValueKey('state'),
                      opacity: after,
                      child: _InWords(state!),
                    )
                  : null,
            ),
            Unfold(
              alignment: side,
              child: why == null
                  ? null
                  : _Failed(why!, key: const ValueKey('failed'), onRetry: onRetry, onDrop: onDrop),
            ),
          ],
        ),
      ),
    );
  }

  /// Bubbles of one group sit together like one long capsule in pieces.
  BorderRadius get _corners {
    const round = Radius.circular(22), tight = Radius.circular(7);
    final top = line.first ? round : tight, bottom = line.last ? round : tight;
    return line.mine
        ? BorderRadius.only(topLeft: round, bottomLeft: round, topRight: top, bottomRight: bottom)
        : BorderRadius.only(topLeft: top, bottomLeft: bottom, topRight: round, bottomRight: round);
  }
}

/// Who wrote it and what they do here.
class _Name extends StatelessWidget {
  const _Name(this.message, {required this.color});

  final ChatMessage message;
  final Color color;

  /// Customers know who they are.
  static String? _workOf(Role role) => switch (role) {
    Role.customer => null,
    Role.rider => 'rider',
    Role.shopkeeper => 'pharmacy',
    Role.support => 'support',
    Role.admin => 'admin',
  };

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text.rich(
      TextSpan(
        text: message.senderName,
        children: [
          if (_workOf(message.senderRole) case final work?)
            TextSpan(
              text: ', $work',
              style: const TextStyle(fontWeight: FontWeight.w400),
            ),
        ],
      ),
      style: context.text.labelMedium!.copyWith(color: color),
    ),
  );
}

/// What is inside the bubble.
class _Content extends ConsumerWidget {
  const _Content(this.bubble, {required this.way, required this.after, required this.name});

  final MessageBubble bubble;
  final Animation<double> way, after;

  /// The colour of the name of whoever wrote it.
  final Color name;

  /// A photo or a product and the words with it are equally wide.
  static const _photo = Size(236, 290), _frame = 5.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.pal, line = bubble.line, message = line.message, mine = line.mine;
    final photo = message.photo, product = ref.row(Col.products, message.productId);
    final photoFrom = mine ? 'Your photo' : 'Photo from ${firstNameOf(message.senderName)}';
    // Support and riders have no products on their phone, so there the words name it.
    final words = message.text.isNotEmpty && message.text != product?.name;
    final onTop = [
      if (line.named)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: _Name(message, color: name),
        ),
      if (photo != null)
        Padding(
          padding: const EdgeInsets.all(_frame),
          child: Pressable(
            onTap: () => bubble.onPhoto(photo),
            depth: 0.98,
            label: photoFrom,
            hint: 'Opens it',
            shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
            child: StoredPhoto(
              photo,
              width: _photo.width,
              height: _photo.height,
              radius: 18,
              label: photoFrom,
            ),
          ),
        ),
      if (product != null)
        Padding(padding: const EdgeInsets.all(_frame), child: ProductCard(product)),
    ];
    // Without any words the time lies on the photo.
    final onPhoto = photo != null && product == null && !words;
    final corner = onPhoto ? const Offset(_frame + 8, _frame + 8) : const Offset(12, 8);
    final ink = onPhoto ? Colors.white : (mine ? pal.onPrimary : pal.muted);
    final content = Stack(
      // A finger needs more room for the dots than one line of words is high.
      clipBehavior: Clip.none,
      children: [
        BubbleParts(
          around: onTop.isEmpty ? kWordsPadding : kWordsPadding.copyWith(top: Gap.xs),
          corner: corner,
          over: onPhoto,
          top: onTop.isEmpty
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: onTop,
                ),
          words: words
              ? LinkedText(message.text, orderOf: bubble.orderOf, onOrder: bubble.onOrder)
              : null,
          end: FadeTransition(
            opacity: after,
            child: _Time(
              message.at,
              state: bubble.state,
              ink: ink,
              hasMore: bubble.onMore != null,
              shaded: onPhoto,
            ),
          ),
        ),
        if (bubble.onMore case final more?)
          Positioned(
            right: 0,
            bottom: 0,
            child: _More(
              from: onPhoto ? corner + _Time.shade : corner,
              ink: ink,
              canCopy: message.text.isNotEmpty,
              onTap: more,
            ),
          ),
      ],
    );
    return AnimatedBuilder(
      animation: way,
      builder: (context, child) {
        final t = part(way.value.clamp(0, 1), 0, 0.45);
        // My words were in the field already and change their colour on the way. Those of
        // others take the place of the grains.
        return Opacity(
          opacity: mine ? 1 : t,
          child: DefaultTextStyle(
            style: context.text.bodyMedium!.copyWith(
              color: mine ? Color.lerp(pal.ink, pal.onPrimary, t) : pal.ink,
            ),
            child: child!,
          ),
        );
      },
      child: switch ((photo, product)) {
        (null, null) => content,
        (final photo, _) => ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (photo == null ? ProductCard.width : _photo.width) + 2 * _frame,
          ),
          child: content,
        ),
      },
    );
  }
}

/// The time, and for my own messages how far they have come.
class _Time extends StatelessWidget {
  const _Time(
    this.at, {
    required this.state,
    required this.ink,
    required this.hasMore,
    required this.shaded,
  });

  final DateTime at;
  final MessageState? state;
  final Color ink;

  /// Whether there are dots behind it. [_More] draws them.
  final bool hasMore;

  /// Whether it lies on a photo, which can have any colour.
  final bool shaded;

  /// The dark space around it there.
  static const shade = Offset(8, 3);

  @override
  Widget build(BuildContext context) {
    final line = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        ExcludeSemantics(
          child: Text(
            clockLabel(at),
            style: context.text.bodySmall!.copyWith(fontSize: 12.5, height: 1.3, color: ink),
          ),
        ),
        if (state == MessageState.failed)
          Icon(Icons.error_outline_rounded, size: 15, color: ink)
        else if (state case final state?)
          ReadMark(state, ink: ink),
        if (hasMore) const SizedBox(width: _More.width),
      ],
    );
    return shaded
        ? DecoratedBox(
            decoration: const ShapeDecoration(color: Color(0x99000000), shape: StadiumBorder()),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: shade.dx, vertical: shade.dy),
              child: line,
            ),
          )
        : line;
  }
}

/// The same as a long press on the bubble, for everybody who does not know of that or cannot do it.
/// A small arrow in the corner, with enough room around it for a finger. It is no row of dots,
/// because that would read as if somebody were typing.
class _More extends StatelessWidget {
  const _More({required this.from, required this.ink, required this.canCopy, required this.onTap});

  static const width = 18.0;

  /// How far it is from the corner.
  final Offset from;
  final Color ink;
  final bool canCopy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    depth: 0.86,
    shape: const CircleBorder(),
    label: canCopy ? 'Copy or report' : 'Report',
    child: SizedBox.square(
      dimension: 48,
      child: Padding(
        padding: EdgeInsets.only(right: from.dx, bottom: from.dy),
        child: Align(
          alignment: Alignment.bottomRight,
          child: SizedBox(
            width: width,
            height: MediaQuery.textScalerOf(context).scale(12.5) * 1.3,
            child: Icon(Icons.expand_more_rounded, size: 18, color: ink),
          ),
        ),
      ),
    ),
  );
}

/// How far my last message has come, for everybody who does not know the mark yet.
class _InWords extends StatelessWidget {
  const _InWords(this.state);

  final MessageState state;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
    child: ExcludeSemantics(
      child: Swap(
        duration: Motion.quick,
        alignment: Alignment.centerRight,
        child: Text(
          state.words,
          key: ValueKey(state),
          style: context.text.bodySmall!.copyWith(fontSize: 13),
        ),
      ),
    ),
  );
}

/// A message that is still here only, with the way to send it again.
class _Failed extends StatelessWidget {
  const _Failed(this.why, {super.key, required this.onRetry, required this.onDrop});

  final String why;
  final VoidCallback? onRetry, onDrop;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
        child: Semantics(
          liveRegion: true,
          child: Text(
            'Not sent. $why',
            textAlign: TextAlign.end,
            style: context.text.bodySmall!.copyWith(color: context.pal.bad),
          ),
        ),
      ),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: Gap.s,
        children: [
          CapsuleButton(
            label: 'Delete',
            tone: ButtonTone.danger,
            small: true,
            expand: false,
            onPressed: onDrop,
          ),
          CapsuleButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            small: true,
            expand: false,
            onPressed: onRetry,
          ),
        ],
      ),
    ],
  );
}
