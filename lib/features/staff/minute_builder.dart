import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/reads.dart';

/// Builds again every minute, for words that go with the time: "Waiting for 4 min". Keep
/// what is inside small, so that a page does not rebuild around it.
class MinuteBuilder extends ConsumerStatefulWidget {
  const MinuteBuilder({super.key, this.since, required this.builder});

  /// Counts whole minutes from here. Otherwise it goes along with the clock on the wall.
  final DateTime? since;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  ConsumerState<MinuteBuilder> createState() => _MinuteBuilderState();
}

class _MinuteBuilderState extends ConsumerState<MinuteBuilder> {
  late final AppLifecycleListener _life;
  Timer? _next;

  @override
  void initState() {
    super.initState();
    // A phone that slept has missed its minutes.
    _life = AppLifecycleListener(onShow: _look);
    _wait();
  }

  @override
  void didUpdateWidget(MinuteBuilder old) {
    super.didUpdateWidget(old);
    if (old.since != widget.since) _wait();
  }

  @override
  void dispose() {
    _next?.cancel();
    _life.dispose();
    super.dispose();
  }

  void _wait() {
    final now = ref.read(clockProvider)();
    final gone = now.difference(widget.since ?? DateTime(now.year)).inMilliseconds;
    _next?.cancel();
    _next = Timer(Duration(milliseconds: 60000 - gone % 60000), _look);
  }

  void _look() {
    if (!mounted) return;
    setState(() {});
    _wait();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, ref.watch(clockProvider)());
}
