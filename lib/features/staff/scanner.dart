import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'shelves.dart' show looksLikeBarcode;

/// Hears a barcode scanner on a page without a text field. A scanner is a keyboard in a hurry
/// that presses Enter when it is done, so nobody has to tap anything before a scan.
class ScanListener extends StatefulWidget {
  const ScanListener({super.key, required this.onScan, required this.child});

  /// Null while there is nothing to scan.
  final ValueChanged<String>? onScan;
  final Widget child;

  @override
  State<ScanListener> createState() => _ScanListenerState();
}

class _ScanListenerState extends State<ScanListener> {
  String _heard = '';
  Duration _last = Duration.zero;

  /// Whether this page is the one the person looks at, with nothing on top of it.
  bool _here = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (!_here || widget.onScan == null || event is KeyUpEvent) return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null) {
      return KeyEventResult.ignored;
    }
    // A person who types this slowly is not a scanner.
    if (event.timeStamp - _last > const Duration(milliseconds: 500)) _heard = '';
    _last = event.timeStamp;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _heard;
      _heard = '';
      // Enter also presses the button that has the focus.
      if (!looksLikeBarcode(code)) return KeyEventResult.ignored;
      widget.onScan!(code);
      return KeyEventResult.handled;
    }
    final keys = HardwareKeyboard.instance, letter = event.character;
    if (letter == null || keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (!RegExp(r'^[0-9A-Za-z-]$').hasMatch(letter)) return KeyEventResult.ignored;
    _heard += letter;
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    _here =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        (ModalRoute.isCurrentOf(Navigator.of(context).context) ?? true);
    return widget.child;
  }
}
