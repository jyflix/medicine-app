import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../chats.dart';
import 'landing.dart';
import 'read_mark.dart';

/// The space around the words of a bubble. The field has the same, so the words stay where
/// they are when a message leaves it.
const kWordsPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 11);

/// One message with its photo, and under the last one of a group the time and how far it
/// has come. Press long to copy it.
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
  final VoidCallback? onRetry, onDrop;

  @override
  Widget build(BuildContext context) {
    final m = line.message, mine = line.mine, pal = context.pal;
    final theirs = Pal.of(m.senderRole, pal.isDark ? Brightness.dark : Brightness.light);
    final color = mine ? pal.primary : theirs.soft;
    final ink = mine ? pal.onPrimary : pal.ink;
    final who = mine ? 'You' : m.senderName;
    return Padding(
      padding: EdgeInsets.only(top: line.first ? Gap.m : 3),
      child: Column(
        crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (line.named)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
              child: ExcludeSemantics(
                child: Text.rich(
                  TextSpan(
                    text: m.senderName,
                    children: [
                      if (_workOf(m.senderRole) case final work?)
                        TextSpan(
                          text: ', $work',
                          style: TextStyle(fontWeight: FontWeight.w400, color: pal.muted),
                        ),
                    ],
                  ),
                  style: context.text.labelMedium!.copyWith(color: theirs.primaryText),
                ),
              ),
            ),
          LayoutBuilder(
            builder: (context, box) => ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.min(box.maxWidth * 0.84, 460)),
              child: Semantics(
                container: true,
                label: '$who, ${clockLabel(m.at)}',
                customSemanticsActions: {
                  if (m.text.isNotEmpty)
                    const CustomSemanticsAction(label: 'Copy'): () => _copy(context),
                },
                child: GestureDetector(
                  excludeFromSemantics: true,
                  onLongPress: m.text.isEmpty ? null : () => _copy(context),
                  child: Landing(
                    arrival: arrival,
                    builder: (context, way) => BubbleShape(
                      way: way,
                      arrival: arrival,
                      color: color,
                      corners: _corners,
                      fromRight: mine,
                      child: _Content(
                        message: m,
                        ink: ink,
                        way: mine ? way : null,
                        onPhoto: onPhoto,
                        orderOf: orderOf,
                        onOrder: onOrder,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Unfold(
            alignment: mine ? Alignment.topRight : Alignment.topLeft,
            child: line.last && why == null
                ? _Footer(at: m.at, state: state, inWords: newest, mine: mine)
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

  void _copy(BuildContext context) {
    Haptics.tick();
    unawaited(Clipboard.setData(ClipboardData(text: line.message.text)));
    Toast.show(context, 'Message copied', icon: Icons.copy_rounded);
  }

  /// Customers know who they are.
  static String? _workOf(Role role) => switch (role) {
    Role.customer => null,
    Role.rider => 'delivery partner',
    Role.shopkeeper => 'pharmacy',
    Role.support => 'support',
    Role.admin => 'admin',
  };
}

/// The photo and the words.
class _Content extends StatelessWidget {
  const _Content({
    required this.message,
    required this.ink,
    required this.way,
    required this.onPhoto,
    required this.orderOf,
    required this.onOrder,
  });

  final ChatMessage message;
  final Color ink;

  /// Words that come from the field change their colour on the way.
  final Animation<double>? way;
  final ValueChanged<String> onPhoto;
  final String? Function(String number) orderOf;
  final ValueChanged<String> onOrder;

  static const _photo = Size(216, 268);

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyLarge!, before = context.pal.ink;
    final photo = message.photo;
    final words = message.text.isEmpty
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
            padding: const EdgeInsets.all(5),
            child: Pressable(
              onTap: () => onPhoto(photo),
              depth: 0.98,
              label: 'Photo from ${firstNameOf(message.senderName)}',
              hint: 'Opens it',
              shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
              child: StoredPhoto(
                photo,
                width: _photo.width,
                height: _photo.height,
                radius: 18,
                label: 'Photo from ${firstNameOf(message.senderName)}',
              ),
            ),
          ),
        ?words,
      ],
    );
    return way == null
        ? DefaultTextStyle(
            style: style.copyWith(color: ink),
            child: content,
          )
        : AnimatedBuilder(
            animation: way!,
            builder: (context, child) => DefaultTextStyle(
              style: style.copyWith(
                color: Color.lerp(before, ink, part(way!.value.clamp(0, 1), 0, 0.45)),
              ),
              child: child!,
            ),
            child: content,
          );
  }
}

/// Words with links, phone numbers and order numbers that can be tapped.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key, required this.orderOf, required this.onOrder});

  final String text;
  final String? Function(String number) orderOf;
  final ValueChanged<String> onOrder;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  late List<MessagePart> _parts = partsOf(widget.text);
  final _taps = <TapGestureRecognizer>[];

  void _forget() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void didUpdateWidget(LinkedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _parts = partsOf(widget.text);
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  VoidCallback? _actionOf(MessagePart part) => switch (part.kind) {
    PartKind.words => null,
    PartKind.link => () => Launch.web(context, part.text),
    PartKind.email => () => Launch.email(context, part.text),
    PartKind.phone => () => Launch.call(context, part.text),
    PartKind.order => switch (widget.orderOf(part.text.toUpperCase())) {
      final id? => () => widget.onOrder(id),
      _ => null,
    },
  };

  @override
  Widget build(BuildContext context) {
    _forget();
    return Text.rich(
      TextSpan(
        children: [
          for (final part in _parts)
            if (_actionOf(part) case final action?)
              TextSpan(
                text: part.text,
                recognizer: _tap(action),
                style: const TextStyle(
                  decoration: TextDecoration.underline,
                  fontWeight: FontWeight.w700,
                ),
              )
            else
              TextSpan(text: part.text),
        ],
      ),
    );
  }

  TapGestureRecognizer _tap(VoidCallback action) {
    final tap = TapGestureRecognizer()..onTap = action;
    _taps.add(tap);
    return tap;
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
      key: const ValueKey('footer'),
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
