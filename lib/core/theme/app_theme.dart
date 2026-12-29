import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart' show Role;

import 'page_move.dart';
import 'palette.dart';
import 'tokens.dart';

export 'letters.dart';
export 'palette.dart';
export 'tokens.dart';

/// Headings, labels and numbers.
const String kDisplayFont = 'Lexend';

/// Everything you read. Built so 0/O and 1/l/I cannot be confused.
const String kBodyFont = 'Atkinson';

/// Short ways to the theme: `context.pal.primary`, `context.text.titleLarge`.
extension ThemeReads on BuildContext {
  Pal get pal => Theme.of(this).extension<Pal>()!;
  TextTheme get text => Theme.of(this).textTheme;

  /// How much larger words are than in the design. For widths that have to grow with them.
  double get letters => MediaQuery.textScalerOf(this).scale(16) / 16;

  /// Whether letters are small enough for things to stand side by side. That is so with every size
  /// in the settings of the app. A phone that is itself set to very large letters needs the whole
  /// width for them, so small pictures are left out and what stood beside goes below.
  bool get roomy => letters < 1.5;
}

/// Big numbers: prices, counts, codes, minutes.
TextStyle numberStyle(double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
    TextStyle(
      fontFamily: kDisplayFont,
      fontSize: size,
      fontWeight: weight,
      height: 1.1,
      letterSpacing: size >= 28 ? -0.8 : -0.2,
      color: color,
      leadingDistribution: TextLeadingDistribution.even,
    );

TextTheme _textTheme(Pal pal) {
  TextStyle head(double size, FontWeight w, double height, double track) => TextStyle(
    fontFamily: kDisplayFont,
    fontSize: size,
    fontWeight: w,
    height: height,
    letterSpacing: track,
    color: pal.ink,
    leadingDistribution: TextLeadingDistribution.even,
  );
  TextStyle body(double size, FontWeight w, {Color? color}) => TextStyle(
    fontFamily: kBodyFont,
    fontSize: size,
    fontWeight: w,
    height: 1.42,
    color: color ?? pal.ink,
    leadingDistribution: TextLeadingDistribution.even,
  );
  return TextTheme(
    displayLarge: head(42, FontWeight.w800, 1.06, -1.4),
    displayMedium: head(34, FontWeight.w800, 1.1, -1),
    displaySmall: head(29, FontWeight.w700, 1.14, -0.7),
    headlineLarge: head(26, FontWeight.w700, 1.18, -0.5),
    headlineMedium: head(23, FontWeight.w700, 1.2, -0.4),
    headlineSmall: head(20, FontWeight.w700, 1.24, -0.3),
    titleLarge: head(18, FontWeight.w600, 1.28, -0.2),
    titleMedium: head(16, FontWeight.w600, 1.3, -0.1),
    titleSmall: head(14, FontWeight.w600, 1.3, 0),
    bodyLarge: body(17, FontWeight.w400),
    bodyMedium: body(15.5, FontWeight.w400),
    bodySmall: body(14, FontWeight.w400, color: pal.muted),
    labelLarge: head(15.5, FontWeight.w600, 1.2, 0),
    labelMedium: head(13, FontWeight.w600, 1.2, 0),
    labelSmall: head(11.5, FontWeight.w600, 1.2, 0.1),
  );
}

/// The Material theme for one role in one brightness, made from [Pal], [Corner] and the two
/// fonts.
ThemeData buildTheme(Role role, Brightness brightness) {
  final pal = Pal.of(role, brightness);
  final text = _textTheme(pal);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: pal.primary,
    onPrimary: pal.onPrimary,
    primaryContainer: pal.soft,
    onPrimaryContainer: pal.onSoft,
    secondary: pal.accent,
    onSecondary: pal.onAccent,
    secondaryContainer: pal.soft,
    onSecondaryContainer: pal.onSoft,
    tertiary: pal.info,
    onTertiary: pal.surface,
    error: pal.bad,
    onError: pal.isDark ? pal.badSoft : Colors.white,
    errorContainer: pal.badSoft,
    onErrorContainer: pal.bad,
    surface: pal.surface,
    onSurface: pal.ink,
    onSurfaceVariant: pal.muted,
    surfaceContainerLowest: pal.bg,
    surfaceContainerLow: pal.surface,
    surfaceContainer: pal.surface,
    surfaceContainerHigh: pal.sunken,
    surfaceContainerHighest: pal.sunken,
    outline: pal.line,
    outlineVariant: pal.line,
    inverseSurface: pal.ink,
    onInverseSurface: pal.bg,
    inversePrimary: pal.accent,
    shadow: pal.shadow,
    surfaceTint: Colors.transparent,
  );

  OutlineInputBorder field(Color color, [double width = 0]) => OutlineInputBorder(
    borderRadius: Corner.medium,
    borderSide: width == 0 ? BorderSide.none : BorderSide(color: color, width: width),
  );
  const buttonPadding = EdgeInsets.symmetric(horizontal: 22, vertical: 15);

  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    extensions: [pal],
    fontFamily: kBodyFont,
    textTheme: text,
    scaffoldBackgroundColor: pal.bg,
    canvasColor: pal.bg,
    dividerColor: pal.line,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values) platform: PageMove(pal),
        TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: const CupertinoPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: pal.bg,
      foregroundColor: pal.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
      systemOverlayStyle: overlayStyleFor(brightness),
    ),
    cardTheme: CardThemeData(
      color: pal.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: Corner.large),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        padding: buttonPadding,
        minimumSize: const Size(48, 52),
        textStyle: text.labelLarge,
        disabledBackgroundColor: pal.sunken,
        disabledForegroundColor: pal.muted,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        padding: buttonPadding,
        minimumSize: const Size(48, 52),
        textStyle: text.labelLarge,
        foregroundColor: pal.ink,
        side: BorderSide(color: pal.line, width: 1.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(48, 48),
        textStyle: text.labelLarge,
        foregroundColor: pal.primaryText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: pal.ink, minimumSize: const Size(48, 48)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: pal.sunken,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      hintStyle: text.bodyMedium!.copyWith(color: pal.muted),
      labelStyle: text.bodyMedium!.copyWith(color: pal.muted),
      floatingLabelStyle: text.labelMedium!.copyWith(color: pal.primaryText),
      helperStyle: text.bodySmall,
      errorStyle: text.bodySmall!.copyWith(color: pal.bad),
      errorMaxLines: 3,
      prefixIconColor: pal.muted,
      suffixIconColor: pal.muted,
      border: field(pal.line),
      enabledBorder: field(pal.line),
      focusedBorder: field(pal.primaryText, 2),
      errorBorder: field(pal.bad, 1.5),
      focusedErrorBorder: field(pal.bad, 2),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: pal.surface,
      selectedColor: pal.primary,
      side: BorderSide(color: pal.line),
      shape: const StadiumBorder(),
      labelStyle: text.labelMedium,
      secondaryLabelStyle: text.labelMedium!.copyWith(color: pal.onPrimary),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      showCheckmark: false,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: pal.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: pal.line,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Corner.sheet)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: pal.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: Corner.large),
      titleTextStyle: text.headlineSmall,
      contentTextStyle: text.bodyMedium,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: pal.muted,
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodySmall,
      contentPadding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 2),
      shape: const RoundedRectangleBorder(borderRadius: Corner.medium),
    ),
    dividerTheme: DividerThemeData(color: pal.line, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: pal.primary,
      linearTrackColor: pal.sunken,
      circularTrackColor: pal.sunken,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(7))),
      side: BorderSide(color: pal.muted, width: 1.8),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: pal.primary,
      inactiveTrackColor: pal.sunken,
      thumbColor: pal.primary,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: pal.primaryText,
      selectionColor: pal.primary.withValues(alpha: 0.28),
      selectionHandleColor: pal.primaryText,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: pal.ink, borderRadius: Corner.small),
      textStyle: text.labelMedium!.copyWith(color: pal.bg),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
  );
}

/// Symbols of the phone that stay readable on a page of the given brightness. [below] is the colour
/// behind its buttons.
SystemUiOverlayStyle overlayStyleFor(Brightness brightness, {Color below = Colors.transparent}) {
  final icons = brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: icons,
    statusBarBrightness: brightness,
    systemNavigationBarColor: below,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}
