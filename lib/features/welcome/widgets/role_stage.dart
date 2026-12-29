import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../app/reveal.dart';
import '../../../core/kit.dart';

/// The capsule of a role, large, on the pages where this role signs in or up. Its scene plays with
/// [scene].
///
/// With [melt] the emblem closes to the small capsule that lies across the doors of the app. Those
/// grow out of this very shape, so to the eye it is one capsule all the way from the role picker
/// into the home of the role.
class RoleStage extends StatelessWidget {
  const RoleStage({
    super.key,
    required this.role,
    required this.scene,
    this.melt = kAlwaysDismissedAnimation,
  });

  final Role role;
  final Animation<double> scene, melt;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _StagePainter(role, context.pal.brightness, scene, melt),
    ),
  );
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.role, this.brightness, this.scene, this.melt)
    : super(repaint: Listenable.merge([scene, melt]));

  final Role role;
  final Brightness brightness;
  final Animation<double> scene, melt;

  @override
  void paint(Canvas canvas, Size size) {
    final pal = Pal.of(role, brightness);
    paintDoors(canvas, Offset.zero & size, pal.accent, pal.primary, round: size.height / 2);
    final window = RolePainter.windowOf(size.height) * (1 - Motion.travel.transform(melt.value));
    if (window <= 0) return;
    canvas
      ..save()
      ..translate((size.width - window) / 2, (size.height - window) / 2);
    RoleEmblem.painter(role, brightness, scene.value).paint(canvas, Size.square(window));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      role != old.role || brightness != old.brightness || scene != old.scene || melt != old.melt;
}

/// Lets the capsule of a role fly between the role picker, where the [child] is a [RoleCapsule],
/// and the page where it signs in, where that is a [RoleStage].
class RoleFlight extends StatelessWidget {
  const RoleFlight({super.key, required this.role, required this.child});

  final Role role;
  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? child
      : Hero(
          tag: ('role', role),
          createRectTween: (from, to) => RectTween(begin: from, end: to),
          flightShuttleBuilder: _fly,
          child: child,
        );

  static Widget _fly(
    BuildContext context,
    Animation<double> way,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    final (row, stage) = direction == HeroFlightDirection.push ? (from, to) : (to, from);
    final capsule = (row.widget as Hero).child as RoleCapsule;
    final scene = ((stage.widget as Hero).child as RoleStage).scene;
    final size = (row.findRenderObject()! as RenderBox).size;
    // Words need a Material above them, and there is none between two pages.
    return Material(
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: Listenable.merge([way, scene]),
        builder: (context, words) => CustomPaint(
          painter: RolePainter(
            capsule.role,
            context.pal.brightness,
            art: capsule.art,
            big: way.value,
            scene: scene.value,
          ),
          child: Opacity(opacity: (1 - way.value * 3).clamp(0, 1), child: words),
        ),
        // The words stay as they were set, however large the capsule gets around them.
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: size.width,
          maxWidth: size.width,
          minHeight: size.height,
          maxHeight: size.height,
          child: capsule.face(row),
        ),
      ),
    );
  }
}
