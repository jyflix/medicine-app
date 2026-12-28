import 'package:material_ui/material_ui.dart';

export '../../common/layout.dart' show wholeTimes;

/// How the care pages tell that letters are large.
extension LargeLetters on BuildContext {
  /// Whether letters are so large for this screen that words need the whole width. A capsule,
  /// words and a time do not fit side by side then.
  bool get largeLetters =>
      MediaQuery.textScalerOf(this).scale(28) > MediaQuery.sizeOf(this).width / 10;
}
