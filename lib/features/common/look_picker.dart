import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/reveal.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';

/// Light, dark or whatever the phone does, as three small living pictures of the app. The
/// scooter rides in the one that is on. Choosing another peels the new look open from the
/// finger.
class LookPicker extends ConsumerStatefulWidget {
  const LookPicker({super.key});

  @override
  ConsumerState<LookPicker> createState() => _LookPickerState();
}

class _LookPickerState extends ConsumerState<LookPicker> {
  /// Where the finger last came down.
  Offset? _touch;

  void _choose(BuildContext tile, ThemeMode mode) {
    void change() =>
        ref.read(settingsProvider.notifier).change((settings) => settings.copyWith(theme: mode));
    final next = switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    Haptics.snap();
    if (next == Theme.of(context).brightness) return change();
    final from = _touch ?? globalRect(tile).center;
    RevealHost.of(context).peel(from: from, change: change).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(settingsProvider.select((s) => s.theme));
    return Listener(
      onPointerDown: (e) => _touch = e.position,
      child: Panel(
        // The rings around the pictures reach into the margin.
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Gap.s,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text('Theme', style: context.text.titleMedium),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (mode, name) in const [
                  (ThemeMode.system, 'System'),
                  (ThemeMode.light, 'Light'),
                  (ThemeMode.dark, 'Dark'),
                ])
                  Expanded(
                    child: Builder(
                      builder: (tile) => _Look(
                        mode: mode,
                        name: name,
                        chosen: mode == now,
                        onTap: () => _choose(tile, mode),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Look extends StatelessWidget {
  const _Look({required this.mode, required this.name, required this.chosen, required this.onTap});

  final ThemeMode mode;
  final String name;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Pressable(
      onTap: chosen ? null : onTap,
      selected: chosen,
      label: mode == ThemeMode.system ? 'System, like your phone' : name,
      depth: 0.96,
      child: Column(
        children: [
          Springy(
            target: chosen ? 1 : 0,
            builder: (context, on, child) => CustomPaint(
              painter: _RingPainter(on: on, ring: pal.primary, edge: pal.line),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.all(_RingPainter.room),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_RingPainter.corner),
                child: switch (mode) {
                  ThemeMode.light => _Miniature(Brightness.light, riding: chosen),
                  ThemeMode.dark => _Miniature(Brightness.dark, riding: chosen),
                  ThemeMode.system => Stack(
                    children: [
                      _Miniature(Brightness.light, riding: chosen),
                      ClipPath(
                        clipper: const _Dusk(),
                        child: _Miniature(Brightness.dark, riding: chosen),
                      ),
                    ],
                  ),
                },
              ),
            ),
          ),
          const SizedBox(height: Gap.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              name,
              style: context.text.labelLarge!.copyWith(color: chosen ? pal.primaryText : pal.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// A hairline around every picture, so that each stands out from a page of its own colour,
/// and a ring around the one that is on.
class _RingPainter extends CustomPainter {
  const _RingPainter({required this.on, required this.ring, required this.edge});

  final double on;
  final Color ring, edge;

  static const room = 6.0, corner = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final picture = (Offset.zero & size).deflate(room);
    canvas.drawRRect(
      RRect.fromRectAndRadius(picture.inflate(0.5), const Radius.circular(corner)),
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke,
    );
    if (on < 0.02) return;
    // Grows out of the edge of the picture.
    final away = 4.5 * on;
    canvas.drawRRect(
      RRect.fromRectAndRadius(picture.inflate(away), Radius.circular(corner + away)),
      Paint()
        ..color = ring
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * on.clamp(0, 1),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => on != old.on || ring != old.ring || edge != old.edge;
}

/// The app in one look, very small: the street, a line or two and a button.
class _Miniature extends ConsumerWidget {
  const _Miniature(this.brightness, {required this.riding});

  final Brightness brightness;
  final bool riding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = buildTheme(ref.watch(roleProvider) ?? Role.customer, brightness);
    return Theme(
      data: theme,
      child: Builder(
        builder: (context) {
          final pal = context.pal;
          Widget bar(double part, double height, Color color) => FractionallySizedBox(
            widthFactor: part,
            child: DecoratedBox(
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
              child: SizedBox(height: height),
            ),
          );
          return ColoredBox(
            color: pal.bg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RideScene(height: 110, speed: riding ? 1 : 0),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      bar(0.8, 6, pal.ink),
                      bar(0.55, 5, pal.muted),
                      bar(1, 14, pal.primary),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The upper right half, where the night starts.
class _Dusk extends CustomClipper<Path> {
  const _Dusk();

  @override
  Path getClip(Size size) => Path()
    ..moveTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width * 0.1, size.height)
    ..lineTo(size.width * 0.9, 0)
    ..close();

  @override
  bool shouldReclip(_Dusk old) => false;
}
