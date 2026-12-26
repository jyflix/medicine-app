import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

/// Every colour in the app, for one role in one brightness.
///
/// The idea: each role is a two-tone capsule. [primary] is one half and [accent] is the
/// other, so the colour on screen always tells you whose side of the shop you are on.
/// Read it with `context.pal`.
@immutable
final class Pal extends ThemeExtension<Pal> {
  const Pal({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.onAccent,
    required this.soft,
    required this.onSoft,
    required this.primaryText,
    required this.bg,
    required this.surface,
    required this.sunken,
    required this.line,
    required this.ink,
    required this.muted,
    required this.good,
    required this.goodSoft,
    required this.warn,
    required this.warnSoft,
    required this.bad,
    required this.badSoft,
    required this.info,
    required this.infoSoft,
    required this.shadow,
  });

  factory Pal.of(Role role, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final (primary, onPrimary, soft, onSoft, primaryText) = switch ((role, dark)) {
      (Role.customer, false) => (0xFF087F5B, 0xFFFFFFFF, 0xFFD9F2E6, 0xFF05513A, 0xFF067352),
      (Role.customer, true) => (0xFF2FC48D, 0xFF03251A, 0xFF123A2C, 0xFFA9EFD0, 0xFF5FDDAE),
      (Role.shopkeeper, false) => (0xFF2554D0, 0xFFFFFFFF, 0xFFDFE8FF, 0xFF163A98, 0xFF2350C8),
      (Role.shopkeeper, true) => (0xFF7DA2FF, 0xFF071A4A, 0xFF1B2C5C, 0xFFC9D8FF, 0xFF9DB9FF),
      (Role.rider, false) => (0xFFFF7A1F, 0xFF2B1000, 0xFFFFE8D6, 0xFF7A3200, 0xFFB24A00),
      (Role.rider, true) => (0xFFFF8E3D, 0xFF2B1000, 0xFF43230E, 0xFFFFD3B0, 0xFFFFA766),
      (Role.admin, false) => (0xFF7A2E74, 0xFFFFFFFF, 0xFFF8E3F3, 0xFF5A1D55, 0xFF7A2E74),
      (Role.admin, true) => (0xFFE08AD6, 0xFF3A0A36, 0xFF43203F, 0xFFF8D0F1, 0xFFEBA3E2),
      (Role.support, false) => (0xFF0B6E80, 0xFFFFFFFF, 0xFFD6F1F5, 0xFF084C59, 0xFF0A6677),
      (Role.support, true) => (0xFF4CC3D6, 0xFF04252C, 0xFF123A42, 0xFFB5EDF6, 0xFF74D5E5),
    };
    final (accent, onAccent) = switch (role) {
      Role.customer => (0xFFFFD45E, 0xFF3A2A00),
      Role.shopkeeper => (0xFFFFB899, 0xFF4A1B05),
      Role.rider => (0xFFDDF26B, 0xFF2A3300),
      Role.admin => (0xFFFFC4DD, 0xFF4F0E33),
      Role.support => (0xFFFF9F8F, 0xFF4D1007),
    };
    return Pal(
      brightness: brightness,
      primary: Color(primary),
      onPrimary: Color(onPrimary),
      accent: Color(accent),
      onAccent: Color(onAccent),
      soft: Color(soft),
      onSoft: Color(onSoft),
      primaryText: Color(primaryText),
      bg: dark ? const Color(0xFF0B1310) : const Color(0xFFF2F6F3),
      surface: dark ? const Color(0xFF15211C) : const Color(0xFFFFFFFF),
      sunken: dark ? const Color(0xFF1D2B26) : const Color(0xFFE7EEEA),
      line: dark ? const Color(0xFF2A3A34) : const Color(0xFFD8E2DC),
      ink: dark ? const Color(0xFFECF4F0) : const Color(0xFF0E1F19),
      muted: dark ? const Color(0xFFA2B3AB) : const Color(0xFF50625A),
      good: dark ? const Color(0xFF6CDB8D) : const Color(0xFF147538),
      goodSoft: dark ? const Color(0xFF143722) : const Color(0xFFDDF5E3),
      warn: dark ? const Color(0xFFFFC46B) : const Color(0xFF955200),
      warnSoft: dark ? const Color(0xFF3E2B0A) : const Color(0xFFFFEFD1),
      bad: dark ? const Color(0xFFFF9A92) : const Color(0xFFC22A2A),
      badSoft: dark ? const Color(0xFF471C1A) : const Color(0xFFFDE3E1),
      info: dark ? const Color(0xFF9CC5FF) : const Color(0xFF1F5FB8),
      infoSoft: dark ? const Color(0xFF172F52) : const Color(0xFFE0ECFC),
      shadow: dark ? const Color(0x66000000) : const Color(0x1A10352A),
    );
  }

  final Brightness brightness;

  /// First half of the capsule: main buttons, headers, the active tab.
  final Color primary;
  final Color onPrimary;

  /// Second half of the capsule: badges, highlights, celebration. Same in both themes.
  final Color accent;
  final Color onAccent;

  /// A quiet tint of [primary] for chips, icon wells and selected rows.
  final Color soft;
  final Color onSoft;

  /// [primary] adjusted so it is readable as text on [bg], [surface] and [soft].
  final Color primaryText;

  /// Page background.
  final Color bg;

  /// Cards and sheets.
  final Color surface;

  /// Wells inside cards: text fields, tracks, skeletons.
  final Color sunken;

  /// Hairlines.
  final Color line;
  final Color ink;

  /// Supporting text. Passes 4.5:1 on [bg], [surface] and [sunken].
  final Color muted;

  final Color good, goodSoft;
  final Color warn, warnSoft;
  final Color bad, badSoft;
  final Color info, infoSoft;
  final Color shadow;

  bool get isDark => brightness == Brightness.dark;

  /// Lies over the page while something else has the attention: a sheet, a page that rises.
  Color get scrim => isDark ? const Color(0x8C000000) : const Color(0x730B1F18);

  /// One soft shadow for things that float. Cards sit flat.
  List<BoxShadow> get lift => [
    BoxShadow(color: shadow, blurRadius: 24, offset: const Offset(0, 10), spreadRadius: -6),
  ];

  @override
  Pal copyWith() => this;

  @override
  Pal lerp(Pal? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return Pal(
      brightness: t < 0.5 ? brightness : other.brightness,
      primary: mix(primary, other.primary),
      onPrimary: mix(onPrimary, other.onPrimary),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      soft: mix(soft, other.soft),
      onSoft: mix(onSoft, other.onSoft),
      primaryText: mix(primaryText, other.primaryText),
      bg: mix(bg, other.bg),
      surface: mix(surface, other.surface),
      sunken: mix(sunken, other.sunken),
      line: mix(line, other.line),
      ink: mix(ink, other.ink),
      muted: mix(muted, other.muted),
      good: mix(good, other.good),
      goodSoft: mix(goodSoft, other.goodSoft),
      warn: mix(warn, other.warn),
      warnSoft: mix(warnSoft, other.warnSoft),
      bad: mix(bad, other.bad),
      badSoft: mix(badSoft, other.badSoft),
      info: mix(info, other.info),
      infoSoft: mix(infoSoft, other.infoSoft),
      shadow: mix(shadow, other.shadow),
    );
  }
}
