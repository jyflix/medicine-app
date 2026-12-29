import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import '../theme/app_theme.dart';
import 'motion.dart';
import 'panel.dart';

/// A person: their initials on one of eight colours.
///
/// Pass `AppUser.tint` as [tint], so someone has the same colour everywhere. Set [online]
/// for people who can be on or off duty: a full dot when they are on, a hollow one when
/// they are off. Leave it null to show no dot.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.tint = 0, this.size = 44, this.online});

  final String name;

  /// 0 to 7. Anything else wraps around.
  final int tint;
  final double size;
  final bool? online;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (back, ink) = _tintOf(context, tint);
    // On a small one there is room for one letter that can be read.
    final small = size < 28, letters = _initialsOf(name);
    return Semantics(
      label: switch (online) {
        null => name,
        true => '$name, online',
        false => '$name, offline',
      },
      excludeSemantics: true,
      child: Springy(
        target: online == null ? 0 : 1,
        spring: Motion.bouncy,
        builder: (context, dot, _) => Springy(
          target: online ?? false ? 1 : 0,
          builder: (context, lit, child) => CustomPaint(
            painter: _AvatarPainter(back: back, dot: dot, lit: lit, on: pal.good, off: pal.muted),
            child: child,
          ),
          child: _Initials(
            small ? letters.characters.first : letters,
            size: size,
            ink: ink,
            share: small ? 0.52 : 0.37,
          ),
        ),
      ),
    );
  }
}

/// A few people at once, overlapping, with a count of the rest: the riders on duty, the
/// members of a chat.
class AvatarStack extends StatelessWidget {
  const AvatarStack({super.key, required this.people, this.size = 34, this.max = 4});

  final List<({String name, int tint})> people;
  final double size;

  /// Most circles to show. The last one becomes a count when there are more people.
  final int max;

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return const SizedBox.shrink();
    final pal = context.pal;
    final shown = people.length <= max ? people.length : max - 1;
    final more = people.length - shown;
    final circles = shown + (more > 0 ? 1 : 0);
    final step = size * 0.72;
    return Semantics(
      label: [for (final p in people.take(shown)) p.name, if (more > 0) '$more more'].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        width: size + step * (circles - 1),
        height: size,
        child: Stack(
          children: [
            for (var i = 0; i < circles; i++)
              Positioned(
                left: i * step,
                child: () {
                  final (back, ink) = i < shown
                      ? _tintOf(context, people[i].tint)
                      : (pal.sunken, pal.muted);
                  final covered = i < circles - 1;
                  return CustomPaint(
                    painter: _DiscPainter(back, next: covered ? step : null),
                    // One letter, in the middle of what the next circle leaves free.
                    child: Transform.translate(
                      offset: Offset(covered ? size * -0.09 : 0, 0),
                      child: _Initials(
                        i < shown ? _initialsOf(people[i].name).characters.first : '+$more',
                        size: size,
                        ink: ink,
                      ),
                    ),
                  );
                }(),
              ),
          ],
        ),
      ),
    );
  }
}

/// The icon for each role, for use on its own in a menu or a tag.
extension RoleLook on Role {
  IconData get icon => switch (this) {
    Role.customer => Icons.person_rounded,
    Role.shopkeeper => Icons.storefront_rounded,
    Role.rider => Icons.two_wheeler_rounded,
    Role.admin => Icons.admin_panel_settings_rounded,
    Role.support => Icons.support_agent_rounded,
  };
}

/// Which side of the shop someone is on: the role's icon in that role's own colours,
/// whoever is looking.
class RoleIcon extends StatelessWidget {
  const RoleIcon(this.role, {super.key, this.size = 44});

  final Role role;
  final double size;

  @override
  Widget build(BuildContext context) {
    final own = Pal.of(role, context.pal.brightness);
    return Semantics(
      label: role.label,
      child: IconWell(role.icon, color: own.soft, ink: own.onSoft, size: size),
    );
  }
}

/// Back and ink of each tint, first in light and then in dark. All pass 7:1.
const _tints = [
  (Color(0xFFBDE9D3), Color(0xFF0A4A35), Color(0xFF1F5441), Color(0xFFC3F2DD)),
  (Color(0xFFFFE08F), Color(0xFF4F3900), Color(0xFF5C4710), Color(0xFFFFE9AE)),
  (Color(0xFFFFCDB3), Color(0xFF6E2B08), Color(0xFF6B3A20), Color(0xFFFFDCCB)),
  (Color(0xFFFFC8D4), Color(0xFF701A36), Color(0xFF6C2B40), Color(0xFFFFD6DF)),
  (Color(0xFFDDCEFB), Color(0xFF402482), Color(0xFF463571), Color(0xFFE7DCFF)),
  (Color(0xFFC2DEFC), Color(0xFF103F75), Color(0xFF234B73), Color(0xFFD0E6FF)),
  (Color(0xFFB8E8EC), Color(0xFF0A464E), Color(0xFF1A5058), Color(0xFFC6F1F5)),
  (Color(0xFFDFD8C9), Color(0xFF483B22), Color(0xFF4D4535), Color(0xFFF0E8D6)),
];

(Color, Color) _tintOf(BuildContext context, int tint) {
  final (back, ink, darkBack, darkInk) = _tints[tint % _tints.length];
  return context.pal.isDark ? (darkBack, darkInk) : (back, ink);
}

String _initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final last = parts.length > 1 ? parts.last.characters.first : '';
  return (parts.first.characters.first + last).toUpperCase();
}

class _Initials extends StatelessWidget {
  const _Initials(this.letters, {required this.size, required this.ink, this.share = 0.37});

  final String letters;
  final double size;
  final Color ink;

  /// How large the letters are, compared with the circle.
  final double share;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      child: Text(
        letters,
        maxLines: 1,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: size * share,
          fontWeight: FontWeight.w600,
          height: 1,
          letterSpacing: -0.2,
          color: ink,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
    ),
  );
}

/// The circle with a bite taken out for the dot. The gap is real, so an avatar sits well
/// on any background.
class _AvatarPainter extends CustomPainter {
  const _AvatarPainter({
    required this.back,
    required this.dot,
    required this.lit,
    required this.on,
    required this.off,
  });

  final Color back, on, off;

  /// 0 without a dot, 1 with it.
  final double dot;

  /// 0 hollow, 1 full.
  final double lit;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final disc = Path()..addOval(Offset.zero & size);
    if (dot <= 0.01) {
      canvas.drawPath(disc, Paint()..color = back);
      return;
    }
    final at = Offset(r, r) + Offset.fromDirection(math.pi / 4, r * 0.98);
    final t = lit.clamp(0.0, 1.0);
    // Swells a little on the way from hollow to full, so a change catches the eye.
    final d = r * 0.27 * dot * (1 + 0.22 * math.sin(math.pi * t));
    final bite = Path()..addOval(Rect.fromCircle(center: at, radius: d + r * 0.11 * dot));
    canvas.drawPath(Path.combine(PathOperation.difference, disc, bite), Paint()..color = back);
    // A ring whose line grows until it closes the middle.
    final line = lerpDouble(d * 0.46, d, t)!;
    canvas.drawCircle(
      at,
      d - line / 2,
      Paint()
        ..color = Color.lerp(off, on, t)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = line,
    );
  }

  @override
  bool shouldRepaint(_AvatarPainter old) =>
      back != old.back || dot != old.dot || lit != old.lit || on != old.on || off != old.off;
}

/// A circle that makes room for the one overlapping it, [next] pixels to the right.
class _DiscPainter extends CustomPainter {
  const _DiscPainter(this.color, {this.next});

  final Color color;
  final double? next;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    var disc = Path()..addOval(Offset.zero & size);
    if (next case final next?) {
      final other = Path()
        ..addOval(Rect.fromCircle(center: Offset(r + next, r), radius: r + size.width * 0.055));
      disc = Path.combine(PathOperation.difference, disc, other);
    }
    canvas.drawPath(disc, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DiscPainter old) => color != old.color || next != old.next;
}
