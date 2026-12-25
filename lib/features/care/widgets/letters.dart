import 'package:material_ui/material_ui.dart';

extension LargeLetters on BuildContext {
  /// Whether letters are so large for this screen that words need the whole width. A capsule,
  /// words and a time do not fit side by side then.
  bool get largeLetters =>
      MediaQuery.textScalerOf(this).scale(28) > MediaQuery.sizeOf(this).width / 10;
}

/// [words] in which a time stays in one piece at the end of a line, never "8:30" above "am".
String wholeTimes(String words) => words.replaceAll(RegExp(r' (?=[ap]m\b)'), '\u00a0');
