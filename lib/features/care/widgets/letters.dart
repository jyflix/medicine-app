import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';

export '../../common/layout.dart' show wholeTimes;

/// How the care pages tell that letters are very large.
extension LargeLetters on BuildContext {
  /// Whether letters are larger than the settings of the app make them, because the phone itself
  /// is set to very large ones. Words need the whole width then.
  ///
  /// Up to there every page keeps its shape, and a name that is too long for its line gets a
  /// little smaller.
  bool get largeLetters => letters > 1.42;
}
