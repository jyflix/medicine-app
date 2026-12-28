import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/reads.dart';

/// [t] without its seconds, for an [EveryMinute] that builds every minute.
DateTime minuteOf(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute);

/// The time, a minute at a time: one clock for all that waits for a time of day.
final minuteProvider = NotifierProvider.autoDispose<Minutes, DateTime>(Minutes.new);

/// Gives the minute that is running, and moves on when it is over.
final class Minutes extends Notifier<DateTime> {
  Timer? _next;

  @override
  DateTime build() {
    ref.watch(clockProvider);
    // A phone that slept has missed its minutes.
    final life = AppLifecycleListener(onShow: _look);
    ref.onDispose(() {
      _next?.cancel();
      life.dispose();
    });
    return _wait();
  }

  void _look() => state = _wait();

  /// Gives the minute that is running, and looks again when it is over.
  DateTime _wait() {
    final now = ref.read(clockProvider)();
    _next?.cancel();
    _next = Timer(
      const Duration(minutes: 1) - Duration(seconds: now.second, milliseconds: now.millisecond),
      _look,
    );
    return minuteOf(now);
  }
}

/// Follows the clock: looks at it every minute and builds again when what [read] makes of the
/// time has changed. For "in 40 min", for a dose that becomes late, and for midnight.
class EveryMinute<T> extends ConsumerWidget {
  const EveryMinute({super.key, required this.read, required this.builder});

  final T Function(DateTime now) read;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clock = ref.watch(clockProvider);
    ref.watch(minuteProvider.select((_) => read(clock())));
    return builder(context, read(clock()));
  }
}
