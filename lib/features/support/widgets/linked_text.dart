import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';
import '../chats.dart';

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
  late List<({MessagePart part, TapGestureRecognizer? tap})> _parts = _read();

  List<({MessagePart part, TapGestureRecognizer? tap})> _read() => [
    for (final part in partsOf(widget.text))
      (
        part: part,
        tap: part.kind == PartKind.words
            ? null
            : (TapGestureRecognizer()..onTap = () => _open(part)),
      ),
  ];

  void _forget() {
    for (final (part: _, :tap) in _parts) {
      tap?.dispose();
    }
  }

  @override
  void didUpdateWidget(LinkedText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    _forget();
    _parts = _read();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  String? _order(MessagePart part) => widget.orderOf(part.text.toUpperCase());

  void _open(MessagePart part) {
    Haptics.tap();
    switch (part.kind) {
      case PartKind.words:
      case PartKind.link:
        Launch.web(context, part.text).ignore();
      case PartKind.email:
        Launch.email(context, part.text).ignore();
      case PartKind.phone:
        Launch.call(context, part.text).ignore();
      case PartKind.order:
        if (_order(part) case final id?) widget.onOrder(id);
    }
  }

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        for (final (:part, :tap) in _parts)
          // Whoever cannot open an order sees its number as plain text.
          if (tap == null || part.kind == PartKind.order && _order(part) == null)
            TextSpan(text: part.text)
          else
            TextSpan(
              // A phone number stays in one piece.
              text: part.kind == PartKind.phone ? part.text.replaceAll(' ', '\u00A0') : part.text,
              recognizer: tap,
              style: const TextStyle(
                decoration: TextDecoration.underline,
                fontWeight: FontWeight.w700,
              ),
            ),
      ],
    ),
    // A bubble is no wider than its longest line.
    textWidthBasis: TextWidthBasis.longestLine,
  );
}
