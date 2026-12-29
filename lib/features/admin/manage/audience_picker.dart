import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import 'audience.dart';
import 'three_columns.dart';
import 'tool_tiles.dart' show TileName;

/// Chooses who gets a notification: everyone, or only some of the roles.
class AudiencePicker extends StatelessWidget {
  const AudiencePicker({
    super.key,
    required this.audience,
    required this.value,
    required this.onChanged,
  });

  /// How many people there are of each role.
  final Map<Role, int> audience;

  /// The chosen roles. Null is everyone.
  final Set<Role>? value;
  final ValueChanged<Set<Role>?> onChanged;

  /// After everyone, a first tap means only this role. More of them can be added then, and all of
  /// them are everyone again.
  void _tap(Role role) {
    final roles = {...?value};
    roles.contains(role) ? roles.remove(role) : roles.add(role);
    onChanged(roles.length == audience.length ? null : roles);
  }

  @override
  Widget build(BuildContext context) {
    final roles = audience.keys.toList();
    // Everyone goes first, and takes the columns that the others leave empty.
    final wide = 1 + (3 - (roles.length + 1) % 3) % 3;
    final everyone = (
      wide,
      _Option(
        roles: wide == 1 ? roles.take(3).toList() : roles,
        name: 'Everyone',
        people: audience.values.fold(0, (sum, n) => sum + n),
        chosen: value == null,
        onTap: () => onChanged(null),
      ),
    );
    final tiles = [
      // Where there is one role only, it is everyone.
      if (roles.length > 1) everyone,
      for (final role in roles)
        (
          roles.length > 1 ? 1 : 3,
          _Option(
            roles: [role],
            name: role.people,
            people: audience[role]!,
            chosen: value?.contains(role) ?? roles.length == 1,
            onTap: () => _tap(role),
          ),
        ),
    ];
    final rows = <List<(int, Widget)>>[];
    var free = 0;
    for (final tile in tiles) {
      if (free == 0) {
        rows.add([]);
        free = 3;
      }
      rows.last.add(tile);
      free -= tile.$1;
    }
    return ThreeColumns(rows);
  }
}

/// One choice: the emblems of the [roles], which come alive when it is chosen, and a name.
class _Option extends StatefulWidget {
  const _Option({
    required this.roles,
    required this.name,
    required this.people,
    required this.chosen,
    required this.onTap,
  });

  final List<Role> roles;
  final String name;
  final int people;
  final bool chosen;
  final VoidCallback onTap;

  @override
  State<_Option> createState() => _OptionState();
}

class _OptionState extends State<_Option> with SingleTickerProviderStateMixin {
  late final _scene = AnimationController(vsync: this, duration: Motion.scene);

  @override
  void didUpdateWidget(_Option old) {
    super.didUpdateWidget(old);
    if (widget.chosen && !old.chosen && !Motion.reduced(context)) _scene.forward(from: 0);
  }

  @override
  void dispose() {
    _scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, roomy = context.roomy, chosen = widget.chosen;
    final radius = BorderRadius.circular(24), color = chosen ? pal.soft : pal.surface;
    final emblems = AnimatedBuilder(
      animation: _scene,
      builder: (context, _) =>
          _Emblems(widget.roles, size: roomy ? 54 : 42, rim: color, t: _scene.value),
    );
    return Pressable(
      onTap: widget.onTap,
      label: '${widget.name}, ${count(widget.people, 'person', 'people')}',
      selected: chosen,
      depth: 0.96,
      shape: RoundedRectangleBorder(borderRadius: radius),
      child: AnimatedContainer(
        duration: Motion.quick,
        padding: roomy
            ? const EdgeInsets.fromLTRB(6, 10, 6, 11)
            : const EdgeInsets.fromLTRB(12, 10, 14, 10),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: chosen ? pal.primary : pal.primary.withValues(alpha: 0),
            width: 2.5,
          ),
        ),
        decoration: BoxDecoration(color: color, borderRadius: radius),
        child: roomy
            ? Stack(
                fit: StackFit.passthrough,
                children: [
                  Column(
                    children: [
                      emblems,
                      const SizedBox(height: 5),
                      TileName(widget.name, color: chosen ? pal.onSoft : null),
                    ],
                  ),
                  Positioned(top: 0, right: 4, child: _Tick(chosen)),
                ],
              )
            : Row(
                spacing: Gap.m,
                children: [
                  if (widget.roles.length == 1) emblems,
                  Expanded(
                    child: WholeWords(child: Text(widget.name, style: context.text.titleMedium)),
                  ),
                  _Tick(chosen),
                ],
              ),
      ),
    );
  }
}

/// The emblems of some roles, one over the other like people who stand together.
class _Emblems extends StatelessWidget {
  const _Emblems(this.roles, {required this.size, required this.rim, required this.t});

  final List<Role> roles;
  final double size;

  /// The colour behind them, which sets one apart from the next.
  final Color rim;

  /// See [RoleEmblem.t].
  final double t;

  @override
  Widget build(BuildContext context) {
    // With only three of them there is little room, see [AudiencePicker].
    final step = size * (roles.length > 3 ? 0.68 : 0.4);
    return SizedBox(
      width: size + step * (roles.length - 1),
      height: size,
      child: Stack(
        children: [
          for (final (i, role) in roles.indexed)
            Positioned(
              left: step * i,
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: rim),
                child: RoleEmblem(role, size: size, t: t),
              ),
            ),
        ],
      ),
    );
  }
}

/// Pops in when something is chosen.
class _Tick extends StatelessWidget {
  const _Tick(this.shown);

  final bool shown;

  @override
  Widget build(BuildContext context) => Springy(
    target: shown ? 1 : 0,
    spring: Motion.bouncy,
    builder: (context, t, child) => Transform.scale(scale: t.clamp(0, 1.4), child: child),
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.primary),
      child: SizedBox.square(
        dimension: 22,
        child: Icon(Icons.check_rounded, size: 15, color: context.pal.onPrimary),
      ),
    ),
  );
}
