import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../chats.dart';
import 'landing.dart';
import 'linked_text.dart';
import 'message_menu.dart';
import 'product_card.dart';
import 'read_mark.dart';

/// The space around the words of a bubble. The field has the same, so the words stay where
/// they are when a message leaves it.
const kWordsPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

/// One message with its photo, and under the last one of a group the time and how far it
/// has come. Press long to copy it, or to see what else can be done with it.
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

  /// My last message says its state in words.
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
    final color = mine ? pal.primary : theirs.soft;
    final ink = mine ? pal.onPrimary : pal.ink;
    final who = mine ? 'You' : m.senderName;
    return Landing(
      arrival: arrival,
      builder: (context, way, after) => Padding(
        padding: EdgeInsets.only(top: line.first ? Gap.m : 3),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (line.named)
              FadeTransition(
                opacity: after,
                child: _Name(m, color: theirs.primaryText),
              ),
            LayoutBuilder(
              builder: (context, box) {
                final room = math.min(box.maxWidth * 0.84, box.maxWidth - _More.size);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.min(room, 460)),
                      child: Semantics(
                        container: true,
                        label: '$who, ${clockLabel(m.at)}',
                        customSemanticsActions: {
                          if (m.text.isNotEmpty)
                            const CustomSemanticsAction(label: 'Copy'): () =>
                                copyMessage(context, m),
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
                            color: color,
                            corners: _corners,
                            fromRight: mine,
                            child: _Content(
                              message: m,
                              ink: ink,
                              mine: mine,
                              way: way,
                              onPhoto: onPhoto,
                              orderOf: orderOf,
                              onOrder: onOrder,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (more != null)
                      FadeTransition(
                        opacity: after,
                        child: _More(canCopy: m.text.isNotEmpty, onTap: more),
                      ),
                  ],
                );
              },
            ),
            Unfold(
              alignment: mine ? Alignment.topRight : Alignment.topLeft,
              child: line.last && why == null
                  ? FadeTransition(
                      opacity: after,
                      key: const ValueKey('footer'),
                      child: _Footer(at: m.at, state: state, inWords: newest, mine: mine),
                    )
                  : null,
            ),
            Unfold(
              alignment: Alignment.topRight,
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

/// The same as a long press on the bubble, for everybody who does not know of that or cannot do it.
class _More extends StatelessWidget {
  const _More({required this.canCopy, required this.onTap});

  static const size = 48.0;

  final bool canCopy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    depth: 0.9,
    shape: const CircleBorder(),
    label: canCopy ? 'Copy or report' : 'Report',
    child: SizedBox.square(
      dimension: size,
      child: Icon(Icons.more_horiz_rounded, size: 20, color: context.pal.muted),
    ),
  );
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
    child: ExcludeSemantics(
      child: Text.rich(
        TextSpan(
          text: message.senderName,
          children: [
            if (_workOf(message.senderRole) case final work?)
              TextSpan(
                text: ', $work',
                style: TextStyle(fontWeight: FontWeight.w400, color: context.pal.muted),
              ),
          ],
        ),
        style: context.text.labelMedium!.copyWith(color: color),
      ),
    ),
  );
}

/// The photo, the words and the product.
class _Content extends ConsumerWidget {
  const _Content({
    required this.message,
    required this.ink,
    required this.mine,
    required this.way,
    required this.onPhoto,
    required this.orderOf,
    required this.onOrder,
  });

  final ChatMessage message;
  final Color ink;
  final bool mine;
  final Animation<double> way;
  final ValueChanged<String> onPhoto;
  final String? Function(String number) orderOf;
  final ValueChanged<String> onOrder;

  /// A photo or a product and the words with it are equally wide.
  static const _photo = Size(236, 290), _frame = 5.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.text.bodyLarge!, before = context.pal.ink;
    final photo = message.photo, product = ref.row(Col.products, message.productId);
    final photoFrom = mine ? 'Your photo' : 'Photo from ${firstNameOf(message.senderName)}';
    // Support and riders have no products on their phone, so there the words name it.
    final words = message.text.isEmpty || message.text == product?.name
        ? null
        : Padding(
            padding: kWordsPadding,
            child: LinkedText(message.text, orderOf: orderOf, onOrder: onOrder),
          );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (photo != null)
          Padding(
            padding: const EdgeInsets.all(_frame),
            child: Pressable(
              onTap: () => onPhoto(photo),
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
        ?words,
        if (product != null)
          Padding(
            padding: EdgeInsets.fromLTRB(_frame, words == null ? _frame : 0, _frame, _frame),
            child: ProductCard(product),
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
            style: style.copyWith(color: mine ? Color.lerp(before, ink, t) : ink),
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
class _Footer extends StatelessWidget {
  const _Footer({required this.at, required this.state, required this.inWords, required this.mine});

  final DateTime at;
  final MessageState? state;
  final bool inWords, mine;

  @override
  Widget build(BuildContext context) {
    final quiet = context.text.bodySmall!.copyWith(fontSize: 13);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            ExcludeSemantics(child: Text(clockLabel(at), style: quiet)),
            if (state case final state?) ...[
              ReadMark(state),
              if (inWords)
                Swap(
                  duration: Motion.quick,
                  alignment: Alignment.centerLeft,
                  child: Text(state.words, key: ValueKey(state), style: quiet),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A message that is still here only, with the way to send it again.
class _Failed extends StatelessWidget {
  const _Failed(this.why, {super.key, required this.onRetry, required this.onDrop});

  final String why;
  final VoidCallback? onRetry, onDrop;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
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
          children: [
            TextButton(onPressed: onDrop, child: const Text('Delete')),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 20),
              label: const Text('Try again'),
            ),
          ],
        ),
      ],
    ),
  );
}
