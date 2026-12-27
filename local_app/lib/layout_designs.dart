import 'package:flutter/material.dart';

import 'app/app_destination.dart';

part 'layout_designs_picker.dart';

enum MoneyLayoutNav { bottom, top, drawer, floating, rail, side }

enum MoneyCalendarStructure {
  classic,
  summaryFirst,
  calendarFirst,
  ledger,
  dashboard,
  wide,
  bento,
  planner,
  glass,
  minimal,
  insights,
  colourBlocks,
}

enum MoneyAddPlacement {
  floatingRight,
  floatingCenter,
  openingCard,
  monthBar,
  closingCard,
}

class MoneyLayoutSpec {
  final int id;
  final String name;
  final String description;
  final bool dark;
  final bool wideFocused;
  final MoneyLayoutNav navigation;
  final MoneyCalendarStructure calendarStructure;
  final Color canvas;
  final Color surface;
  final Color surfaceAlt;
  final Color primary;
  final Color secondary;
  final Color border;
  final Color positive;
  final Color negative;
  final Color muted;
  final Color dayTotal;
  final double radius;
  final double buttonRadius;
  final double cardElevation;
  final IconData motifIcon;
  final Color backdropStart;
  final Color backdropEnd;
  final double backdropOpacity;
  final double buttonHeight;
  final double navExtent;
  final MoneyAddPlacement addPlacement;
  final bool glassSurface;

  const MoneyLayoutSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.dark,
    required this.wideFocused,
    required this.navigation,
    required this.calendarStructure,
    required this.canvas,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.secondary,
    required this.border,
    required this.positive,
    required this.negative,
    required this.muted,
    required this.dayTotal,
    required this.radius,
    required this.buttonRadius,
    required this.cardElevation,
    this.motifIcon = Icons.auto_awesome_rounded,
    this.backdropStart = Colors.transparent,
    this.backdropEnd = Colors.transparent,
    this.backdropOpacity = 0.08,
    this.buttonHeight = 42,
    this.navExtent = 64,
    this.addPlacement = MoneyAddPlacement.floatingRight,
    this.glassSurface = false,
  });
}

class MoneyLayoutTokens {
  final double pagePadding;
  final double sectionGap;
  final double titleSize;
  final double bodySize;
  final double iconSize;
  final double borderWidth;
  final double controlHorizontalPadding;

  const MoneyLayoutTokens({
    required this.pagePadding,
    required this.sectionGap,
    required this.titleSize,
    required this.bodySize,
    required this.iconSize,
    required this.borderWidth,
    required this.controlHorizontalPadding,
  });
}

extension MoneyLayoutDesignTokens on MoneyLayoutSpec {
  MoneyLayoutTokens get tokens => switch (calendarStructure) {
    MoneyCalendarStructure.ledger => const MoneyLayoutTokens(
      pagePadding: 10,
      sectionGap: 6,
      titleSize: 19,
      bodySize: 13,
      iconSize: 20,
      borderWidth: 1.2,
      controlHorizontalPadding: 12,
    ),
    MoneyCalendarStructure.minimal => const MoneyLayoutTokens(
      pagePadding: 12,
      sectionGap: 8,
      titleSize: 20,
      bodySize: 13.5,
      iconSize: 20,
      borderWidth: 1,
      controlHorizontalPadding: 14,
    ),
    MoneyCalendarStructure.dashboard ||
    MoneyCalendarStructure.bento ||
    MoneyCalendarStructure.insights => const MoneyLayoutTokens(
      pagePadding: 16,
      sectionGap: 12,
      titleSize: 22,
      bodySize: 14,
      iconSize: 22,
      borderWidth: 1,
      controlHorizontalPadding: 18,
    ),
    MoneyCalendarStructure.wide => const MoneyLayoutTokens(
      pagePadding: 18,
      sectionGap: 12,
      titleSize: 22,
      bodySize: 14,
      iconSize: 22,
      borderWidth: 1,
      controlHorizontalPadding: 18,
    ),
    MoneyCalendarStructure.planner ||
    MoneyCalendarStructure.summaryFirst => const MoneyLayoutTokens(
      pagePadding: 14,
      sectionGap: 10,
      titleSize: 21,
      bodySize: 13.5,
      iconSize: 21,
      borderWidth: 1,
      controlHorizontalPadding: 16,
    ),
    MoneyCalendarStructure.colourBlocks => const MoneyLayoutTokens(
      pagePadding: 16,
      sectionGap: 12,
      titleSize: 22,
      bodySize: 15,
      iconSize: 24,
      borderWidth: 1,
      controlHorizontalPadding: 18,
    ),
    MoneyCalendarStructure.glass => const MoneyLayoutTokens(
      pagePadding: 14,
      sectionGap: 10,
      titleSize: 21,
      bodySize: 13.5,
      iconSize: 21,
      borderWidth: 0.9,
      controlHorizontalPadding: 16,
    ),
    MoneyCalendarStructure.calendarFirst ||
    MoneyCalendarStructure.classic => const MoneyLayoutTokens(
      pagePadding: 12,
      sectionGap: 8,
      titleSize: 20,
      bodySize: 13.5,
      iconSize: 20,
      borderWidth: 1,
      controlHorizontalPadding: 14,
    ),
  };
}

const int colourBlocksLayoutId = 16;

const moneyLayouts = <MoneyLayoutSpec>[
  MoneyLayoutSpec(
    id: 0,
    name: 'Ocean Tide',
    description:
        'Airy coastal glass with a permanent side rail and wave-inspired surfaces.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.side,
    calendarStructure: MoneyCalendarStructure.glass,
    canvas: Color(0xFFEAF7FC),
    surface: Color(0xFFF7FCFF),
    surfaceAlt: Color(0xFFDDF3FA),
    primary: Color(0xFF087CB8),
    secondary: Color(0xFF19A9C5),
    border: Color(0xFF9DD6E5),
    positive: Color(0xFF16845A),
    negative: Color(0xFFC54848),
    muted: Color(0xFF4D7282),
    dayTotal: Color(0xFF0A6E9B),
    radius: 22,
    buttonRadius: 18,
    cardElevation: 1,
    motifIcon: Icons.water_rounded,
    backdropStart: Color(0xFFCDEFFC),
    backdropEnd: Color(0xFFF4FBFE),
    backdropOpacity: 0.12,
    buttonHeight: 44,
    navExtent: 72,
    addPlacement: MoneyAddPlacement.monthBar,
    glassSurface: true,
  ),
  MoneyLayoutSpec(
    id: 1,
    name: 'Sun Glow',
    description:
        'Warm sunrise dashboard with generous cards and a large centre add action.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.bottom,
    calendarStructure: MoneyCalendarStructure.dashboard,
    canvas: Color(0xFFFFF3DA),
    surface: Color(0xFFFFFBF1),
    surfaceAlt: Color(0xFFFFE8B9),
    primary: Color(0xFFF28B22),
    secondary: Color(0xFFE0A42D),
    border: Color(0xFFE9BF78),
    positive: Color(0xFF37834C),
    negative: Color(0xFFC34E42),
    muted: Color(0xFF775D3E),
    dayTotal: Color(0xFFD66E18),
    radius: 20,
    buttonRadius: 22,
    cardElevation: 2,
    motifIcon: Icons.wb_sunny_rounded,
    backdropStart: Color(0xFFFFD980),
    backdropEnd: Color(0xFFFFF8E8),
    backdropOpacity: 0.14,
    buttonHeight: 48,
    navExtent: 72,
    addPlacement: MoneyAddPlacement.floatingCenter,
  ),
  MoneyLayoutSpec(
    id: 2,
    name: 'Forest Cabin',
    description:
        'Deep woodland planner with sturdy side controls and natural card textures.',
    dark: true,
    wideFocused: false,
    navigation: MoneyLayoutNav.side,
    calendarStructure: MoneyCalendarStructure.planner,
    canvas: Color(0xFF102419),
    surface: Color(0xFF183524),
    surfaceAlt: Color(0xFF244A33),
    primary: Color(0xFF62C77B),
    secondary: Color(0xFFC69B4A),
    border: Color(0xFF3E6548),
    positive: Color(0xFF6ED58C),
    negative: Color(0xFFFF8177),
    muted: Color(0xFFB4C7B4),
    dayTotal: Color(0xFF245F39),
    radius: 14,
    buttonRadius: 12,
    cardElevation: 1,
    motifIcon: Icons.forest_rounded,
    backdropStart: Color(0xFF0A1D12),
    backdropEnd: Color(0xFF25472D),
    backdropOpacity: 0.13,
    buttonHeight: 42,
    navExtent: 78,
    addPlacement: MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id: 3,
    name: 'Desert Ledger',
    description:
        'Structured finance-book layout with square controls and desert warmth.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.top,
    calendarStructure: MoneyCalendarStructure.ledger,
    canvas: Color(0xFFF6E5C7),
    surface: Color(0xFFFFF5E3),
    surfaceAlt: Color(0xFFF2D5A7),
    primary: Color(0xFF9A4C1E),
    secondary: Color(0xFFC7802D),
    border: Color(0xFFCB9E68),
    positive: Color(0xFF4F7E45),
    negative: Color(0xFFB54438),
    muted: Color(0xFF765D47),
    dayTotal: Color(0xFF8B451F),
    radius: 3,
    buttonRadius: 3,
    cardElevation: 0,
    motifIcon: Icons.landscape_rounded,
    backdropStart: Color(0xFFE7B66F),
    backdropEnd: Color(0xFFFFF1D8),
    backdropOpacity: 0.11,
    buttonHeight: 38,
    navExtent: 54,
    addPlacement: MoneyAddPlacement.closingCard,
  ),
  MoneyLayoutSpec(
    id: 4,
    name: 'Sakura Pastel',
    description:
        'Notebook-like cherry blossom theme with soft side navigation and rounded controls.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.side,
    calendarStructure: MoneyCalendarStructure.planner,
    canvas: Color(0xFFFFF2F7),
    surface: Color(0xFFFFFBFD),
    surfaceAlt: Color(0xFFFFE2EE),
    primary: Color(0xFFD85B96),
    secondary: Color(0xFFAE78D3),
    border: Color(0xFFE8B8CD),
    positive: Color(0xFF43805A),
    negative: Color(0xFFC84E67),
    muted: Color(0xFF806778),
    dayTotal: Color(0xFFB4497C),
    radius: 18,
    buttonRadius: 18,
    cardElevation: 1,
    motifIcon: Icons.local_florist_rounded,
    backdropStart: Color(0xFFFFDDEB),
    backdropEnd: Color(0xFFF5E8FF),
    backdropOpacity: 0.12,
    buttonHeight: 44,
    navExtent: 70,
    addPlacement: MoneyAddPlacement.monthBar,
  ),
  MoneyLayoutSpec(
    id: 5,
    name: 'Tropical Bento',
    description:
        'Bright modular finance tiles, strong colour blocks and large top-level actions.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.top,
    calendarStructure: MoneyCalendarStructure.bento,
    canvas: Color(0xFFEAF9EF),
    surface: Color(0xFFFBFFFC),
    surfaceAlt: Color(0xFFDDF5E4),
    primary: Color(0xFF159447),
    secondary: Color(0xFF19A6C7),
    border: Color(0xFFA9D7B4),
    positive: Color(0xFF17864A),
    negative: Color(0xFFD05044),
    muted: Color(0xFF4F755F),
    dayTotal: Color(0xFF137B57),
    radius: 24,
    buttonRadius: 14,
    cardElevation: 2,
    motifIcon: Icons.eco_rounded,
    backdropStart: Color(0xFFCFF3D5),
    backdropEnd: Color(0xFFFFF4C7),
    backdropOpacity: 0.13,
    buttonHeight: 50,
    navExtent: 76,
    addPlacement: MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id: 6,
    name: 'Aurora Glass',
    description:
        'Translucent violet-blue panels over an aurora-inspired midnight background.',
    dark: true,
    wideFocused: false,
    navigation: MoneyLayoutNav.side,
    calendarStructure: MoneyCalendarStructure.glass,
    canvas: Color(0xFF10152E),
    surface: Color(0xFF1C2444),
    surfaceAlt: Color(0xFF28345F),
    primary: Color(0xFF8D72FF),
    secondary: Color(0xFF3DD9E8),
    border: Color(0xFF48547A),
    positive: Color(0xFF56D9A0),
    negative: Color(0xFFFF7F92),
    muted: Color(0xFFB6BEDA),
    dayTotal: Color(0xFF4B46A5),
    radius: 24,
    buttonRadius: 20,
    cardElevation: 2,
    motifIcon: Icons.auto_awesome_rounded,
    backdropStart: Color(0xFF24105C),
    backdropEnd: Color(0xFF063A55),
    backdropOpacity: 0.16,
    buttonHeight: 46,
    navExtent: 74,
    addPlacement: MoneyAddPlacement.floatingRight,
    glassSurface: true,
  ),
  MoneyLayoutSpec(
    id: 7,
    name: 'Mountain Scenic',
    description:
        'Quiet alpine layout with restrained monochrome controls and scenic breathing room.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.top,
    calendarStructure: MoneyCalendarStructure.minimal,
    canvas: Color(0xFFF2F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE8EFF3),
    primary: Color(0xFF315C73),
    secondary: Color(0xFF6D8796),
    border: Color(0xFFC6D4DC),
    positive: Color(0xFF387654),
    negative: Color(0xFFB84C4C),
    muted: Color(0xFF60727D),
    dayTotal: Color(0xFF315C73),
    radius: 8,
    buttonRadius: 8,
    cardElevation: 0,
    motifIcon: Icons.terrain_rounded,
    backdropStart: Color(0xFFDDEAF0),
    backdropEnd: Color(0xFFF9FBFC),
    backdropOpacity: 0.10,
    buttonHeight: 38,
    navExtent: 48,
    addPlacement: MoneyAddPlacement.monthBar,
  ),
  MoneyLayoutSpec(
    id: 8,
    name: 'Midnight Neon',
    description:
        'High-energy city-night dashboard with glowing dock controls and a centre action.',
    dark: true,
    wideFocused: false,
    navigation: MoneyLayoutNav.floating,
    calendarStructure: MoneyCalendarStructure.dashboard,
    canvas: Color(0xFF070817),
    surface: Color(0xFF11142B),
    surfaceAlt: Color(0xFF1B2042),
    primary: Color(0xFF8C3DFF),
    secondary: Color(0xFF00D8FF),
    border: Color(0xFF343A67),
    positive: Color(0xFF24E6A3),
    negative: Color(0xFFFF567C),
    muted: Color(0xFFA7AFD0),
    dayTotal: Color(0xFF31228C),
    radius: 18,
    buttonRadius: 28,
    cardElevation: 3,
    motifIcon: Icons.location_city_rounded,
    backdropStart: Color(0xFF13003E),
    backdropEnd: Color(0xFF00283E),
    backdropOpacity: 0.16,
    buttonHeight: 50,
    navExtent: 78,
    addPlacement: MoneyAddPlacement.floatingCenter,
    glassSurface: true,
  ),
  MoneyLayoutSpec(
    id: 9,
    name: 'Coastal Breeze',
    description:
        'Landscape-first coastal workspace with permanent navigation and day details.',
    dark: false,
    wideFocused: true,
    navigation: MoneyLayoutNav.rail,
    calendarStructure: MoneyCalendarStructure.wide,
    canvas: Color(0xFFEAF5FA),
    surface: Color(0xFFFAFDFF),
    surfaceAlt: Color(0xFFDCEEF6),
    primary: Color(0xFF2C83B8),
    secondary: Color(0xFF40A8C4),
    border: Color(0xFFABD0DF),
    positive: Color(0xFF2D8058),
    negative: Color(0xFFC24A45),
    muted: Color(0xFF567486),
    dayTotal: Color(0xFF216B92),
    radius: 16,
    buttonRadius: 12,
    cardElevation: 1,
    motifIcon: Icons.sailing_rounded,
    backdropStart: Color(0xFFCFEAF6),
    backdropEnd: Color(0xFFF7FCFF),
    backdropOpacity: 0.10,
    buttonHeight: 42,
    navExtent: 68,
    addPlacement: MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id: 10,
    name: 'Sunset Copper',
    description:
        'Copper sunset finance dashboard with a strong side menu and insight-heavy cards.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.drawer,
    calendarStructure: MoneyCalendarStructure.insights,
    canvas: Color(0xFFF8E1C5),
    surface: Color(0xFFFFF3E4),
    surfaceAlt: Color(0xFFF1C89E),
    primary: Color(0xFFB85A24),
    secondary: Color(0xFF8C5A32),
    border: Color(0xFFD09E70),
    positive: Color(0xFF4F7D47),
    negative: Color(0xFFB5443C),
    muted: Color(0xFF785B43),
    dayTotal: Color(0xFF9A4B24),
    radius: 12,
    buttonRadius: 10,
    cardElevation: 1,
    motifIcon: Icons.wb_twilight_rounded,
    backdropStart: Color(0xFFECA85B),
    backdropEnd: Color(0xFFFFE8C7),
    backdropOpacity: 0.13,
    buttonHeight: 44,
    navExtent: 66,
    addPlacement: MoneyAddPlacement.closingCard,
  ),
  MoneyLayoutSpec(
    id: 11,
    name: 'Garden Mint',
    description:
        'Fresh botanical layout with oversized round controls and soft mint cards.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.floating,
    calendarStructure: MoneyCalendarStructure.bento,
    canvas: Color(0xFFEEF8EC),
    surface: Color(0xFFFCFFFA),
    surfaceAlt: Color(0xFFDFF1DC),
    primary: Color(0xFF3C9561),
    secondary: Color(0xFF63A5B5),
    border: Color(0xFFB8D7B7),
    positive: Color(0xFF328457),
    negative: Color(0xFFC4524C),
    muted: Color(0xFF5D7660),
    dayTotal: Color(0xFF347A54),
    radius: 30,
    buttonRadius: 30,
    cardElevation: 2,
    motifIcon: Icons.yard_rounded,
    backdropStart: Color(0xFFD8F0D4),
    backdropEnd: Color(0xFFF7F2D3),
    backdropOpacity: 0.13,
    buttonHeight: 52,
    navExtent: 82,
    addPlacement: MoneyAddPlacement.floatingCenter,
  ),
  MoneyLayoutSpec(
    id: 12,
    name: 'Arctic Blue',
    description:
        'Icy sidebar card stack with crisp blue totals and compact planning controls.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.side,
    calendarStructure: MoneyCalendarStructure.calendarFirst,
    canvas: Color(0xFFEAF4FB),
    surface: Color(0xFFF9FCFF),
    surfaceAlt: Color(0xFFDDEBF7),
    primary: Color(0xFF2777B8),
    secondary: Color(0xFF5CA8D3),
    border: Color(0xFFAAC9E0),
    positive: Color(0xFF307D58),
    negative: Color(0xFFC24C4C),
    muted: Color(0xFF557086),
    dayTotal: Color(0xFF245F9A),
    radius: 14,
    buttonRadius: 12,
    cardElevation: 1,
    motifIcon: Icons.ac_unit_rounded,
    backdropStart: Color(0xFFD7ECFA),
    backdropEnd: Color(0xFFF8FCFF),
    backdropOpacity: 0.12,
    buttonHeight: 42,
    navExtent: 74,
    addPlacement: MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id: 13,
    name: 'Vintage Ledger',
    description:
        'Retro finance-book styling with compact rectangular controls and paper warmth.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.drawer,
    calendarStructure: MoneyCalendarStructure.ledger,
    canvas: Color(0xFFF0DFC1),
    surface: Color(0xFFFFF3D7),
    surfaceAlt: Color(0xFFE8D0A8),
    primary: Color(0xFF7B4C25),
    secondary: Color(0xFF9A6B39),
    border: Color(0xFFB79367),
    positive: Color(0xFF557444),
    negative: Color(0xFFA84A3D),
    muted: Color(0xFF6F5A45),
    dayTotal: Color(0xFF70431F),
    radius: 4,
    buttonRadius: 4,
    cardElevation: 0,
    motifIcon: Icons.menu_book_rounded,
    backdropStart: Color(0xFFE2C28F),
    backdropEnd: Color(0xFFFFEED0),
    backdropOpacity: 0.11,
    buttonHeight: 38,
    navExtent: 60,
    addPlacement: MoneyAddPlacement.openingCard,
  ),
  MoneyLayoutSpec(
    id: 14,
    name: 'Lavender Mist',
    description:
        'Soft lavender interface with pill controls, airy spacing and calm rounded panels.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.top,
    calendarStructure: MoneyCalendarStructure.summaryFirst,
    canvas: Color(0xFFF6F0FC),
    surface: Color(0xFFFFFBFF),
    surfaceAlt: Color(0xFFEDE0F7),
    primary: Color(0xFF8B63C7),
    secondary: Color(0xFFD175B0),
    border: Color(0xFFD5C1E5),
    positive: Color(0xFF4A815F),
    negative: Color(0xFFC35368),
    muted: Color(0xFF74667E),
    dayTotal: Color(0xFF7655AE),
    radius: 26,
    buttonRadius: 28,
    cardElevation: 1,
    motifIcon: Icons.spa_rounded,
    backdropStart: Color(0xFFE8D8F6),
    backdropEnd: Color(0xFFFFEFF7),
    backdropOpacity: 0.12,
    buttonHeight: 46,
    navExtent: 62,
    addPlacement: MoneyAddPlacement.monthBar,
  ),
  MoneyLayoutSpec(
    id: 15,
    name: 'Slate Executive',
    description:
        'Dark landscape executive workspace with restrained gold accents and strong panels.',
    dark: true,
    wideFocused: true,
    navigation: MoneyLayoutNav.rail,
    calendarStructure: MoneyCalendarStructure.wide,
    canvas: Color(0xFF11171D),
    surface: Color(0xFF1A222A),
    surfaceAlt: Color(0xFF242E38),
    primary: Color(0xFFD3AA52),
    secondary: Color(0xFF7CA6BF),
    border: Color(0xFF3C4B57),
    positive: Color(0xFF63C990),
    negative: Color(0xFFFF7470),
    muted: Color(0xFFAAB5BE),
    dayTotal: Color(0xFF2B4658),
    radius: 8,
    buttonRadius: 6,
    cardElevation: 1,
    motifIcon: Icons.business_center_rounded,
    backdropStart: Color(0xFF0C1116),
    backdropEnd: Color(0xFF202B34),
    backdropOpacity: 0.10,
    buttonHeight: 40,
    navExtent: 66,
    addPlacement: MoneyAddPlacement.closingCard,
  ),
  MoneyLayoutSpec(
    id: colourBlocksLayoutId,
    name: 'Colour Blocks',
    description:
        'Bold colour-coded payments, the whole week on screen and your balance up top.',
    dark: false,
    wideFocused: false,
    navigation: MoneyLayoutNav.bottom,
    calendarStructure: MoneyCalendarStructure.colourBlocks,
    canvas: Color(0xFFE9EDF7),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF1F4FB),
    primary: Color(0xFF3A45D6),
    secondary: Color(0xFFB8358F),
    border: Color(0xFF7D88AE),
    positive: Color(0xFF0B7A5B),
    negative: Color(0xFFB3261E),
    muted: Color(0xFF4A5478),
    dayTotal: Color(0xFF3A45D6),
    radius: 20,
    buttonRadius: 23,
    cardElevation: 0,
    motifIcon: Icons.grid_view_rounded,
    buttonHeight: 50,
    navExtent: 74,
    addPlacement: MoneyAddPlacement.monthBar,
  ),
];

MoneyLayoutSpec moneyLayout(int index) =>
    moneyLayouts[index.clamp(0, moneyLayouts.length - 1).toInt()];

const _colourBlocksDark = MoneyLayoutSpec(
  id: colourBlocksLayoutId,
  name: 'Colour Blocks',
  description:
      'Bold colour-coded payments, the whole week on screen and your balance up top.',
  dark: true,
  wideFocused: false,
  navigation: MoneyLayoutNav.bottom,
  calendarStructure: MoneyCalendarStructure.colourBlocks,
  canvas: Color(0xFF0B1026),
  surface: Color(0xFF1B2348),
  surfaceAlt: Color(0xFF252F5C),
  primary: Color(0xFFF5C022),
  secondary: Color(0xFFBBA8F7),
  border: Color(0xFF7F8BB8),
  positive: Color(0xFF4FD3A5),
  negative: Color(0xFFFF9A8F),
  muted: Color(0xFFAEB7DC),
  dayTotal: Color(0xFF3A45D6),
  radius: 20,
  buttonRadius: 23,
  cardElevation: 0,
  motifIcon: Icons.grid_view_rounded,
  buttonHeight: 50,
  navExtent: 74,
  addPlacement: MoneyAddPlacement.monthBar,
);

extension MoneyLayoutBrightness on MoneyLayoutSpec {
  bool get isColourBlocks =>
      calendarStructure == MoneyCalendarStructure.colourBlocks;

  /// Colour Blocks has its own light and dark palettes. Other presets keep a
  /// single native palette.
  MoneyLayoutSpec forBrightness(Brightness brightness) =>
      isColourBlocks && brightness == Brightness.dark
      ? _colourBlocksDark
      : this;
}

class MoneyThemeBackdrop extends StatelessWidget {
  final MoneyLayoutSpec layout;
  final Widget child;
  const MoneyThemeBackdrop({
    super.key,
    required this.layout,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (layout.isColourBlocks) {
      return Material(color: theme.scaffoldBackgroundColor, child: child);
    }
    final nativeBrightness =
        layout.dark == (theme.brightness == Brightness.dark);
    final backdropStart = nativeBrightness
        ? layout.backdropStart
        : theme.scaffoldBackgroundColor;
    final backdropCanvas = nativeBrightness
        ? layout.canvas
        : theme.scaffoldBackgroundColor;
    final backdropEnd = nativeBrightness
        ? layout.backdropEnd
        : theme.colorScheme.surfaceContainerLow;
    final primaryMotif = nativeBrightness
        ? layout.primary
        : theme.colorScheme.primary;
    final secondaryMotif = nativeBrightness
        ? layout.secondary
        : theme.colorScheme.secondary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final motifSize = (constraints.maxWidth * 0.70)
            .clamp(120.0, 420.0)
            .toDouble();
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [backdropStart, backdropCanvas, backdropEnd],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: -motifSize * 0.18,
                top: -motifSize * 0.16,
                child: IgnorePointer(
                  child: Icon(
                    layout.motifIcon,
                    size: motifSize,
                    color: primaryMotif.withValues(
                      alpha: layout.backdropOpacity,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: -motifSize * 0.28,
                bottom: -motifSize * 0.34,
                child: IgnorePointer(
                  child: Icon(
                    layout.motifIcon,
                    size: motifSize * 0.72,
                    color: secondaryMotif.withValues(
                      alpha: layout.backdropOpacity * 0.72,
                    ),
                  ),
                ),
              ),
              child,
            ],
          ),
        );
      },
    );
  }
}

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
  final Color dayTotal;
  final Color onDayTotal;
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
    required this.dayTotal,
    required this.onDayTotal,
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
  final dayTotal = moneyReadableHighlight(
    nativeBrightness ? layout.dayTotal : primary,
    surfaceAlt,
    alternateBackground: surface,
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
    dayTotal: dayTotal,
    onDayTotal: moneyReadableForeground(dayTotal),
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
  required bool compact,
  required bool highContrast,
  required int brightnessLevel,
  required bool reduceAnimation,
}) {
  layout = layout.forBrightness(brightness);
  final isDark = brightness == Brightness.dark;
  final fontFamily = layout.isColourBlocks ? 'Figtree' : null;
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
  final tokens = layout.tokens;
  final baseTextTheme = ThemeData(
    fontFamily: fontFamily,
    brightness: brightness,
    useMaterial3: true,
  ).textTheme;
  final presetTextTheme = baseTextTheme.copyWith(
    bodyMedium: baseTextTheme.bodyMedium?.copyWith(fontSize: tokens.bodySize),
    titleMedium: baseTextTheme.titleMedium?.copyWith(
      fontSize: tokens.titleSize - 2,
      fontWeight: FontWeight.w800,
    ),
    titleLarge: baseTextTheme.titleLarge?.copyWith(
      fontSize: tokens.titleSize,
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
    // Keep compact presets horizontally dense without shrinking vertical
    // touch targets below the 48dp Android accessibility minimum.
    visualDensity: VisualDensity(horizontal: compact ? -2 : -1, vertical: 0),
    textTheme: presetTextTheme,
    iconTheme: IconThemeData(size: tokens.iconSize, color: onSurface),
    scaffoldBackgroundColor: canvas,
    canvasColor: canvas,
    dividerColor: border,
    appBarTheme: AppBarTheme(
      backgroundColor: layout.navigation == MoneyLayoutNav.top
          ? surface
          : canvas,
      foregroundColor: onSurface,
      elevation: layout.cardElevation,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: tokens.titleSize,
        fontWeight: FontWeight.w900,
        color: onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: layout.cardElevation,
      margin: EdgeInsets.symmetric(vertical: tokens.sectionGap / 2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(layout.radius),
        side: layout.isColourBlocks && !highContrast
            ? BorderSide.none
            : BorderSide(
                color: border,
                width: highContrast
                    ? tokens.borderWidth + 0.5
                    : tokens.borderWidth,
              ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: primary.withValues(alpha: isDark ? 0.24 : 0.18),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? primary : muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w900
              : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? primary : muted,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: primary.withValues(alpha: isDark ? 0.24 : 0.18),
      selectedIconTheme: IconThemeData(color: primary),
      unselectedIconTheme: IconThemeData(color: muted),
      selectedLabelTextStyle: TextStyle(
        color: primary,
        fontWeight: FontWeight.w900,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: muted,
        fontWeight: FontWeight.w600,
      ),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: surface),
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
        minimumSize: Size(
          0,
          layout.buttonHeight < 48 ? 48 : layout.buttonHeight,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.controlHorizontalPadding,
        ),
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
        minimumSize: Size(
          0,
          layout.buttonHeight < 48 ? 48 : layout.buttonHeight,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.controlHorizontalPadding,
        ),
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
      contentPadding: EdgeInsets.symmetric(horizontal: tokens.pagePadding),
    ),
    bottomSheetTheme: layout.isColourBlocks
        ? BottomSheetThemeData(
            backgroundColor: surface,
            modalBackgroundColor: surface,
          )
        : null,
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
