import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// Waits with news until somebody is there to see it. What was dealt with on another page
/// folds away when they come back, in front of their eyes, and not behind the page above.
class WhenSeen<T> extends StatefulWidget {
  const WhenSeen({super.key, required this.value, required this.builder});

  final T value;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<WhenSeen<T>> createState() => _WhenSeenState<T>();
}

class _WhenSeenState<T> extends State<WhenSeen<T>> {
  late T _shown = widget.value;
  bool _here = true;

  /// Runs while the page above is still leaving.
  Timer? _soon;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final here = TickerMode.valuesOf(context).enabled;
    if (here == _here) return;
    _here = here;
    _soon?.cancel();
    _soon = !here
        ? null
        : Timer(Motion.base, () {
            if (mounted) setState(() => _shown = widget.value);
          });
  }

  @override
  void didUpdateWidget(WhenSeen<T> old) {
    super.didUpdateWidget(old);
    if (_here && !(_soon?.isActive ?? false)) _shown = widget.value;
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shown);
}
