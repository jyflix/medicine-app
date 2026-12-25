import 'package:material_ui/material_ui.dart';

/// Something that crosses the screen once, above every page, and is gone afterwards. Nobody can
/// touch it and no screen reader hears it.
class Flight extends StatefulWidget {
  const Flight._({
    required this.time,
    required this.at,
    required this.onReach,
    required this.onOver,
    required this.builder,
  });

  /// [onReach] runs once: when it is [at] this share of its way, or when it ends before that
  /// because the app closes under it.
  static void launch(
    OverlayState overlay, {
    required Duration time,
    required double at,
    required VoidCallback onReach,
    required Widget Function(Animation<double> way) builder,
  }) {
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Flight._(
        time: time,
        at: at,
        onReach: onReach,
        onOver: () => entry
          ..remove()
          ..dispose(),
        builder: builder,
      ),
    );
    overlay.insert(entry);
  }

  final Duration time;
  final double at;
  final VoidCallback onReach, onOver;
  final Widget Function(Animation<double> way) builder;

  @override
  State<Flight> createState() => _FlightState();
}

class _FlightState extends State<Flight> with SingleTickerProviderStateMixin {
  late final _way = AnimationController(vsync: this, duration: widget.time);
  bool _reached = false;

  @override
  void initState() {
    super.initState();
    _way
      ..addListener(() {
        if (_way.value >= widget.at) _reach();
      })
      ..forward().whenCompleteOrCancel(() {
        _reach();
        widget.onOver();
      });
  }

  void _reach() {
    if (_reached) return;
    _reached = true;
    widget.onReach();
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: ExcludeSemantics(child: widget.builder(_way)));
}
