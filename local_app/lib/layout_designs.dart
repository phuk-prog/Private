import 'package:flutter/material.dart';

/// The colours for one brightness of the app's look.
class MoneyLayoutSpec {
  final bool dark;
  final Color canvas;
  final Color surface;
  final Color surfaceAlt;
  final Color primary;
  final Color secondary;
  final Color border;
  final Color positive;
  final Color negative;
  final Color muted;

  const MoneyLayoutSpec({
    required this.dark,
    required this.canvas,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.secondary,
    required this.border,
    required this.positive,
    required this.negative,
    required this.muted,
  });

  double get radius => 20;
  double get buttonRadius => 23;
  double get buttonHeight => 50;

  MoneyLayoutSpec forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? colourBlocksDark : colourBlocks;
}

/// The one look, in light and dark.
const colourBlocks = MoneyLayoutSpec(
  dark: false,
  canvas: Color(0xFFE9EDF7),
  surface: Color(0xFFFFFFFF),
  surfaceAlt: Color(0xFFF1F4FB),
  primary: Color(0xFF3A45D6),
  secondary: Color(0xFFB8358F),
  border: Color(0xFF7D88AE),
  positive: Color(0xFF0B7A5B),
  negative: Color(0xFFB3261E),
  muted: Color(0xFF4A5478),
);

const colourBlocksDark = MoneyLayoutSpec(
  dark: true,
  canvas: Color(0xFF0B1026),
  surface: Color(0xFF1B2348),
  surfaceAlt: Color(0xFF252F5C),
  primary: Color(0xFFF5C022),
  secondary: Color(0xFFBBA8F7),
  border: Color(0xFF7F8BB8),
  positive: Color(0xFF4FD3A5),
  negative: Color(0xFFFF9A8F),
  muted: Color(0xFFAEB7DC),
);

double moneyContrastRatio(Color a, Color b) {
  final aLum = a.computeLuminance();
  final bLum = b.computeLuminance();
  final lighter = aLum > bLum ? aLum : bLum;
  final darker = aLum > bLum ? bLum : aLum;
  return (lighter + 0.05) / (darker + 0.05);
}

Color moneyReadableForeground(Color background) {
  const dark = Color(0xFF071820);
  const light = Colors.white;
  return moneyContrastRatio(dark, background) >=
          moneyContrastRatio(light, background)
      ? dark
      : light;
}

/// Keeps a preset's hue but forces highlights away from similarly bright
/// surfaces. Light backgrounds receive darker accents; dark backgrounds
/// receive lighter accents. This is deliberately shared by every preset so
/// user-selected colours can never turn important controls into low-contrast
/// decoration.
Color moneyReadableHighlight(
  Color requested,
  Color background, {
  Color? alternateBackground,
  double minimumRatio = 4.5,
}) {
  bool passes(Color candidate) =>
      moneyContrastRatio(candidate, background) >= minimumRatio &&
      (alternateBackground == null ||
          moneyContrastRatio(candidate, alternateBackground) >= minimumRatio);
  if (passes(requested)) return requested;

  final backgrounds = <Color>[
    background,
    if (alternateBackground != null) alternateBackground,
  ];
  final averageLuminance =
      backgrounds.fold<double>(
        0,
        (sum, color) => sum + color.computeLuminance(),
      ) /
      backgrounds.length;
  final lighten = averageLuminance < 0.35;
  final hsl = HSLColor.fromColor(requested);
  final targetLightness = lighten ? 0.96 : 0.10;

  for (var step = 1; step <= 32; step++) {
    final t = step / 32.0;
    final next = hsl.lightness + (targetLightness - hsl.lightness) * t;
    final candidate = hsl
        .withLightness(next.clamp(0.0, 1.0).toDouble())
        .toColor();
    if (passes(candidate)) return candidate;
  }

  const darkFallback = Color(0xFF071820);
  const lightFallback = Colors.white;
  if (passes(lightFallback)) return lightFallback;
  if (passes(darkFallback)) return darkFallback;
  return moneyContrastRatio(lightFallback, background) >=
          moneyContrastRatio(darkFallback, background)
      ? lightFallback
      : darkFallback;
}

class MoneyLayoutColors {
  final Color canvas;
  final Color surface;
  final Color surfaceAlt;
  final Color primary;
  final Color secondary;
  final Color border;
  final Color positive;
  final Color negative;
  final Color muted;
  final Color onSurface;

  const MoneyLayoutColors({
    required this.canvas,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.secondary,
    required this.border,
    required this.positive,
    required this.negative,
    required this.muted,
    required this.onSurface,
  });
}

/// Resolves a layout palette against the user's current light/dark preference.
/// Every semantic highlight is contrast-checked against the surfaces where it
/// is used, rather than trusting the raw preset swatch.
MoneyLayoutColors moneyLayoutColors(
  BuildContext context,
  MoneyLayoutSpec preset,
) {
  final theme = Theme.of(context);
  final layout = preset.forBrightness(theme.brightness);
  final scheme = theme.colorScheme;
  final nativeBrightness = layout.dark == (theme.brightness == Brightness.dark);
  final canvas = nativeBrightness
      ? layout.canvas
      : theme.scaffoldBackgroundColor;
  final surface = nativeBrightness ? layout.surface : scheme.surface;
  final surfaceAlt = nativeBrightness
      ? layout.surfaceAlt
      : scheme.surfaceContainerHigh;
  final primary = moneyReadableHighlight(
    scheme.primary,
    surface,
    alternateBackground: canvas,
    minimumRatio: 4.8,
  );
  final secondary = moneyReadableHighlight(
    nativeBrightness ? layout.secondary : scheme.secondary,
    surface,
    alternateBackground: surfaceAlt,
  );
  final border = moneyReadableHighlight(
    nativeBrightness ? layout.border : theme.dividerColor,
    surface,
    alternateBackground: canvas,
    minimumRatio: 3,
  );
  final positive = moneyReadableHighlight(
    scheme.tertiary,
    surface,
    alternateBackground: surfaceAlt,
  );
  final negative = moneyReadableHighlight(
    scheme.error,
    surface,
    alternateBackground: surfaceAlt,
  );
  final muted = moneyReadableHighlight(
    nativeBrightness ? layout.muted : scheme.onSurfaceVariant,
    surface,
    alternateBackground: surfaceAlt,
  );
  return MoneyLayoutColors(
    canvas: canvas,
    surface: surface,
    surfaceAlt: surfaceAlt,
    primary: primary,
    secondary: secondary,
    border: border,
    positive: positive,
    negative: negative,
    muted: muted,
    onSurface: moneyReadableForeground(surface),
  );
}

class MoneyNoTransitionsPageTransitionsBuilder extends PageTransitionsBuilder {
  const MoneyNoTransitionsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

ThemeData moneyLayoutTheme({
  required MoneyLayoutSpec layout,
  required Brightness brightness,
  required Color accent,
  required bool highContrast,
  required int brightnessLevel,
  required bool reduceAnimation,
}) {
  layout = layout.forBrightness(brightness);
  final isDark = brightness == Brightness.dark;
  final fontFamily = 'Figtree';
  final nativeBrightness = layout.dark == isDark;
  final seeded = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  );

  Color tone(Color value) {
    final amount = (brightnessLevel.clamp(1, 3) - 1) * 0.045;
    return Color.lerp(value, Colors.white, amount)!;
  }

  final canvas = tone(
    nativeBrightness
        ? layout.canvas
        : (isDark ? const Color(0xFF0B1520) : seeded.surfaceContainerLowest),
  );
  final surface = tone(nativeBrightness ? layout.surface : seeded.surface);
  final surfaceAlt = tone(
    nativeBrightness
        ? layout.surfaceAlt
        : (isDark ? seeded.surfaceContainerHigh : seeded.surfaceContainerLow),
  );

  final primary = moneyReadableHighlight(
    accent,
    surface,
    alternateBackground: canvas,
    minimumRatio: highContrast ? 5.0 : 4.5,
  );
  final secondary = moneyReadableHighlight(
    nativeBrightness ? layout.secondary : seeded.secondary,
    surface,
    alternateBackground: surfaceAlt,
  );
  final positive = moneyReadableHighlight(
    nativeBrightness ? layout.positive : seeded.tertiary,
    surface,
    alternateBackground: surfaceAlt,
  );
  final negative = moneyReadableHighlight(
    nativeBrightness ? layout.negative : seeded.error,
    surface,
    alternateBackground: surfaceAlt,
  );
  final muted = moneyReadableHighlight(
    nativeBrightness ? layout.muted : seeded.onSurfaceVariant,
    surface,
    alternateBackground: surfaceAlt,
  );
  final baseBorder = nativeBrightness ? layout.border : seeded.outlineVariant;
  final border = moneyReadableHighlight(
    highContrast
        ? (isDark ? Colors.white70 : const Color(0xFF40515B))
        : baseBorder,
    surface,
    alternateBackground: canvas,
    minimumRatio: highContrast ? 4.5 : 3,
  );
  final onSurface = moneyReadableForeground(surface);
  final onPrimary = moneyReadableForeground(primary);
  final onSecondary = moneyReadableForeground(secondary);
  final onPositive = moneyReadableForeground(positive);
  final onNegative = moneyReadableForeground(negative);
  final baseTextTheme = ThemeData(
    fontFamily: fontFamily,
    brightness: brightness,
    useMaterial3: true,
  ).textTheme;
  final presetTextTheme = baseTextTheme.copyWith(
    bodyLarge: baseTextTheme.bodyLarge?.copyWith(letterSpacing: 0),
    labelLarge: baseTextTheme.labelLarge?.copyWith(letterSpacing: 0),
    bodyMedium: baseTextTheme.bodyMedium?.copyWith(
      fontSize: 15,
      letterSpacing: 0,
    ),
    titleMedium: baseTextTheme.titleMedium?.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w800,
    ),
    titleLarge: baseTextTheme.titleLarge?.copyWith(
      fontSize: 22,
      fontWeight: FontWeight.w900,
    ),
  );

  final scheme = seeded.copyWith(
    primary: primary,
    onPrimary: onPrimary,
    secondary: secondary,
    onSecondary: onSecondary,
    tertiary: positive,
    onTertiary: onPositive,
    error: negative,
    onError: onNegative,
    surface: surface,
    onSurface: onSurface,
    onSurfaceVariant: muted,
    outline: border,
    outlineVariant: border,
  );

  const noTransitions = MoneyNoTransitionsPageTransitionsBuilder();
  final transitionTheme = reduceAnimation
      ? const PageTransitionsTheme(
          builders: <TargetPlatform, PageTransitionsBuilder>{
            TargetPlatform.android: noTransitions,
            TargetPlatform.fuchsia: noTransitions,
            TargetPlatform.iOS: noTransitions,
            TargetPlatform.linux: noTransitions,
            TargetPlatform.macOS: noTransitions,
            TargetPlatform.windows: noTransitions,
          },
        )
      : const PageTransitionsTheme();

  return ThemeData(
    fontFamily: fontFamily,
    colorScheme: scheme,
    brightness: brightness,
    useMaterial3: true,
    pageTransitionsTheme: transitionTheme,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity(horizontal: -1, vertical: 0),
    textTheme: presetTextTheme,
    iconTheme: IconThemeData(size: 24, color: onSurface),
    scaffoldBackgroundColor: canvas,
    canvasColor: canvas,
    dividerColor: border,
    appBarTheme: AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 22,
        fontWeight: FontWeight.w900,
        color: onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.radius),
        side: !highContrast
            ? BorderSide.none
            : BorderSide(color: border, width: 1.5),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 74,
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 26,
          color: states.contains(WidgetState.selected) ? primary : muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: fontFamily,
          fontSize: 12.5,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? primary : muted,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceAlt,
      labelStyle: TextStyle(color: muted),
      hintStyle: TextStyle(color: muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(layout.buttonRadius),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(layout.buttonRadius),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(layout.buttonRadius),
        borderSide: BorderSide(color: primary, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        minimumSize: Size(0, layout.buttonHeight),
        padding: EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.buttonRadius),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: highContrast ? onSurface : primary,
        side: BorderSide(
          color: highContrast ? border : primary,
          width: highContrast ? 1.6 : 1.2,
        ),
        minimumSize: Size(0, layout.buttonHeight),
        padding: EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.buttonRadius),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: highContrast ? onSurface : primary,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.buttonRadius),
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: primary,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.buttonRadius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      textStyle: TextStyle(color: onSurface, fontFamily: fontFamily),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.buttonRadius),
        side: BorderSide(color: border),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: TextStyle(color: onSurface),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceAlt,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.buttonRadius),
        ),
      ),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(surface),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(layout.buttonRadius),
            side: BorderSide(color: border),
          ),
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? onPrimary : muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? primary
            : border.withValues(alpha: 0.72),
      ),
      trackOutlineColor: WidgetStatePropertyAll(border),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? onPrimary : onSurface,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? primary : surfaceAlt,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: border)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(layout.buttonRadius),
          ),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: surface,
      headerForegroundColor: onSurface,
      subHeaderForegroundColor: onSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.radius + 2),
        side: BorderSide(color: border),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: onPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.buttonRadius + 4),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surfaceAlt,
      selectedColor: primary.withValues(alpha: isDark ? 0.26 : 0.20),
      labelStyle: TextStyle(color: onSurface, fontFamily: fontFamily),
      side: BorderSide(color: border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.buttonRadius),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: primary,
      textColor: onSurface,
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      modalBackgroundColor: surface,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.radius + 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: primary,
      contentTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: onPrimary,
        fontWeight: FontWeight.w700,
      ),
      actionTextColor: onPrimary,
    ),
  );
}
