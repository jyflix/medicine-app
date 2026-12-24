import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/reads.dart';

/// [t] without its seconds, for a [Ticking] that builds every minute.
DateTime minuteOf(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute);

/// Follows the clock: looks at it every minute and builds again when what [read] makes of the
/// time has changed. For "in 40 min", for a dose that becomes late, and for midnight.
class Ticking<T> extends ConsumerStatefulWidget {
  const Ticking({super.key, required this.read, required this.builder});

  final T Function(DateTime now) read;
  final Widget Function(BuildContext context, T value) builder;

  @override
  ConsumerState<Ticking<T>> createState() => _TickingState<T>();
}

class _TickingState<T> extends ConsumerState<Ticking<T>> {
  late final AppLifecycleListener _life;
  Timer? _next;
  late T _shown;

  @override
  void initState() {
    super.initState();
    // A phone that slept has missed its minutes.
    _life = AppLifecycleListener(onShow: _look);
    _wait();
  }

  @override
  void dispose() {
    _next?.cancel();
    _life.dispose();
    super.dispose();
  }

  void _wait() {
    final now = ref.read(clockProvider)();
    _next?.cancel();
    _next = Timer(
      const Duration(minutes: 1) - Duration(seconds: now.second, milliseconds: now.millisecond),
      _look,
    );
  }

  void _look() {
    if (!mounted) return;
    if (widget.read(ref.read(clockProvider)()) != _shown) setState(() {});
    _wait();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _shown = widget.read(ref.watch(clockProvider)()));
}
