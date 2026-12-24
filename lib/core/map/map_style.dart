import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// The colours of the drawn town, mixed from the app's own palette so a map belongs to the
/// screen around it in light and in dark.
@immutable
final class MapTones {
  const MapTones._({
    required this.land,
    required this.block,
    required this.blockAlt,
    required this.plaza,
    required this.street,
    required this.avenue,
    required this.park,
    required this.lawn,
    required this.tree,
    required this.treeShade,
    required this.water,
    required this.ripple,
    required this.roof,
    required this.wall,
  });

  factory MapTones.of(Pal pal) {
    Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
    return pal.isDark
        ? MapTones._(
            land: mix(pal.bg, pal.surface, 0.5),
            block: mix(pal.surface, pal.sunken, 0.15),
            blockAlt: mix(pal.surface, pal.sunken, 0.45),
            plaza: mix(pal.surface, pal.warnSoft, 0.35),
            street: mix(pal.sunken, pal.line, 0.9),
            avenue: mix(pal.line, pal.muted, 0.1),
            park: mix(pal.surface, pal.goodSoft, 0.85),
            lawn: mix(pal.goodSoft, pal.good, 0.1),
            tree: mix(pal.goodSoft, pal.good, 0.24),
            treeShade: mix(pal.goodSoft, pal.bg, 0.5),
            water: mix(pal.infoSoft, pal.bg, 0.12),
            ripple: mix(pal.infoSoft, pal.info, 0.16),
            roof: mix(pal.sunken, pal.line, 0.55),
            wall: mix(pal.bg, Colors.black, 0.25),
          )
        : MapTones._(
            land: mix(pal.bg, pal.sunken, 0.35),
            block: mix(pal.sunken, pal.line, 0.12),
            blockAlt: mix(pal.sunken, pal.line, 0.42),
            plaza: mix(pal.sunken, pal.warnSoft, 0.8),
            street: pal.surface,
            avenue: mix(pal.surface, pal.warnSoft, 0.45),
            park: mix(pal.goodSoft, pal.good, 0.07),
            lawn: mix(pal.goodSoft, pal.good, 0.14),
            tree: mix(pal.goodSoft, pal.good, 0.34),
            treeShade: mix(pal.goodSoft, pal.good, 0.52),
            water: mix(pal.infoSoft, pal.info, 0.13),
            ripple: mix(pal.infoSoft, pal.surface, 0.6),
            roof: mix(pal.surface, pal.bg, 0.35),
            wall: mix(pal.line, pal.muted, 0.16),
          );
  }

  final Color land, block, blockAlt, plaza;
  final Color street, avenue;
  final Color park, lawn, tree, treeShade;
  final Color water, ripple;
  final Color roof, wall;
}
