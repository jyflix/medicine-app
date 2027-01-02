import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Keeps the clock above the app and the buttons below it readable, whatever look was chosen in
/// the app itself. The innermost one decides.
///
/// Without it, phones up to Android 14 lay a grey veil over the top of every page.
class PhoneBars extends StatelessWidget {
  const PhoneBars({super.key, this.on, this.below, required this.child});

  /// How bright it is behind the clock, where that is not as bright as the theme.
  final Brightness? on;

  /// The colour at the lower edge, where that is not the background of the theme.
  final Color? below;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: overlayStyleFor(
      on ?? Theme.of(context).brightness,
      // Before Android 10 a page ends above the buttons, which have a strip of their own.
      below: MediaQuery.viewPaddingOf(context).bottom > 0
          ? Colors.transparent
          : below ?? context.pal.bg,
    ),
    child: child,
  );
}
